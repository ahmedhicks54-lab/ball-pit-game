--!strict
--[[
	Layout: where everything in the world goes. The world is one long line along
	the +X axis. Each level is a "segment":

	  [ lobby: shop + deposit pad ] [ ball pit ] [ exit area ] [ red glass wall ]

	Two conveyor lanes run along the -Z side of the whole world: one forward
	(+X) and one back (-X).

	Everything here is computed from Balance, so the world grows when you add
	levels or make pits bigger. Pure Luau numbers only (no Vector3), so the
	server, the client and tools/BalanceReport.luau can all use it.
]]

-- `script` only exists inside Roblox; tools/BalanceReport.luau loads this
-- file with the plain Luau CLI, where the path require is used instead.
local Balance = if script then require(script.Parent.Balance) else (require :: any)("./Balance")

local Layout = {}

-- Cross-section (Z axis). The playable floor spans FLOOR_MIN_Z..FLOOR_MAX_Z.
Layout.FLOOR_MIN_Z = -30
Layout.FLOOR_MAX_Z = 20
Layout.PIT_DEPTH = 0 -- pits sit on the floor (raised cushion walls, not a hole)
Layout.RIM_HEIGHT = 2.2 -- height of the red cushion walls (plus a rounded top)
Layout.RIM_THICKNESS = 1.4
Layout.PIPE_HEIGHT = 8
Layout.PIPE_RADIUS = 1
Layout.SHOP_Z = 13
Layout.DEPOSIT_Z = 11
Layout.DEPOSIT_SIZE = 8
Layout.CONVEYOR_FORWARD_Z = -23
Layout.CONVEYOR_BACK_Z = -27
Layout.CONVEYOR_WIDTH = 4
Layout.CEILING_HEIGHT = 34 -- the whole world is indoors
Layout.WALL_HEIGHT = Layout.CEILING_HEIGHT
Layout.WALL_THICKNESS = 2

-- Lengths along X.
Layout.LOBBY_LENGTH = 26 -- shop and deposit pad stand side by side here
Layout.EXIT_LENGTH = 14

-- Pit size: big enough for its balls at this depth, never smaller than
-- MIN_PIT_SIDE, and never wider than MAX_PIT_HALF_WIDTH * 2 (longer instead).
Layout.PIT_FILL_LAYERS = 1.2
Layout.MIN_PIT_SIDE = 7
Layout.MAX_PIT_HALF_WIDTH = 12
-- Pits never get longer than this. Pits with more balls sink into the floor
-- instead, so the balls still sit about PIT_FILL_LAYERS deep above floor level.
Layout.MAX_PIT_LENGTH = 48
-- Pits at least this deep get ladders so you can always climb out.
Layout.LADDER_DEPTH = 1.6

export type Segment = {
	level: number,
	startX: number,
	endX: number,
	shopX: number,
	depositX: number,
	pitStartX: number,
	pitEndX: number,
	pitLength: number, -- inner size along X
	pitHalfWidth: number, -- inner half size along Z
	pitCenterX: number,
	pipeZ: number, -- pipes stand at +/- this Z
	mouthZ: number, -- pipe mouths pour at +/- this Z
	wallX: number,
	pipeCount: number, -- refill pipes per side
	depth: number, -- how far the pit floor sinks below the hall floor
}

local function pitSizeFor(pitSize: number): (number, number, number)
	local d = Balance.BALL_DIAMETER
	local area = pitSize * d * d / Layout.PIT_FILL_LAYERS
	local side = math.max(Layout.MIN_PIT_SIDE, math.sqrt(area))
	local halfWidth = math.min(Layout.MAX_PIT_HALF_WIDTH, math.ceil(side / 2))
	local length = math.max(Layout.MIN_PIT_SIDE, math.ceil(area / (halfWidth * 2)))
	if length <= Layout.MAX_PIT_LENGTH then
		return length, halfWidth, 0
	end
	-- Too many balls for the floor area: sink the pit so the top of the
	-- balls stays at the usual height.
	length = Layout.MAX_PIT_LENGTH
	local perLayer = math.floor(length / d) * math.floor(halfWidth * 2 / d)
	local layers = pitSize / perLayer
	local depth = math.ceil((layers - Layout.PIT_FILL_LAYERS) * d * 10) / 10
	return length, halfWidth, depth
end

