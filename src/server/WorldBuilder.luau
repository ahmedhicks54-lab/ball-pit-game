--!strict
--[[
	WorldBuilder: builds the shared, static parts of the world on the server
	from Layout + Balance: the tiled hall with marble walls, the red leather
	cushion around each pit, shops, deposit pads, signs and the conveyor belt.

	The parts that are different for every player (balls, red glass walls with
	counters, refill pipes) are built on the client in WorldView.

	Looks come from Roblox's built-in materials (CeramicTiles, Marble,
	Leather, ...), so no textures need uploading.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)

local WorldBuilder = {}

local M = Enum.Material

local COLORS = {
	floorTile = Color3.fromRGB(222, 225, 229),
	rug = Color3.fromRGB(120, 18, 28),
	marble = Color3.fromRGB(242, 242, 240),
	grout = Color3.fromRGB(205, 207, 212),
	black = Color3.fromRGB(28, 28, 32),
	trim = Color3.fromRGB(225, 225, 228),
	ceiling = Color3.fromRGB(250, 250, 250),
	light = Color3.fromRGB(255, 248, 236),
	cushion = Color3.fromRGB(168, 16, 28),
	cushionTop = Color3.fromRGB(190, 24, 36),
	pitMat = Color3.fromRGB(52, 52, 58),
	red = Color3.fromRGB(205, 22, 38),
	white = Color3.fromRGB(245, 245, 245),
	deposit = Color3.fromRGB(70, 225, 120),
	belt = Color3.fromRGB(26, 26, 30),
	rail = Color3.fromRGB(190, 192, 198),
	gold = Color3.fromRGB(255, 200, 40),
	goldDeep = Color3.fromRGB(214, 150, 20),
	goldLight = Color3.fromRGB(255, 232, 120),
}

local function makePart(props: { [string]: any }): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = M.SmoothPlastic
	for key, value in props do
		(part :: any)[key] = value
	end
	return part
end

-- Decoration only: no collisions, queries or touches (cheaper physics).
local function makeDecor(props: { [string]: any }): Part
	local part = makePart(props)
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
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
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = color or Color3.new(1, 1, 1)
	label.Text = text
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.12, 0)
	padding.PaddingBottom = UDim.new(0.12, 0)
	padding.Parent = label
	label.Parent = gui
	gui.Parent = part
end

-- A black sign board with a red strip underneath and white text.
local function makeSign(parent: Instance, cframe: CFrame, width: number, height: number, text: string, bothSides: boolean)
	local board = makePart({
		Name = "Sign",
		Size = Vector3.new(width, height, 0.3),
		CFrame = cframe,
		Color = COLORS.black,
		Parent = parent,
	})
	makeDecor({
		Name = "SignTrim",
		Size = Vector3.new(width, 0.2, 0.34),
		CFrame = cframe * CFrame.new(0, -height / 2 - 0.1, 0),
		Color = COLORS.red,
		Material = M.Neon,
		Parent = parent,
	})
	addSurfaceText(board, Enum.NormalId.Front, text)
	if bothSides then
		addSurfaceText(board, Enum.NormalId.Back, text)
	end
	return board
end

-- Side walls (white marble "brick" walls with a black baseboard), a ceiling
-- with light strips, and marble pillars, over a stretch of the world.
local GROUT_SPACING = 2.5

