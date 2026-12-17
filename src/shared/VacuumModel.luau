--!strict
--[[
	VacuumModel: builds the vacuum Tool for a tier. The server hands it to
	players (VacuumTool) and the shop renders it as a picture.

	The model is a handheld cyclone vacuum: a motor body at the back, a clear
	tapered glass chamber in the middle (the client shows the balls swirling
	in it) and a slim nozzle with a ring at the mouth. Each vacuum's glowing
	wires and trim are the colour in its name, and higher ranks add fins,
	side scoops, a halo and sparkles. The Heavenly Vacuum is the top model
	in gold.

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

-- Every vacuum has a near-black body with a hint of its colour, and its
-- glowing wires, rings and trim are the colour in its name (Balance.
-- VACUUM_COLORS). Higher ranks ("Turbo", "Hyper" ...) get a glossier body
-- and fancier parts.
local GOLD_BODY = rgb(255, 196, 40)
local GOLD_ACCENT = rgb(255, 244, 170)

type FullLook = Look & { accentB: Color3 }

local function shapeFor(info: Balance.VacuumInfo, gold: boolean?): FullLook
	local entry = Balance.VACUUM_COLORS[info.colorIndex] or Balance.VACUUM_COLORS[1]
	local accent = if gold then GOLD_ACCENT else rgb(entry.rgb[1], entry.rgb[2], entry.rgb[3])
	local rank = info.rank
	local body = if gold then GOLD_BODY else rgb(16, 16, 20):Lerp(accent, 0.14)
	return {
		body = body,
		bodyMaterial = if gold then M.Foil elseif rank >= 3 then M.Metal else M.SmoothPlastic,
		trim = accent,
		accentB = accent:Lerp(Color3.new(1, 1, 1), 0.55),
		glass = Color3.fromRGB(215, 220, 230):Lerp(accent, 0.3),
		chamberScale = 1 + 0.004 * (info.tier - 1),
		nozzleLength = 0.8 + 0.004 * (info.tier - 1),
		fins = rank >= 2,
		sideIntakes = rank >= 3,
		halo = rank >= 4,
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
	local look = shapeFor(info, gold)
	local variant = 2 -- side stripes on every vacuum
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
	handle.Reflectance = 0.06 + 0.06 * info.rank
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

	if look.fins then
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

	if info.rank >= 5 or gold then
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

	if gold then
		-- Heavenly Vacuum: feathered angel wings off the back of the body
		-- and a glowing halo floating above the carry handle.
		local feather = rgb(255, 252, 240)
		for _, side in { -1, 1 } do
			for i = 1, 5 do
				local length = 1.5 - (i - 1) * 0.18
				local wing = block(
					handle, tool, "Feather",
					Vector3.new(0.05, 0.32, length),
					CFrame.new(side * 0.55, 0.35, 0.45)
						* CFrame.Angles(0, side * math.rad(28), 0)
						* CFrame.Angles(math.rad(-58 + i * 16), 0, 0)
						* CFrame.new(side * 0.02 * i, 0, length / 2),
					feather, M.SmoothPlastic
				)
				wing.Reflectance = 0.1
			end
			block(handle, tool, "WingTrim", Vector3.new(0.07, 0.12, 1.55),
				CFrame.new(side * 0.56, 0.5, 0.45) * CFrame.Angles(0, side * math.rad(28), 0) * CFrame.Angles(math.rad(-42), 0, 0) * CFrame.new(0, 0, 0.78),
				GOLD_ACCENT, M.Neon)
		end
		local crown = Instance.new("Part")
		crown.Name = "HeavenlyHalo"
		crown.Shape = Enum.PartType.Cylinder
		crown.Size = Vector3.new(0.06, 1.1, 1.1)
		crown.CFrame = handle.CFrame * CFrame.new(0, 1.55, 0.15) * CFrame.Angles(0, 0, math.rad(90))
		crown.Color = rgb(255, 236, 120)
		crown.Material = M.Neon
		finish(crown, handle, tool)
		local glow = Instance.new("PointLight")
		glow.Color = rgb(255, 230, 150)
		glow.Range = 8
		glow.Brightness = 1.5
		glow.Shadows = false
		glow.Parent = crown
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
