--!strict
-- WorldBuilder: builds the plaza and the empty boards. Rocks, balls and effects
-- are drawn by each player's own device (client/BoardView).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Sim = require(ReplicatedStorage.Shared.Sim)
local Layout = require(ReplicatedStorage.Shared.Layout)

local NIGHT = Color3.fromRGB(34, 26, 84)
local FIELD = Color3.fromRGB(104, 82, 214)
local LANE = Color3.fromRGB(118, 96, 228)
local FRAME = Color3.fromRGB(238, 230, 255)
local TUBE = Color3.fromRGB(110, 235, 220)
local CORAL = Color3.fromRGB(255, 120, 110)
local GOLD = Color3.fromRGB(255, 200, 80)
local FONT = Enum.Font.FredokaOne

local WorldBuilder = {}

local world = Instance.new("Folder")
world.Name = "World"
local boards: { [number]: { sign: TextLabel } } = {}
local charts: { { title: TextLabel, body: TextLabel } } = {}

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function disc(parent: Instance, name: string, radius: number, height: number, top: Vector3, color: Color3, material: Enum.Material?): Part
	local p = part(
		parent, name, Vector3.new(height, radius * 2, radius * 2),
		CFrame.new(top - Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), color, material
	)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = FONT
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextScaled = true
	for key, value in props do
		(label :: any)[key] = value
	end
	label.Parent = parent
	return label
end

local function surface(parent: Part, face: Enum.NormalId): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0
	gui.Parent = parent
	return gui
end

function WorldBuilder.standCFrame(slot: number): CFrame
	return Layout.standCFrame(slot)
end

-- Builds a board the first time someone gets that slot.
function WorldBuilder.ensureBoard(slot: number)
	if boards[slot] then
		return
	end
	local at = Layout.slotCFrame(slot)
	local folder = Instance.new("Folder")
	folder.Name = "Board" .. slot
	local W, H, T = Layout.BOARD_WIDTH, Layout.BOARD_HEIGHT, Layout.TUBE
	local bottom, top = -Layout.GUTTER, H + Layout.RACK
	local middle, tall = (bottom + top) / 2, top - bottom

	local function bar(name: string, x: number, y: number, w: number, h: number, color: Color3, material: Enum.Material?): Part
		return part(folder, name, Vector3.new(w, h, 3.4), at * CFrame.new(x, y, 0), color, material)
	end
	part(folder, "Back", Vector3.new(W + T * 2 + 1.6, tall + 1.6, 1), at * CFrame.new(W / 2, middle, -2.2), NIGHT)
	part(folder, "Field", Vector3.new(W, H, 0.4), at * CFrame.new(W / 2, H / 2, -1.6), FIELD)
	for c = 2, Sim.COLUMNS, 2 do
		local stripe = part(
			folder, "Lane", Vector3.new(Sim.CELL * Layout.SCALE, H, 0.1),
			at * CFrame.new((c - 0.5) * Sim.CELL * Layout.SCALE, H / 2, -1.38), LANE
		)
		stripe.CanCollide = false
	end
	-- The inner walls and shelf are shallow, so they never hide a ball or rock.
	local function thin(name: string, x: number, y: number, w: number, h: number)
		part(folder, name, Vector3.new(w, h, 1), at * CFrame.new(x, y, -1.1), FRAME)
	end
	thin("WallLeft", -0.3, H / 2, 0.6, H)
	thin("WallRight", W + 0.3, H / 2, 0.6, H)
	thin("RackShelf", W / 2, H + 0.2, W, 0.4)
	bar("OuterLeft", -T - 0.4, middle, 0.8, tall + 1.6, FRAME)
	bar("OuterRight", W + T + 0.4, middle, 0.8, tall + 1.6, FRAME)
	bar("Top", W / 2, top + 0.4, W + T * 2, 0.8, FRAME)
	bar("Bottom", W / 2, bottom - 0.4, W + T * 2, 0.8, FRAME)
	-- Glowing strips at the back of the tubes the balls ride up
	for _, x in { -T / 2 - 0.3, W + T / 2 + 0.3 } do
		part(folder, "Tube", Vector3.new(0.5, H, 0.2), at * CFrame.new(x, H / 2, -1.6), TUBE, Enum.Material.Neon)
	end
	-- The line rocks must not cross
	local lineY = (Sim.FLOOR + (Sim.ROWS - 1) * Sim.CELL) * Layout.SCALE
	for i = 0, 6 do
		part(folder, "Line", Vector3.new(2.4, 0.35, 0.2), at * CFrame.new(i * 4 + 2, lineY, -1.3), CORAL, Enum.Material.Neon)
	end

	-- The launcher
	local mouth = part(folder, "Launcher", Vector3.new(1.6, 4.6, 4.6), at * CFrame.new(W / 2, H - 0.7, -0.4) * CFrame.Angles(0, 0, math.pi / 2), CORAL)
	mouth.Shape = Enum.PartType.Cylinder
	local lip = part(folder, "LauncherLip", Vector3.new(0.7, 5.4, 5.4), at * CFrame.new(W / 2, H - 1.7, -0.4) * CFrame.Angles(0, 0, math.pi / 2), GOLD)
	lip.Shape = Enum.PartType.Cylinder

	-- Pedestal, standing pad and name sign
	part(folder, "Pedestal", Vector3.new(W + T * 2 - 4, Layout.BASE_HEIGHT + bottom - 0.8, 5),
		at * CFrame.new(W / 2, (bottom - 0.8 - Layout.BASE_HEIGHT) / 2, -0.5), Color3.fromRGB(70, 54, 150))
	local pad = (at * CFrame.new(W / 2, -Layout.BASE_HEIGHT, 14)).Position
	disc(folder, "Pad", 7, 0.6, pad + Vector3.new(0, 0.6, 0), GOLD)
	disc(folder, "PadTop", 6, 0.7, pad + Vector3.new(0, 0.7, 0), Color3.fromRGB(94, 72, 190))
	local signPart = part(folder, "Sign", Vector3.new(24, 3.8, 0.6), at * CFrame.new(W / 2, (bottom - 0.8 - Layout.BASE_HEIGHT) / 2, 2.3), CORAL)
	local sign = text(surface(signPart, Enum.NormalId.Back), {
		Size = UDim2.fromScale(0.92, 0.8),
		Position = UDim2.fromScale(0.04, 0.1),
		Text = "Free board",
	})
	folder.Parent = world
	boards[slot] = { sign = sign }