local function addShell(parent: Instance, startX: number, length: number, pillar: boolean)
	local floorWidth = Layout.FLOOR_MAX_Z - Layout.FLOOR_MIN_Z
	local floorCenterZ = (Layout.FLOOR_MAX_Z + Layout.FLOOR_MIN_Z) / 2
	local h = Layout.CEILING_HEIGHT
	local centerX = startX + length / 2
	for _, side in { -1, 1 } do
		local wallZ = if side < 0 then Layout.FLOOR_MIN_Z - 0.5 else Layout.FLOOR_MAX_Z + 0.5
		local inner = wallZ - side * 0.5 -- the wall's face toward the hall
		makePart({
			Name = "Wall",
			Size = Vector3.new(length, h, 1),
			Position = Vector3.new(centerX, h / 2, wallZ),
			Color = COLORS.marble,
			Material = M.Marble,
			Parent = parent,
		})
		-- Grout lines make the marble read as long brick tiles.
		for y = 1.2 + GROUT_SPACING, h - 2, GROUT_SPACING do
			makeDecor({
				Name = "Grout",
				Size = Vector3.new(length, 0.08, 0.05),
				Position = Vector3.new(centerX, y, inner - side * 0.02),
				Color = COLORS.grout,
				Parent = parent,
			})
		end
		makePart({
			Name = "Baseboard",
			Size = Vector3.new(length, 1.2, 0.3),
			Position = Vector3.new(centerX, 0.6, inner - side * 0.15),
			Color = COLORS.black,
			Parent = parent,
		})
		makeDecor({
			Name = "Crown",
			Size = Vector3.new(length, 0.8, 0.5),
			Position = Vector3.new(centerX, h - 0.4, inner - side * 0.25),
			Color = COLORS.trim,
			Material = M.Marble,
			Parent = parent,
		})
		if pillar then
			local pillarZ = inner - side * 0.75
			makePart({
				Name = "Pillar",
				Size = Vector3.new(2.4, h, 1.5),
				Position = Vector3.new(startX + 1.2, h / 2, pillarZ),
				Color = COLORS.marble,
				Material = M.Marble,
				Parent = parent,
			})
			for _, y in { 0.75, h - 0.75 } do
				makeDecor({
					Name = "PillarCap",
					Size = Vector3.new(2.8, 1.5, 1.9),
					Position = Vector3.new(startX + 1.2, y, pillarZ),
					Color = COLORS.black,
					Parent = parent,
				})
			end
		end
	end
	makePart({
		Name = "Ceiling",
		Size = Vector3.new(length, 1, floorWidth + 2),
		Position = Vector3.new(centerX, h + 0.5, floorCenterZ),
		Color = COLORS.ceiling,
		Material = M.Plaster,
		Parent = parent,
	})
	for _, z in { floorCenterZ - 12, floorCenterZ + 12 } do
		makeDecor({
			Name = "LightStrip",
			Size = Vector3.new(length - 2, 0.2, 1.2),
			Position = Vector3.new(centerX, h - 0.1, z),
			Color = COLORS.light,
			Material = M.Neon,
			CastShadow = false,
			Parent = parent,
		})
	end
end

-- Each pit's cushion is the colour of its balls, nudged round the colour
-- wheel and made deeper so the balls stand out against it.
local CUSHION_HUE_SHIFT = 0.07
local CUSHION_SATURATION = 0.85
local CUSHION_VALUE = 0.55

local function cushionColors(level: number): (Color3, Color3, Color3)
	if level == Balance.GOLDEN_LEVEL then
		return COLORS.goldDeep, COLORS.gold, Color3.fromRGB(120, 84, 20)
	end
	local info = Balance.Levels[level]
	local hue = ((if info then info.hue else 0) + CUSHION_HUE_SHIFT) % 1
	return Color3.fromHSV(hue, CUSHION_SATURATION, CUSHION_VALUE),
		Color3.fromHSV(hue, CUSHION_SATURATION * 0.9, CUSHION_VALUE + 0.12),
		Color3.fromHSV(hue, CUSHION_SATURATION * 0.6, CUSHION_VALUE * 0.55)
end

