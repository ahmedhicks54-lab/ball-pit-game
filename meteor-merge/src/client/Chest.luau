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

-- The chest is about 2.9 wide and 2.1 tall (times scale), around its middle.
function Chest.pieces(color: Color3, scale: number): { Prism.Piece }
	local pieces: { Prism.Piece } = {}
	local function add(part: BasePart, x: number, y: number, z: number, turn: CFrame?)
		local offset = Chest.TURN * CFrame.new(Vector3.new(x, y + 0.08, z) * scale) * (turn or CFrame.new())
		table.insert(pieces, { part = part, offset = offset, color = part.Color })
	end
	local function box(wide: number, tall: number, deep: number, tint: Color3): BasePart
		return Prism.part("Part", Vector3.new(wide, tall, deep) * scale, tint)
	end
	-- A cylinder lies along X, just like a chest's lid.
	local function roll(diameter: number, long: number, tint: Color3): BasePart
		return Prism.cylinder(diameter * scale, long * scale, tint)
	end
	local pale = color:Lerp(WHITE, 0.3)

	add(box(2.5, 1.1, 1.7, color), 0, -0.55, 0)
	add(roll(1.7, 2.5, color:Lerp(WHITE, 0.06)), 0, 0, 0)
	add(box(1.9, 0.05, 0.06, pale), 0, 0, 0.85) -- where the lid closes
	for _, side in { -1, 1 } do
		add(roll(1.96, 0.36, METAL), side * 1.2, 0, 0)
		add(roll(2.02, 0.09, EDGE), side * 1.02, 0, 0)
		add(roll(2.02, 0.09, EDGE), side * 1.38, 0, 0)
		-- The side: coloured panels in a metal frame
		add(roll(1.4, 0.1, pale), side * 1.42, 0, 0)
		add(box(0.1, 1.1, 1.3, pale), side * 1.4, -0.56, 0)
		add(box(0.16, 0.16, 1.96, EDGE), side * 1.42, 0, 0)
		add(box(0.46, 1.14, 0.3, IRON), side * 1.2, -0.59, 0.87)
		add(box(0.56, 1.14, 0.2, EDGE), side * 1.2, -0.59, 0.8)
		add(box(0.5, 1.14, 0.3, EDGE), side * 1.2, -0.59, -0.84)
		for _, stud in { { 0.94, 0.3 }, { 0.7, 0.7 }, { 0.3, 0.94 } } do
			add(Prism.ball(0.15 * scale, WHITE), side * 1.2, stud[1], stud[2])
		end
		for _, y in { -0.26, -0.92 } do
			add(Prism.ball(0.17 * scale, WHITE), side * 1.2, y, 1.02)
		end
	end
	add(box(0.76, 0.84, 0.16, EDGE), 0, -0.08, 0.9)
	add(box(0.58, 0.66, 0.1, METAL:Lerp(IRON, 0.35)), 0, -0.08, 0.96)
	add(roll(0.26, 0.1, HOLE), 0, 0.03, 0.99, Prism.FACING)
	add(box(0.16, 0.34, 0.1, HOLE), 0, -0.17, 0.99)
	return pieces
end

return Chest
