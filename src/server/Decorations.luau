--!strict
--[[
	Decorations: themed props around every room, built from parts so they
	need no uploaded meshes. Each level gets one theme (Garden, Lounge,
	Beach, Arcade, Space, Candy, cycling), and each theme has three props
	placed in the free corners: by the shop wall, by the deposit, near the
	conveyor and in the exit area after the pit.

	Props are anchored. Only their base blocks you; leaves, shades and so
	on are decoration with no collisions or queries, which keeps physics
	cheap. Lamps carry a small PointLight with shadows off.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Layout = require(ReplicatedStorage.Shared.Layout)

local Decorations = {}

local M = Enum.Material

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

type Builder = (model: Model, at: CFrame) -> ()

local function part(model: Model, props: { [string]: any }, solid: boolean?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = M.SmoothPlastic
	p.CastShadow = true
	if not solid then
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
	end
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = model
	return p
end

local UP = CFrame.Angles(0, 0, math.rad(90)) -- cylinder axis X -> Y

-- Vertical cylinder standing on `at` with its bottom at height y.
local function post(model: Model, at: CFrame, y: number, height: number, diameter: number, color: Color3, material: Enum.Material?, solid: boolean?): Part
	return part(model, {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, diameter, diameter),
		CFrame = at * CFrame.new(0, y + height / 2, 0) * UP,
		Color = color,
		Material = material or M.SmoothPlastic,
	}, solid)
end

local function ball(model: Model, at: CFrame, offset: Vector3, diameter: number, color: Color3, material: Enum.Material?): Part
	return part(model, {
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * diameter,
		CFrame = at * CFrame.new(offset),
		Color = color,
		Material = material or M.SmoothPlastic,
	})
end

-- A cone made of stacked cylinders, narrowing from `bottom` to `top`.
local function cone(model: Model, at: CFrame, y: number, height: number, bottom: number, top: number, color: Color3, material: Enum.Material?, steps: number?)
	local n = steps or 5
	for i = 1, n do
		local t = (i - 0.5) / n
		post(model, at, y + height * (i - 1) / n, height / n + 0.01, bottom + (top - bottom) * t, color, material)
	end
end

local function lamp(model: Model, at: Vector3, color: Color3, range: number)
	local holder = part(model, { Name = "LightBulb", Shape = Enum.PartType.Ball, Size = Vector3.one * 0.6, CFrame = CFrame.new(at), Color = color, Material = M.Neon })
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = holder
end

-- A ring of tilted leaves fanning out from a point.
local function leafCrown(model: Model, at: CFrame, count: number, length: number, width: number, droop: number, color: Color3, tilt: number?)
	for i = 1, count do
		local angle = (i / count) * math.pi * 2 + (tilt or 0)
		local cf = at * CFrame.Angles(0, angle, 0) * CFrame.Angles(math.rad(-droop), 0, 0) * CFrame.new(0, 0, -length / 2)
		part(model, {
			Name = "Leaf",
			Size = Vector3.new(width, 0.12, length),
			CFrame = cf,
			Color = if i % 2 == 0 then color else color:Lerp(rgb(20, 60, 20), 0.25),
			Material = M.Grass,
		})
	end
end

---------------------------------------------------------------------------
-- Garden

local TERRACOTTA = rgb(196, 98, 58)

local function pot(model: Model, at: CFrame, diameter: number, height: number, color: Color3?)
	local c = color or TERRACOTTA
	post(model, at, 0, height * 0.15, diameter * 0.78, c:Lerp(rgb(0, 0, 0), 0.15), M.Concrete, true)
	cone(model, at, height * 0.15, height * 0.75, diameter * 0.8, diameter, c, M.Concrete, 4)
	post(model, at, height * 0.88, height * 0.12, diameter * 1.08, c:Lerp(rgb(255, 255, 255), 0.1), M.Concrete)
	post(model, at, height * 0.9, 0.05, diameter * 0.95, rgb(70, 45, 30), M.Ground)
end

local function fern(model: Model, at: CFrame)
	pot(model, at, 2.2, 2)
	local top = at * CFrame.new(0, 2.1, 0)
	leafCrown(model, top, 9, 2.6, 0.5, 35, rgb(60, 160, 60))
	leafCrown(model, top * CFrame.new(0, 0.3, 0), 7, 2.1, 0.45, 15, rgb(80, 185, 70), 0.4)
	leafCrown(model, top * CFrame.new(0, 0.5, 0), 5, 1.4, 0.4, -10, rgb(110, 205, 80), 0.9)
end

local function flowerBush(model: Model, at: CFrame)
	pot(model, at, 2.6, 1.6, rgb(240, 240, 235))
	local base = at * CFrame.new(0, 2.3, 0)
	for _, o in { Vector3.new(0, 0.4, 0), Vector3.new(0.7, 0, 0.3), Vector3.new(-0.6, 0.1, 0.5), Vector3.new(0.2, 0.1, -0.7), Vector3.new(-0.4, 0.8, -0.2) } do
		ball(model, base, o, 1.8, rgb(70, 160, 70), M.Grass)
	end
	local colors = { rgb(255, 90, 140), rgb(255, 220, 60), rgb(255, 255, 255), rgb(190, 110, 255) }
	for i = 1, 14 do
		local a = i * 2.4
		local o = Vector3.new(math.cos(a) * 1.05, 0.2 + (i % 4) * 0.3, math.sin(a) * 1.05)
		ball(model, base, o, 0.35, colors[i % #colors + 1], M.Neon).Material = M.SmoothPlastic
	end
end

local function topiary(model: Model, at: CFrame)
	pot(model, at, 2, 1.8, rgb(60, 62, 70))
	post(model, at, 1.8, 2.6, 0.3, rgb(110, 75, 45), M.Wood)
	ball(model, at, Vector3.new(0, 4.9, 0), 2.6, rgb(60, 150, 65), M.Grass)
	ball(model, at, Vector3.new(0, 6.6, 0), 1.6, rgb(70, 165, 70), M.Grass)
end

---------------------------------------------------------------------------
-- Lounge

local function floorLamp(model: Model, at: CFrame)
	post(model, at, 0, 0.2, 1.6, rgb(30, 30, 34), M.Metal, true)
	post(model, at, 0.2, 5.2, 0.16, rgb(200, 170, 100), M.Metal)
	cone(model, at, 5.1, 1.5, 2.2, 1.3, rgb(250, 238, 210), M.Fabric, 4)
	lamp(model, (at * CFrame.new(0, 5.4, 0)).Position, rgb(255, 214, 150), 14)
end

local function armchair(model: Model, at: CFrame)
	local fabric = rgb(40, 90, 120)
	part(model, { Size = Vector3.new(3.2, 1.2, 3), CFrame = at * CFrame.new(0, 0.9, 0), Color = fabric, Material = M.Fabric }, true)
	part(model, { Size = Vector3.new(3.2, 2.4, 0.7), CFrame = at * CFrame.new(0, 2.1, 1.15) * CFrame.Angles(math.rad(-8), 0, 0), Color = fabric, Material = M.Fabric })
	for _, side in { -1, 1 } do
		part(model, { Size = Vector3.new(0.6, 1.0, 3), CFrame = at * CFrame.new(side * 1.6, 1.9, 0), Color = fabric:Lerp(rgb(0, 0, 0), 0.15), Material = M.Fabric })
	end
	part(model, { Size = Vector3.new(2.6, 0.4, 2.2), CFrame = at * CFrame.new(0, 1.7, -0.25), Color = fabric:Lerp(rgb(255, 255, 255), 0.15), Material = M.Fabric })
	for _, c in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		post(model, at * CFrame.new(c.X * 1.35, 0, c.Y * 1.25), 0, 0.3, 0.3, rgb(90, 60, 35), M.Wood)
	end
end

local function sideTable(model: Model, at: CFrame)
	post(model, at, 0, 2.2, 0.3, rgb(100, 68, 40), M.Wood, true)
	post(model, at, 0, 0.12, 1.2, rgb(100, 68, 40), M.Wood)
	post(model, at, 2.2, 0.15, 2, rgb(120, 82, 50), M.Wood)
	local books = { rgb(200, 50, 50), rgb(50, 110, 200), rgb(230, 180, 40) }
	for i, c in books do
		part(model, { Size = Vector3.new(1, 0.22, 0.75), CFrame = at * CFrame.new(-0.1, 2.36 + (i - 1) * 0.22, 0) * CFrame.Angles(0, math.rad(i * 12), 0), Color = c })
	end
	ball(model, at, Vector3.new(0.55, 2.55, 0.45), 0.4, rgb(240, 240, 240), M.Glass).Transparency = 0.3
end

---------------------------------------------------------------------------
-- Beach

local function palmTree(model: Model, at: CFrame)
	local cf = at
	local bark = rgb(150, 110, 70)
	for i = 0, 7 do
		local segment = cf * CFrame.new(0, 0.55, 0)
		post(model, segment, -0.55, 1.12, 0.9 - i * 0.05, if i % 2 == 0 then bark else bark:Lerp(rgb(80, 55, 30), 0.3), M.Wood, i == 0)
		cf = segment * CFrame.new(0, 0.55, 0) * CFrame.Angles(math.rad(3.5), 0, 0)
	end
	leafCrown(model, cf, 8, 4.2, 0.9, 25, rgb(50, 160, 60))
	for i = 1, 3 do
		local a = i * 2.1
		ball(model, cf, Vector3.new(math.cos(a) * 0.35, -0.3, math.sin(a) * 0.35), 0.55, rgb(110, 70, 35))
	end
end

local function beachUmbrella(model: Model, at: CFrame)
	post(model, at, 0, 5, 0.18, rgb(240, 240, 240), M.Metal, true)
	local stripes = { rgb(255, 80, 80), rgb(255, 255, 255) }
	for i = 1, 4 do
		post(model, at, 4.3 + (i - 1) * 0.25, 0.26, 5.2 - (i - 1) * 1.2, stripes[i % 2 + 1], M.Fabric)
	end
	-- Towel and a beach ball underneath.
	part(model, { Size = Vector3.new(2.2, 0.06, 4), CFrame = at * CFrame.new(1.4, 0.03, 0.2) * CFrame.Angles(0, math.rad(12), 0), Color = rgb(40, 170, 230), Material = M.Fabric })
end

local function beachBall(model: Model, at: CFrame)
	local colors = { rgb(255, 60, 60), rgb(255, 255, 255), rgb(40, 140, 255), rgb(255, 220, 30) }
	for i = 1, 4 do
		local slice = part(model, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(1.6, 1.6, 1.6) - Vector3.new(0, 0, 0.01 * i),
			CFrame = at * CFrame.new(0, 0.8, 0) * CFrame.Angles(0, math.rad(45 * i), 0),
			Color = colors[i],
		}, i == 1)
		slice.Size = Vector3.new(1.6, 1.6, 0.4 + 0.3 * i)
	end
	part(model, { Size = Vector3.new(3, 0.5, 1.2), CFrame = at * CFrame.new(0, 0.25, 2), Color = rgb(235, 205, 150), Material = M.Sand }, true)
	part(model, { Shape = Enum.PartType.Ball, Size = Vector3.new(0.8, 0.5, 0.8), CFrame = at * CFrame.new(0.8, 0.6, 2), Color = rgb(255, 150, 120) })
end

---------------------------------------------------------------------------
-- Arcade

local function arcadeCabinet(model: Model, at: CFrame)
	local body = rgb(40, 30, 90)
	part(model, { Size = Vector3.new(2.6, 6, 2.2), CFrame = at * CFrame.new(0, 3, 0), Color = body }, true)
	part(model, { Size = Vector3.new(2.2, 1.6, 0.1), CFrame = at * CFrame.new(0, 4.2, -1.12) * CFrame.Angles(math.rad(-10), 0, 0), Color = rgb(60, 230, 255), Material = M.Neon })
	part(model, { Size = Vector3.new(2.6, 0.6, 0.2), CFrame = at * CFrame.new(0, 5.6, -1.12), Color = rgb(255, 60, 200), Material = M.Neon })
	part(model, { Size = Vector3.new(2.6, 0.3, 1), CFrame = at * CFrame.new(0, 3.1, -1.5), Color = rgb(20, 20, 26) })
	post(model, at * CFrame.new(-0.6, 0, -1.6), 3.25, 0.35, 0.12, rgb(30, 30, 30))
	ball(model, at, Vector3.new(-0.6, 3.7, -1.6), 0.3, rgb(255, 40, 40))
	for i, c in { rgb(255, 230, 40), rgb(60, 220, 90), rgb(60, 140, 255) } do
		post(model, at * CFrame.new(0.1 + i * 0.32, 0, -1.6), 3.25, 0.08, 0.22, c, M.Neon)
	end
	for _, side in { -1, 1 } do
		part(model, { Size = Vector3.new(0.08, 5.8, 0.1), CFrame = at * CFrame.new(side * 1.31, 3, -1.1), Color = rgb(255, 60, 200), Material = M.Neon })
	end
end

local function gumballMachine(model: Model, at: CFrame)
	post(model, at, 0, 2.2, 0.5, rgb(200, 30, 40), M.Metal, true)
	post(model, at, 0, 0.3, 1.4, rgb(200, 30, 40), M.Metal)
	part(model, { Size = Vector3.new(1.4, 1.2, 1.4), CFrame = at * CFrame.new(0, 2.8, 0), Color = rgb(220, 35, 45) })
	post(model, at * CFrame.new(0, 0, -0.71), 2.6, 0.5, 0.3, rgb(230, 230, 235), M.Metal)
	local glass = ball(model, at, Vector3.new(0, 4.3, 0), 2.1, rgb(230, 240, 255), M.Glass)
	glass.Transparency = 0.55
	local colors = { rgb(255, 80, 80), rgb(255, 220, 40), rgb(60, 200, 255), rgb(120, 230, 80), rgb(255, 120, 220) }
	for i = 1, 22 do
		local a, h = i * 2.4, (i % 6) * 0.22
		local r = 0.75 - math.abs(h - 0.5) * 0.4
		ball(model, at, Vector3.new(math.cos(a) * r, 3.75 + h, math.sin(a) * r), 0.32, colors[i % #colors + 1]).Reflectance = 0.2
	end
	ball(model, at, Vector3.new(0, 5.4, 0), 0.5, rgb(220, 35, 45))
end

local function neonStar(model: Model, at: CFrame)
	post(model, at, 0, 0.3, 1.2, rgb(30, 30, 36), M.Metal, true)
	post(model, at, 0.3, 3, 0.15, rgb(60, 60, 66), M.Metal)
	local center = at * CFrame.new(0, 4.6, 0)
	for i = 0, 4 do
		part(model, {
			Size = Vector3.new(0.18, 1.6, 0.18),
			CFrame = center * CFrame.Angles(0, 0, math.rad(i * 72)) * CFrame.new(0, 0.8, 0),
			Color = rgb(255, 230, 60),
			Material = M.Neon,
		})
	end
	lamp(model, center.Position, rgb(255, 220, 80), 10)
end

---------------------------------------------------------------------------
-- Space

local function rocket(model: Model, at: CFrame)
	local white, red = rgb(240, 240, 245), rgb(220, 40, 50)
	post(model, at, 0.8, 4.5, 1.8, white, M.Metal, true)
	post(model, at, 2.2, 0.35, 1.84, red, M.Metal)
	cone(model, at, 5.3, 2, 1.8, 0.2, red, M.Metal, 6)
	part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.1, 0.8, 0.8), CFrame = at * CFrame.new(0, 4, -0.9) * CFrame.Angles(0, math.rad(90), 0), Color = rgb(80, 200, 255), Material = M.Neon })
	for i = 0, 2 do
		part(model, { Size = Vector3.new(0.15, 1.8, 1.2), CFrame = at * CFrame.Angles(0, math.rad(i * 120), 0) * CFrame.new(0, 1.4, 1.15), Color = red, Material = M.Metal })
	end
	cone(model, at, 0, 0.8, 0.6, 1.4, rgb(255, 140, 20), M.Neon, 3)
end

local function planetLamp(model: Model, at: CFrame)
	post(model, at, 0, 0.25, 1.4, rgb(30, 30, 40), M.Metal, true)
	post(model, at, 0.25, 2.6, 0.14, rgb(160, 160, 170), M.Metal)
	local planet = ball(model, at, Vector3.new(0, 4, 0), 2, rgb(255, 150, 80), M.Neon)
	planet.Transparency = 0.1
	part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.06, 3.2, 3.2), CFrame = at * CFrame.new(0, 4, 0) * CFrame.Angles(math.rad(20), 0, math.rad(90)), Color = rgb(180, 140, 255), Material = M.Neon, Transparency = 0.35 })
	lamp(model, (at * CFrame.new(0, 4, 0)).Position, rgb(255, 170, 110), 12)