-- The leather cushion around a pit: padded walls with a round bolster on
-- top and round corner posts.
local function buildCushion(segment: Layout.Segment, model: Instance)
	local cushion, cushionTop, pitMat = cushionColors(segment.level)
	local half = segment.pitHalfWidth
	local t = Layout.RIM_THICKNESS
	local h = Layout.RIM_HEIGHT
	local outerLength = segment.pitLength + t * 2
	local outerWidth = half * 2 + t * 2
	local cx = segment.pitCenterX

	local depth = segment.depth
	makePart({
		Name = "PitMat",
		Size = Vector3.new(segment.pitLength, 0.1, half * 2),
		Position = Vector3.new(cx, 0.05 - depth, 0),
		Color = pitMat,
		Material = M.Fabric,
		CanCollide = false,
		Parent = model,
	})

	-- {size along X, size along Z, center X, center Z, bolster runs along X?}
	type Side = { sx: number, sz: number, px: number, pz: number, alongX: boolean }
	local sides: { Side } = {
		{ sx = outerLength - t, sz = t, px = cx, pz = -(half + t / 2), alongX = true },
		{ sx = outerLength - t, sz = t, px = cx, pz = half + t / 2, alongX = true },
		{ sx = t, sz = outerWidth - t, px = segment.pitStartX - t / 2, pz = 0, alongX = false },
		{ sx = t, sz = outerWidth - t, px = segment.pitEndX + t / 2, pz = 0, alongX = false },
	}
	for i, spec in sides do
		local sx, sz, px, pz, alongX = spec.sx, spec.sz, spec.px, spec.pz, spec.alongX
		makePart({
			Name = "Cushion" .. i,
			Size = Vector3.new(sx, h, sz),
			Position = Vector3.new(px, h / 2, pz),
			Color = cushion,
			Material = M.Leather,
			Parent = model,
		})
		local bolsterLength = if alongX then sx else sz
		makePart({
			Name = "Bolster" .. i,
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(bolsterLength, t, t),
			CFrame = CFrame.new(px, h, pz) * (if alongX then CFrame.identity else CFrame.Angles(0, math.rad(90), 0)),
			Color = cushionTop,
			Material = M.Leather,
			Parent = model,
		})
	end
	for _, x in { segment.pitStartX - t / 2, segment.pitEndX + t / 2 } do
		for _, z in { -(half + t / 2), half + t / 2 } do
			makePart({
				Name = "CornerPost",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(h, t * 1.15, t * 1.15),
				CFrame = CFrame.new(x, h / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
				Color = cushion,
				Material = M.Leather,
				Parent = model,
			})
			makePart({
				Name = "CornerCap",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * t * 1.15,
				Position = Vector3.new(x, h, z),
				Color = cushionTop,
				Material = M.Leather,
				Parent = model,
			})
		end
	end
	if depth > 0 then
		-- The sunken part: a floor at the bottom and padded walls down to it.
		makePart({
			Name = "PitBottom",
			Size = Vector3.new(segment.pitLength + 2, 1, half * 2 + 2),
			Position = Vector3.new(cx, -depth - 0.5, 0),
			Color = pitMat,
			Material = M.Fabric,
			Parent = model,
		})
		local wallHeight = depth + 1
		for _, spec in {
			{ Vector3.new(segment.pitLength + 2, wallHeight, 1), Vector3.new(cx, 0, -(half + 0.5)) },
			{ Vector3.new(segment.pitLength + 2, wallHeight, 1), Vector3.new(cx, 0, half + 0.5) },
			{ Vector3.new(1, wallHeight, half * 2), Vector3.new(segment.pitStartX - 0.5, 0, 0) },
			{ Vector3.new(1, wallHeight, half * 2), Vector3.new(segment.pitEndX + 0.5, 0, 0) },
		} do
			makePart({
				Name = "PitLiner",
				Size = spec[1],
				Position = spec[2] + Vector3.new(0, -wallHeight / 2 + 0.01, 0),
				Color = cushion,
				Material = M.Leather,
				Parent = model,
			})
		end
		if depth >= Layout.LADDER_DEPTH then
			-- Deep pits get ladders in the corners so you can always climb out.
			for _, x in { segment.pitStartX + 1, segment.pitEndX - 1 } do
				for _, z in { -(half - 1), half - 1 } do
					local ladder = Instance.new("TrussPart")
					ladder.Name = "Ladder"
					ladder.Anchored = true
					ladder.Size = Vector3.new(2, math.ceil(depth + h + 2), 2)
					ladder.Position = Vector3.new(x, -depth + ladder.Size.Y / 2, z)
					ladder.Color = COLORS.gold
					ladder.Material = M.Metal
					ladder.Parent = model
				end
			end
		end
	end

	-- A padded step on the lobby side makes climbing in easy.
	makePart({
		Name = "Step",
		Size = Vector3.new(1.6, h / 2, 5),
		Position = Vector3.new(segment.pitStartX - t - 0.8, h / 4, 0),
		Color = cushion,
		Material = M.Leather,
		Parent = model,
	})
end

local function buildShop(segment: Layout.Segment, model: Instance)
	local shop = Instance.new("Model")
	shop.Name = "Shop"
	local x, z = segment.shopX, Layout.SHOP_Z
	local counter = makePart({
		Name = "Counter",
		Size = Vector3.new(8, 3, 3),
		Position = Vector3.new(x, 1.5, z),
		Color = COLORS.black,
		Parent = shop,
	})
	makeDecor({
		Name = "FrontPanel",
		Size = Vector3.new(7.4, 2.2, 0.2),
		Position = Vector3.new(x, 1.5, z - 1.55),
		Color = COLORS.cushion,
		Material = M.Leather,
		Parent = shop,
	})
	makePart({
		Name = "Top",
		Size = Vector3.new(8.6, 0.35, 3.6),
		Position = Vector3.new(x, 3.17, z),
		Color = COLORS.marble,
		Material = M.Marble,
		Parent = shop,
	})
	for _, dx in { -3.9, 3.9 } do
		makePart({
			Name = "Post",
			Size = Vector3.new(0.35, 6, 0.35),
			Position = Vector3.new(x + dx, 6.3, z + 1.4),
			Color = COLORS.black,
			Material = M.Metal,
			Parent = shop,
		})
	end
	-- Striped awning, tilted toward the hall.
	local stripes = 9
	for i = 1, stripes do
		local sx = x - 4.5 + (i - 0.5) * (9 / stripes)
		makePart({
			Name = "Awning",
			Size = Vector3.new(9 / stripes, 0.25, 4.8),
			CFrame = CFrame.new(sx, 9, z - 0.2) * CFrame.Angles(math.rad(-14), 0, 0),
			Color = if i % 2 == 0 then COLORS.white else COLORS.red,
			Material = M.Fabric,
			Parent = shop,
		})
	end
	makeSign(shop, CFrame.new(x, 10.6, z + 0.6), 7, 1.6, "SHOP", true)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ShopPrompt"
	prompt.ActionText = "Open Shop"
	prompt.ObjectText = "Vacuums & Bags"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = counter
	shop.Parent = model
end

local function buildDeposit(segment: Layout.Segment, level: Balance.LevelInfo, model: Instance)
	local x, z = segment.depositX, Layout.DEPOSIT_Z
	local size = Layout.DEPOSIT_SIZE
	local pad = makePart({
		Name = "DepositPad",
		Size = Vector3.new(size + 0.6, 0.3, size + 0.6),
		Position = Vector3.new(x, 0.15, z),
		Color = COLORS.black,
		Material = M.DiamondPlate,
		Parent = model,
	})
	pad:SetAttribute("Level", segment.level)
	makeDecor({
		Name = "DepositGlow",
		Size = Vector3.new(size - 1.4, 0.32, size - 1.4),
		Position = Vector3.new(x, 0.17, z),
		Color = COLORS.deposit,
		Material = M.Neon,
		Parent = model,
	})
	-- Red neon frame
	for _, spec in {
		{ Vector3.new(size - 0.6, 0.34, 0.25), Vector3.new(0, 0, (size - 0.6) / 2) },
		{ Vector3.new(size - 0.6, 0.34, 0.25), Vector3.new(0, 0, -(size - 0.6) / 2) },
		{ Vector3.new(0.25, 0.34, size - 0.6), Vector3.new((size - 0.6) / 2, 0, 0) },
		{ Vector3.new(0.25, 0.34, size - 0.6), Vector3.new(-(size - 0.6) / 2, 0, 0) },
	} do
		makeDecor({
			Name = "DepositFrame",
			Size = spec[1],
			Position = Vector3.new(x, 0.18, z) + spec[2],
			Color = COLORS.red,
			Material = M.Neon,
			Parent = model,
		})
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(9, 2.6)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	billboard.MaxDistance = 120
	billboard.LightInfluence = 0
	local padText = Instance.new("TextLabel")
	padText.Size = UDim2.fromScale(1, 1)
	padText.BackgroundColor3 = COLORS.black
	padText.BackgroundTransparency = 0.15
	padText.Font = Enum.Font.GothamBlack
	padText.TextScaled = true
	padText.TextColor3 = Color3.new(1, 1, 1)
	padText.Text = if segment.level == Balance.GOLDEN_LEVEL
		then `DEPOSIT  x{Balance.GOLDEN_DEPOSIT_BOOST} BEST LEVEL`
		else `DEPOSIT  {Balance.formatMultiplier(level.multiplier)}`
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.25, 0)
	corner.Parent = padText
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.red
	stroke.Thickness = 3
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = padText
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.15, 0)
	padding.PaddingBottom = UDim.new(0.15, 0)
	padding.Parent = padText
	padText.Parent = billboard
	billboard.Parent = pad