Layout.Segments = {} :: { Segment }
local cursor = 0
for index = 1, Balance.LEVEL_COUNT do
	local level = Balance.Levels[index]
	local pitLength, pitHalfWidth, depth = pitSizeFor(level.pitSize)
	local startX = cursor
	local pitStartX = startX + Layout.LOBBY_LENGTH
	local pitEndX = pitStartX + pitLength
	local endX = pitEndX + Layout.EXIT_LENGTH + Layout.WALL_THICKNESS
	table.insert(Layout.Segments, {
		level = level.index,
		startX = startX,
		endX = endX,
		shopX = startX + 7,
		depositX = startX + 17,
		pitStartX = pitStartX,
		pitEndX = pitEndX,
		pitLength = pitLength,
		pitHalfWidth = pitHalfWidth,
		pitCenterX = (pitStartX + pitEndX) / 2,
		pipeZ = pitHalfWidth + Layout.RIM_THICKNESS + Layout.PIPE_RADIUS + 1,
		mouthZ = math.max(0, pitHalfWidth - 1),
		wallX = endX - Layout.WALL_THICKNESS / 2,
		pipeCount = math.max(1, math.floor(pitLength / 18)),
		depth = depth,
	})
	cursor = endX
end

Layout.WORLD_START_X = 0
Layout.WORLD_END_X = cursor
Layout.FINALE_LENGTH = 30 -- a small trophy area after the last level

-- The Infinite Golden Ball Pit: one big room far past the end of the hall,
-- reached only through the golden doors. It is Segments[GOLDEN_LEVEL].
Layout.GOLDEN_GAP = 80
Layout.GOLDEN_HALF_WIDTH = 18 -- pit half size along Z
Layout.GOLDEN_ROOM_HALF_Z = 36 -- room walls at +/- this Z
Layout.GOLDEN_ROOM_HEIGHT = 44
Layout.GOLDEN_PIPES_PER_SIDE = 4
do
	local d = Balance.BALL_DIAMETER
	local half = Layout.GOLDEN_HALF_WIDTH
	local area = Balance.GOLDEN_PIT_SIZE * d * d / Layout.PIT_FILL_LAYERS
	local pitLength = math.ceil(area / (half * 2))
	local startX = Layout.WORLD_END_X + Layout.FINALE_LENGTH + Layout.GOLDEN_GAP
	local pitStartX = startX + Layout.LOBBY_LENGTH
	local pitEndX = pitStartX + pitLength
	local endX = pitEndX + 16
	Layout.Segments[Balance.GOLDEN_LEVEL] = {
		level = Balance.GOLDEN_LEVEL,
		startX = startX,
		endX = endX,
		shopX = startX + 7,
		depositX = startX + 17,
		pitStartX = pitStartX,
		pitEndX = pitEndX,
		pitLength = pitLength,
		pitHalfWidth = half,
		pitCenterX = (pitStartX + pitEndX) / 2,
		pipeZ = half + Layout.RIM_THICKNESS + Layout.PIPE_RADIUS + 1,
		mouthZ = half - 1,
		wallX = endX,
		pipeCount = Layout.GOLDEN_PIPES_PER_SIDE,
		depth = 0,
	}
end
Layout.Golden = Layout.Segments[Balance.GOLDEN_LEVEL]

-- Which level's segment contains this X position (clamped to the world).
-- Anywhere in the golden room is GOLDEN_LEVEL.
function Layout.levelAtX(x: number): number
	if x >= Layout.Golden.startX - 2 then
		return Balance.GOLDEN_LEVEL
	end
	for index = 1, Balance.LEVEL_COUNT do
		local segment = Layout.Segments[index]
		if x < segment.endX then
			return segment.level
		end
	end
	return Balance.LEVEL_COUNT
end

-- X positions of the refill pipes along a pit (the same on both sides).
-- Longer pits get more pipes.
function Layout.pipeXs(segment: Segment): { number }
	local count = segment.pipeCount
	local xs = {}
	for i = 1, count do
		table.insert(xs, segment.pitStartX + segment.pitLength * (i - 0.5) / count)
	end
	return xs
end

-- True if (x, z) is over the deposit pad of this segment.
function Layout.isOnDeposit(segment: Segment, x: number, z: number): boolean
	local half = Layout.DEPOSIT_SIZE / 2
	return math.abs(x - segment.depositX) <= half and math.abs(z - Layout.DEPOSIT_Z) <= half
end

-- Distance on the XZ plane from (x, z) to the pit's inner rectangle (0 inside).
function Layout.distanceToPit(segment: Segment, x: number, z: number): number
	local dx = math.max(segment.pitStartX - x, 0, x - segment.pitEndX)
	local dz = math.max(math.abs(z) - segment.pitHalfWidth, 0)
	return math.sqrt(dx * dx + dz * dz)
end

return Layout
