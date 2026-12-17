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

local Balance = require(game:GetService("ReplicatedStorage").Shared.Balance)
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

type SaveData = Types.SaveData

local STORE_NAME = "BallPitPlayerData"
local SCHEMA_VERSION = 1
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
	existed: boolean?,
	key: string,
	data: SaveData,
	saving: boolean,
	released: boolean,
}

local PlayerData = {}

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
PlayerData.Loaded = loadedEvent.Event -- fires (player, profile)

local jobId = if game.JobId ~= "" then game.JobId else "studio-" .. tostring(math.random(1, 1e9))

local function defaultData(): SaveData
	return {
		version = SCHEMA_VERSION,
		coins = 0,
		vacuumTier = 1,
		bagTier = 1,
		unlockedLevel = 1,
		frontierCollected = 0,
		bag = 0,
		completed = false,
	}
end

local function asInt(value: any, default: number, minValue: number, maxValue: number): number
	if typeof(value) ~= "number" or value ~= value then
		return default
	end
	return math.clamp(math.floor(value), minValue, maxValue)
end

-- Fills in missing fields and clamps bad values. Also the place to migrate
-- older save versions in the future.
local function sanitize(raw: any): SaveData
	local data = defaultData()
	if typeof(raw) ~= "table" then
		return data
	end
	data.coins = asInt(raw.coins, 0, 0, 1e30)
	data.vacuumTier = asInt(raw.vacuumTier, 1, 1, #Balance.Vacuums)
	data.bagTier = asInt(raw.bagTier, 1, 1, #Balance.Bags)
	data.unlockedLevel = asInt(raw.unlockedLevel, 1, 1, Balance.LEVEL_COUNT)
	local goal = Balance.Levels[data.unlockedLevel].goal
	data.frontierCollected = asInt(raw.frontierCollected, 0, 0, goal - 1)
	-- Infinite Bag owners can carry more than their bag tier holds.
	data.bag = asInt(raw.bag, 0, 0, Balance.INFINITE_BAG_CAPACITY)
	data.completed = raw.completed == true and data.unlockedLevel == Balance.LEVEL_COUNT
	if data.completed then
		data.frontierCollected = 0
	end
	return data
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
local lastLoadFound = false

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
			lastLoadFound = record.data ~= nil
			print(`[PlayerData] load {key}: found={record.data ~= nil} level={(loaded :: SaveData).unlockedLevel} coins={(loaded :: SaveData).coins}`)
			return { data = loaded, lock = { jobId = jobId, time = os.time() } }
		end)
	end)
	if not ok then
		error(err)
	end
	return loaded ~= nil, loaded
end

local function loadData(player: Player, key: string): SaveData?
	if not savingEnabled then
		return defaultData()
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
				return defaultData()
			end
			if RunService:IsStudio() then
				warn("[PlayerData] Load failed in Studio, playing without saving:", gotLock)
				savingEnabled = false
				return defaultData()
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
	local snapshot = table.clone(profile.data)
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
	if ok then
		print(`[PlayerData] saved {profile.key}: level={snapshot.unlockedLevel} coins={snapshot.coins} release={release}`)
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
	local profile: Profile = { player = player, key = key, data = data, saving = false, released = false, existed = lastLoadFound }
	profiles[player] = profile
	loadedEvent:Fire(player, profile)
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