end

local function buildConveyor(segment: Layout.Segment, model: Instance, length: number)
	for _, lane in { { z = Layout.CONVEYOR_FORWARD_Z, dir = 1 }, { z = Layout.CONVEYOR_BACK_Z, dir = -1 } } do
		local belt = makePart({
			Name = if lane.dir > 0 then "ConveyorForward" else "ConveyorBack",
			Size = Vector3.new(length, 1, Layout.CONVEYOR_WIDTH),
			Position = Vector3.new(segment.startX + length / 2, 0, lane.z),
			Color = COLORS.belt,
			Material = M.Rubber,
			Parent = model,
		})
		-- An anchored part with a velocity carries whatever stands on it.
		belt.AssemblyLinearVelocity = Vector3.new(Balance.CONVEYOR_SPEED * lane.dir, 0, 0)
		belt:SetAttribute("ConveyorDirection", lane.dir)
		for _, side in { -1, 1 } do
			makePart({
				Name = "Rail",
				Size = Vector3.new(length, 0.5, 0.25),
				Position = Vector3.new(
					segment.startX + length / 2,
					0.75,
					lane.z + side * (Layout.CONVEYOR_WIDTH / 2 - 0.125)
				),
				Color = COLORS.rail,
				Material = M.Metal,
				CanCollide = false,
				Parent = model,
			})
		end
		-- White chevrons (">") that show which way the lane moves.
		for x = segment.startX + 6, segment.endX - 4, 20 do
			local tip = Vector3.new(x + 0.6 * lane.dir, 0.52, lane.z)
			for _, side in { -1, 1 } do
				local arm = Vector3.new(-lane.dir * 0.6, 0, side * 0.6)
				local center = tip + arm
				makeDecor({
					Name = "Arrow",
					Size = Vector3.new(0.3, 0.05, 1.7),
					CFrame = CFrame.lookAt(center, center + arm),
					Color = COLORS.white,
					Material = M.Neon,
					Parent = model,
				})
			end
		end
	end
