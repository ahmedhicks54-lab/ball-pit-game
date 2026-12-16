--!strict
--[[
	BallManager: owns every ball part. Balls only exist on this client, so the
	physics costs no network traffic and every player has their own pits.

	Each pit has a list of ball ids from the server (see GameService). To save
	performance, only pits near the player are "materialized" as real parts;
	the rest are just a list of ids until you walk closer.

	The pit right after your unlocked level is shown full but can't be
	vacuumed (you see it through the red glass).

	Performance: thousands of loose physics balls would lag, so balls are
	anchored (frozen) while they rest. A ball only gets physics while the
	vacuum pulls it, while it falls from a pipe, or when a ball under it was
	taken. Once it lands and stops moving it is frozen again.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)
local Types = require(ReplicatedStorage.Shared.Types)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local ClientState = require(script.Parent.ClientState)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local LevelStateRemote = Remotes:WaitForChild("LevelState") :: RemoteEvent
local CollectRejected = Remotes:WaitForChild("CollectRejected") :: RemoteEvent

-- One colour per level (see Balance.COLOR_*).
local function levelColor(level: number): Color3
	local info = Balance.Levels[level]
	return Color3.fromHSV(info.hue, Balance.COLOR_SATURATION, Balance.COLOR_VALUE)
end
local BALL_PHYSICS = PhysicalProperties.new(0.4, 0.4, 0.35, 1, 1)
local MATERIALIZE_DISTANCE = 20 -- studs past a segment's ends
local SPAWNS_PER_FRAME = 120
local POUR_SECONDS = 3.5

export type BallInfo = { level: number, id: number }

type Pit = {
	level: number,
	generation: number,
	locked: boolean, -- decoration only (the next, still locked level)
	ids: { [number]: boolean }, -- balls that should exist
	parts: { [number]: Part },
	materialized: boolean,
	spawnToken: number, -- bumps to cancel an in-progress spawn
}

local BallManager = {}

local folder = Instance.new("Folder")
folder.Name = "MyBalls"
folder.Parent = workspace
BallManager.Folder = folder

local pits: { [number]: Pit } = {}
local wakeParams = OverlapParams.new()
wakeParams.FilterType = Enum.RaycastFilterType.Include
wakeParams.FilterDescendantsInstances = { folder }
local infoByPart: { [Part]: BallInfo } = {}
local captured: { [Part]: boolean } = {} -- balls flying into the nozzle
local BALL_SHINE = 0.28

local function newBall(level: number, id: number, position: Vector3, anchored: boolean): Part
	local ball = Instance.new("Part")
	ball.Name = "Ball"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * Balance.BALL_DIAMETER
	ball.Color = levelColor(level)
	-- Glossy: smooth plastic with a bit of mirror shine.
	ball.Material = Enum.Material.SmoothPlastic
	ball.Reflectance = BALL_SHINE
	ball.TopSurface = Enum.SurfaceType.Smooth
	ball.BottomSurface = Enum.SurfaceType.Smooth
	ball.CastShadow = false
	ball.CanTouch = false
	ball.Anchored = anchored
	ball.CustomPhysicalProperties = BALL_PHYSICS
	ball.Position = position
	ball.Parent = folder
	infoByPart[ball] = { level = level, id = id }
	return ball
end

-- A tidy grid inside the pit, layer by layer, with a little jitter so it
-- looks natural. Starting from a grid avoids balls exploding apart.
local function gridPosition(segment: Layout.Segment, index: number): Vector3
	local d = Balance.BALL_DIAMETER
	local nx = math.max(1, math.floor(segment.pitLength / d))
	local nz = math.max(1, math.floor(segment.pitHalfWidth * 2 / d))
	local perLayer = nx * nz
	local layer = index // perLayer
	local inLayer = index % perLayer
	local ix = inLayer % nx
	local iz = inLayer // nx
	local jitter = d * 0.08
	return Vector3.new(
		segment.pitStartX + d / 2 + ix * d + (math.random() - 0.5) * jitter,
		-Layout.PIT_DEPTH + d / 2 + 0.05 + layer * d,
		-segment.pitHalfWidth + d / 2 + iz * d + (math.random() - 0.5) * jitter
	)
end

local function destroyParts(pit: Pit)
	pit.spawnToken += 1
	for _, part in pit.parts do
		infoByPart[part] = nil
		captured[part] = nil
		part:Destroy()
	end
	pit.parts = {}
end

local function sortedIds(pit: Pit): { number }
	local list = {}
	for id in pit.ids do
		table.insert(list, id)
	end
	table.sort(list)
	return list
end

-- Spawns parts for every id in the pit that has none yet.
local function materialize(pit: Pit, pour: boolean)
	pit.materialized = true
	pit.spawnToken += 1
	local token = pit.spawnToken
	local segment = Layout.Segments[pit.level]
	local list = sortedIds(pit)

	task.spawn(function()
		if pour then
			local mouths: { { x: number, side: number } } = {}
			for _, x in Layout.pipeXs(segment) do
				for _, side in { -1, 1 } do
					table.insert(mouths, { x = x, side = side })
				end
			end
			local perFrame = math.max(2, math.ceil(#list / (POUR_SECONDS * 60)))
			local spawned = 0
			for _, id in list do
				if pit.spawnToken ~= token then
					return
				end
				if pit.ids[id] and not pit.parts[id] then
					local mouth = mouths[(spawned % #mouths) + 1]
					local position = Vector3.new(
						mouth.x + (math.random() - 0.5) * Layout.PIPE_RADIUS,
						Layout.PIPE_HEIGHT - Layout.PIPE_RADIUS,
						mouth.side * segment.mouthZ + (math.random() - 0.5) * Layout.PIPE_RADIUS
					)
					local ball = newBall(pit.level, id, position, false)
					ball.AssemblyLinearVelocity = Vector3.new(
						(math.random() - 0.5) * 4,
						-2,
						-mouth.side * (1 + math.random() * segment.pitHalfWidth)
					)
					pit.parts[id] = ball
				end
				spawned += 1
				if spawned % perFrame == 0 then
					RunService.Heartbeat:Wait()
				end
			end
		else
			for index, id in list do
				if pit.spawnToken ~= token then
					return
				end
				if pit.ids[id] and not pit.parts[id] then
					pit.parts[id] = newBall(pit.level, id, gridPosition(segment, index - 1), true)
				end
				if index % SPAWNS_PER_FRAME == 0 then
					RunService.Heartbeat:Wait()
				end
			end
		end
	end)
end

local function dematerialize(pit: Pit)
	destroyParts(pit)
	pit.materialized = false
end

local function makeLockedPit(level: number): Pit
	local ids = {}
	for id = 1, Balance.Levels[level].pitSize do
		ids[id] = true
	end
	return {
		level = level,
		generation = 0,
		locked = true,
		ids = ids,
		parts = {},
		materialized = false,
		spawnToken = 0,
	}
end

local function onLevelState(state: Types.LevelState)
	local existing = pits[state.level]
	local wasMaterialized = existing ~= nil and existing.materialized
	if existing then
		destroyParts(existing)
	end
	local ids = {}
	for id = 1, state.spawnCount do
		ids[id] = true
	end
	local pit: Pit = {
		level = state.level,
		generation = state.generation,
		locked = false,
		ids = ids,
		parts = {},
		materialized = false,
		spawnToken = if existing then existing.spawnToken + 1 else 0,
	}
	pits[state.level] = pit
	if wasMaterialized then
		if state.refill then
			Sounds.play("Refill")
		end
		materialize(pit, state.refill)
	end
end

local function onRejected(level: number, generation: number, ids: { number })
	local pit = pits[level]
	if not pit or pit.generation ~= generation then
		return
	end
	local segment = Layout.Segments[level]
	for _, id in ids do
		pit.ids[id] = true
		if pit.materialized and not pit.parts[id] then
			-- Drop it back into the pit from above.
			local position = Vector3.new(
				segment.pitCenterX + (math.random() - 0.5) * (segment.pitLength - 1),
				Layout.RIM_HEIGHT + 2,
				(math.random() - 0.5) * (segment.pitHalfWidth * 2 - 1)
			)
			pit.parts[id] = newBall(level, id, position, false)
		end
	end
end

-- Info about a ball part, or nil if it isn't a ball we can vacuum.
function BallManager.getInfo(part: BasePart): BallInfo?
	local info = infoByPart[part :: Part]
	if not info or captured[part :: Part] then
		return nil
	end
	local pit = pits[info.level]
	if not pit or pit.locked then
		return nil
	end
	return info
end

function BallManager.getGeneration(level: number): number
	local pit = pits[level]
	return if pit then pit.generation else -1
end

local function wakeAbove(position: Vector3)
	for _, other in workspace:GetPartBoundsInRadius(position, Balance.BALL_DIAMETER * 1.6, wakeParams) do
		if other.Anchored and other.Position.Y > position.Y + 0.05 and BallManager.getInfo(other) then
			other.Anchored = false
		end
	end
end

-- Takes a ball out of physics so the vacuum can fly it smoothly into the
-- nozzle. It no longer bumps into anything, so it can never get stuck.
-- Returns the ball's info, or nil if it can't be taken.
function BallManager.capture(part: BasePart): BallInfo?
	local info = BallManager.getInfo(part)
	if not info then
		return nil
	end
	local ball = part :: Part
	captured[ball] = true
	local position = ball.Position
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	wakeAbove(position)
	return info
end

-- The info of a captured ball if it still belongs to a live pit (a pit
-- that refilled or unloaded meanwhile drops its balls).
function BallManager.capturedInfo(part: BasePart): BallInfo?
	local info = infoByPart[part :: Part]
	if not info or not captured[part :: Part] or not part.Parent then
		return nil
	end
	local pit = pits[info.level]
	if not pit or pit.parts[info.id] ~= part then
		return nil
	end
	return info
end

-- Removes a ball the vacuum swallowed.
function BallManager.consume(part: BasePart)
	local info = infoByPart[part :: Part]
	captured[part :: Part] = nil
	if not info then
		if part.Parent then
			part:Destroy()
		end
		return
	end
	infoByPart[part :: Part] = nil
	local pit = pits[info.level]
	if pit then
		pit.ids[info.id] = nil
		pit.parts[info.id] = nil
	end
	local position = part.Position
	part:Destroy()
	-- Let the balls resting on top of it fall into the gap.
	wakeAbove(position)
end

-- Gives a ball physics so it can be pulled (call before setting velocity).
function BallManager.release(part: BasePart)
	if part.Anchored then
		part.Anchored = false
	end
end

local function updateMaterialized()
	local state = ClientState.state
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not state or not root then
		return
	end
	local x = root.Position.X
	local current = Layout.levelAtX(x)
	local unlocked = state.unlockedLevel

	-- The next locked pit is decoration until the server unlocks it.
	local nextLevel = unlocked + 1
	if nextLevel <= Balance.LEVEL_COUNT and not pits[nextLevel] then
		pits[nextLevel] = makeLockedPit(nextLevel)
	end

	for level, pit in pits do
		local segment = Layout.Segments[level]
		local near = x > segment.startX - MATERIALIZE_DISTANCE and x < segment.endX + MATERIALIZE_DISTANCE
		local wanted = near or level == current + 1
		if wanted and not pit.materialized then
			materialize(pit, false)
		elseif not wanted and pit.materialized then
			dematerialize(pit)
		end
	end
end

-- Puts back balls that escaped the pit: ones that fell off the world or
-- flew far away right away, and ones resting outside the rim (for example
-- dropped when the bag filled up) after a few seconds.
local STRAY_SECONDS = 4
local strayingSince: { [Part]: number } = {}
local stillCount: { [Part]: number } = {}

local function rescueStrays()
	local now = os.clock()
	for part, info in infoByPart do
		if part.Anchored then
			continue
		end
		local segment = Layout.Segments[info.level]
		local position = part.Position
		local outside = Layout.distanceToPit(segment, position.X, position.Z) > Balance.BALL_DIAMETER / 2
		local resting = part.AssemblyLinearVelocity.Magnitude < 2
		local lost = position.Y < -20 or Layout.distanceToPit(segment, position.X, position.Z) > 40
		-- Freeze balls that have settled inside the pit (two checks in a row,
		-- so a ball at the top of a bounce isn't frozen mid-air).
		if not outside and not lost and part.AssemblyLinearVelocity.Magnitude < 0.3 then
			local count = (stillCount[part] or 0) + 1
			if count >= 2 then
				stillCount[part] = nil
				part.Anchored = true
				continue
			end
			stillCount[part] = count
		else
			stillCount[part] = nil
		end
		if outside and resting and not lost then
			local since = strayingSince[part]
			if not since then
				strayingSince[part] = now
				continue
			elseif now - since < STRAY_SECONDS then
				continue
			end
		elseif not lost then
			strayingSince[part] = nil
			continue
		end
		strayingSince[part] = nil
		part.AssemblyLinearVelocity = Vector3.zero
		part.Position = Vector3.new(
			segment.pitCenterX + (math.random() - 0.5) * (segment.pitLength - 1),
			Layout.RIM_HEIGHT + 2,
			(math.random() - 0.5) * (segment.pitHalfWidth * 2 - 1)
		)
	end
	for part in strayingSince do
		if not infoByPart[part] then
			strayingSince[part] = nil
		end
	end
	for part in stillCount do
		if not infoByPart[part] then
			stillCount[part] = nil
		end
	end
end

function BallManager.start()
	LevelStateRemote.OnClientEvent:Connect(onLevelState)
	CollectRejected.OnClientEvent:Connect(onRejected)
	task.spawn(function()
		while true do
			updateMaterialized()
			rescueStrays()
			task.wait(0.5)
		end
	end)
end

return BallManager
