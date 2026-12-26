--!strict
--[[
	Icons: little 3D models for buttons and cards, made of parts and shown in a
	ViewportFrame. Our own art, no image uploads needed.
]]

local Prism = require(script.Parent.Prism)
local Chest = require(script.Parent.Chest)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shapes = require(ReplicatedStorage.Shared.Shapes)

local Icons = {}

local INK = Color3.fromRGB(52, 30, 92)
local CREAM = Color3.fromRGB(255, 244, 224)
local CORAL = Color3.fromRGB(255, 104, 92)
local GOLD = Color3.fromRGB(255, 200, 62)
local MINT = Color3.fromRGB(70, 222, 178)
local SKY = Color3.fromRGB(74, 170, 255)
local VIOLET = Color3.fromRGB(160, 96, 255)
local ORANGE = Color3.fromRGB(255, 150, 60)

type Add = (class: string, size: Vector3, at: CFrame, color: Color3, neon: boolean?) -> ()
type Canvas = {
	box: Add,
	ball: (diameter: number, at: Vector3, color: Color3) -> (),
	disc: (diameter: number, depth: number, at: Vector3, color: Color3) -> (),
	put: (part: BasePart, at: CFrame) -> (),
	shape: (kind: number, scale: number, depth: number, at: Vector3, color: Color3, turn: number?) -> (),
}

local v3 = Vector3.new
local cf = CFrame.new

-- Every drawing fits in a box from -1 to 1.
local drawings: { [string]: (Canvas) -> () } = {
	bomb = function(c)
		c.ball(1.45, v3(-0.1, -0.2, 0), INK:Lerp(SKY, 0.15))
		c.ball(0.32, v3(-0.42, 0.18, 0.55), CREAM)
		c.box("Part", v3(0.5, 0.3, 0.5), cf(0.4, 0.5, 0) * CFrame.Angles(0, 0, -0.7), GOLD)
		c.shape(Shapes.STAR, 0.36, 0.2, v3(0.66, 0.74, 0.2), ORANGE)
	end,
	lift = function(c)
		c.shape(Shapes.SQUARE, 0.42, 0.6, v3(-0.5, -0.5, 0), ORANGE)
		c.shape(Shapes.PENTAGON, 0.42, 0.6, v3(0.45, -0.5, 0), CORAL)
		c.shape(Shapes.TRIANGLE, 0.62, 0.35, v3(0, 0.5, 0.2), CREAM)
		c.box("Part", v3(0.4, 0.5, 0.35), cf(0, -0.02, 0.2), CREAM)
	end,
	press = function(c)
		c.box("Part", v3(0.28, 0.9, 0.28), cf(0, 0.6, 0), GOLD)
		c.box("Part", v3(1.75, 0.36, 0.8), cf(0, 0.1, 0), CORAL)
		c.box("Part", v3(1.75, 0.1, 0.84), cf(0, 0.22, 0), CREAM)
		c.box("Part", v3(0.72, 0.4, 0.6), cf(-0.42, -0.62, 0), ORANGE)
		c.box("Part", v3(0.72, 0.4, 0.6), cf(0.42, -0.62, 0), GOLD)
	end,
	sort = function(c)
		c.ball(0.78, v3(-0.5, 0.36, 0), MINT)
		c.ball(0.78, v3(0.5, 0.36, 0), MINT)
		c.ball(1, v3(0, -0.4, 0.2), GOLD)
		c.disc(1.5, 0.08, v3(0, -0.42, -0.1), CREAM)
	end,
	ball = function(c)
		c.disc(1.95, 0.08, v3(0, 0, -0.2), CREAM)
		c.ball(1.3, v3(0, 0, 0), VIOLET)
		c.ball(0.3, v3(-0.28, 0.3, 0.45), CREAM)
	end,
	shop = function(c)
		c.box("Part", v3(1.5, 0.9, 0.7), cf(0, -0.4, 0), CREAM)
		c.box("Part", v3(0.5, 0.68, 0.1), cf(-0.35, -0.5, 0.4), INK)
		c.box("Part", v3(0.5, 0.4, 0.1), cf(0.36, -0.36, 0.4), SKY)
		for i = 0, 4 do
			c.box("Part", v3(0.36, 0.62, 0.95), cf(-0.72 + i * 0.36, 0.34, 0.12), if i % 2 == 0 then CORAL else CREAM)
			c.ball(0.36, v3(-0.72 + i * 0.36, 0.05, 0.42), if i % 2 == 0 then CORAL else CREAM)
		end
	end,
	vip = function(c)
		c.box("Part", v3(1.6, 0.36, 0.5), cf(0, -0.5, 0), GOLD)
		for i = -1, 1 do
			c.shape(Shapes.TRIANGLE, if i == 0 then 0.6 else 0.45, 0.5, v3(i * 0.55, if i == 0 then 0.12 else 0, 0), GOLD)
			c.ball(0.3, v3(i * 0.62, if i == 0 then 0.75 else 0.48, 0.1), CORAL)
		end
	end,
	tasks = function(c)
		c.box("Part", v3(1.35, 1.7, 0.3), cf(0, -0.05, 0), ORANGE)
		c.box("Part", v3(1.1, 1.35, 0.3), cf(0, -0.12, 0.1), CREAM)
		c.box("Part", v3(0.6, 0.3, 0.4), cf(0, 0.76, 0.1), INK)
		for i = 0, 2 do
			c.box("Part", v3(0.18, 0.18, 0.1), cf(-0.34, 0.28 - i * 0.4, 0.3), if i < 2 then MINT else CORAL)
			c.box("Part", v3(0.5, 0.13, 0.1), cf(0.14, 0.28 - i * 0.4, 0.3), INK)
		end
	end,
	league = function(c)
		c.box("Part", v3(0.6, 1, 0.6), cf(0, -0.35, 0.1), GOLD)
		c.box("Part", v3(0.6, 0.65, 0.6), cf(-0.6, -0.52, 0), SKY)
		c.box("Part", v3(0.6, 0.42, 0.6), cf(0.6, -0.64, 0), CORAL)
		c.shape(Shapes.STAR, 0.42, 0.25, v3(0, 0.55, 0.1), CREAM)
	end,
	gear = function(c)
		for i = 0, 3 do
			c.box("Part", v3(1.75, 0.42, 0.4), CFrame.Angles(0, 0, i * math.pi / 4), CREAM)
		end
		c.disc(1.3, 0.5, v3(0, 0, 0), CREAM)
		c.disc(0.6, 0.6, v3(0, 0, 0.05), INK)
	end,
	chest = function(c)
		for _, piece in Chest.pieces(Chest.GOLD, 0.62) do
			c.put(piece.part, piece.offset)
		end
	end,
	heart = function(c)
		c.disc(1, 0.6, v3(-0.36, 0.26, 0), CORAL)
		c.disc(1, 0.6, v3(0.36, 0.26, 0), CORAL)
		c.box("Part", v3(1.02, 1.02, 0.59), cf(0, -0.1, 0) * CFrame.Angles(0, 0, math.pi / 4), CORAL)
		c.ball(0.26, v3(-0.42, 0.42, 0.3), CREAM)
	end,
	shard = function(c)
		c.shape(Shapes.KITE, 0.95, 0.4, v3(0, 0, 0), GOLD)
		c.shape(Shapes.KITE, 0.55, 0.5, v3(-0.05, 0.06, 0.05), CREAM)
	end,
	hollow = function(c) -- a shard you still need
		c.shape(Shapes.KITE, 0.95, 0.4, v3(0, 0, 0), INK:Lerp(CREAM, 0.25))
		c.shape(Shapes.KITE, 0.62, 0.5, v3(0, 0.02, 0.05), INK)
	end,
	gift = function(c)
		c.box("Part", v3(1.4, 1, 1), cf(0, -0.35, 0), CORAL)
		c.box("Part", v3(1.6, 0.32, 1.2), cf(0, 0.28, 0), CORAL:Lerp(CREAM, 0.2))
		c.box("Part", v3(0.3, 1.32, 1.24), cf(0, -0.18, 0.02), GOLD)
		c.ball(0.42, v3(-0.26, 0.6, 0), GOLD)
		c.ball(0.42, v3(0.26, 0.6, 0), GOLD)
	end,
	star = function(c)
		c.shape(Shapes.STAR, 1, 0.4, v3(0, -0.05, 0), GOLD)
		c.shape(Shapes.STAR, 0.6, 0.5, v3(0, -0.04, 0.05), CREAM)
	end,
	fast = function(c)
		for i = 0, 1 do
			c.shape(Shapes.TRIANGLE, 0.62, 0.3, v3(-0.42 + i * 0.84, 0, 0), CREAM, -math.pi / 2)
		end
	end,
}

