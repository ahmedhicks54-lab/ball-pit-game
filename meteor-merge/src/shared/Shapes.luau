--!strict
--[[
	Shapes: the outline of every kind of block, in board units (a block is about
	2 units apart from its neighbour). The physics and the pictures both use
	these, so a ball always bounces off exactly what you see.
]]

export type Point = { x: number, y: number }
export type Outline = { Point }

local Shapes = {}

-- sin and cos can differ in the last digit between devices, so round them:
-- every phone, PC and server must work out exactly the same shot.
local function round(n: number): number
	return math.round(n * 1e5) / 1e5
end

local function ngon(sides: number, radius: number, turn: number): Outline
	local points = {}
	for i = 0, sides - 1 do
		local angle = turn + i / sides * math.pi * 2
		table.insert(points, { x = round(math.cos(angle) * radius), y = round(math.sin(angle) * radius) })
	end
	return points
end

local function outline(...: number): Outline
	local numbers = { ... }
	local points = {}
	for i = 1, #numbers, 2 do
		table.insert(points, { x = numbers[i], y = numbers[i + 1] })
	end
	return points
end

local function star(outer: number, inner: number): Outline
	local points = {}
	for i = 0, 9 do
		local angle = math.pi / 2 + i / 10 * math.pi * 2
		local radius = if i % 2 == 0 then outer else inner
		table.insert(points, { x = round(math.cos(angle) * radius), y = round(math.sin(angle) * radius) })
	end
	return points
end

-- Every outline goes round anticlockwise.
Shapes.SQUARE = 1
Shapes.ROUND = 2
Shapes.PENTAGON = 3
Shapes.HEXAGON = 4
Shapes.TRIANGLE = 5
Shapes.KITE = 6
Shapes.TRAPEZOID = 7
Shapes.STAR = 8 -- the bonus ring after you clear the board
Shapes.GIANT_STAR = 9 -- slides from side to side while balls fly
Shapes.CAPSULE = 10 -- long; gets shorter as it takes damage
Shapes.SLAB = 11 -- one brick of a layered wall, as wide as w
Shapes.MISSILE = 12 -- all one colour; takes off after two shots
Shapes.BOULDER = 13

local half = math.pi / 2
Shapes.Outlines = {
	outline(-0.86, -0.86, 0.86, -0.86, 0.86, 0.86, -0.86, 0.86),
	ngon(12, 0.93, 0),
	ngon(5, 0.98, half),
	ngon(6, 0.95, 0),
	outline(-0.95, -0.78, 0.95, -0.78, 0, 0.95),
	outline(0, -0.98, 0.92, 0.25, 0, 0.92, -0.92, 0.25),
	outline(-0.92, -0.75, 0.92, -0.75, 0.6, 0.8, -0.6, 0.8),
	star(0.95, 0.52),
	star(1.85, 1),
	{}, -- the capsule is a line with a radius
	{}, -- slabs are as wide as they say
	outline(-0.6, -0.95, 0.6, -0.95, 0.6, 0.25, 0, 1, -0.6, 0.25),
	outline(-1.1, -1.5, 0.7, -1.6, 1.7, -0.6, 1.5, 0.9, 0.5, 1.65, -0.9, 1.45, -1.75, 0.4),
} :: { Outline }

Shapes.CAPSULE_RADIUS = 0.62
Shapes.SLAB_HALF = 0.47

-- Blocks sit a little crooked. Rock.a picks one of these turns.
Shapes.TURNS = { 0, 8, -8, 16, -16, 180, 26 } -- degrees
local TURN_X: { number }, TURN_Y: { number } = {}, {}
for i, degrees in Shapes.TURNS do
	TURN_X[i], TURN_Y[i] = round(math.cos(math.rad(degrees))), round(math.sin(math.rad(degrees)))
end

function Shapes.turn(a: number): (number, number)
	return TURN_X[a] or 1, TURN_Y[a] or 0
end

export type Kind = { k: number, a: number, w: number, f: number, hp: number, max: number }

-- The corners around the block's middle: turned, and squashed by f.
function Shapes.corners(rock: Kind): Outline
	local cos, sin = Shapes.turn(rock.a)
	local points = Shapes.Outlines[rock.k]
	if rock.k == Shapes.SLAB then
		local w, h = rock.w, Shapes.SLAB_HALF
		points = outline(-w, -h, w, -h, w, h, -w, h)
	end
	local result = {}
	for i, p in points do
		result[i] = { x = p.x * cos - p.y * sin, y = (p.x * sin + p.y * cos) * rock.f }
	end
	return result
end

-- Half the length of a capsule: it burns down like a fuse.
function Shapes.capsuleHalf(rock: Kind): number
	return rock.w * math.max(0.12, rock.hp / rock.max)
end

-- How far the block reaches from its middle, and how far up.
function Shapes.reach(rock: Kind): (number, number)
	if rock.k == Shapes.CAPSULE then
		local _, sin = Shapes.turn(rock.a)
		return rock.w + Shapes.CAPSULE_RADIUS, (rock.w * math.abs(sin) + Shapes.CAPSULE_RADIUS) * rock.f
	end
	local far, up = 0, 0
	for _, p in Shapes.corners(rock) do
		far = math.max(far, p.x * p.x + p.y * p.y)
		up = math.max(up, p.y)
	end
	return math.sqrt(far), up
end

return Shapes
