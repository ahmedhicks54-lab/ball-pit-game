--!strict
--[[
	Chest: our treasure chest. A round lid, pale metal bands with studs, and a
	lock plate with a keyhole. The colour tells how good it is.
]]

local Prism = require(script.Parent.Prism)

local Chest = {}

local WHITE = Color3.new(1, 1, 1)
local METAL = Color3.fromRGB(214, 206, 196)
local EDGE = Color3.fromRGB(255, 249, 236)
local IRON = Color3.fromRGB(122, 114, 112)
local HOLE = Color3.fromRGB(52, 42, 54)

-- From common to best
Chest.GREEN = Color3.fromRGB(38, 190, 104) -- 2 balls
Chest.BLUE = Color3.fromRGB(38, 92, 232) -- 3 balls
Chest.PURPLE = Color3.fromRGB(158, 60, 236) -- a power-up
Chest.GOLD = Color3.fromRGB(255, 172, 20) -- the star vault

-- How a chest stands: turned a bit, so you see its side and its round lid.
Chest.TURN = CFrame.Angles(0.2, 0, 0) * CFrame.Angles(0, -0.5, 0)

export type Model = { body: { Prism.Piece }, lid: { Prism.Piece } }
type Add = (part: BasePart, x: number, y: number, z: number, turn: CFrame?) -> ()

local HINGE = Vector3.new(0, 0, -0.85) -- the lid turns around the back edge
local LID_SIDE = { { x = 0.85, y = 0 }, { x = 0.55, y = 0.65 }, { x = 0, y = 0.86 }, { x = -0.55, y = 0.65 }, { x = -0.85, y = 0 } }

-- Positions are around the middle of the edge between the body and the lid.
local function adder(pieces: { Prism.Piece }, scale: number, from: Vector3): Add
	return function(part, x, y, z, turn)
		local offset = CFrame.new((Vector3.new(x, y, z) - from) * scale) * (turn or CFrame.new())
		table.insert(pieces, { part = part, offset = offset, color = part.Color })
	end
end

local function makers(scale: number)
	local function box(wide: number, tall: number, deep: number, tint: Color3): BasePart
		return Prism.part("Part", Vector3.new(wide, tall, deep) * scale, tint)
	end
	-- A cylinder lies along X, just like a chest's lid.
	local function roll(diameter: number, long: number, tint: Color3): BasePart
		return Prism.cylinder(diameter * scale, long * scale, tint)
	end
	return box, roll
end

local function buildBody(add: Add, color: Color3, scale: number)
	local box = makers(scale)
	local pale = color:Lerp(WHITE, 0.3)
	add(box(2.5, 1.1, 1.7, color), 0, -0.55, 0)
	for _, side in { -1, 1 } do
		add(box(0.1, 1.1, 1.3, pale), side * 1.4, -0.56, 0)
		add(box(0.46, 1.14, 0.3, IRON), side * 1.2, -0.59, 0.87)
		add(box(0.56, 1.14, 0.2, EDGE), side * 1.2, -0.59, 0.8)
		add(box(0.5, 1.14, 0.3, EDGE), side * 1.2, -0.59, -0.84)
		for _, y in { -0.26, -0.92 } do
			add(Prism.ball(0.17 * scale, WHITE), side * 1.2, y, 1.02)
		end
	end
end

local function buildLock(add: Add, scale: number)
	local box, roll = makers(scale)
	add(box(0.76, 0.84, 0.16, EDGE), 0, -0.08, 0.9)
	add(box(0.58, 0.66, 0.1, METAL:Lerp(IRON, 0.35)), 0, -0.08, 0.96)
	add(roll(0.26, 0.1, HOLE), 0, 0.03, 0.99, Prism.FACING)
	add(box(0.16, 0.34, 0.1, HOLE), 0, -0.17, 0.99)
end

local function buildStuds(add: Add, side: number, scale: number)
	for _, stud in { { 0.94, 0.3 }, { 0.7, 0.7 }, { 0.3, 0.94 } } do
		add(Prism.ball(0.15 * scale, WHITE), side * 1.2, stud[1], stud[2])
	end
end

-- A chest that stays shut. It is about 2.9 wide and 2.1 tall (times scale).
function Chest.pieces(color: Color3, scale: number): { Prism.Piece }
	local pieces: { Prism.Piece } = {}
	local add = adder(pieces, scale, Vector3.new(0, -0.08, 0))
	local box, roll = makers(scale)
	buildBody(add, color, scale)
	add(roll(1.7, 2.5, color:Lerp(WHITE, 0.06)), 0, 0, 0)
	add(box(1.9, 0.05, 0.06, color:Lerp(WHITE, 0.3)), 0, 0, 0.85) -- where the lid closes
	for _, side in { -1, 1 } do
		add(roll(1.96, 0.36, METAL), side * 1.2, 0, 0)
		add(roll(2.02, 0.09, EDGE), side * 1.02, 0, 0)
		add(roll(2.02, 0.09, EDGE), side * 1.38, 0, 0)
		add(roll(1.4, 0.1, color:Lerp(WHITE, 0.3)), side * 1.42, 0, 0)
		add(box(0.16, 0.16, 1.96, EDGE), side * 1.42, 0, 0)
		buildStuds(add, side, scale)
	end
	buildLock(add, scale)
	for _, piece in pieces do
		piece.offset = Chest.TURN * piece.offset
	end
	return pieces
end

-- The same chest with a hollow lid that can swing open. See Chest.place.
function Chest.opening(color: Color3, scale: number): Model
	local model: Model = { body = {}, lid = {} }
	local body, lid = adder(model.body, scale, Vector3.zero), adder(model.lid, scale, HINGE)
	local box = makers(scale)
	buildBody(body, color, scale)
	body(Prism.part("Part", Vector3.new(2.1, 0.06, 1.4) * scale, Color3.fromRGB(255, 226, 120), Enum.Material.Neon), 0, 0.01, 0) -- something shines inside

	-- Six planks bent into an arch, this wide and this far from the middle
	local function arch(x: number, wide: number, radius: number, tint: Color3)
		for i = 1, 6 do
			local angle = (i - 0.5) * math.pi / 6
			lid(box(wide, radius * 0.55, 0.1, tint), x, math.sin(angle) * radius, math.cos(angle) * radius, CFrame.Angles(-angle, 0, 0))
		end
	end
	arch(0, 2.5, 0.8, color:Lerp(WHITE, 0.06))
	for _, side in { -1, 1 } do
		arch(side * 1.2, 0.5, 0.88, EDGE)
		arch(side * 1.2, 0.34, 0.92, METAL)
		Prism.build(LID_SIDE, scale, 0.1 * scale, 0, color:Lerp(WHITE, 0.3), nil, function(piece)
			lid(piece.part, side * 1.38, 0, 0, Prism.FACING * piece.offset)
		end)
		lid(box(0.16, 0.16, 1.8, EDGE), side * 1.4, 0.06, 0)
		buildStuds(lid, side, scale)
	end
	buildLock(lid, scale)
	return model
end

-- Puts an opening chest somewhere. angle: how far the lid is open.
function Chest.place(model: Model, at: CFrame, scale: number, angle: number)
	local base = at * Chest.TURN
	for _, piece in model.body do
		piece.part.CFrame = base * piece.offset
	end
	local hinge = base * CFrame.new(HINGE * scale) * CFrame.Angles(-angle, 0, 0)
	for _, piece in model.lid do
		piece.part.CFrame = hinge * piece.offset
	end
end

return Chest