end

function WorldBuilder.setOwner(slot: number, name: string?)
	local board = boards[slot]
	if board then
		board.sign.Text = name or "Free board"
	end
end

function WorldBuilder.setLeaderboard(index: number, title: string, body: string)
	for i, chart in charts do
		-- Both charts are on both sides of the plaza sign.
		if (i - 1) % 2 + 1 == index then
			chart.title.Text = title
			chart.body.Text = body
		end
	end
end

local function buildSky()
	Lighting.ClockTime = 0
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(150, 140, 185)
	Lighting.OutdoorAmbient = Color3.fromRGB(165, 150, 205)
	Lighting.ExposureCompensation = 0.15
	Lighting.GlobalShadows = false
	local sky = Instance.new("Sky")
	sky.StarCount = 5000
	sky.Parent = Lighting
	local air = Instance.new("Atmosphere")
	air.Density = 0.2
	air.Color = Color3.fromRGB(150, 120, 230)
	air.Decay = Color3.fromRGB(70, 50, 140)
	air.Parent = Lighting
end

local function buildPlaza()
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end
	local floor = Vector3.new(0, Layout.FLOOR_Y, 0)
	disc(world, "Ground", 520, 6, floor, Color3.fromRGB(58, 44, 120))
	disc(world, "Ring", 96, 0.3, floor + Vector3.new(0, 0.1, 0), Color3.fromRGB(110, 86, 210))
	disc(world, "Plaza", 92, 0.4, floor + Vector3.new(0, 0.2, 0), Color3.fromRGB(78, 60, 158))
	disc(world, "Middle", 26, 0.6, floor + Vector3.new(0, 0.5, 0), GOLD)
	disc(world, "MiddleTop", 24.5, 0.8, floor + Vector3.new(0, 0.6, 0), Color3.fromRGB(94, 72, 190))

	-- Crystals between the boards
	local rng = Random.new(7)
	for i = 1, Layout.RING_SIZE do
		local angle = (i - 0.5) / Layout.RING_SIZE * math.pi * 2
		local spot = Vector3.new(math.sin(angle), 0, math.cos(angle)) * (Layout.RING_RADIUS + 4)
		local color = Color3.fromHSV(i / Layout.RING_SIZE, 0.45, 1)
		for j = 1, 3 do
			local tall = rng:NextNumber(5, 13)
			local lean = CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, 3), rng:NextNumber(-0.35, 0.35))
			part(world, "Crystal", Vector3.new(2.4, tall, 2.4),
				CFrame.new(spot + Vector3.new((j - 2) * 3, tall / 2 - 1, rng:NextNumber(-2, 2))) * lean, color, Enum.Material.Neon).Transparency = 0.25
		end
	end

	-- Leaderboards in the middle, readable from both sides
	local slab = part(world, "Leaderboards", Vector3.new(34, 18, 1.5), CFrame.new(0, 11, 0), NIGHT)
	part(world, "LeaderboardsTop", Vector3.new(35, 1, 2.2), CFrame.new(0, 20.4, 0), FRAME)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = surface(slab, face)
		for column = 0, 1 do
			local title = text(gui, {
				Size = UDim2.fromScale(0.46, 0.13),
				Position = UDim2.fromScale(0.02 + column * 0.5, 0.03),
				TextColor3 = GOLD,
				Text = "",
			})
			local body = text(gui, {
				Size = UDim2.fromScale(0.46, 0.8),
				Position = UDim2.fromScale(0.02 + column * 0.5, 0.17),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				Text = "",
			})
			local limit = Instance.new("UITextSizeConstraint")
			limit.MaxTextSize = 34
			limit.Parent = body
			table.insert(charts, { title = title, body = body })
		end
	end

	for _, old in Workspace:GetChildren() do
		if old:IsA("SpawnLocation") then
			old:Destroy()
		end
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Anchored = true
	spawn.Size = Vector3.new(12, 1, 12)
	spawn.Position = floor + Vector3.new(0, 0.4, 16)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = world
end

function WorldBuilder.build()
	buildSky()
	buildPlaza()
	for slot = 1, Layout.RING_SIZE do
		WorldBuilder.ensureBoard(slot)
	end
	world.Parent = Workspace
end

return WorldBuilder