end

local function crystals(model: Model, at: CFrame)
	part(model, { Size = Vector3.new(2.4, 0.5, 2.4), CFrame = at * CFrame.new(0, 0.25, 0), Color = rgb(60, 55, 70), Material = M.Slate }, true)
	local colors = { rgb(120, 80, 255), rgb(60, 220, 255), rgb(255, 80, 220) }
	for i = 1, 6 do
		local a = i * 1.05
		local h = 1.2 + (i % 3) * 0.8
		part(model, {
			Size = Vector3.new(0.45, h, 0.45),
			CFrame = at * CFrame.new(math.cos(a) * 0.55, 0.5 + h / 2 - 0.2, math.sin(a) * 0.55) * CFrame.Angles(math.cos(a) * 0.35, a, math.sin(a) * 0.35),
			Color = colors[i % 3 + 1],
			Material = M.Neon,
			Transparency = 0.15,
		})
	end
end

---------------------------------------------------------------------------
-- Candy

local function lollipop(model: Model, at: CFrame)
	post(model, at, 0, 0.3, 1.4, rgb(255, 255, 255), M.SmoothPlastic, true)
	post(model, at, 0.3, 4.5, 0.25, rgb(250, 250, 250))
	local center = at * CFrame.new(0, 5.8, 0)
	local colors = { rgb(255, 70, 140), rgb(255, 255, 255), rgb(255, 200, 40), rgb(80, 200, 255) }
	for i = 1, 6 do
		part(model, {
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.4 - i * 0.01, 3.2 - (i - 1) * 0.5, 3.2 - (i - 1) * 0.5),
			CFrame = center * CFrame.new(0, 0, -0.01 * i) * CFrame.Angles(0, math.rad(90), 0),
			Color = colors[i % #colors + 1],
		})
	end
