--!strict
--[[
	WorldBuilder: builds the shared, static parts of the world on the server
	from Layout + Balance: floors, pit rims, shops, deposit pads, signs and the
	conveyor belt.

	The parts that are different for every player (balls, red glass walls with
	counters, refill pipes) are built on the client in WorldView.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)

local WorldBuilder = {}

local COLORS = {
	floor = Color3.fromRGB(236, 240, 245),
	lobby = Color3.fromRGB(214, 226, 240),
	pitFloor = Color3.fromRGB(120, 180, 235),
	rim = Color3.fromRGB(255, 255, 255),
	shop = Color3.fromRGB(255, 196, 92),
	shopRoof = Color3.fromRGB(240, 90, 90),
	deposit = Color3.fromRGB(80, 210, 120),
	belt = Color3.fromRGB(60, 64, 72),
	beltArrow = Color3.fromRGB(255, 214, 64),
	trophy = Color3.fromRGB(255, 200, 40),
	wall = Color3.fromRGB(205, 220, 240),
	ceiling = Color3.fromRGB(245, 245, 250),
	light = Color3.fromRGB(255, 250, 235),
}

local function makePart(props: { [string]: any }): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = Enum.Material.SmoothPlastic
	for key, value in props do
		(part :: any)[key] = value
	end
	return part
end

local function addSurfaceText(part: BasePart, face: Enum.NormalId, text: string, color: Color3?)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = color or Color3.new(1, 1, 1)
	label.Text = text
	label.Parent = gui
	gui.Parent = part
end

-- Side walls, a ceiling and ceiling lights over a stretch of the world.
local LIGHT_SPACING = 16

local function addShell(parent: Instance, startX: number, length: number)
	local floorWidth = Layout.FLOOR_MAX_Z - Layout.FLOOR_MIN_Z
	local floorCenterZ = (Layout.FLOOR_MAX_Z + Layout.FLOOR_MIN_Z) / 2
	local h = Layout.CEILING_HEIGHT
	for _, z in { Layout.FLOOR_MIN_Z - 0.5, Layout.FLOOR_MAX_Z + 0.5 } do
		makePart({
			Name = "SideWall",
			Size = Vector3.new(length, h, 1),
			Position = Vector3.new(startX + length / 2, h / 2, z),
			Color = COLORS.wall,
			Parent = parent,
		})
	end
	makePart({
		Name = "Ceiling",
		Size = Vector3.new(length, 1, floorWidth + 2),
		Position = Vector3.new(startX + length / 2, h + 0.5, floorCenterZ),
		Color = COLORS.ceiling,
		Parent = parent,
	})
	for x = startX + LIGHT_SPACING / 2, startX + length, LIGHT_SPACING do
		local panel = makePart({
			Name = "CeilingLight",
			Size = Vector3.new(6, 0.2, 6),
			Position = Vector3.new(x, h - 0.1, floorCenterZ),
			Color = COLORS.light,
			Material = Enum.Material.Neon,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
			Parent = parent,
		})
		local light = Instance.new("SurfaceLight")
		light.Face = Enum.NormalId.Bottom
		light.Range = 40
		light.Angle = 120
		light.Brightness = 1.5
		light.Color = COLORS.light
		light.Parent = panel
	end
end

local function buildSegment(segment: Layout.Segment, parent: Instance)
	local level = Balance.Levels[segment.level]
	local model = Instance.new("Model")
	model.Name = "Level" .. segment.level
	model:SetAttribute("Level", segment.level)
	-- Always stream the whole segment to clients; balls are spawned locally
	-- and need the pit to exist.
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	local length = segment.endX - segment.startX

	-- Floor, with a hole cut out for the sunken pit.
	local half = segment.pitHalfWidth
	local t = Layout.RIM_THICKNESS
	local holeStartX = segment.pitStartX - t
	local holeEndX = segment.pitEndX + t
	local holeHalfZ = half + t
	local floorPieces = {
		-- before and after the pit, full width
		{ segment.startX, holeStartX, Layout.FLOOR_MIN_Z, Layout.FLOOR_MAX_Z },
		{ holeEndX, segment.endX, Layout.FLOOR_MIN_Z, Layout.FLOOR_MAX_Z },
		-- beside the pit
		{ holeStartX, holeEndX, Layout.FLOOR_MIN_Z, -holeHalfZ },
		{ holeStartX, holeEndX, holeHalfZ, Layout.FLOOR_MAX_Z },
	}
	for _, piece in floorPieces do
		local x0, x1, z0, z1 = piece[1], piece[2], piece[3], piece[4]
		makePart({
			Name = "Floor",
			Size = Vector3.new(x1 - x0, 1, z1 - z0),
			Position = Vector3.new((x0 + x1) / 2, -0.5, (z0 + z1) / 2),
			Color = COLORS.floor,
			Parent = model,
		})
	end
	-- Lobby tint
	makePart({
		Name = "LobbyFloor",
		Size = Vector3.new(Layout.LOBBY_LENGTH - 2, 0.1, Layout.FLOOR_MAX_Z - Layout.CONVEYOR_FORWARD_Z - 4),
		Position = Vector3.new(
			segment.startX + Layout.LOBBY_LENGTH / 2,
			0.05,
			(Layout.FLOOR_MAX_Z + Layout.CONVEYOR_FORWARD_Z + 2) / 2
		),
		Color = COLORS.lobby,
		CanCollide = false,
		Parent = model,
	})

	-- Pit: sunk PIT_DEPTH into the floor, with walls that stick up a little
	-- (RIM_HEIGHT) above the floor. Low enough to walk or jump over.
	local innerZ = half * 2
	local depth = Layout.PIT_DEPTH
	local h = Layout.RIM_HEIGHT
	makePart({
		Name = "PitFloor",
		Size = Vector3.new(segment.pitLength + t * 2, 1, innerZ + t * 2),
		Position = Vector3.new(segment.pitCenterX, -depth - 0.5, 0),
		Color = COLORS.pitFloor,
		Parent = model,
	})
	local wallHeight = depth + h
	local wallY = (h - depth) / 2
	local rimSpecs = {
		{ Vector3.new(segment.pitLength + t * 2, wallHeight, t), Vector3.new(segment.pitCenterX, wallY, -(half + t / 2)) },
		{ Vector3.new(segment.pitLength + t * 2, wallHeight, t), Vector3.new(segment.pitCenterX, wallY, half + t / 2) },
		{ Vector3.new(t, wallHeight, innerZ), Vector3.new(segment.pitStartX - t / 2, wallY, 0) },
		{ Vector3.new(t, wallHeight, innerZ), Vector3.new(segment.pitEndX + t / 2, wallY, 0) },
	}
	for i, spec in rimSpecs do
		makePart({
			Name = "Rim" .. i,
			Size = spec[1],
			Position = spec[2],
			Color = COLORS.rim,
			Parent = model,
		})
	end

	-- Shop stand
	local shop = Instance.new("Model")
	shop.Name = "Shop"
	local counter = makePart({
		Name = "Counter",
		Size = Vector3.new(8, 3, 3),
		Position = Vector3.new(segment.shopX, 1.5, Layout.SHOP_Z),
		Color = COLORS.shop,
		Parent = shop,
	})
	for _, x in { -3.5, 3.5 } do
		makePart({
			Name = "Post",
			Size = Vector3.new(0.6, 6, 0.6),
			Position = Vector3.new(segment.shopX + x, 6, Layout.SHOP_Z + 1),
			Color = COLORS.rim,
			Parent = shop,
		})
	end
	makePart({
		Name = "Roof",
		Size = Vector3.new(9, 0.6, 5),
		Position = Vector3.new(segment.shopX, 9.3, Layout.SHOP_Z),
		Color = COLORS.shopRoof,
		Parent = shop,
	})
	local sign = makePart({
		Name = "Sign",
		Size = Vector3.new(8, 2, 0.4),
		Position = Vector3.new(segment.shopX, 8, Layout.SHOP_Z - 2.3),
		Color = COLORS.shopRoof,
		Parent = shop,
	})
	addSurfaceText(sign, Enum.NormalId.Front, "SHOP")
	addSurfaceText(sign, Enum.NormalId.Back, "SHOP")
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ShopPrompt"
	prompt.ActionText = "Open Shop"
	prompt.ObjectText = "Vacuums & Bags"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = counter
	shop.Parent = model

	-- Deposit pad
	local pad = makePart({
		Name = "DepositPad",
		Size = Vector3.new(Layout.DEPOSIT_SIZE, 0.4, Layout.DEPOSIT_SIZE),
		Position = Vector3.new(segment.depositX, 0.2, Layout.DEPOSIT_Z),
		Color = COLORS.deposit,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	pad:SetAttribute("Level", segment.level)
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(10, 3)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	billboard.MaxDistance = 150
	billboard.LightInfluence = 0
	local padText = Instance.new("TextLabel")
	padText.Size = UDim2.fromScale(1, 1)
	padText.BackgroundTransparency = 1
	padText.Font = Enum.Font.FredokaOne
	padText.TextScaled = true
	padText.TextColor3 = Color3.new(1, 1, 1)
	padText.TextStrokeTransparency = 0.3
	padText.Text = `DEPOSIT  {Balance.formatMultiplier(level.multiplier)}`
	padText.Parent = billboard
	billboard.Parent = pad

	-- Level sign above the lobby
	local levelSign = makePart({
		Name = "LevelSign",
		Size = Vector3.new(0.4, 4, 14),
		-- High up, so it doesn't cover the ball counter on the glass wall.
		Position = Vector3.new(segment.startX + 1, 26, -1),
		Color = Color3.fromRGB(70, 90, 140),
		Parent = model,
	})
	addSurfaceText(levelSign, Enum.NormalId.Right, `LEVEL {segment.level}`)
	addSurfaceText(levelSign, Enum.NormalId.Left, `LEVEL {segment.level}`)

	-- Side walls and ceiling: the whole world is one long indoor hall.
	addShell(model, segment.startX, length)

	-- Conveyor belt chunk (two lanes). An anchored part with a velocity
	-- carries whatever stands on it.
	for _, lane in { { z = Layout.CONVEYOR_FORWARD_Z, dir = 1 }, { z = Layout.CONVEYOR_BACK_Z, dir = -1 } } do
		local belt = makePart({
			Name = if lane.dir > 0 then "ConveyorForward" else "ConveyorBack",
			Size = Vector3.new(length, 1, Layout.CONVEYOR_WIDTH),
			Position = Vector3.new(segment.startX + length / 2, 0, lane.z),
			Color = COLORS.belt,
			Parent = model,
		})
		belt.AssemblyLinearVelocity = Vector3.new(Balance.CONVEYOR_SPEED * lane.dir, 0, 0)
		belt:SetAttribute("ConveyorDirection", lane.dir)
		-- Yellow chevrons (">") that show which way the lane moves.
		for x = segment.startX + 4, segment.endX - 4, 10 do
			local tip = Vector3.new(x + 0.7 * lane.dir, 0.55, lane.z)
			for _, side in { -1, 1 } do
				local arm = Vector3.new(-lane.dir * 0.707, 0, side * 0.707)
				local center = tip + arm
				makePart({
					Name = "Arrow",
					Size = Vector3.new(0.4, 0.1, 2),
					CFrame = CFrame.lookAt(center, center + arm),
					Color = COLORS.beltArrow,
					Material = Enum.Material.Neon,
					CanCollide = false,
					CanQuery = false,
					CanTouch = false,
					Parent = model,
				})
			end
		end
	end

	model.Parent = parent
end

local function buildFinale(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "Finale"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local startX = Layout.WORLD_END_X
	local length = Layout.FINALE_LENGTH
	local floorWidth = Layout.FLOOR_MAX_Z - Layout.FLOOR_MIN_Z
	local floorCenterZ = (Layout.FLOOR_MAX_Z + Layout.FLOOR_MIN_Z) / 2
	makePart({
		Name = "Floor",
		Size = Vector3.new(length, 1, floorWidth),
		Position = Vector3.new(startX + length / 2, -0.5, floorCenterZ),
		Color = COLORS.lobby,
		Parent = model,
	})
	makePart({
		Name = "TrophyBase",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3, 6, 6),
		CFrame = CFrame.new(startX + length / 2, 1.5, -2) * CFrame.Angles(0, 0, math.rad(90)),
		Color = COLORS.rim,
		Parent = model,
	})
	makePart({
		Name = "Trophy",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(5, 5, 5),
		Position = Vector3.new(startX + length / 2, 5.5, -2),
		Color = COLORS.trophy,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	local sign = makePart({
		Name = "Sign",
		Size = Vector3.new(0.4, 5, 24),
		Position = Vector3.new(startX + length - 1, 10, -2),
		Color = Color3.fromRGB(70, 90, 140),
		Parent = model,
	})
	addSurfaceText(sign, Enum.NormalId.Left, "YOU CLEARED EVERY PIT!")
	addShell(model, startX, length)
	makePart({
		Name = "EndWall",
		Size = Vector3.new(1, Layout.CEILING_HEIGHT, floorWidth + 2),
		Position = Vector3.new(startX + length + 0.5, Layout.CEILING_HEIGHT / 2, floorCenterZ),
		Color = COLORS.wall,
		Parent = model,
	})
	model.Parent = parent
end

function WorldBuilder.build(): Folder
	-- The Baseplate template's own floor and spawn would get in the way.
	for _, name in { "Baseplate", "SpawnLocation" } do
		local existing = workspace:FindFirstChild(name)
		if existing and existing:IsA("BasePart") then
			existing:Destroy()
		end
	end

	-- Indoors: the ceiling blocks the sun, so light comes from ambient light
	-- and the ceiling panels.
	Lighting.ClockTime = 14
	Lighting.Brightness = 1
	Lighting.Ambient = Color3.fromRGB(150, 150, 160)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 160)

	local world = Instance.new("Folder")
	world.Name = "World"

	for _, segment in Layout.Segments do
		buildSegment(segment, world)
	end
	buildFinale(world)

	-- Back wall at the very start
	local floorWidth = Layout.FLOOR_MAX_Z - Layout.FLOOR_MIN_Z
	local floorCenterZ = (Layout.FLOOR_MAX_Z + Layout.FLOOR_MIN_Z) / 2
	makePart({
		Name = "StartWall",
		Size = Vector3.new(1, Layout.CEILING_HEIGHT, floorWidth + 2),
		Position = Vector3.new(Layout.WORLD_START_X - 0.5, Layout.CEILING_HEIGHT / 2, floorCenterZ),
		Color = COLORS.wall,
		Parent = world,
	})

	local first = Layout.Segments[1]
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(6, 0.4, 6)
	-- Face down the line (+X), toward the pit.
	spawn.CFrame = CFrame.new(first.startX + 5, 0.2, 2) * CFrame.Angles(0, -math.pi / 2, 0)
	spawn.Color = COLORS.lobby
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Parent = world

	world.Parent = workspace
	return world
end

return WorldBuilder
