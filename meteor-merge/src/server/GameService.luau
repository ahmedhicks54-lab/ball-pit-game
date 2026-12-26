--!strict
--[[
	GameService: the rules of the game, run by the server.

	A player only ever sends "fire at this aim", "use this power-up" or "collect
	this". The server plays the shot itself with the shared Sim and tells
	everyone the result, so nothing can be faked.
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

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ReadyRemote = Remotes:WaitForChild("Ready") :: RemoteEvent
local FireRemote = Remotes:WaitForChild("Fire") :: RemoteEvent
local ActionRemote = Remotes:WaitForChild("Action") :: RemoteEvent
local BoardRemote = Remotes:WaitForChild("Board") :: RemoteEvent
local StateRemote = Remotes:WaitForChild("State") :: RemoteEvent
local NotifyRemote = Remotes:WaitForChild("Notify") :: RemoteEvent

local EARLY = 0.6 -- seconds of network wobble allowed between shots
local FRAME_BUDGET = 0.004 -- seconds of simulating before letting the server breathe
local DAY = 86400

type Session = {
	player: Player,
	profile: PlayerData.Profile,
	slot: number,
	readyAt: number, -- when the current shot can have finished playing
	working: boolean, -- a shot is being simulated right now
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

local function boardOf(data: Types.SaveData): Board.Board
	local board = data.board or Board.new(roll)
	data.board = board
	return board
end

local function isVip(session: Session): boolean
	return session.player:GetAttribute(Monetization.VIP_ATTRIBUTE) == true
end

local function snapshot(session: Session): Types.Snapshot
	local data = session.profile.data
	local board = boardOf(data)
	return {
		row = board.row,
		turn = board.turn,
		balls = board.balls,
		rocks = board.rocks,
		marks = board.marks,
		seed = board.seed,
		score = board.score,
		over = board.over,
		ring = board.ring,
		bomb = board.bomb,
		event = board.event,
		drop = Board.drop(board),
		prize = board.prize,
		skin = data.skin,
		gold = isVip(session),
	}
end

-- New day, new tasks.
local function checkDay(data: Types.SaveData)
	local today = os.time() // DAY
	if data.day ~= today then
		data.day = today
		data.dayGifts = 0
		for _, name in PlayerData.COUNTS do
			data.dayCounts[name] = 0
		end
		for _, entry in Rules.Tasks do
			data.dayDone[entry.id] = false
		end
	end
end

local function count(data: Types.SaveData, name: string, amount: number)
	data.counts[name] += amount
	data.dayCounts[name] += amount
end

local function stateOf(session: Session): Types.PlayerState
	local data = session.profile.data
	checkDay(data)
	return {
		items = data.items,
		best = data.best,
		bestRow = data.bestRow,
		top = data.top,
		shards = data.shards,
		revives = data.revives,
		counts = data.counts,
		dayCounts = data.dayCounts,
		dayDone = data.dayDone,
		dayGifts = data.dayGifts,
		dayEnds = (data.day + 1) * DAY,
		goals = data.goals,
		skins = data.skins,
		skin = data.skin,
		vip = isVip(session),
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
		board = snapshot(session),
	}
end

-- Sends a board to everyone who can see it.
local function sendBoard(session: Session, fx: string?)
	local msg = message(session, "set")
	msg.fx = fx
	BoardRemote:FireAllClients(msg)
end

-- Keeps the records and the numbers in the player list up to date.
local function updateRecords(session: Session)
	local data = session.profile.data
	local board = boardOf(data)
	data.best = math.max(data.best, board.score)
	data.bestRow = math.max(data.bestRow, board.row)
	data.top = math.max(data.top, board.top)
	local stats = session.player:FindFirstChild("leaderstats")
	if stats then
		-- Roblox shortens big numbers in the player list by itself.
		(stats:FindFirstChild("Best") :: NumberValue).Value = data.best;
		(stats:FindFirstChild("Row") :: IntValue).Value = board.row
	end
end

local function noLoot(): Types.Loot
	return { items = {}, shards = 0, vault = false, skin = nil }
end

local function giveItem(data: Types.SaveData, loot: Types.Loot, id: string, amount: number)
	data.items[id] += amount
	loot.items[id] = (loot.items[id] or 0) + amount
end

local function giveItems(session: Session, loot: Types.Loot, amount: number)
	local total = 0
	for _, item in Rules.Items do
		total += item.weight
	end
	for _ = 1, amount do
		local at = random:NextNumber() * total
		for _, item in Rules.Items do
			at -= item.weight
			if at <= 0 then
				giveItem(session.profile.data, loot, item.id, 1)
				break
			end
		end
	end
end

-- Star shards fill the strip under the tube; the last one opens the vault.
local function giveShards(session: Session, loot: Types.Loot, amount: number)
	local data = session.profile.data
	data.shards += amount
	loot.shards += amount
	while data.shards >= Rules.SHARDS do
		data.shards -= Rules.SHARDS
		loot.vault = true
		giveItems(session, loot, Rules.VAULT_ITEMS)
		local board = boardOf(data)
		local balls = {}
		for _ = 1, Rules.VAULT_BALLS do
			table.insert(balls, Board.drop(board) + 2)
		end
		Board.give(board, balls, roll)
		if random:NextNumber() < Rules.VAULT_SKIN then
			local skin = Skins.roll(random:NextNumber())
			if not data.skins[skin.id] then
				data.skins[skin.id] = true
				loot.skin = skin.id
			end
		end
	end
end

-- Bought balls join the tube as soon as no shot is being worked out.
local function handOverBalls(session: Session): boolean
	local data = session.profile.data
	if data.strongBalls < 1 or session.working then
		return false
	end
	local board = boardOf(data)
	local balls = {}
	for _ = 1, data.strongBalls do
		table.insert(balls, board.top)
	end
	data.strongBalls = 0
	Board.give(board, balls, roll)
	return true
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

-- phase says where the player saw the giant stars. They may choose it freely:
-- waiting for the right moment gives the same result.
local function onFire(player: Player, aim: any, turn: any, phase: any)
	local session = sessions[player]
	if not session or session.working then
		return
	end
	local data = session.profile.data
	local board = boardOf(data)
	local now = os.clock()
	if not isWhole(aim, -Sim.AIM_STEPS, Sim.AIM_STEPS) or not isWhole(phase, 0, Sim.PHASES - 1) or board.over or turn ~= board.turn or now < session.readyAt - EARLY then
		-- Out of step: send the real board so the player's screen catches up.
		if allowed(session) then
			BoardRemote:FireClient(player, message(session, "set"))
		end
		return
	end

	session.working = true
	local volley = Sim.newVolley(Board.shot(board, aim, phase))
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
	-- Players can fast-forward, so only the fastest possible time counts.
	session.readyAt = math.max(now, session.readyAt) + volley.steps / Sim.STEPS_PER_SECOND / Rules.FAST_SPEED

	checkDay(data)
	local outcome = Board.advance(board, volley, roll)
	local loot = noLoot()
	giveItems(session, loot, volley.items + outcome.marks)
	giveShards(session, loot, volley.shards)
	handOverBalls(session)
	count(data, "shots", 1)
	count(data, "merges", #outcome.steps)
	count(data, "chests", volley.chests + outcome.marks)
	count(data, "broken", volley.broken)
	updateRecords(session)

	local msg = message(session, "shot")
	msg.aim = aim
	msg.phase = phase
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
	msg.deep = outcome.deep
	BoardRemote:FireClient(player, msg)
end

-- Buttons -------------------------------------------------------------------------

local Actions: { [string]: (Session, any) -> () } = {}

-- The player's screen lost track; send everything again.
function Actions.sync(session: Session)
	if not session.working then
		BoardRemote:FireClient(session.player, message(session, "set"))
		sendState(session)
	end
end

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
	checkDay(data)
	data.items[id] -= 1
	Board.use(board, id, roll)
	if id == "bomb" then
		NotifyRemote:FireClient(session.player, "text", "Bomb loaded! Aim your first ball at the blocks you want gone")
	end
	count(data, "used", 1)
	updateRecords(session)
	sendBoard(session, id)
	sendState(session)
end

-- Uses up a bought revive. They wait in the save until a run is over.
function Actions.revive(session: Session)
	local data = session.profile.data
	local board = boardOf(data)
	if data.revives < 1 or not board.over or session.working then
		return
	end
	data.revives -= 1
	Board.revive(board, roll)
	sendBoard(session, "revive")
	sendState(session)
end

-- The reward dial for a new biggest ball.
function Actions.prize(session: Session)
	local board = boardOf(session.profile.data)
	if board.prize < 1 or session.working then
		return
	end
	local at, pick = random:NextNumber() * 100, #Rules.PRIZE_ODDS
	for i, odds in Rules.PRIZE_ODDS do
		at -= odds
		if at <= 0 then
			pick = i
			break
		end
	end
	local level = math.max(1, board.prize + Rules.PRIZE_STEPS[pick])
	board.prize = 0
	Board.give(board, { level }, roll)
	updateRecords(session)
	NotifyRemote:FireClient(session.player, "prize", { pick = pick, level = level })
	sendBoard(session)
end

function Actions.endRun(session: Session)
	local data = session.profile.data
	if session.working then
		return
	end
	local board = boardOf(data)
	local result = { score = board.score, row = board.row, top = board.top, best = data.best }
	data.runs += 1
	data.board = Board.new(roll)
	session.readyAt = 0
	updateRecords(session)
	sendBoard(session, "run")
	sendState(session)
	NotifyRemote:FireClient(session.player, "runEnded", result)
end

local function collected(session: Session, loot: Types.Loot)
	sendState(session)
	NotifyRemote:FireClient(session.player, "loot", loot)
end

-- Collecting a finished daily task also opens any gift the points now reach.
function Actions.task(session: Session, id: any)
	local data = session.profile.data
	checkDay(data)
	local points, found = 0, false
	for _, entry in Rules.Tasks do
		if entry.id == id and not data.dayDone[entry.id] and data.dayCounts[entry.count] >= entry.goal then
			data.dayDone[entry.id] = true
			found = true
		end
		points += if data.dayDone[entry.id] then entry.points else 0
	end
	if not found then
		return
	end
	local loot = noLoot()
	while data.dayGifts < #Rules.Gifts and points >= Rules.Gifts[data.dayGifts + 1].points do
		data.dayGifts += 1
		for item, amount in Rules.Gifts[data.dayGifts].items do
			giveItem(data, loot, item, if isVip(session) then amount * 2 else amount)
		end
	end
	collected(session, loot)
end

function Actions.goal(session: Session, id: any)
	local data = session.profile.data
	for _, goal in Rules.Goals do
		if goal.id == id then
			local reached = if goal.id == "score" then data.best
				elseif goal.id == "top" then 2 ^ data.top
				elseif goal.id == "row" then data.bestRow
				else data.counts[goal.id]
			if reached >= Rules.goalAt(goal, data.goals[goal.id]) then
				data.goals[goal.id] += 1
				local loot = noLoot()
				giveItem(data, loot, goal.item, if isVip(session) then 2 else 1)
				collected(session, loot)
			end
			return
		end
	end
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

local function onLoaded(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return -- already left
	end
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
		for id, amount in Rules.STARTING_ITEMS :: { [string]: number } do
			data.items[id] += amount
		end
	end
	local session: Session = {
		player = player,
		profile = profile,
		slot = slot,
		readyAt = 0,
		working = false,
		tokens = 12,
		tokensAt = os.clock(),
	}
	sessions[player] = session
	handOverBalls(session)

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local best = Instance.new("NumberValue")
	best.Name = "Best"
	best.Parent = leaderstats
	local row = Instance.new("IntValue")
	row.Name = "Row"
	row.Parent = leaderstats
	leaderstats.Parent = player
	updateRecords(session)

	player.CharacterAdded:Connect(function(character)
		placeCharacter(player, character)
	end)
	if player.Character then
		task.spawn(placeCharacter, player, player.Character)
	end

	-- The client may be ready before or after the save has loaded.
	sendState(session)
	sendBoard(session)
	player:SetAttribute("Slot", slot)
end

local function onReady(player: Player)
	local own = sessions[player]
	if own then
		sendState(own)
	end
	-- Catch up on every board that is already being played.
	for _, session in sessions do
		BoardRemote:FireClient(player, message(session, "set"))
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
	BoardRemote:FireAllClients({ kind = "leave", slot = session.slot, userId = player.UserId })
end

-- For the shop: hands over what was bought.
function GameService.give(player: Player, product: Monetization.Product): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	local data = session.profile.data
	local loot = noLoot()
	for id, amount in product.gives do
		giveItem(data, loot, id, amount)
	end
	data.strongBalls += product.strongBalls or 0
	if product.revives then
		data.revives += product.revives
		Actions.revive(session, nil)
	end
	if handOverBalls(session) then
		updateRecords(session)
		sendBoard(session)
	end
	collected(session, loot)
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
end

return GameService
