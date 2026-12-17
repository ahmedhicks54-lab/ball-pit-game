--!strict
--[[
	GameService: the server's rules. The server owns coins, bag contents,
	upgrades and unlocked levels; the client only *asks*.

	Balls are physics objects on the client (hundreds of them would be too much
	network traffic). For every pit the server keeps a "generation": how many
	balls the client should have (ids 1..spawnCount) and which ids were already
	vacuumed. When the client vacuums a ball it sends its id, and the server
	checks:
	  * the level is unlocked and the generation matches,
	  * the id is real and not already taken,
	  * the bag has room,
	  * the player is standing near that pit (within vacuum range),
	  * the rate is possible for their vacuum (token bucket).
	Anything rejected is sent back so the client can put the ball back.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)
local Types = require(ReplicatedStorage.Shared.Types)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local PlayerData = require(script.Parent.PlayerData)
local Testing = require(script.Parent.Testing)

local GOLDEN = Balance.GOLDEN_LEVEL

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ClientReady = Remotes:WaitForChild("ClientReady") :: RemoteEvent
local Collect = Remotes:WaitForChild("Collect") :: RemoteEvent
local CollectRejected = Remotes:WaitForChild("CollectRejected") :: RemoteEvent
local PlayerStateRemote = Remotes:WaitForChild("PlayerState") :: RemoteEvent
local LevelStateRemote = Remotes:WaitForChild("LevelState") :: RemoteEvent
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent
local Buy = Remotes:WaitForChild("Buy") :: RemoteFunction

local MAX_IDS_PER_BATCH = 150
local RANGE_SLACK = 14 -- extra studs allowed for lag and character size
local RATE_SLACK = 1.5 -- how much faster than the vacuum's rate we tolerate
local DEPOSIT_CHECK_INTERVAL = 0.25

type PitState = {
	generation: number,
	spawnCount: number,
	collected: { [number]: boolean },
	collectedCount: number,
	emptied: boolean, -- a refill is on its way
}

type Session = {
	player: Player,
	profile: PlayerData.Profile,
	pits: { [number]: PitState },
	tokens: number,
	lastTokenTime: number,
	ackSeq: number,
	clientReady: boolean,
	started: boolean,
	lastBuy: number,
}

local GameService = {}

local sessions: { [Player]: Session } = {}

local function hasHeavenly(session: Session): boolean
	return session.player:GetAttribute(Monetization.HEAVENLY_ATTRIBUTE) == true
end

local function hasInfinite(session: Session): boolean
	return session.player:GetAttribute(Monetization.INFINITE_ATTRIBUTE) == true
end

local function hasGolden(session: Session): boolean
	return session.player:GetAttribute(Monetization.GOLDEN_ATTRIBUTE) == true
end

-- Levels whose pit you may vacuum and whose deposit pad you may use.
local function canUseLevel(session: Session, level: number): boolean
	if level == GOLDEN then
		return hasGolden(session)
	end
	return level >= 1 and level <= session.profile.data.unlockedLevel
end

local function bagCapacity(session: Session): number
	return Balance.bagCapacityFor(session.profile.data.bagTier, hasInfinite(session))
end

local function vacuumOf(session: Session): Balance.VacuumInfo
	return Balance.vacuumFor(session.profile.data.vacuumTier, hasHeavenly(session))
end

local function sendPlayerState(session: Session)
	local data = session.profile.data
	local state: Types.PlayerState = {
		coins = data.coins,
		bag = data.bag,
		bagCapacity = bagCapacity(session),
		vacuumTier = data.vacuumTier,
		bagTier = data.bagTier,
		unlockedLevel = data.unlockedLevel,
		frontierCollected = data.frontierCollected,
		completed = data.completed,
		ackSeq = session.ackSeq,
		heavenlyVacuum = hasHeavenly(session),
		infiniteBag = hasInfinite(session),
	}
	PlayerStateRemote:FireClient(session.player, state)
	-- VacuumTool and everyone's clients read these to dress the character.
	session.player:SetAttribute("VacuumTier", data.vacuumTier)
	session.player:SetAttribute("BagTier", data.bagTier)
end

local function sendPit(session: Session, level: number, refill: boolean)
	local pit = session.pits[level]
	local state: Types.LevelState = {
		level = level,
		generation = pit.generation,
		spawnCount = pit.spawnCount - pit.collectedCount,
		refill = refill,
	}
	-- On (re)send we renumber: the client gets ids 1..remaining. Rebuild the
	-- server side to match so both agree.
	if pit.collectedCount > 0 then
		pit.generation += 1
		state.generation = pit.generation
		pit.spawnCount = state.spawnCount
		pit.collected = {}
		pit.collectedCount = 0
	end
	LevelStateRemote:FireClient(session.player, state)
end

local function newPit(spawnCount: number, generation: number): PitState
	return { generation = generation, spawnCount = spawnCount, collected = {}, collectedCount = 0, emptied = false }
end

local function setupPits(session: Session)
	local data = session.profile.data
	for level = 1, data.unlockedLevel do
		local pitSize = Balance.Levels[level].pitSize
		if level == data.unlockedLevel and not data.completed then
			-- The frontier pit may have been refilled a few times already.
			session.pits[level] = newPit(pitSize - data.frontierCollected % pitSize, 1)
		else
			session.pits[level] = newPit(pitSize, 1)
		end
	end
	session.pits[GOLDEN] = newPit(Balance.GOLDEN_PIT_SIZE, 1)
end

local function startSession(session: Session)
	if session.started or not session.clientReady then
		return
	end
	session.started = true
	sendPlayerState(session)
	for level = 1, session.profile.data.unlockedLevel do
		sendPit(session, level, false)
	end
	if hasGolden(session) then
		sendPit(session, GOLDEN, false)
	end
	if PlayerData.isSaving() then
		local data = session.profile.data
		local text = if session.profile.existed
			then `Save loaded: level {data.unlockedLevel}`
			else "No save found, starting fresh"
		task.delay(2, function()
			if session.player.Parent then
				Notify:FireClient(session.player, "Message", text)
			end
		end)
	else
		-- Only happens in Studio: tell the tester why nothing will be kept.
		task.delay(3, function()
			local text = if RunService:IsStudio()
				then "Progress is NOT saving in Studio. Turn on Game Settings > Security > Enable Studio Access to API Services."
				else "Progress is NOT saving: " .. PlayerData.lastError
			Notify:FireClient(session.player, "Message", text)
		end)
	end
end

local function refillPit(session: Session, level: number)
	local pitSize = Balance.Levels[level].pitSize
	local old = session.pits[level]
	session.pits[level] = newPit(pitSize, (old and old.generation or 0) + 1)
	sendPit(session, level, true)
	Notify:FireClient(session.player, "Refill", level)
end

-- You have vacuumed the frontier level's goal: open its red wall.
local function advanceLevel(session: Session, level: number)
	local data = session.profile.data
	if level == data.unlockedLevel and not data.completed then
		if level < Balance.LEVEL_COUNT then
			data.unlockedLevel = level + 1
			data.frontierCollected = 0
			session.pits[level + 1] = newPit(Balance.Levels[level + 1].pitSize, 1)
			Notify:FireClient(session.player, "LevelCleared", level)
			sendPit(session, level + 1, false)
		else
			data.completed = true
			data.frontierCollected = 0
			Notify:FireClient(session.player, "GameComplete", level)
		end
		task.spawn(function()
			if PlayerData.save(session.profile, false) and session.player.Parent then
				Notify:FireClient(session.player, "Message", "Progress saved!")
			end
		end)
	end
end

-- Every pit refills from its pipes when it is empty.
local function onPitEmptied(session: Session, level: number)
	local delay = if level == GOLDEN then Balance.GOLDEN_REFILL_DELAY else 1.5
	task.delay(delay, function()
		if sessions[session.player] == session then
			refillPit(session, level)
			sendPlayerState(session)
		end
	end)
end

local function takeToken(session: Session): boolean
	local vacuum = vacuumOf(session)
	local now = os.clock()
	local rate = vacuum.suckRate * RATE_SLACK
	local burst = math.max(6, vacuum.suckRate * 3)
	session.tokens = math.min(burst, session.tokens + (now - session.lastTokenTime) * rate)
	session.lastTokenTime = now
	if session.tokens >= 1 then
		session.tokens -= 1
		return true
	end
	return false
end

local function isNearPit(session: Session, level: number): boolean
	local character = session.player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false
	end
	local vacuum = vacuumOf(session)
	local position = root.Position
	return Layout.distanceToPit(Layout.Segments[level], position.X, position.Z) <= vacuum.range + RANGE_SLACK
end

local function onCollect(player: Player, seq: any, level: any, generation: any, ids: any)
	local session = sessions[player]
	if not session or not session.started then
		return
	end
	if typeof(seq) ~= "number" or typeof(level) ~= "number" or typeof(generation) ~= "number" then
		return
	end
	if typeof(ids) ~= "table" or #ids == 0 or #ids > MAX_IDS_PER_BATCH then
		return
	end
	session.ackSeq = math.max(session.ackSeq, seq)

	local data = session.profile.data
	local pit = session.pits[level]
	local rejected = {}
	if level % 1 ~= 0 or not canUseLevel(session, level) or not pit or pit.generation ~= generation then
		-- Old generation (e.g. right after a refill): the client already
		-- replaced those balls, so nothing to send back.
		sendPlayerState(session)
		return
	end

	local nearPit = isNearPit(session, level)
	local capacity = bagCapacity(session)
	local bagWasFull = false
	local added = 0
	for _, id in ids do
		local valid = typeof(id) == "number" and id % 1 == 0 and id >= 1 and id <= pit.spawnCount
		if valid and not pit.collected[id] then
			if nearPit and data.bag < capacity and takeToken(session) then
				pit.collected[id] = true
				pit.collectedCount += 1
				data.bag += 1
				added += 1
			else
				bagWasFull = bagWasFull or data.bag >= capacity
				table.insert(rejected, id)
			end
		end
	end

	local isFrontier = level == data.unlockedLevel and not data.completed
	if isFrontier and added > 0 then
		data.frontierCollected += added
		if data.frontierCollected >= Balance.Levels[level].goal then
			advanceLevel(session, level)
		end
	end

	if #rejected > 0 then
		CollectRejected:FireClient(player, level, generation, rejected)
		if bagWasFull then
			Notify:FireClient(player, "BagFull")
		end
	end

	if pit.collectedCount >= pit.spawnCount and not pit.emptied then
		pit.emptied = true
		onPitEmptied(session, level)
	end
	sendPlayerState(session)
end

local function onBuy(player: Player, track: any, tier: any): (boolean, string)
	local session = sessions[player]
	if not session or not session.started then
		return false, "Still loading..."
	end
	local now = os.clock()
	if now - session.lastBuy < 0.2 then
		return false, "Slow down!"
	end
	session.lastBuy = now
	if typeof(tier) ~= "number" or tier % 1 ~= 0 then
		return false, "Invalid item."
	end

	local data = session.profile.data
	local current: number
	local item: { price: number, name: string, requiredLevel: number }?
	if track == "Vacuum" then
		current = data.vacuumTier
		item = Balance.Vacuums[tier]
	elseif track == "Bag" then
		current = data.bagTier
		item = Balance.Bags[tier]
	else
		return false, "Invalid item."
	end

	if tier <= current then
		return false, "You already own this."
	end
	if tier ~= current + 1 or not item then
		return false, "Buy the one before it first."
	end
	if data.unlockedLevel < item.requiredLevel then
		return false, `Must reach level {item.requiredLevel} first.`
	end
	if data.coins < item.price then
		return false, "Not enough coins."
	end

	data.coins -= item.price
	if track == "Vacuum" then
		data.vacuumTier = tier
	else
		data.bagTier = tier
	end
	sendPlayerState(session)
	-- Upgrades are the most painful thing to lose, so save them straight away.
	task.spawn(PlayerData.save, session.profile, false)
	return true, `Bought {item.name}!`
end

local function checkDeposits()
	for player, session in sessions do
		local data = session.profile.data
		if not session.started or data.bag <= 0 then
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			continue
		end
		local position = root.Position
		if position.Y > 8 then
			continue
		end
		local level = Layout.levelAtX(position.X)
		local segment = Layout.Segments[level]
		if canUseLevel(session, level) and Layout.isOnDeposit(segment, position.X, position.Z) then
			-- The golden pad pays a few times your best level's multiplier.
			local multiplier = if level == GOLDEN
				then Balance.Levels[data.unlockedLevel].multiplier * Balance.GOLDEN_DEPOSIT_BOOST
				else Balance.Levels[level].multiplier
			local amount = math.floor(data.bag * Balance.BALL_VALUE * multiplier * vacuumOf(session).coinBoost)
			local balls = data.bag
			data.coins += amount
			data.bag = 0
			Notify:FireClient(player, "Deposit", amount, balls)
			sendPlayerState(session)
		end
	end
end

local function onProfileLoaded(player: Player, profile: PlayerData.Profile)
	local session: Session = {
		player = player,
		profile = profile,
		pits = {},
		tokens = 6,
		lastTokenTime = os.clock(),
		ackSeq = 0,
		clientReady = false,
		started = false,
		lastBuy = 0,
	}
	setupPits(session)
	sessions[player] = session
	-- Play-test perk for you only (see Testing).
	if Testing.OWNER_COINS > 0 and Testing.isTester(player) and profile.data.coins < Testing.OWNER_COINS then
		profile.data.coins = Testing.OWNER_COINS
	end
	-- Owning or buying a creator item changes your stats right away.
	for _, attribute in { Monetization.HEAVENLY_ATTRIBUTE, Monetization.INFINITE_ATTRIBUTE } do
		player:GetAttributeChangedSignal(attribute):Connect(function()
			if sessions[player] == session and session.started then
				sendPlayerState(session)
			end
		end)
	end
	player:GetAttributeChangedSignal(Monetization.GOLDEN_ATTRIBUTE):Connect(function()
		if sessions[player] == session and session.started and hasGolden(session) then
			sendPit(session, GOLDEN, false)
		end
	end)
	if player:GetAttribute("ClientReady") then
		session.clientReady = true
		startSession(session)
	end
end

function GameService.start()
	PlayerData.Loaded:Connect(onProfileLoaded)
	PlayerData.SaveFailed:Connect(function(player: Player, message: string)
		if player.Parent then
			Notify:FireClient(player, "Message", "Saving failed: " .. string.sub(message, 1, 120))
		end
	end)

	ClientReady.OnServerEvent:Connect(function(player: Player)
		player:SetAttribute("ClientReady", true)
		local session = sessions[player]
		if session then
			session.clientReady = true
			startSession(session)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)

	Collect.OnServerEvent:Connect(onCollect)
	Buy.OnServerInvoke = onBuy

	task.spawn(function()
		while true do
			task.wait(DEPOSIT_CHECK_INTERVAL)
			checkDeposits()
		end
	end)
end

return GameService
