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
local GOLDEN = Balance.GOLDEN_LEVEL
-- Real gold: Roblox's Foil material is a polished metallic gold when
-- tinted yellow-orange. Extra reflectance would wash it out to grey.
local GOLD = Color3.fromRGB(255, 190, 35)
local GOLD_MATERIAL = Enum.Material.Foil
local GOLD_SHINE = 0

local function levelColor(level: number): Color3
	if level == GOLDEN then
		return GOLD
	end
	local info = Balance.Levels[level]
	return Color3.fromHSV(info.hue, Balance.COLOR_SATURATION, Balance.COLOR_VALUE)
end
local BALL_PHYSICS = PhysicalProperties.new(0.4, 0.4, 0.35, 1, 1)
local MATERIALIZE_DISTANCE = 20 -- studs past a segment's ends
local SPAWNS_PER_FRAME = 120
local POUR_SECONDS = 3.5
-- Only the top layers of a pit are real balls. Everything under them is a
-- solid "bed" (so nobody sinks), and it turns back into real balls one
-- layer at a time as you dig down. That way a pit can hold 100,000+ balls
-- without lag.
local REAL_LAYERS = 3

local bedFolder = Instance.new("Folder")
bedFolder.Name = "PitBeds"
bedFolder.Parent = workspace

local exposeLayers: (pit: any) -> ()
local setBed: (pit: any, layers: number) -> ()

export type BallInfo = { level: number, id: number }