end

local function cupcake(model: Model, at: CFrame)
	cone(model, at, 0, 1.4, 2, 2.6, rgb(255, 150, 190), M.SmoothPlastic, 3)
	post(model, at, 0, 1.4, 1.9, rgb(255, 150, 190), M.SmoothPlastic, true).Transparency = 1
	ball(model, at, Vector3.new(0, 1.8, 0), 2.7, rgb(255, 245, 235))
	ball(model, at, Vector3.new(0, 2.6, 0), 1.9, rgb(255, 235, 225))
	ball(model, at, Vector3.new(0, 3.35, 0), 0.6, rgb(220, 20, 40)).Reflectance = 0.25
	local colors = { rgb(255, 80, 80), rgb(80, 200, 255), rgb(255, 220, 40), rgb(120, 230, 80) }
	for i = 1, 12 do
		local a = i * 2.3
		part(model, { Size = Vector3.new(0.25, 0.08, 0.08), CFrame = at * CFrame.new(math.cos(a) * 0.9, 2.2 + (i % 3) * 0.25, math.sin(a) * 0.9) * CFrame.Angles(0, a, 0.5), Color = colors[i % 4 + 1], Material = M.Neon })
	end
end

local function candyCane(model: Model, at: CFrame)
	local cf = at
	for i = 0, 9 do
		post(model, cf, 0, 0.62, 0.55, if i % 2 == 0 then rgb(230, 30, 40) else rgb(255, 255, 255), M.SmoothPlastic, i == 0)
		cf = cf * CFrame.new(0, 0.6, 0)
	end
	for i = 1, 5 do
		cf = cf * CFrame.Angles(0, 0, math.rad(-34)) * CFrame.new(0, 0.32, 0)
		post(model, cf, -0.31, 0.62, 0.55, if i % 2 == 0 then rgb(230, 30, 40) else rgb(255, 255, 255))
		cf = cf * CFrame.new(0, 0.3, 0)
	end
