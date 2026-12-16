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

-- Each adjective step gets its own colours: {body, trim, glass, material}.
-- The shape grows fancier with the step (see shapeFor).
type Palette = { body: Color3, trim: Color3, glass: Color3, material: Enum.Material? }
local PALETTES: { Palette } = {
	{ body = rgb(120, 108, 96), trim = rgb(170, 150, 120), glass = rgb(170, 165, 155) }, -- Dusty
	{ body = rgb(24, 24, 28), trim = rgb(220, 30, 40), glass = rgb(150, 150, 160) }, -- Trusty
	{ body = rgb(250, 250, 248), trim = rgb(255, 128, 20), glass = rgb(220, 215, 205) }, -- Zippy
	{ body = rgb(40, 40, 46), trim = rgb(255, 220, 30), glass = rgb(235, 230, 190) }, -- Speedy
	{ body = rgb(30, 34, 40), trim = rgb(130, 235, 40), glass = rgb(200, 235, 180) }, -- Turbo
	{ body = rgb(245, 245, 250), trim = rgb(30, 190, 110), glass = rgb(190, 235, 210) }, -- Hyper
	{ body = rgb(30, 50, 60), trim = rgb(20, 210, 200), glass = rgb(170, 225, 235) }, -- Mighty
	{ body = rgb(40, 20, 16), trim = rgb(255, 90, 20), glass = rgb(250, 190, 150) }, -- Blazing
	{ body = rgb(20, 30, 70), trim = rgb(60, 170, 255), glass = rgb(190, 215, 255) }, -- Electric
	{ body = rgb(225, 240, 250), trim = rgb(120, 210, 255), glass = rgb(220, 245, 255), material = M.Ice }, -- Frosty
	{ body = rgb(30, 40, 20), trim = rgb(160, 255, 30), glass = rgb(200, 255, 140) }, -- Toxic
	{ body = rgb(60, 20, 90), trim = rgb(255, 200, 60), glass = rgb(210, 190, 240) }, -- Royal
	{ body = rgb(250, 225, 240), trim = rgb(255, 110, 200), glass = rgb(255, 220, 245), material = M.Glass }, -- Crystal
	{ body = rgb(14, 12, 20), trim = rgb(150, 60, 230), glass = rgb(110, 90, 150) }, -- Shadow
	{ body = rgb(16, 20, 60), trim = rgb(90, 120, 255), glass = rgb(140, 150, 230) }, -- Cosmic
	{ body = rgb(40, 10, 50), trim = rgb(255, 60, 220), glass = rgb(220, 150, 240) }, -- Galactic
	{ body = rgb(245, 248, 255), trim = rgb(90, 235, 255), glass = rgb(230, 250, 255), material = M.Marble }, -- Celestial
	{ body = rgb(60, 6, 14), trim = rgb(255, 40, 60), glass = rgb(240, 150, 160) }, -- Mythic
	{ body = rgb(20, 16, 10), trim = rgb(255, 150, 20), glass = rgb(255, 210, 150) }, -- Legendary
	{ body = rgb(250, 250, 255), trim = rgb(255, 255, 255), glass = rgb(240, 240, 255) }, -- Godly
}

local GOLD_PALETTE: Palette = {
	body = rgb(255, 196, 40),
	trim = rgb(255, 236, 140),
	glass = rgb(255, 225, 150),
	material = M.Foil,
}

-- Shapes get fancier along the ladder.
local function shapeFor(step: number): Look
	local palette = PALETTES[step] or PALETTES[1]
	return {
		body = palette.body,
		bodyMaterial = palette.material or M.SmoothPlastic,
		trim = palette.trim,
		glass = palette.glass,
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
	local look = shapeFor(info.step)
	if gold then
		look.body = GOLD_PALETTE.body
		look.bodyMaterial = GOLD_PALETTE.material :: Enum.Material
		look.trim = GOLD_PALETTE.trim
		look.glass = GOLD_PALETTE.glass
	end
	-- Higher marks inside a step add stripes, then fins and glowing trim.
	local variant = math.clamp(info.mark * 2 - 1, 1, 10)
	local trim = look.trim
	local trimMaterial = if gold or info.step >= 10 or info.mark >= 4 then M.Neon else M.SmoothPlastic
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
				trim, trimMaterial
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

	-- Thin metal cyclone filter down the middle of the glass.
	tube(handle, tool, "Filter", 0.16, segmentLength * segments - 0.1, chamberMid, rgb(200, 200, 210), M.Metal)
	-- A ring band halfway along the glass.
	tube(handle, tool, "Band", (wide + narrow) / 2 + 0.06, 0.08, chamberMid, trim, trimMaterial)

	-- Nozzle and the ring at its mouth.
	local nozzleLength = look.nozzleLength
	tube(handle, tool, "NozzleNeck", 0.62, 0.14, chamberEnd - 0.05, trim, trimMaterial)
	tube(handle, tool, "Nozzle", 0.46, nozzleLength, chamberEnd - 0.1 - nozzleLength / 2, look.body, look.bodyMaterial)
	local mouthZ = chamberEnd - 0.1 - nozzleLength
	local mouth = tube(handle, tool, "MouthRing", 0.62, 0.14, mouthZ, trim, trimMaterial)
	mouth.Material = if trimMaterial == M.Neon then M.Neon else M.Rubber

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