type Pit = {
	level: number,
	generation: number,
	locked: boolean, -- decoration only (the next, still locked level)
	ids: { [number]: boolean }, -- balls that should exist
	parts: { [number]: Part },
	materialized: boolean,
	spawnToken: number, -- bumps to cancel an in-progress spawn
	count: number, -- how many ids are in `ids`
	bedLayers: number, -- full layers under the real balls that are only a solid bed
	bed: Part?,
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
	ball.Material = if level == GOLDEN then GOLD_MATERIAL else Enum.Material.SmoothPlastic
	ball.Reflectance = if level == GOLDEN then GOLD_SHINE else BALL_SHINE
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
-- Full layers are laid in neat rows. The last, partly filled layer is
-- scattered at random over the whole pit instead of a slab in one corner.
local function gridPosition(segment: Layout.Segment, index: number, total: number): Vector3
	local d = Balance.BALL_DIAMETER
	local nx = math.max(1, math.floor(segment.pitLength / d))
	local nz = math.max(1, math.floor(segment.pitHalfWidth * 2 / d))
	local perLayer = nx * nz
	local layer = index // perLayer
	local inLayer = index % perLayer
	local fullLayers = total // perLayer
	if layer >= fullLayers then
		-- Loose balls on top: anywhere in the pit, resting at random depths
		-- in the dips between the balls below, some piled a little higher.
		local width = segment.pitHalfWidth * 2 - d
		local baseY = -segment.depth + d / 2 + 0.05 + fullLayers * d
		return Vector3.new(
			segment.pitStartX + d / 2 + math.random() * (segment.pitLength - d),
			baseY - d * 0.25 + math.random() * d * (if math.random() < 0.15 then 0.9 else 0.3),
			-segment.pitHalfWidth + d / 2 + math.random() * width
		)
	end
	local lift = 0
	local ix = inLayer % nx
	local iz = inLayer // nx
	local jitter = d * 0.08
	return Vector3.new(
		segment.pitStartX + d / 2 + ix * d + (math.random() - 0.5) * jitter,
		-segment.depth + d / 2 + 0.05 + layer * d + lift,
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
	setBed(pit, 0)
end

local function perLayer(segment: Layout.Segment): number
	local d = Balance.BALL_DIAMETER
	return math.max(1, math.floor(segment.pitLength / d)) * math.max(1, math.floor(segment.pitHalfWidth * 2 / d))
end

-- Full layers that should be bed (not real balls) for this many balls.
local function bedLayersFor(segment: Layout.Segment, count: number): number
	return math.max(0, count // perLayer(segment) - REAL_LAYERS)
end

-- Makes the bed fill the bottom `layers` layers of the pit.
setBed = function(pit: Pit, layers: number)
	pit.bedLayers = layers
	if layers <= 0 then
		if pit.bed then
			pit.bed:Destroy()
			pit.bed = nil
		end
		return
	end
	local segment = Layout.Segments[pit.level]
	local d = Balance.BALL_DIAMETER
	local bed = pit.bed
	if not bed then
		local part = Instance.new("Part")
		part.Name = "Bed" .. pit.level
		part.Anchored = true
		part.CanTouch = false
		part.CanQuery = false
		part.Material = Enum.Material.SmoothPlastic
		part.Color = (if pit.level == GOLDEN then GOLD else levelColor(pit.level)):Lerp(Color3.new(0, 0, 0), 0.35)
		part.Parent = bedFolder
		pit.bed = part
		bed = part
	end
	local height = layers * d + 0.05
	;(bed :: Part).Size = Vector3.new(segment.pitLength, height, segment.pitHalfWidth * 2)
	;(bed :: Part).Position = Vector3.new(segment.pitCenterX, -segment.depth + height / 2, 0)
end

local function sortedIds(pit: Pit): { number }
	local list = {}
	for id in pit.ids do
		table.insert(list, id)
	end
	table.sort(list)
	return list
end

-- Streams of balls arcing out of every pipe mouth into the pit. Purely a
-- visual: a small pool of anchored, non-colliding balls per pipe, moved
-- along a curve each frame. Returns a function that stops the streams
-- (they finish the balls already in the air first).
local STREAM_BALLS_PER_PIPE = 14
local STREAM_FLIGHT = 0.55
local function playPourStreams(level: number, segment: Layout.Segment): () -> ()
	local color = levelColor(level)
	local d = Balance.BALL_DIAMETER
	type Drop = { part: Part, from: Vector3, to: Vector3, born: number }
	local drops: { Drop } = {}
	local fx = Instance.new("Folder")
	fx.Name = "PourStreams"
	fx.Parent = workspace
	local mouths: { Vector3 } = {}
	for _, x in Layout.pipeXs(segment) do
		for _, side in { -1, 1 } do
			table.insert(mouths, Vector3.new(x, Layout.PIPE_HEIGHT - Layout.PIPE_RADIUS * 0.6, side * segment.mouthZ))
		end
	end
	local function launch(drop: Drop, mouth: Vector3, now: number)
		local inward = if mouth.Z > 0 then -1 else 1
		drop.from = mouth + Vector3.new((math.random() - 0.5) * 0.8, 0, (math.random() - 0.5) * 0.8)
		drop.to = Vector3.new(
			mouth.X + (math.random() - 0.5) * 5,
			d - segment.depth,
			mouth.Z + inward * (2 + math.random() * (segment.pitHalfWidth - 2))
		)
		drop.born = now
	end
	local now = os.clock()
	for m, mouth in mouths do
		for i = 1, STREAM_BALLS_PER_PIPE do
			local part = Instance.new("Part")
			part.Name = "PourBall"
			part.Shape = Enum.PartType.Ball
			part.Size = Vector3.one * d
			part.Color = color
			part.Material = if level == GOLDEN then GOLD_MATERIAL else Enum.Material.SmoothPlastic
			part.Reflectance = if level == GOLDEN then GOLD_SHINE else BALL_SHINE
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Transparency = 1
			part.Parent = fx
			local drop: Drop = { part = part, from = mouth, to = mouth, born = 0 }
			-- Stagger so the stream is continuous from the start.
			launch(drop, mouth, now - STREAM_FLIGHT * (i / STREAM_BALLS_PER_PIPE) + 0.001 * m)
			drop.born += STREAM_FLIGHT -- first ones wait their turn
			table.insert(drops, drop)
		end
	end
	local stopping = false
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock()
		local alive = 0
		for index, drop in drops do
			local p = (t - drop.born) / STREAM_FLIGHT
			if p >= 1 then
				if stopping then
					drop.part.Transparency = 1
					continue
				end
				launch(drop, mouths[(index - 1) // STREAM_BALLS_PER_PIPE + 1], t)
				p = 0
			end
			if p < 0 then
				drop.part.Transparency = 1
				alive += 1
				continue
			end
			alive += 1
			-- Shoot out of the mouth, then fall under gravity into the pit.
			local flat = drop.from:Lerp(drop.to, p)
			local y = drop.from.Y + (drop.to.Y - drop.from.Y) * p * p + math.sin(p * math.pi) * 1.2
			drop.part.CFrame = CFrame.new(flat.X, y, flat.Z)
			drop.part.Transparency = 0
		end
		if stopping and alive == 0 then
			connection:Disconnect()
			fx:Destroy()
		end
	end)
	return function()
		stopping = true
	end
end

-- Spawns parts for every id in the pit that has none yet.
local function materialize(pit: Pit, pour: boolean)
	pit.materialized = true
	pit.spawnToken += 1
	local token = pit.spawnToken
	local segment = Layout.Segments[pit.level]
	local all = sortedIds(pit)
	local total = #all
	pit.count = total
	local bedLayers = bedLayersFor(segment, total)
	setBed(pit, bedLayers)
	-- Only the balls above the bed get parts; `offset` keeps their layer.
	local offset = bedLayers * perLayer(segment)
	local list = table.move(all, offset + 1, total, 1, {})

	task.spawn(function()
		if pour then
			-- The pipes pour a stream of look-alike balls (no physics) while
			-- the real balls appear frozen in place, bottom layer first, so
			-- the pit visibly fills up without any lag.
			local stop = playPourStreams(pit.level, segment)
			local perFrame = math.max(2, math.ceil(#list / (POUR_SECONDS * 60)))
			for index, id in list do
				if pit.spawnToken ~= token then
					stop()
					return
				end
				if pit.ids[id] and not pit.parts[id] then
					pit.parts[id] = newBall(pit.level, id, gridPosition(segment, offset + index - 1, total), true)
				end
				if index % perFrame == 0 then
					RunService.Heartbeat:Wait()
				end
			end
			stop()
		else
			for index, id in list do
				if pit.spawnToken ~= token then
					return
				end
				if pit.ids[id] and not pit.parts[id] then
					pit.parts[id] = newBall(pit.level, id, gridPosition(segment, offset + index - 1, total), true)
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
		count = Balance.Levels[level].pitSize,
		bedLayers = 0,
		bed = nil,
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
		count = state.spawnCount,
		bedLayers = 0,
		bed = nil,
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
		if not pit.ids[id] then
			pit.count += 1
		end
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

-- As you dig, turn the top layer of the bed back into real balls so there
-- are always about REAL_LAYERS layers of real balls above it.
exposeLayers = function(pit: Pit)
	if not pit.materialized or pit.bedLayers <= 0 then
		return
	end
	local segment = Layout.Segments[pit.level]
	local target = bedLayersFor(segment, pit.count)
	if target >= pit.bedLayers then
		return
	end
	local per = perLayer(segment)
	local hidden = {}
	local need = (pit.bedLayers - target) * per
	for id in pit.ids do
		if not pit.parts[id] then
			table.insert(hidden, id)
			if #hidden >= need then
				break
			end
		end
	end
	local first = target * per
	for i, id in hidden do
		local index = first + i - 1
		-- Pass a total that makes this a full layer (no random scatter).
		pit.parts[id] = newBall(pit.level, id, gridPosition(segment, index, (index // per + 1) * per), true)
	end
	setBed(pit, target)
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
		if pit.ids[info.id] then
			pit.count -= 1
		end
		pit.ids[info.id] = nil
		pit.parts[info.id] = nil
	end
	local position = part.Position
	part:Destroy()
	if pit then
		exposeLayers(pit)
	end
	-- Let the balls resting on top of it fall into the gap.
	wakeAbove(position)
end

-- Gives a ball physics so it can be pulled (call before setting velocity).
function BallManager.release(part: BasePart)
	if part.Anchored then
		part.Anchored = false
	end
end

-- The golden pipes never stop pouring while you are in the golden room.
local stopGoldenStreams: (() -> ())? = nil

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

	local inGolden = current == GOLDEN and pits[GOLDEN] ~= nil
	if inGolden and not stopGoldenStreams then
		stopGoldenStreams = playPourStreams(GOLDEN, Layout.Golden)
	elseif not inGolden and stopGoldenStreams then
		stopGoldenStreams()
		stopGoldenStreams = nil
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
