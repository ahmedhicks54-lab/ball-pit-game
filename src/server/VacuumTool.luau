--!strict
--[[
	VacuumTool: builds each player's vacuum and keeps it in their hands.

	The model is a handheld cyclone vacuum: a motor body at the back, a clear
	tapered glass chamber in the middle (the client shows the balls swirling
	in it) and a slim nozzle with a ring at the mouth. Each of the ten
	families in Balance.VACUUM_FAMILIES has its own colours and a slightly
	different shape, and fancier tiers inside a family add stripes, fins and
	glowing trim. When the player buys a vacuum the tool is rebuilt.

	Everything is welded to the Handle and is massless with no collisions, so
	it never pushes balls or the character around. The client finds these by
	name: Handle, Chamber, and the NozzleTip and ChamberCenter attachments.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)

local VacuumTool = {}

local M = Enum.Material

type Look = {
	body: Color3,
	bodyMaterial: Enum.Material,
	trim: Color3,
	glass: Color3,
	chamberScale: number, -- wider and longer chamber for later families
	nozzleLength: number,
	fins: boolean, -- rear fins
	sideIntakes: boolean, -- two small side scoops on the chamber
	halo: boolean, -- glowing ring floating around the chamber
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- One look per family, in the same order as Balance.VACUUM_FAMILIES.
local LOOKS: { Look } = {
	{ -- Dust Bunny
		body = rgb(24, 24, 28), bodyMaterial = M.SmoothPlastic, trim = rgb(220, 30, 40),
		glass = rgb(150, 150, 160), chamberScale = 1, nozzleLength = 0.8,
		fins = false, sideIntakes = false, halo = false,
	},
	{ -- Gobbler
		body = rgb(240, 240, 236), bodyMaterial = M.SmoothPlastic, trim = rgb(255, 128, 20),
		glass = rgb(200, 210, 220), chamberScale = 1.05, nozzleLength = 0.9,
		fins = false, sideIntakes = false, halo = false,
	},
	{ -- Whirlwind
		body = rgb(52, 56, 64), bodyMaterial = M.SmoothPlastic, trim = rgb(30, 210, 200),
		glass = rgb(170, 225, 235), chamberScale = 1.1, nozzleLength = 0.9,
		fins = false, sideIntakes = true, halo = false,
	},
	{ -- Thunder Gulp
		body = rgb(24, 34, 72), bodyMaterial = M.SmoothPlastic, trim = rgb(255, 214, 30),
		glass = rgb(190, 200, 235), chamberScale = 1.12, nozzleLength = 1,
		fins = true, sideIntakes = false, halo = false,
	},
	{ -- Cyclone
		body = rgb(185, 190, 198), bodyMaterial = M.Metal, trim = rgb(40, 120, 255),
		glass = rgb(190, 215, 255), chamberScale = 1.16, nozzleLength = 1,
		fins = false, sideIntakes = true, halo = false,
	},
	{ -- Tempest
		body = rgb(48, 24, 72), bodyMaterial = M.SmoothPlastic, trim = rgb(0, 230, 255),
		glass = rgb(200, 190, 240), chamberScale = 1.2, nozzleLength = 1.05,
		fins = true, sideIntakes = true, halo = false,
	},
	{ -- Meteor
		body = rgb(40, 36, 36), bodyMaterial = M.Slate, trim = rgb(255, 110, 20),
		glass = rgb(240, 200, 170), chamberScale = 1.22, nozzleLength = 1.1,
		fins = true, sideIntakes = false, halo = false,
	},
	{ -- Supernova
		body = rgb(248, 244, 250), bodyMaterial = M.SmoothPlastic, trim = rgb(255, 70, 190),
		glass = rgb(255, 215, 240), chamberScale = 1.26, nozzleLength = 1.1,
		fins = true, sideIntakes = true, halo = true,
	},
	{ -- Void Eater
		body = rgb(16, 12, 24), bodyMaterial = M.SmoothPlastic, trim = rgb(170, 60, 255),
		glass = rgb(150, 120, 200), chamberScale = 1.32, nozzleLength = 1.15,
		fins = true, sideIntakes = true, halo = true,
	},
	{ -- Black Hole
		body = rgb(10, 10, 12), bodyMaterial = M.SmoothPlastic, trim = rgb(255, 196, 40),
		glass = rgb(110, 95, 140), chamberScale = 1.38, nozzleLength = 1.2,
		fins = true, sideIntakes = true, halo = true,
	},
}

local GOLD = rgb(255, 200, 60)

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

local function buildTool(tier: number): Tool
	local info = Balance.getVacuum(tier)
	local look = LOOKS[info.family] or LOOKS[1]
	local variant = info.variant
	local trim = if Balance.VACUUM_PREFIXES[variant] == "Golden" then GOLD else look.trim
	local trimMaterial = if variant >= 5 then M.Neon else M.SmoothPlastic
	local s = look.chamberScale

	local tool = Instance.new("Tool")
	tool.Name = "Vacuum"
	tool.ToolTip = info.name
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("Tier", tier)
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

	if look.halo or variant >= 9 then
		local halo = tube(handle, tool, "Halo", wide + 0.35, 0.05, chamberMid + 0.1, trim, M.Neon)
		halo.Transparency = 0.25
	end

	if variant >= 9 then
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

local function currentTier(player: Player): number
	local tier = player:GetAttribute("VacuumTier")
	return if typeof(tier) == "number" then tier else 1
end

local function giveTool(player: Player, character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not humanoid or not backpack then
		return
	end
	local tier = currentTier(player)

	-- Swap out an older vacuum.
	for _, container in { character, backpack } do
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child.Name == "Vacuum" then
				if child:GetAttribute("Tier") == tier then
					return
				end
				child:Destroy()
			end
		end
	end

	local ok, built = pcall(buildTool, tier)
	if not ok then
		warn(`[VacuumTool] building vacuum tier {tier} failed: {built}`)
		ok, built = pcall(buildTool, 1)
	end
	if not ok then
		warn(`[VacuumTool] building the starter vacuum failed too: {built}`)
		return
	end
	local tool = built :: Tool
	tool.Parent = backpack
	print(`[VacuumTool] gave {player.Name} the {tool.ToolTip}`)
	task.defer(function()
		if humanoid.Parent and tool.Parent == backpack then
			humanoid:EquipTool(tool)
		end
	end)
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	-- Roblox swaps in a fresh Backpack around spawning; give it a moment so
	-- the vacuum doesn't land in the old one that's about to be removed.
	task.wait(0.1)
	local backpack = player:WaitForChild("Backpack", 10)
	if humanoid and backpack and character.Parent then
		giveTool(player, character)
	end
end

-- Safety net: every couple of seconds make sure every living character has
-- a vacuum, in hand or in the backpack, and hand one out if not.
local function ensureEveryoneHasOne()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and character.Parent and humanoid and humanoid.Health > 0 then
			giveTool(player, character)
		end
	end
end

function VacuumTool.start()
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		player:GetAttributeChangedSignal("VacuumTier"):Connect(function()
			local character = player.Character
			if character and character.Parent then
				giveTool(player, character)
			end
		end)
		if player.Character then
			task.spawn(onCharacterAdded, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	task.spawn(function()
		while true do
			task.wait(2)
			ensureEveryoneHasOne()
		end
	end)
end

return VacuumTool