end

---------------------------------------------------------------------------

type Theme = { name: string, props: { Builder } }
local THEMES: { Theme } = {
	{ name = "Garden", props = { fern, flowerBush, topiary } },
	{ name = "Lounge", props = { floorLamp, armchair, sideTable } },
	{ name = "Beach", props = { palmTree, beachUmbrella, beachBall } },
	{ name = "Arcade", props = { arcadeCabinet, gumballMachine, neonStar } },
	{ name = "Space", props = { rocket, planetLamp, crystals } },
	{ name = "Candy", props = { lollipop, cupcake, candyCane } },
}

-- Spots with free floor in every segment, facing into the room.
-- {x offset from a reference, reference, z, which prop}
local function spots(segment: Layout.Segment): { { cf: CFrame, prop: number } }
	local wallZ = Layout.FLOOR_MAX_Z - 2.2
	local nearBelt = -19
	local function at(x: number, z: number, faceZ: number): CFrame
		return CFrame.lookAt(Vector3.new(x, 0, z), Vector3.new(x, 0, faceZ))
	end
	return {
		{ cf = at(segment.startX + 2.3, wallZ, 0), prop = 1 },
		{ cf = at(segment.depositX + 6, wallZ - 0.5, 0), prop = 2 },
		{ cf = at(segment.startX + 5, nearBelt, 0), prop = 3 },
		{ cf = at(segment.startX + 18, nearBelt, 0), prop = 1 },
		{ cf = at(segment.pitEndX + 7, wallZ, 0), prop = 2 },
		{ cf = at(segment.pitEndX + 7, nearBelt, 0), prop = 3 },
	}
end

function Decorations.build(segment: Layout.Segment, parent: Instance)
	local theme = THEMES[(segment.level - 1) % #THEMES + 1]
	local model = Instance.new("Model")
	model.Name = `Decor{segment.level}_{theme.name}`
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	for _, spot in spots(segment) do
		local ok, err = pcall(theme.props[spot.prop], model, spot.cf)
		if not ok then
			warn(`[Decorations] {theme.name} prop {spot.prop} failed: {err}`)
		end
	end
	model.Parent = parent
end

return Decorations
