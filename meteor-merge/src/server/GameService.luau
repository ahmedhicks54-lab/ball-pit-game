--!strict
--[[
	GameService: the rules of the game, run by the server.

	A player only ever sends "fire at this aim", "use this power-up" or "buy
	this". The server plays the shot itself with the shared Sim, pays the coins
	it earned and tells everyone the result, so nothing can be faked.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Sim = require(Shared.Sim)
local Rules = require(Shared.Rules)
local Board = require(Shared.Board)
local Skins = require(Shared.Skins)
local Types = require(Shared.Types)
local Monetization = require(Shared.Monetization)
local PlayerData = require(script.Parent.PlayerData)
local WorldBuilder = require(script.Parent.WorldBuilder)
local Boss = require(script.Parent.Boss)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ReadyRemote = Remotes:WaitForChild("Ready") :: RemoteEvent
local FireRemote = Remotes:WaitForChild("Fire") :: RemoteEvent
local ActionRemote = Remotes:WaitForChild("Action") :: RemoteEvent
local BoardRemote = Remotes:WaitForChild("Board") :: RemoteEvent
local StateRemote = Remotes:WaitForChild("State") :: RemoteEvent
local NotifyRemote = Remotes:WaitForChild("Notify") :: RemoteEvent

local MAX_COINS = 1e300
local EARLY = 0.6 -- seconds of network wobble allowed between shots
local FRAME_BUDGET = 0.004 -- seconds of simulating before letting the server breathe

type Session = {
	player: Player,
	profile: PlayerData.Profile,
	slot: number,
	readyAt: number, -- when the current shot has finished playing
	working: boolean, -- a shot is being simulated right now
	friends: number,
	tokens: number, -- simple rate limit
	tokensAt: number,
}

local GameService = {}

local sessions: { [Player]: Session } = {}
local slots: { [number]: Player } = {}
local random = Random.new()

local function roll(low: number?, high: number?): number
	if low and high then
		return random:NextInteger(low, high)
	end
	return random:NextNumber()
end

local function gearOf(data: Types.SaveData): Board.Gear
	return {
		power = data.up.power,
		slots = data.up.slots,
		bounce = data.up.bounce,
		blast = data.up.blast,
		shower = data.up.shower,
		strong = data.perks.strong,
		head = data.perks.head,
		lucky = data.perks.lucky,
	}
end

local function newRun(data: Types.SaveData)
	for _, upgrade in Rules.Upgrades do
		data.up[upgrade.id] = 0
	end
	data.up.power = Rules.startPower(data.perks.head)
	data.coins = 0
	data.board = Board.new(gearOf(data), roll)
end

local function boardOf(data: Types.SaveData): Board.Board
	if not data.board then
		newRun(data)
	end
	return data.board :: Board.Board
end

local function today(): number
	return os.time() // 86400
end

local function snapshot(data: Types.SaveData): Types.Snapshot
	local board = boardOf(data)
	local shot = Board.shot(board, 0, gearOf(data))
	return {
		wave = board.wave,
		turn = board.turn,
		balls = board.balls,
		rocks = board.rocks,
		seed = board.seed,
		charge = board.charge,
		score = board.score,
		over = board.over,
		ring = board.ring,
		meter = board.meter,
		meterMax = Rules.chestRocks(data.perks.lucky),
		bounces = shot.bounces,
		blast = shot.blast,
		drop = shot.drop,
		nova = shot.nova,
		skin = data.skin,
	}
end

local function starsNow(data: Types.SaveData): number
	return Rules.starsFor(boardOf(data).wave, Rules.startWave(data.perks.head))
end

local function stateOf(session: Session): Types.PlayerState
	local data = session.profile.data
	return {
		coins = data.coins,
		stars = data.stars,
		up = data.up,
		perks = data.perks,
		items = data.items,
		best = data.best,
		top = data.top,
		runs = data.runs,
		skins = data.skins,
		skin = data.skin,
		dailyDay = data.dailyDay,
		dailyReady = today() > data.dailyLast,
		doubleCoins = session.player:GetAttribute(Monetization.DOUBLE_ATTRIBUTE) == true,
		hyperSpeed = session.player:GetAttribute(Monetization.HYPER_ATTRIBUTE) == true,
		friends = session.friends,
		starsNow = starsNow(data),
	}
end

local function sendState(session: Session)
	StateRemote:FireClient(session.player, stateOf(session))
end

local function message(session: Session, kind: string): Types.BoardMessage
	return {
		kind = kind,
		slot = session.slot,
		userId = session.player.UserId,
		name = session.player.DisplayName,
		board = snapshot(session.profile.data),
	}
end

-- Sends a board to everyone who can see it.
local function sendBoard(session: Session, fx: string?)
	local msg = message(session, "set")
	msg.fx = fx
	BoardRemote:FireAllClients(msg)
end

local function updateStats(session: Session)
	local data = session.profile.data
	local stats = session.player:FindFirstChild("leaderstats")
	if stats then
		(stats:FindFirstChild("Wave") :: IntValue).Value = boardOf(data).wave;
		(stats:FindFirstChild("Best") :: IntValue).Value = data.best
	end
end

local function coinBoost(session: Session): number
	local data = session.profile.data
	local skinCount = 0
	for _ in data.skins do
		skinCount += 1
	end
	return Rules.greed(data.up.greed)
		* Rules.starCoins(data.perks.coins)
		* (1 + (skinCount - 1) * Rules.SKIN_COINS)
		* (1 + math.min(session.friends, Rules.MAX_FRIENDS) * Rules.FRIEND_BONUS)
		* (if session.player:GetAttribute(Monetization.DOUBLE_ATTRIBUTE) == true then 2 else 1)
end

local function addCoins(data: Types.SaveData, amount: number)
	data.coins = math.min(data.coins + math.max(0, math.floor(amount)), MAX_COINS)
end

local function rollItem(): string
	local total = 0
	for _, item in Rules.Items do
		total += item.weight
	end
	local at = random:NextNumber() * total
	for _, item in Rules.Items do
		at -= item.weight
		if at <= 0 then
			return item.id
		end
	end
	return Rules.Items[1].id
end

-- Opens chests that were broken: coins, sometimes a power-up, rarely a skin.
-- (The balls inside already poured out on the board.)
local function openChests(session: Session, count: number, loot: Types.Loot)
	local data = session.profile.data
	for _ = 1, count do
		local coins = Rules.CHEST_COINS * Rules.rockHp(boardOf(data).wave) * coinBoost(session)
		loot.coins += coins
		if random:NextNumber() < Rules.CHEST_ITEM then
			local id = rollItem()
			data.items[id] += 1
			loot.items[id] = (loot.items[id] or 0) + 1
		end
		if random:NextNumber() < Rules.CHEST_SKIN then
			local skin = Skins.roll(random:NextNumber())
			if data.skins[skin.id] then
				data.stars += 1 -- already had it
			else
				data.skins[skin.id] = true
				loot.skin = skin.id
			end
		end
	end
end

local function speedAllowed(session: Session, speed: any): number
	if speed == Rules.PASS_SPEED and session.player:GetAttribute(Monetization.HYPER_ATTRIBUTE) == true then
		return Rules.PASS_SPEED
	elseif speed == 2 and session.profile.data.best >= Rules.FAST_WAVE then
		return 2
	end
	return 1
end

local function allowed(session: Session): boolean
	local now = os.clock()
	session.tokens = math.min(12, session.tokens + (now - session.tokensAt) * 6)
	session.tokensAt = now
	if session.tokens < 1 then
		return false
	end
	session.tokens -= 1
	return true
end

local function isWhole(value: any, low: number, high: number): boolean
	return typeof(value) == "number" and value == math.floor(value) and value >= low and value <= high
end

-- Shots --------------------------------------------------------------------------

local function onFire(player: Player, aim: any, turn: any, speed: any)
	local session = sessions[player]
	if not session or not allowed(session) then
		return
	end
	if not isWhole(aim, -Sim.AIM_STEPS, Sim.AIM_STEPS) then
		return
	end
	local data = session.profile.data
	local board = boardOf(data)
	local now = os.clock()
	if session.working or board.over or turn ~= board.turn or now < session.readyAt - EARLY then
		-- Out of step: send the real board so the player's screen catches up.
		if not session.working then
			BoardRemote:FireClient(player, message(session, "set"))
		end
		return
	end

	session.working = true
	local gear = gearOf(data)
	local volley = Sim.newVolley(Board.shot(board, aim, gear))
	local started = os.clock()
	while not volley.done do
		for _ = 1, 40 do
			Sim.step(volley)
		end
		if os.clock() - started > FRAME_BUDGET then
			task.wait()
			started = os.clock()
		end
	end
	session.working = false
	if session.profile.released then
		return
	end

	local useSpeed = speedAllowed(session, speed)
	session.readyAt = math.max(now, session.readyAt) + volley.steps / Sim.STEPS_PER_SECOND / useSpeed

	local combo = Board.combo(volley)
	local topBefore = board.top
	local loot: Types.Loot = { coins = 0, items = {}, skin = nil }
	loot.coins = volley.pay * coinBoost(session) * Rules.comboBonus(combo)
	openChests(session, volley.chests, loot)
	addCoins(data, loot.coins)
	local outcome = Board.advance(board, volley, gearOf(data), roll)
	data.merges += volley.merges + #outcome.steps
	data.top = math.max(data.top, volley.top, board.top)
	local bigBall: number? = nil
	if board.top > topBefore then
		bigBall = board.top
		if board.top // Rules.BIG_BALL_EVERY > topBefore // Rules.BIG_BALL_EVERY then
			local id = rollItem()
			data.items[id] += 1
			loot.items[id] = (loot.items[id] or 0) + 1
		end
	end
	data.best = math.max(data.best, board.wave)
	updateStats(session)
	Boss.hit(player, combo + #outcome.steps)

	local msg = message(session, "shot")
	msg.aim = aim
	msg.speed = useSpeed
	msg.line = outcome.line
	msg.steps = outcome.steps
	for _, other in Players:GetPlayers() do
		if other ~= player then
			BoardRemote:FireClient(other, msg)
		end
	end
	msg.state = stateOf(session)
	msg.loot = loot
	msg.cleared = outcome.cleared
	msg.bigBall = bigBall
	BoardRemote:FireClient(player, msg)
end

-- Buttons -------------------------------------------------------------------------

local Actions: { [string]: (Session, any) -> () } = {}

function Actions.use(session: Session, id: any)
	local data = session.profile.data
	local board = boardOf(data)
	if typeof(id) ~= "string" or not Rules.ItemById[id] or data.items[id] < 1 then
		return
	end
	if session.working or os.clock() < session.readyAt - EARLY then
		return
	end
	local reason = Board.blocked(board, id)
	if reason then
		NotifyRemote:FireClient(session.player, "text", reason)
		return
	end
	data.items[id] -= 1
	local result = Board.use(board, id, gearOf(data), roll)
	local loot: Types.Loot = { coins = result.pay * coinBoost(session), items = {}, skin = nil }
	openChests(session, result.chests, loot)
	addCoins(data, loot.coins)
	for _, level in board.balls do
		data.top = math.max(data.top, level)
	end
	sendBoard(session, id)
	sendState(session)
	if loot.coins > 0 then
		NotifyRemote:FireClient(session.player, "loot", loot)
	end
end

function Actions.upgrade(session: Session, id: any)
	local data = session.profile.data
	local upgrade = if typeof(id) == "string" then Rules.UpgradeById[id] else nil
	if not upgrade then
		return
	end
	local level = data.up[upgrade.id]
	local price = Rules.price(upgrade, level)
	if level >= upgrade.max or data.coins < price or boardOf(data).over or session.working then
		return
	end
	data.coins -= price
	data.up[upgrade.id] += 1
	if upgrade.id == "power" then
		Board.double(boardOf(data), gearOf(data))
	else
		Board.tidy(boardOf(data), gearOf(data))
	end
	sendBoard(session)
	sendState(session)
end

function Actions.perk(session: Session, id: any)
	local data = session.profile.data
	local perk = if typeof(id) == "string" then Rules.PerkById[id] else nil
	if not perk then
		return
	end
	local level = data.perks[perk.id]
	local price = Rules.perkPrice(perk, level)
	if level >= perk.max or data.stars < price then
		return
	end
	data.stars -= price
	data.perks[perk.id] += 1
	if perk.id == "strong" and not session.working then
		Board.double(boardOf(data), gearOf(data))
		sendBoard(session)
	end
	sendState(session)
end

function Actions.endRun(session: Session)
	local data = session.profile.data
	if session.working then
		return
	end
	local wave = boardOf(data).wave
	local stars = starsNow(data)
	data.stars += stars
	data.runs += 1
	newRun(data)
	session.readyAt = 0
	updateStats(session)
	sendBoard(session, "run")
	sendState(session)
	NotifyRemote:FireClient(session.player, "runEnded", { wave = wave, stars = stars })
end

function Actions.daily(session: Session)
	local data = session.profile.data
	local day = today()
	if day <= data.dailyLast then
		return
	end
	data.dailyDay = if day == data.dailyLast + 1 then data.dailyDay + 1 else 1
	data.dailyLast = day
	local gift = Rules.Daily[(data.dailyDay - 1) % #Rules.Daily + 1]
	for id, count in gift do
		data.items[id] += count
	end
	sendState(session)
	NotifyRemote:FireClient(session.player, "loot", { coins = 0, items = gift })
end

function Actions.skin(session: Session, id: any)
	local data = session.profile.data
	if typeof(id) == "string" and data.skins[id] and Skins.ById[id] then
		data.skin = id
		if not session.working then
			sendBoard(session)
		end
		sendState(session)
	end
end

-- Joining and leaving ---------------------------------------------------------------

local function countFriends()
	for player, session in sessions do
		task.spawn(function()
			local count = 0
			for other in sessions do
				if other ~= player then
					local ok, isFriend = pcall(player.IsFriendsWithAsync, player, other.UserId)
					if ok and isFriend then
						count += 1
					end
				end
			end
			if session.friends ~= count and sessions[player] == session then
				session.friends = count
				sendState(session)
			end
		end)
	end
end

local function placeCharacter(player: Player, character: Model)
	local session = sessions[player]
	if session then
		local root = character:WaitForChild("HumanoidRootPart", 10)
		if root and character.Parent then
			task.wait() -- let Roblox finish its own spawn placement first
			character:PivotTo(WorldBuilder.standCFrame(session.slot))
		end
	end
end

local function onLoaded(player: Player, profile: PlayerData.Profile)
	local slot = 1
	while slots[slot] do
		slot += 1
	end
	slots[slot] = player
	WorldBuilder.ensureBoard(slot)
	WorldBuilder.setOwner(slot, player.DisplayName)

	local data = profile.data
	if not data.gifted then
		data.gifted = true
		for id, count in Rules.STARTING_ITEMS :: { [string]: number } do
			data.items[id] += count
		end
	end
	local session: Session = {
		player = player,
		profile = profile,
		slot = slot,
		readyAt = 0,
		working = false,
		friends = 0,
		tokens = 12,
		tokensAt = os.clock(),
	}
	sessions[player] = session

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	for _, name in { "Wave", "Best" } do
		local value = Instance.new("IntValue")
		value.Name = name
		value.Parent = leaderstats
	end
	leaderstats.Parent = player
	updateStats(session)

	local away = os.time() - data.lastSeen
	local offline = 0
	if away >= Rules.OFFLINE_MIN_SECONDS and data.board and not data.board.over then
		offline = math.min(away, Rules.OFFLINE_MAX_SECONDS)
			* Rules.OFFLINE_ROCKS_PER_SECOND
			* Rules.rockHp(data.board.wave)
			* coinBoost(session)
		addCoins(data, offline)
	end

	player.CharacterAdded:Connect(function(character)
		placeCharacter(player, character)
	end)
	if player.Character then
		task.spawn(placeCharacter, player, player.Character)
	end

	-- The client may be ready before or after the save has loaded.
	sendBoard(session)
	player:SetAttribute("Slot", slot)
	sendState(session)
	if offline >= 1 then
		NotifyRemote:FireClient(player, "offline", math.floor(offline))
	end
	countFriends()
end

local function onReady(player: Player)
	-- Catch up on every board that is already being played.
	for _, session in sessions do
		BoardRemote:FireClient(player, message(session, "set"))
	end
	local own = sessions[player]
	if own then
		sendState(own)
	end
end

local function onRemoving(player: Player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	slots[session.slot] = nil
	WorldBuilder.setOwner(session.slot, nil)
	BoardRemote:FireAllClients({ kind = "leave", slot = session.slot, userId = player.UserId, name = "" })
	countFriends()
end

-- For the shop: hands over bought power-ups.
function GameService.give(player: Player, items: { [string]: number }): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	for id, count in items do
		session.profile.data.items[id] += count
	end
	sendState(session)
	NotifyRemote:FireClient(player, "loot", { coins = 0, items = items })
	return true
end

function GameService.refresh(player: Player)
	local session = sessions[player]
	if session then
		sendState(session)
	end
end

function GameService.start()
	PlayerData.Loaded:Connect(onLoaded)
	Players.PlayerRemoving:Connect(onRemoving)
	ReadyRemote.OnServerEvent:Connect(function(player: Player)
		if not player:GetAttribute("SentBoards") then
			player:SetAttribute("SentBoards", true)
			onReady(player)
		end
	end)
	FireRemote.OnServerEvent:Connect(onFire)
	ActionRemote.OnServerEvent:Connect(function(player: Player, name: any, argument: any)
		local session = sessions[player]
		if not session or typeof(name) ~= "string" or not allowed(session) then
			return
		end
		local action = Actions[name]
		if action then
			action(session, argument)
		end
	end)
	PlayerData.SaveFailed:Connect(function(player: Player)
		if player.Parent then
			NotifyRemote:FireClient(player, "text", "Saving is having trouble. We'll keep trying!")
		end
	end)
	Boss.Won:Connect(function(player: Player)
		local session = sessions[player]
		if session then
			session.profile.data.stars += Rules.BOSS_STARS
			local id = rollItem()
			session.profile.data.items[id] += 1
			sendState(session)
			NotifyRemote:FireClient(player, "boss", { stars = Rules.BOSS_STARS, item = id })
		end
	end)
end

return GameService