local camera: Camera = Instance.new("Camera")
camera.FieldOfView = 20
camera.CFrame = CFrame.lookAt(Vector3.new(-1.3, 1.5, 6.6), Vector3.zero)

function Icons.make(name: string, position: UDim2, size: UDim2, parent: Instance): ViewportFrame
	local view = Instance.new("ViewportFrame")
	view.Name = name
	view.BackgroundTransparency = 1
	view.Position = position
	view.Size = size
	view.Ambient = Color3.fromRGB(190, 180, 205)
	view.LightColor = Color3.fromRGB(190, 185, 180)
	view.LightDirection = Vector3.new(0.6, -1, -1.2)
	local eye = camera:Clone()
	eye.Parent = view
	view.CurrentCamera = eye

	local function put(part: BasePart, at: CFrame)
		part.CFrame = at
		part.Parent = view
	end
	drawings[name]({
		put = put,
		box = function(class, partSize, at, color)
			put(Prism.part(class, partSize, color), at)
		end,
		ball = function(diameter, at, color)
			put(Prism.ball(diameter, color), CFrame.new(at))
		end,
		disc = function(diameter, depth, at, color)
			put(Prism.cylinder(diameter, depth, color), CFrame.new(at) * Prism.FACING)
		end,
		shape = function(kind, scale, depth, at, color, turn)
			Prism.build(Shapes.Outlines[kind], scale, depth, at.Z, color, nil, function(piece)
				put(piece.part, CFrame.new(at.X, at.Y, 0) * CFrame.Angles(0, 0, turn or 0) * piece.offset)
			end)
		end,
	})
	view.Parent = parent
	return view
end

return Icons