end

-- A golden door in the lobby wall of every level after the first. It leads
-- to the Infinite Golden Ball Pit (GoldenPit handles the prompt).
local function buildGoldenDoor(segment: Layout.Segment, model: Instance)
	-- In the open space after the pit, where nothing stands in front of it.
	local x = segment.pitEndX + Layout.EXIT_LENGTH / 2
	local wallZ = Layout.FLOOR_MAX_Z
	local door = Instance.new("Model")
	door.Name = "GoldenDoor"
	local width, height = 5, 9
	-- Frame
	for _, spec in {
		{ Vector3.new(0.8, height + 0.8, 0.9), Vector3.new(-(width / 2 + 0.4), (height + 0.8) / 2, 0) },
		{ Vector3.new(0.8, height + 0.8, 0.9), Vector3.new(width / 2 + 0.4, (height + 0.8) / 2, 0) },
		{ Vector3.new(width + 1.6, 0.8, 0.9), Vector3.new(0, height + 0.4, 0) },
	} do
		makePart({
			Name = "DoorFrame",
			Size = spec[1],
			Position = Vector3.new(x, 0, wallZ - 0.45) + spec[2],
			Color = COLORS.goldDeep,
			Material = M.Foil,
			Parent = door,
		})
	end
	local panel = makePart({
		Name = "DoorPanel",
		Size = Vector3.new(width, height, 0.4),
		Position = Vector3.new(x, height / 2, wallZ - 0.2),
		Color = COLORS.gold,
		Material = M.Foil,
		Reflectance = 0.25,
		Parent = door,
	})
	-- Raised panels and a glowing handle.
	for _, dy in { -2.2, 2.2 } do
		makeDecor({
			Name = "DoorInset",
			Size = Vector3.new(width - 1.4, 3.2, 0.12),
			Position = Vector3.new(x, height / 2 + dy, wallZ - 0.45),
			Color = COLORS.goldLight,
			Material = M.Foil,
			Parent = door,
		})
	end
	makeDecor({
		Name = "Handle",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * 0.6,
		Position = Vector3.new(x + width / 2 - 0.8, height / 2, wallZ - 0.6),
		Color = COLORS.goldLight,
		Material = M.Neon,
		Parent = door,
	})
	local light = Instance.new("PointLight")
	light.Color = COLORS.gold
	light.Range = 12
	light.Brightness = 1.5
	light.Parent = panel
	-- Sign over the door
	local sign = makePart({
		Name = "GoldenSign",
		Size = Vector3.new(12, 2.4, 0.3),
		Position = Vector3.new(x, height + 2.4, wallZ - 0.3),
		Color = COLORS.black,
		Parent = door,
	})
	addSurfaceText(sign, Enum.NormalId.Front, "INFINITE GOLDEN BALL PIT", COLORS.gold)
	makeDecor({
		Name = "SignTrim",
		Size = Vector3.new(12.4, 2.8, 0.2),
		Position = Vector3.new(x, height + 2.4, wallZ - 0.1),
		Color = COLORS.gold,
		Material = M.Neon,
		Parent = door,
	})
	local sparkles = Instance.new("Sparkles")
	sparkles.SparkleColor = COLORS.gold
	sparkles.Parent = panel

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GoldenDoorPrompt"
	prompt.ActionText = "Enter"
	prompt.ObjectText = "Infinite Golden Ball Pit"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = panel
	panel:SetAttribute("Level", segment.level)
	door.Parent = model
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
	local floorWidth = Layout.FLOOR_MAX_Z - Layout.FLOOR_MIN_Z
	local floorCenterZ = (Layout.FLOOR_MAX_Z + Layout.FLOOR_MIN_Z) / 2

	if segment.depth <= 0 then
		makePart({
			Name = "Floor",
			Size = Vector3.new(length, 1, floorWidth),
			Position = Vector3.new(segment.startX + length / 2, -0.5, floorCenterZ),
			Color = COLORS.floorTile,
			Material = M.CeramicTiles,
			Parent = model,
		})
	else
		-- Leave a hole where the pit sinks into the floor.
		local half = segment.pitHalfWidth
		local before = segment.pitStartX - segment.startX
		local after = segment.endX - segment.pitEndX
		local pieces = {
			{ Vector3.new(before, 1, floorWidth), Vector3.new(segment.startX + before / 2, -0.5, floorCenterZ) },
			{ Vector3.new(after, 1, floorWidth), Vector3.new(segment.pitEndX + after / 2, -0.5, floorCenterZ) },
			{
				Vector3.new(segment.pitLength, 1, -half - Layout.FLOOR_MIN_Z),
				Vector3.new(segment.pitCenterX, -0.5, (Layout.FLOOR_MIN_Z - half) / 2),
			},
			{
				Vector3.new(segment.pitLength, 1, Layout.FLOOR_MAX_Z - half),
				Vector3.new(segment.pitCenterX, -0.5, (Layout.FLOOR_MAX_Z + half) / 2),
			},
		}
		for _, piece in pieces do
			makePart({
				Name = "Floor",
				Size = piece[1],
				Position = piece[2],
				Color = COLORS.floorTile,
				Material = M.CeramicTiles,
				Parent = model,
			})
		end
	end
	-- A deep red rug under the shop and deposit pad.
	makeDecor({
		Name = "Rug",
		Size = Vector3.new(22, 0.06, 10.5),
		Position = Vector3.new(
			(segment.shopX + segment.depositX) / 2,
			0.03,
			(Layout.SHOP_Z + Layout.DEPOSIT_Z) / 2
		),
		Color = COLORS.rug,
		Material = M.Carpet,
		Parent = model,
	})

	buildCushion(segment, model)
	buildShop(segment, model)
	buildDeposit(segment, level, model)
	if segment.level >= 2 then
		buildGoldenDoor(segment, model)
	end

	-- Level sign hanging high over the lobby, readable from both directions.
	makeSign(
		model,
		CFrame.new(segment.startX + 1.5, 26, -1) * CFrame.Angles(0, math.rad(90), 0),
		14,
		3.5,
		`LEVEL {segment.level}`,
		true
	)

	addShell(model, segment.startX, length, true)
	buildConveyor(segment, model, length)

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
		Color = COLORS.floorTile,
		Material = M.CeramicTiles,
		Parent = model,
	})
	makePart({
		Name = "TrophyBase",
		Size = Vector3.new(5, 3, 5),
		Position = Vector3.new(startX + length / 2, 1.5, -2),
		Color = COLORS.black,
		Material = M.Marble,
		Parent = model,
	})
	makePart({
		Name = "Trophy",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(4, 4, 4),
		Position = Vector3.new(startX + length / 2, 5, -2),
		Color = COLORS.gold,
		Material = M.Foil,
		Parent = model,
	})
	makeSign(
		model,
		CFrame.new(startX + length - 1.5, 10, -2) * CFrame.Angles(0, math.rad(90), 0),
		22,
		4,
		"YOU CLEARED EVERY PIT!",
		true
	)
	addShell(model, startX, length, true)
	makePart({
		Name = "EndWall",
		Size = Vector3.new(1, Layout.CEILING_HEIGHT, floorWidth + 2),
		Position = Vector3.new(startX + length + 0.5, Layout.CEILING_HEIGHT / 2, floorCenterZ),
		Color = COLORS.marble,
		Material = M.Marble,
		Parent = model,
	})
	model.Parent = parent
