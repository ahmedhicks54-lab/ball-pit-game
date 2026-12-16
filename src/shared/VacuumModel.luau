--!strict
--[[
	VacuumModel: builds the vacuum Tool for a tier. The server hands it to
	players (VacuumTool) and the shop renders it as a picture.

	The model is a handheld cyclone vacuum: a motor body at the back, a clear
	tapered glass chamber in the middle (the client shows the balls swirling
	in it) and a slim nozzle with a ring at the mouth. Each adjective step in
	Balance.VACUUM_STEPS has its own colours, the shape grows fancier along
	the ladder, and higher marks inside a step add stripes, fins and glowing
	trim. The Heavenly Vacuum is the top model in gold.

	Everything is welded to the Handle and is massless with no collisions, so
	it never pushes balls or the character around. The client finds these by
	name: Handle, Chamber, and the NozzleTip and ChamberCenter attachments.
]]

local Balance = require(script.Parent.Balance)

local VacuumModel = {}

local M = Enum.Material

type Look = {
	body: Color3,
	bodyMaterial: Enum.Material,
	trim: Color3,
	glass: Color3,
	chamberScale: number, -- wider and longer chamber for later steps
	nozzleLength: number,
	fins: boolean, -- rear fins
	sideIntakes: boolean, -- two small side scoops on the chamber
	halo: boolean, -- glowing ring floating around the chamber
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Every vacuum has a black or dark grey body. What makes each adjective
-- step look different is its two accent colours: the shiny glowing wires,
-- rings, grip and trim. The shape also grows fancier along the ladder.
type Accents = { a: Color3, b: Color3 }
local ACCENTS: { Accents } = {
	{ a = rgb(200, 200, 212), b = rgb(170, 120, 80) }, -- Dusty: silver, bronze
	{ a = rgb(240, 30, 45), b = rgb(255, 255, 255) }, -- Trusty: red, white
	{ a = rgb(255, 130, 15), b = rgb(255, 245, 225) }, -- Zippy: orange, cream
	{ a = rgb(255, 228, 20), b = rgb(255, 120, 0) }, -- Speedy: yellow, orange
	{ a = rgb(140, 255, 30), b = rgb(0, 230, 255) }, -- Turbo: lime, cyan
	{ a = rgb(0, 225, 110), b = rgb(255, 235, 40) }, -- Hyper: emerald, yellow
	{ a = rgb(0, 225, 215), b = rgb(255, 120, 30) }, -- Mighty: teal, orange
	{ a = rgb(255, 70, 0), b = rgb(255, 210, 0) }, -- Blazing: fire, flame
	{ a = rgb(30, 140, 255), b = rgb(200, 245, 255) }, -- Electric: blue, spark
	{ a = rgb(150, 235, 255), b = rgb(255, 255, 255) }, -- Frosty: ice, snow
	{ a = rgb(170, 255, 0), b = rgb(170, 40, 255) }, -- Toxic: acid, purple
	{ a = rgb(140, 50, 255), b = rgb(255, 200, 40) }, -- Royal: purple, gold
	{ a = rgb(255, 100, 210), b = rgb(255, 235, 250) }, -- Crystal: pink, pearl
	{ a = rgb(190, 30, 255), b = rgb(255, 20, 50) }, -- Shadow: violet, blood red
	{ a = rgb(40, 60, 255), b = rgb(255, 80, 200) }, -- Cosmic: deep blue, pink
	{ a = rgb(255, 40, 220), b = rgb(0, 240, 255) }, -- Galactic: magenta, cyan
	{ a = rgb(255, 255, 255), b = rgb(80, 230, 255) }, -- Celestial: white, sky
	{ a = rgb(220, 0, 30), b = rgb(255, 190, 30) }, -- Mythic: crimson, gold
	{ a = rgb(255, 140, 0), b = rgb(150, 40, 255) }, -- Legendary: orange, purple
	{ a = rgb(255, 255, 255), b = rgb(255, 90, 200) }, -- Godly: white, pink
}

local BLACK_BODY = rgb(18, 18, 22)
local GREY_BODY = rgb(52, 54, 60)
local GOLD_BODY = rgb(255, 196, 40)
local GOLD_ACCENTS: Accents = { a = rgb(255, 244, 170), b = rgb(255, 255, 255) }

type FullLook = Look & { accentB: Color3 }

local function shapeFor(step: number, gold: boolean?): FullLook
	local accents = if gold then GOLD_ACCENTS else (ACCENTS[step] or ACCENTS[1])
	local body = if gold then GOLD_BODY elseif step % 2 == 1 then BLACK_BODY else GREY_BODY
	return {
		body = body,
		bodyMaterial = if gold then M.Foil else M.SmoothPlastic,
		trim = accents.a,
		accentB = accents.b,
		glass = Color3.fromRGB(215, 220, 230):Lerp(accents.a, 0.3),
		chamberScale = 1 + 0.02 * (step - 1),
		nozzleLength = 0.8 + 0.02 * (step - 1),
		fins = step >= 6,
		sideIntakes = step >= 9,
		halo = step >= 15,
	}
end

local function finish(part: BasePart, handle: BasePart, parent: Instance)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	-- The handle keeps CanTouch on; tools rely on their handle being normal.
	part.CanTouch = part == handle
	if part ~= handle then
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = part
		weld.Parent = part
	end
	part.Parent = parent
end

-- A cylinder running along the vacuum (the handle's Z axis), centred at z.
local function tube(
	handle: BasePart,
	parent: Instance,
	name: string,
	diameter: number,
	length: number,
	z: number,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Cylinder
	-- Cylinders run along X; turn them to run along Z.
	part.Size = Vector3.new(length, diameter, diameter)
	part.CFrame = handle.CFrame * CFrame.new(0, 0, z) * CFrame.Angles(0, math.rad(90), 0)
	part.Color = color
	part.Material = material
	finish(part, handle, parent)
	return part
end

local function block(
	handle: BasePart,
	parent: Instance,
	name: string,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = handle.CFrame * offset
	part.Color = color
	part.Material = material
	finish(part, handle, parent)
	return part
end

-- Builds the vacuum for a tier. With `gold`, the same model all in gold:
-- the Heavenly Vacuum (pass the top tier for it).
function VacuumModel.build(tier: number, gold: boolean?): Tool
	local info = Balance.getVacuum(tier)
	local look = shapeFor(info.step, gold)
	-- Higher marks inside a step add stripes, then fins.
	local variant = math.clamp(info.mark * 2 - 1, 1, 10)
	local trim = look.trim
	local accentB = look.accentB
	-- Glowing trim makes the accent colours pop against the dark body.
	local trimMaterial = M.Neon
	local s = look.chamberScale

	local tool = Instance.new("Tool")
	tool.Name = "Vacuum"
	tool.ToolTip = if gold then Balance.HEAVENLY_VACUUM.name else info.name
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("Tier", tier)
	tool:SetAttribute("Gold", gold == true)
	-- Held by the motor body; the nozzle (-Z) points forward.
	tool.Grip = CFrame.new(0, 0, 0.6)

	-- Motor body: the part the hand holds.
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.95, 1.05, 1.7)
	handle.Color = look.body
	handle.Material = look.bodyMaterial
	handle.Reflectance = 0.12
	finish(handle, handle, tool)

	-- Rounded back cap with a vent ring.
	tube(handle, tool, "BackCap", 1.0, 0.3, 0.95, look.body, look.bodyMaterial)
	tube(handle, tool, "BackRing", 1.06, 0.1, 0.78, trim, trimMaterial)
	tube(handle, tool, "Vent", 0.55, 0.06, 1.12, rgb(70, 70, 76), M.DiamondPlate)

	-- Carry handle on top, like the inspiration picture: a red grip on posts.
	block(handle, tool, "TopGrip", Vector3.new(0.32, 0.26, 1.25), CFrame.new(0, 0.95, 0.15), trim, M.Rubber)
	block(handle, tool, "GripPostBack", Vector3.new(0.26, 0.42, 0.22), CFrame.new(0, 0.66, 0.68), look.body, look.bodyMaterial)
	block(handle, tool, "GripPostFront", Vector3.new(0.26, 0.42, 0.22), CFrame.new(0, 0.66, -0.4), look.body, look.bodyMaterial)
	block(handle, tool, "PowerButton", Vector3.new(0.18, 0.06, 0.18), CFrame.new(0, 1.1, -0.25), rgb(255, 255, 255), M.Neon)

	-- Side trim stripes (from the second tier of a family on).
	if variant >= 2 then
		for _, side in { -1, 1 } do
			block(
				handle, tool, "Stripe",
				Vector3.new(0.04, 0.14, 1.5),
				CFrame.new(side * 0.49, 0.18, 0),
				accentB, M.Neon
			)
		end
	end

	-- Collar between body and chamber.
	tube(handle, tool, "Collar", 1.12 * s, 0.18, -0.92, trim, trimMaterial)

	-- Clear glass chamber that narrows toward the nozzle: stacked rings.
	local chamberStart = -1.0
	local segments = 5
	local segmentLength = 0.34 * s
	local wide, narrow = 1.04 * s, 0.56
	for i = 1, segments do
		local t = (i - 1) / (segments - 1)
		local diameter = wide + (narrow - wide) * t
		local z = chamberStart - segmentLength * (i - 0.5)
		local ring = tube(handle, tool, if i == 1 then "Chamber" else "Glass", diameter, segmentLength + 0.01, z, look.glass, M.Glass)
		ring.Transparency = 0.6
		ring.Reflectance = 0.15
	end
	local chamberEnd = chamberStart - segmentLength * segments
	local chamberMid = (chamberStart + chamberEnd) / 2

	-- Glowing cyclone filter down the middle of the glass.
	tube(handle, tool, "Filter", 0.14, segmentLength * segments - 0.1, chamberMid, accentB, M.Neon)
	-- A ring band halfway along the glass.
	tube(handle, tool, "Band", (wide + narrow) / 2 + 0.06, 0.08, chamberMid, trim, trimMaterial)

	-- Nozzle and the ring at its mouth.
	local nozzleLength = look.nozzleLength
	tube(handle, tool, "NozzleNeck", 0.62, 0.14, chamberEnd - 0.05, trim, trimMaterial)
	tube(handle, tool, "Nozzle", 0.46, nozzleLength, chamberEnd - 0.1 - nozzleLength / 2, look.body, look.bodyMaterial)
	local mouthZ = chamberEnd - 0.1 - nozzleLength
	local mouth = tube(handle, tool, "MouthRing", 0.62, 0.14, mouthZ, trim, trimMaterial)
	mouth.Material = if trimMaterial == M.Neon then M.Neon else M.Rubber

	-- Shiny wires: two cables along each side of the body that run up and
	-- over onto the chamber, a cage of thin wires along the glass, coils
	-- round the nozzle and a row of lights on top.
	local function cable(name: string, from: Vector3, to: Vector3, diameter: number, color: Color3)
		local length = (to - from).Magnitude
		local part = Instance.new("Part")
		part.Name = name
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(length, diameter, diameter)
		local mid = (from + to) / 2
		part.CFrame = handle.CFrame * CFrame.lookAt(mid, to) * CFrame.Angles(0, math.rad(90), 0)
		part.Color = color
		part.Material = M.Neon
		finish(part, handle, tool)
	end
	for _, side in { -1, 1 } do
		local points = {
			Vector3.new(side * 0.5, -0.2, 0.75),
			Vector3.new(side * 0.56, 0.3, 0.1),
			Vector3.new(side * 0.6, 0.38, -0.7),
			Vector3.new(side * (wide / 2 + 0.03), 0.22, chamberStart - 0.15),
		}
		for i = 1, #points - 1 do
			cable("Wire", points[i], points[i + 1], 0.09, trim)
		end
		cable("Wire", points[1] + Vector3.new(0, -0.18, 0), points[2] + Vector3.new(0, -0.2, 0), 0.06, accentB)
	end
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		local function onGlass(z: number, diameter: number): Vector3
			local r = diameter / 2 + 0.02
			return Vector3.new(math.cos(angle) * r, math.sin(angle) * r, z)
		end
		cable("CageWire", onGlass(chamberStart - 0.02, wide), onGlass(chamberEnd + 0.02, narrow), 0.045, if i % 2 == 0 then trim else accentB)
	end
	for i = 1, 3 do
		tube(handle, tool, "Coil", 0.54, 0.05, chamberEnd - 0.1 - nozzleLength * (i / 4), if i % 2 == 1 then accentB else trim, M.Neon)
	end
	for i = -1, 1 do
		block(handle, tool, "Light", Vector3.new(0.1, 0.06, 0.1), CFrame.new(i * 0.2, 0.55, -0.62), if i == 0 then trim else accentB, M.Neon)
	end

	if look.sideIntakes then
		for _, side in { -1, 1 } do
			block(
				handle, tool, "Intake",
				Vector3.new(0.14, 0.3, 0.7),
				CFrame.new(side * (wide / 2 + 0.04), -0.05, chamberStart - 0.4) * CFrame.Angles(0, side * math.rad(8), 0),
				look.body, look.bodyMaterial
			)
		end
	end

	if look.fins or variant >= 4 then
		for _, angle in { -50, 50, 180 } do
			local fin = block(
				handle, tool, "Fin",
				Vector3.new(0.06, 0.5, 0.55),
				CFrame.new(0, 0, 0.78) * CFrame.Angles(0, 0, math.rad(angle)) * CFrame.new(0, 0.6, 0),
				trim, trimMaterial
			)
			fin.Name = "Fin"
		end
	end

	if look.halo or gold then
		local halo = tube(handle, tool, "Halo", wide + 0.35, 0.05, chamberMid + 0.1, trim, M.Neon)
		halo.Transparency = 0.25
	end

	if info.step >= 17 or gold then
		local sparkleAttachment = Instance.new("Attachment")
		sparkleAttachment.Name = "Sparkle"
		sparkleAttachment.Position = Vector3.new(0, 0, chamberMid)
		sparkleAttachment.Parent = handle
		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkles.Color = ColorSequence.new(trim)
		sparkles.LightEmission = 1
		sparkles.Size = NumberSequence.new(0.15, 0)
		sparkles.Lifetime = NumberRange.new(0.4, 0.7)
		sparkles.Rate = 6
		sparkles.Speed = NumberRange.new(0.5, 1)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Parent = sparkleAttachment
	end

	-- Where balls are swallowed, and where they swirl inside the glass.
	local tip = Instance.new("Attachment")
	tip.Name = "NozzleTip"
	tip.Position = Vector3.new(0, 0, mouthZ - 0.1)
	tip.Parent = handle
	local center = Instance.new("Attachment")
	center.Name = "ChamberCenter"
	center.Position = Vector3.new(0, 0, chamberMid)
	center:SetAttribute("Length", segmentLength * segments)
	center:SetAttribute("Wide", wide)
	center:SetAttribute("Narrow", narrow)
	center.Parent = handle

	return tool
end

return VacuumModel
