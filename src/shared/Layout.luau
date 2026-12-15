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
Layout.PIT_HALF_WIDTH = 12 -- pit inner area spans -12..12 on Z
Layout.RIM_HEIGHT = 3
Layout.RIM_THICKNESS = 1
Layout.PIPE_Z = 17 -- pipes stand at +/- this Z, outside the pit rim
Layout.PIPE_HEIGHT = 14
Layout.SHOP_Z = 13
Layout.DEPOSIT_Z = -6
Layout.DEPOSIT_SIZE = 10
Layout.CONVEYOR_FORWARD_Z = -23
Layout.CONVEYOR_BACK_Z = -27
Layout.CONVEYOR_WIDTH = 4
Layout.WALL_HEIGHT = 30
Layout.WALL_THICKNESS = 2

-- Lengths along X.
Layout.LOBBY_LENGTH = 26
Layout.EXIT_LENGTH = 14
Layout.MIN_PIT_LENGTH = 16
Layout.PIT_FILL_LAYERS = 2.5 -- how many layers deep a full pit is

export type Segment = {
	level: number,
	startX: number,
	endX: number,
	lobbyX: number, -- X of the shop and deposit pad
	pitStartX: number,
	pitEndX: number,
	pitLength: number,
	pitCenterX: number,
	wallX: number,
}

local function pitLengthFor(pitSize: number): number
	local d = Balance.BALL_DIAMETER
	local width = Layout.PIT_HALF_WIDTH * 2
	local length = math.ceil(pitSize * d * d / (Layout.PIT_FILL_LAYERS * width))
	return math.max(Layout.MIN_PIT_LENGTH, length + Layout.RIM_THICKNESS * 2)
end

Layout.Segments = {} :: { Segment }
local cursor = 0
for _, level in Balance.Levels do
	local pitLength = pitLengthFor(level.pitSize)
	local startX = cursor
	local pitStartX = startX + Layout.LOBBY_LENGTH
	local pitEndX = pitStartX + pitLength
	local endX = pitEndX + Layout.EXIT_LENGTH + Layout.WALL_THICKNESS
	table.insert(Layout.Segments, {
		level = level.index,
		startX = startX,
		endX = endX,
		lobbyX = startX + 12,
		pitStartX = pitStartX,
		pitEndX = pitEndX,
		pitLength = pitLength,
		pitCenterX = (pitStartX + pitEndX) / 2,
		wallX = endX - Layout.WALL_THICKNESS / 2,
	})
	cursor = endX
end

Layout.WORLD_START_X = 0
Layout.WORLD_END_X = cursor
Layout.FINALE_LENGTH = 30 -- a small trophy area after the last level

-- Which level's segment contains this X position (clamped to the world).
function Layout.levelAtX(x: number): number
	for _, segment in Layout.Segments do
		if x < segment.endX then
			return segment.level
		end
	end
	return #Layout.Segments
end

-- X positions of the refill pipes along a pit (the same on both sides).
-- Longer pits get more pipes.
function Layout.pipeXs(segment: Segment): { number }
	local count = math.max(1, math.floor(segment.pitLength / 28))
	local xs = {}
	for i = 1, count do
		table.insert(xs, segment.pitStartX + segment.pitLength * (i - 0.5) / count)
	end
	return xs
end

-- True if (x, z) is over the deposit pad of this segment.
function Layout.isOnDeposit(segment: Segment, x: number, z: number): boolean
	local half = Layout.DEPOSIT_SIZE / 2
	return math.abs(x - segment.lobbyX) <= half and math.abs(z - Layout.DEPOSIT_Z) <= half
end

-- Distance on the XZ plane from (x, z) to the pit's inner rectangle (0 inside).
function Layout.distanceToPit(segment: Segment, x: number, z: number): number
	local dx = math.max(segment.pitStartX - x, 0, x - segment.pitEndX)
	local dz = math.max(math.abs(z) - Layout.PIT_HALF_WIDTH, 0)
	return math.sqrt(dx * dx + dz * dz)
end

return Layout
