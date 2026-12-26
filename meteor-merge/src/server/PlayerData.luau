--!strict
--[[
	PlayerData: loads and saves each player's progress with DataStores.

	Safety measures:
	  * Retries with backoff on every DataStore call.
	  * Session lock: a save record remembers which server is using it, so two
	    servers can't overwrite each other (for example when you rejoin quickly).
	    A lock older than LOCK_EXPIRY seconds is treated as abandoned.
	  * If loading fails in a live game, the player is kicked instead of being
	    given empty data, so a hiccup can never wipe a save.
	  * Autosave every AUTOSAVE_INTERVAL seconds, save on leave, and save
	    everyone on shutdown (BindToClose).
	  * In Studio without API access, the game still runs; progress just isn't
	    saved (a warning is printed).
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage").Shared
local Rules = require(Shared.Rules)
local Sim = require(Shared.Sim)
local Shapes = require(Shared.Shapes)
local Skins = require(Shared.Skins)
local Types = require(Shared.Types)

type SaveData = Types.SaveData

local STORE_NAME = "MeteorMergePlayerData"
local SCHEMA_VERSION = 2
local AUTOSAVE_INTERVAL = 60
local LOCK_EXPIRY = 30 * 60 -- seconds
local MAX_ATTEMPTS = 5
local LOCK_WAIT_ATTEMPTS = 6 -- how often to wait for another server's lock
local LOCK_WAIT_SECONDS = 5

type Record = {
	data: SaveData?,
	lock: { jobId: string, time: number }?,
}

export type Profile = {
	player: Player,
	key: string,
	data: SaveData,
	saving: boolean,
	released: boolean,
}

local PlayerData = {}

-- Everything that is counted for tasks and achievements.
PlayerData.COUNTS = { "shots", "merges", "chests", "used", "broken" }

local profiles: { [Player]: Profile } = {}
-- Saves that are still running. When the last player leaves, Roblox shuts the
-- server down right away; BindToClose waits for these so the leave-save lands.
local inFlight = 0
-- Saves still running per save key. If you rejoin and land in the same server
-- (common on mobile), we must not read your save until the old copy of you has
-- finished writing it, or we'd load stale data and later save that over it.
local busyKeys: { [string]: number } = {}
local savingEnabled = true
local store: GlobalDataStore? = nil

local saveFailedEvent = Instance.new("BindableEvent")
PlayerData.SaveFailed = saveFailedEvent.Event -- fires (player, message)
PlayerData.lastError = "" :: string

local loadedEvent = Instance.new("BindableEvent")
-- Fires (player). Use PlayerData.get for the profile: Roblox would hand over a
-- copy of a table, and changes to a copy never get saved.
PlayerData.Loaded = loadedEvent.Event

local jobId = if game.JobId ~= "" then game.JobId else "studio-" .. tostring(math.random(1, 1e9))

local MAX_NUMBER = 1e300

local function defaultData(): SaveData
	return {
		version = SCHEMA_VERSION,
		items = {},
		board = nil,
		best = 0,
		bestRow = 0,
		top = 1,
		runs = 1,
		shards = 0,
		counts = {},
		day = 0,
		dayCounts = {},
		dayDone = {},
		dayGifts = 0,
		goals = {},
		strongBalls = 0,
		revives = 0,
		skins = { [Skins.DEFAULT] = true },
		skin = Skins.DEFAULT,
		lastSeen = os.time(),
		gifted = false,
		receipts = {},
	}
end

local function asNumber(value: any, default: number, minValue: number, maxValue: number): number
	if typeof(value) ~= "number" or value ~= value then
		return default
	end
	return math.clamp(value, minValue, maxValue)
end

local function asInt(value: any, default: number, minValue: number, maxValue: number): number
	return math.floor(asNumber(value, default, minValue, maxValue))
end

local function asTable(value: any): { [any]: any }
	return if typeof(value) == "table" then value else {}
end

-- A saved board, or nil (which starts a new run) if anything about it is off.
local function sanitizeBoard(raw: any): any
	if typeof(raw) ~= "table" or typeof(raw.balls) ~= "table" or typeof(raw.rocks) ~= "table" then
		return nil
	end
	local balls = {}
	for _, level in raw.balls do
		table.insert(balls, asInt(level, 1, 1, Sim.MAX_LEVEL))
	end
	if #balls == 0 then
		return nil
	end
	local event = asInt(raw.event, 0, 0, Rules.DEEP_SHOTS)
	local rocks = {}
	for index, rock in raw.rocks do
		if typeof(rock) ~= "table" or typeof(rock.y) ~= "number" or typeof(rock.k) ~= "number" then
			return nil -- also catches boards from version 1, which looked different
		end
		table.insert(rocks, {
			id = asInt(rock.id, index, 1, 1e9),
			x = asNumber(rock.x, 1, 0, Sim.WIDTH),
			y = asNumber(rock.y, 1, 0, Sim.HEIGHT * 2),
			hp = asNumber(rock.hp, 1, 1, MAX_NUMBER),
			max = asNumber(rock.max, 1, 1, MAX_NUMBER),
			k = asInt(rock.k, 1, 1, Shapes.BOULDER),
			a = asInt(rock.a, 1, 1, #Shapes.TURNS),
			w = asNumber(rock.w, 1, 0, Sim.WIDTH),
			f = asNumber(rock.f, 1, 0.3, 1),
			c = if typeof(rock.c) == "number" then asInt(rock.c, 1, 1, Sim.ONE_BALL) else nil,
			p = if rock.p == true then true else nil,
			u = if rock.u == true and event > 0 then true else nil,
			t = if typeof(rock.t) == "number" then asInt(rock.t, 1, 1, 10) else nil,
			m = if typeof(rock.m) == "number" then (if rock.m < 0 then -1 else 1) else nil,
		})
	end
	local marks = {}
	for _, mark in asTable(raw.marks) do
		if typeof(mark) == "table" then
			table.insert(marks, { y = asNumber(mark.y, 1, 0, Sim.HEIGHT * 2), row = asInt(mark.row, 1, 1, 1e6) })
		end
	end
	return {
		row = asInt(raw.row, 1, 1, 1e6),
		turn = asInt(raw.turn, 1, 1, 1e9),
		balls = balls,
		rocks = rocks,
		marks = marks,
		seed = asInt(raw.seed, 1, 1, 2 ^ 31),
		score = asNumber(raw.score, 0, 0, MAX_NUMBER),
		top = asInt(raw.top, 1, 1, Sim.MAX_LEVEL),
		over = raw.over == true,
		ring = asInt(raw.ring, 0, 0, 1),
		bomb = math.min(1, asInt(raw.bomb, 0, 0, 2)),
		big = asInt(raw.big, 1, 1, 1e6),
		deep = asInt(raw.deep, 1, 1, 1e6),
		event = event,
		nextId = asInt(raw.nextId, 1e6, 1, 1e9),
		prize = asInt(raw.prize, 0, 0, Sim.MAX_LEVEL),
	}
end

-- Fills in missing fields and clamps bad values. Also the place to migrate
-- older save versions in the future.
local function sanitize(raw: any): SaveData
	local data = defaultData()
	if typeof(raw) ~= "table" then
		raw = {} -- a new player
	end
	for _, item in Rules.Items do
		data.items[item.id] = asInt(asTable(raw.items)[item.id], 0, 0, 1e6)
	end
	data.board = sanitizeBoard(raw.board)
	-- Version 1 counted waves here, so its "best" is not a score.
	if raw.version == SCHEMA_VERSION then
		data.best = asNumber(raw.best, 0, 0, MAX_NUMBER)
	end
	data.bestRow = asInt(raw.bestRow, 0, 0, 1e6)
	data.top = asInt(raw.top, 1, 1, Sim.MAX_LEVEL)
	data.runs = asInt(raw.runs, 1, 1, 1e9)
	data.shards = asInt(raw.shards, 0, 0, Rules.SHARDS - 1)
	for _, name in PlayerData.COUNTS do
		data.counts[name] = asInt(asTable(raw.counts)[name], 0, 0, 1e12)
		data.dayCounts[name] = asInt(asTable(raw.dayCounts)[name], 0, 0, 1e9)
	end
	data.day = asInt(raw.day, 0, 0, 1e6)
	for _, entry in Rules.Tasks do
		data.dayDone[entry.id] = asTable(raw.dayDone)[entry.id] == true
	end
	data.dayGifts = asInt(raw.dayGifts, 0, 0, #Rules.Gifts)
	for _, goal in Rules.Goals do
		data.goals[goal.id] = asInt(asTable(raw.goals)[goal.id], 0, 0, 1000)
	end
	data.strongBalls = asInt(raw.strongBalls, 0, 0, 1000)
	data.revives = asInt(raw.revives, 0, 0, 1000)
	for id, owned in asTable(raw.skins) do
		if owned == true and Skins.ById[id] then
			data.skins[id] = true
		end
	end
	if typeof(raw.skin) == "string" and data.skins[raw.skin] then
		data.skin = raw.skin
	end
	data.lastSeen = asInt(raw.lastSeen, os.time(), 0, 1e11)
	data.gifted = raw.gifted == true
	for _, id in asTable(raw.receipts) do
		table.insert(data.receipts, tostring(id))
	end
	return data
end

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, child in value do
		copy[key] = deepCopy(child)
	end
	return copy
end

local isNoApiAccessError: (any) -> boolean

local function withRetries(label: string, fn: () -> ()): (boolean, any)
	local lastError: any = nil
	for attempt = 1, MAX_ATTEMPTS do
		local ok, err = pcall(fn)
		if ok then
			return true, nil
		end
		lastError = err
		if RunService:IsStudio() and isNoApiAccessError(err) then
			return false, err -- retrying won't help
		end
		warn(`[PlayerData] {label} failed (attempt {attempt}/{MAX_ATTEMPTS}): {lastError}`)
		if attempt < MAX_ATTEMPTS then
			task.wait(2 ^ (attempt - 1))
		end
	end
	return false, lastError
end

function isNoApiAccessError(err: any): boolean
	local message = tostring(err)
	return string.find(message, "StudioAccessToApisNotAllowed", 1, true) ~= nil
		or string.find(message, "Studio access to APIs", 1, true) ~= nil
		or string.find(message, "Must publish", 1, true) ~= nil
		or string.find(message, "not allowed to access", 1, true) ~= nil
end

do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		savingEnabled = false
		PlayerData.lastError = tostring(result)
		warn("[PlayerData] DataStores unavailable, progress will NOT be saved:", result)
	end
end

-- Returns the loaded data, or nil if the record is locked by another server.
local function tryLoad(key: string): (boolean, SaveData?)
	local activeStore = store :: GlobalDataStore
	local loaded: SaveData? = nil
	local ok, err = withRetries("load " .. key, function()
		loaded = nil
		activeStore:UpdateAsync(key, function(old: Record?)
			local record: Record = if typeof(old) == "table" then old else {}
			local lock = record.lock
			if lock and lock.jobId ~= jobId and os.time() - lock.time < LOCK_EXPIRY then
				print(`[PlayerData] load {key}: locked by another server {lock.jobId}, waiting`)
				return nil -- someone else holds it; cancel the write
			end
			loaded = sanitize(record.data)
			return { data = deepCopy(loaded), lock = { jobId = jobId, time = os.time() } }
		end)
	end)
	if not ok then
		error(err)
	end
	return loaded ~= nil, loaded
end

local function loadData(player: Player, key: string): SaveData?
	if not savingEnabled then
		return sanitize({})
	end
	for _ = 1, LOCK_WAIT_ATTEMPTS do
		local ok, gotLock, data = pcall(tryLoad, key)
		if not ok then
			if RunService:IsStudio() and isNoApiAccessError(gotLock) then
				savingEnabled = false
				warn(
					"[PlayerData] Studio has no DataStore access. Progress will NOT be saved. "
						.. "Publish the place and turn on Game Settings > Security > "
						.. "'Enable Studio Access to API Services' to test saving."
				)
				return sanitize({})
			end
			if RunService:IsStudio() then
				warn("[PlayerData] Load failed in Studio, playing without saving:", gotLock)
				savingEnabled = false
				return sanitize({})
			end
			return nil
		end
		if gotLock then
			return data
		end
		if not player.Parent then
			return nil
		end
		task.wait(LOCK_WAIT_SECONDS)
	end
	-- The other server never let go. Its lock will expire; ask the player to rejoin.
	return nil
end

local function writeData(profile: Profile, release: boolean): boolean
	if not savingEnabled or not store then
		return true
	end
	local activeStore = store :: GlobalDataStore
	profile.data.lastSeen = os.time()
	local snapshot = deepCopy(profile.data)
	local blocked: string? = nil
	local ok, err = withRetries("save " .. profile.key, function()
		blocked = nil
		activeStore:UpdateAsync(profile.key, function(old: Record?)
			local record: Record = if typeof(old) == "table" then old else {}
			local lock = record.lock
			if lock and lock.jobId ~= jobId then
				-- Another server took over (our lock expired). Don't overwrite it.
				blocked = lock.jobId
				return nil
			end
			return {
				data = snapshot,
				lock = if release then nil else { jobId = jobId, time = os.time() },
			}
		end)
	end)
	if ok and blocked then
		ok = false
		err = `locked by server {blocked}, this server is {jobId}`
	end
	if not ok then
		warn("[PlayerData] Giving up saving", profile.key, err)
		PlayerData.lastError = tostring(err)
		saveFailedEvent:Fire(profile.player, tostring(err))
	end
	return ok
end

function PlayerData.save(profile: Profile, release: boolean): boolean
	-- Wait for an in-flight save so the newest data always lands last.
	while profile.saving do
		task.wait(0.1)
	end
	profile.saving = true
	inFlight += 1
	busyKeys[profile.key] = (busyKeys[profile.key] or 0) + 1
	local ok, result = pcall(writeData, profile, release)
	busyKeys[profile.key] -= 1
	if busyKeys[profile.key] <= 0 then
		busyKeys[profile.key] = nil
	end
	inFlight -= 1
	profile.saving = false
	if not ok then
		warn("[PlayerData] save crashed", profile.key, result)
		return false
	end
	return result == true
end

-- False when DataStores can't be used (Studio without API access).
function PlayerData.isSaving(): boolean
	return savingEnabled and store ~= nil
end

function PlayerData.get(player: Player): Profile?
	return profiles[player]
end

local onPlayerRemoving: (Player) -> ()

local function onPlayerAdded(player: Player)
	local key = "player_" .. player.UserId
	-- An older copy of this player still in this server (rejoined from another
	-- device or after the app was closed): save and let go of it first.
	for other, profile in profiles do
		if other ~= player and profile.key == key then
			task.spawn(onPlayerRemoving, other)
		end
	end
	local waitUntil = os.clock() + 30
	while busyKeys[key] and os.clock() < waitUntil do
		task.wait(0.1)
	end
	local data = loadData(player, key)
	if not player.Parent then
		-- Left while loading. Release the lock we may have taken.
		if data then
			writeData({ player = player, key = key, data = data, saving = false, released = true }, true)
		end
		return
	end
	if not data then
		player:Kick("We couldn't load your save right now, so nothing was changed. Please rejoin in a minute.")
		return
	end
	local profile: Profile = { player = player, key = key, data = data, saving = false, released = false }
	profiles[player] = profile
	loadedEvent:Fire(player)
end

function onPlayerRemoving(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	profiles[player] = nil
	if not profile.released then
		profile.released = true
		PlayerData.save(profile, true)
	end
end

function PlayerData.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_INTERVAL)
			for _, profile in profiles do
				task.spawn(PlayerData.save, profile, false)
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for _, profile in profiles do
			if not profile.released then
				profile.released = true
				pending += 1
				task.spawn(function()
					PlayerData.save(profile, true)
					pending -= 1
				end)
			end
		end
		local deadline = os.clock() + 25
		-- Wait for everyone still in the game and for leave-saves already running.
		while (pending > 0 or inFlight > 0) and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return PlayerData