end

-- The Infinite Golden Ball Pit: one big golden hall with a huge pit, its own
-- shop and deposit pad and a door back. Its golden pipes and balls are made
-- on each client (WorldView / BallManager), like the other pits.
local function buildGoldenRoom(parent: Instance)
	local segment = Layout.Golden
	local model = Instance.new("Model")
	model.Name = "GoldenRoom"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local startX, endX = segment.startX, segment.endX
	local length = endX - startX
	local centerX = (startX + endX) / 2
	local halfZ = Layout.GOLDEN_ROOM_HALF_Z
	local h = Layout.GOLDEN_ROOM_HEIGHT

	makePart({
		Name = "Floor",
		Size = Vector3.new(length, 1, halfZ * 2),
		Position = Vector3.new(centerX, -0.5, 0),
		Color = Color3.fromRGB(245, 236, 210),
		Material = M.Marble,
		Parent = model,
	})
	-- Gold walls with marble panels, four sides.
	local walls = {
		{ size = Vector3.new(length + 2, h, 1), pos = Vector3.new(centerX, h / 2, -halfZ - 0.5) },
		{ size = Vector3.new(length + 2, h, 1), pos = Vector3.new(centerX, h / 2, halfZ + 0.5) },
		{ size = Vector3.new(1, h, halfZ * 2), pos = Vector3.new(startX - 0.5, h / 2, 0) },
		{ size = Vector3.new(1, h, halfZ * 2), pos = Vector3.new(endX + 0.5, h / 2, 0) },
	}
	for _, wall in walls do
		makePart({ Name = "Wall", Size = wall.size, Position = wall.pos, Color = Color3.fromRGB(250, 244, 226), Material = M.Marble, Parent = model })
	end
	-- Gold baseboard and crown on the long walls.
	for _, side in { -1, 1 } do
		for _, y in { 0.75, h - 0.75 } do
			makeDecor({
				Name = "GoldTrim",
				Size = Vector3.new(length, 1.5, 0.4),
				Position = Vector3.new(centerX, y, side * (halfZ - 0.2)),
				Color = COLORS.gold,
				Material = M.Foil,
				Parent = model,
			})
		end
		-- Gold pillars along the walls.
		for px = startX + 4, endX - 2, 12 do
			makePart({
				Name = "GoldPillar",
				Size = Vector3.new(2.4, h, 1.6),
				Position = Vector3.new(px, h / 2, side * (halfZ - 0.8)),
				Color = COLORS.goldDeep,
				Material = M.Foil,
				Parent = model,
			})
		end
	end
	makePart({
		Name = "Ceiling",
		Size = Vector3.new(length + 2, 1, halfZ * 2 + 2),
		Position = Vector3.new(centerX, h + 0.5, 0),
		Color = Color3.fromRGB(255, 246, 220),
		Material = M.Plaster,
		Parent = model,
	})
	for _, z in { -halfZ * 0.6, 0, halfZ * 0.6 } do
		local strip = makeDecor({
			Name = "LightStrip",
			Size = Vector3.new(length - 6, 0.3, 1.6),
			Position = Vector3.new(centerX, h - 0.15, z),
			Color = COLORS.goldLight,
			Material = M.Neon,
			CastShadow = false,
			Parent = model,
		})
		local light = Instance.new("SurfaceLight")
		light.Face = Enum.NormalId.Bottom
		light.Color = COLORS.goldLight
		light.Range = 40
		light.Brightness = 1.2
		light.Parent = strip
	end

	buildCushion(segment, model)
	buildShop(segment, model)
	buildDeposit(segment, Balance.Levels[Balance.GOLDEN_LEVEL], model)

	-- Big sign on the far wall.
	local sign = makePart({
		Name = "GoldenSign",
		Size = Vector3.new(0.4, 6, 40),
		Position = Vector3.new(endX - 0.2, h - 12, 0),
		Color = COLORS.black,
		Parent = model,
	})
	addSurfaceText(sign, Enum.NormalId.Left, "INFINITE GOLDEN BALL PIT", COLORS.gold)

	-- The way back.
	local exit = makePart({
		Name = "ExitDoor",
		Size = Vector3.new(0.4, 9, 5),
		Position = Vector3.new(startX + 0.2, 4.5, 0),
		Color = COLORS.gold,
		Material = M.Foil,
		Parent = model,
	})
	addSurfaceText(exit, Enum.NormalId.Right, "EXIT", COLORS.black)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GoldenExitPrompt"
	prompt.ActionText = "Go back"
	prompt.ObjectText = "Back to your level"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = exit

	model.Parent = parent
end

local function setupLighting()
	-- Indoors: the ceiling blocks the sun, so the hall is lit by ambient
	-- light, the glowing light strips and a little bloom.
	Lighting.ClockTime = 14
	Lighting.Brightness = 1
	Lighting.Ambient = Color3.fromRGB(170, 166, 160)
	Lighting.OutdoorAmbient = Color3.fromRGB(170, 166, 160)
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 1
	if not Lighting:FindFirstChild("BallPitColor") then
		local color = Instance.new("ColorCorrectionEffect")
		color.Name = "BallPitColor"
		color.Brightness = 0.03
		color.Contrast = 0.08
		color.Saturation = 0.12
		color.Parent = Lighting
	end
	if not Lighting:FindFirstChild("BallPitBloom") then
		local bloom = Instance.new("BloomEffect")
		bloom.Name = "BallPitBloom"
		bloom.Intensity = 0.4
		bloom.Size = 24
		bloom.Threshold = 1.6
		bloom.Parent = Lighting
	end
end

function WorldBuilder.build(): Folder
	-- The Baseplate template's own floor and spawn would get in the way.
	for _, name in { "Baseplate", "SpawnLocation" } do
		local existing = workspace:FindFirstChild(name)
		if existing and existing:IsA("BasePart") then
			existing:Destroy()
		end
	end
	setupLighting()

	local world = Instance.new("Folder")
	world.Name = "World"

	for index = 1, Balance.LEVEL_COUNT do
		buildSegment(Layout.Segments[index], world)
	end
	buildFinale(world)
	buildGoldenRoom(world)

	-- Back wall at the very start
	local floorWidth = Layout.FLOOR_MAX_Z - Layout.FLOOR_MIN_Z
	local floorCenterZ = (Layout.FLOOR_MAX_Z + Layout.FLOOR_MIN_Z) / 2
	makePart({
		Name = "StartWall",
		Size = Vector3.new(1, Layout.CEILING_HEIGHT, floorWidth + 2),
		Position = Vector3.new(Layout.WORLD_START_X - 0.5, Layout.CEILING_HEIGHT / 2, floorCenterZ),
		Color = COLORS.marble,
		Material = M.Marble,
		Parent = world,
	})

	local first = Layout.Segments[1]
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(5, 0.2, 5)
	spawn.Transparency = 1
	spawn.CanCollide = false
	-- Face down the line (+X), toward the pit.
	spawn.CFrame = CFrame.new(first.startX + 5, 0.1, 2) * CFrame.Angles(0, -math.pi / 2, 0)
	spawn.Parent = world

	world.Parent = workspace
	return world
end

return WorldBuilder
