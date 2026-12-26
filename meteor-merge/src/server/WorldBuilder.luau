--!strict
-- WorldBuilder: builds the plaza and the empty boards. Blocks, balls and effects
-- are drawn by each player's own device (client/BoardView).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Sim = require(ReplicatedStorage.Shared.Sim)
local Layout = require(ReplicatedStorage.Shared.Layout)

local NIGHT = Color3.fromRGB(44, 28, 96)
local FIELD_TOP = Color3.fromRGB(150, 118, 255)
local FIELD_LOW = Color3.fromRGB(98, 66, 226)
local RIM = Color3.fromRGB(255, 240, 222)
local RIM_SIDE = Color3.fromRGB(232, 190, 186)
local TROUGH = Color3.fromRGB(196, 170, 236)
local CORAL = Color3.fromRGB(255, 104, 92)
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

-- Points along a rounded line: straight to each corner, then round it.
-- Corners are { x, y, radius } in board units; radius 0 is an end.
local function rounded(corners: { { number } }): { Vector2 }
	local points = {}
	for i, corner in corners do
		local here = Vector2.new(corner[1], corner[2])
		if corner[3] == 0 then
			table.insert(points, here)
			continue
		end
		local before = Vector2.new(corners[i - 1][1], corners[i - 1][2])
		local after = Vector2.new(corners[i + 1][1], corners[i + 1][2])
		local from, to = here + (before - here).Unit * corner[3], here + (after - here).Unit * corner[3]
		for step = 0, 5 do
			-- A smooth bend from one side to the other
			local t = step / 5
			local a, b = from:Lerp(here, t), here:Lerp(to, t)
			table.insert(points, a:Lerp(b, t))
		end
	end
	return points
end

-- Builds a board the first time someone gets that slot.
function WorldBuilder.ensureBoard(slot: number)
	if boards[slot] then
		return
	end
	local at = Layout.slotCFrame(slot)
	local folder = Instance.new("Folder")
	folder.Name = "Board" .. slot
	local S, FIELD_Z = Layout.SCALE, Layout.FIELD_Z

	-- A wall that follows the points, with a fat glossy pipe along its top.
	local function rail(points: { Vector2 }, thick: number, low: number, high: number, pipe: number)
		for i = 1, #points - 1 do
			local a, b = points[i] * S, points[i + 1] * S
			local length = (b - a).Magnitude
			local middle = (a + b) / 2
			local along = at * CFrame.new(middle.X, middle.Y, 0) * CFrame.Angles(0, 0, math.atan2(b.Y - a.Y, b.X - a.X))
			part(folder, "Wall", Vector3.new(length + thick * 0.25, thick, high - low), along * CFrame.new(0, 0, (low + high) / 2), RIM_SIDE)
			part(folder, "Rim", Vector3.new(length, pipe, pipe), along * CFrame.new(0, 0, high), RIM).Shape = Enum.PartType.Cylinder
			part(folder, "Joint", Vector3.one * pipe, at * CFrame.new(b.X, b.Y, high), RIM).Shape = Enum.PartType.Ball
		end
		local first = points[1] * S
		part(folder, "Joint", Vector3.one * pipe, at * CFrame.new(first.X, first.Y, high), RIM).Shape = Enum.PartType.Ball
	end

	local W, H = Sim.WIDTH, Sim.HEIGHT
	local out = 0.35 -- the rim stands this far outside the playing field
	local slope = W * Sim.SLOPE
	-- The tray: up the left side from the door, round the top, and back along
	-- the sloping floor.
	rail(rounded({
		{ -out, 1.35, 0 }, { -out, H + out, 1.9 }, { W + out, H + out, 1.9 }, { W + out, slope - out, 1.7 }, { -0.9, -out - 0.08, 0 },
	}), 1.3, FIELD_Z, 1, 1.5)

	-- Behind the little door the left side is closed too, so nothing behind the
	-- box shows through.
	part(folder, "Wall", Vector3.new(1.3, (1.35 + out + 0.3) * S, -1.4 - FIELD_Z),
		at * CFrame.new(-out * S, (1.35 - out - 0.3) / 2 * S, (FIELD_Z - 1.4) / 2), RIM_SIDE)
	-- The back of the tray: a gradient on an invisible plate, so its corners are
	-- round. It ends where the sloping floor is highest.
	local function field(left: number, right: number, low: number, high: number, z: number): Frame
		local plate = part(folder, "Field", Vector3.new((right - left) * S, (high - low) * S, 0.2),
			at * CFrame.new((left + right) / 2 * S, (low + high) / 2 * S, z), NIGHT)
		plate.Transparency = 1
		local paint = Instance.new("Frame")
		paint.Size = UDim2.fromScale(1, 1)
		paint.BorderSizePixel = 0
		paint.BackgroundColor3 = FIELD_LOW
		paint.Parent = surface(plate, Enum.NormalId.Back)
		return paint
	end
	local back = field(-out, W + out, slope - out, H + out, FIELD_Z)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 100)
	corner.Parent = back
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(FIELD_TOP, FIELD_LOW)
	gradient.Rotation = 90
	gradient.Parent = back
	back.BackgroundColor3 = Color3.new(1, 1, 1)
	-- Below that, narrow strips follow the slope down to the door.
	local STRIPS = 6
	local wide = (W - 1 + out) / STRIPS
	for i = 0, STRIPS - 1 do
		local left = -out + i * wide
		field(left, left + wide, (left + 0.9) * Sim.SLOPE - out - 0.08, slope - out + 1.8, FIELD_Z - 0.15)
	end

	-- The ball tube: a trough with a rail on its outer side
	local X, Y, R = Layout.TUBE_X, Layout.TUBE_Y, Layout.TUBE_TURN
	local tube = rounded({ { X, -0.2, 0 }, { X, Y, R }, { Sim.LAUNCH_X, Y, 0 } })
	for i = 1, #tube - 1 do
		local a, b = tube[i] * S, tube[i + 1] * S
		local middle = (a + b) / 2
		part(folder, "Trough", Vector3.new((b - a).Magnitude + 0.7, 2.7, 0.4),
			at * CFrame.new(middle.X, middle.Y, -1.9) * CFrame.Angles(0, 0, math.atan2(b.Y - a.Y, b.X - a.X)), TROUGH)
	end
	local side = 0.78
	rail(rounded({
		{ -0.9, -out - 0.08, 0 }, { X - side, -out - 0.12, 0.6 }, { X - side, Y + side, R + 0.6 }, { Sim.LAUNCH_X - 0.6, Y + side, 0 },
	}), 0.8, -2, 0.5, 0.95)
	rail(rounded({
		{ X + side, 1.35, 0 }, { X + side, Y - side, 0.7 }, { Sim.LAUNCH_X - 0.6, Y - side, 0 },
	}), 0.5, -2, 0.2, 0.6)
	-- The little door the balls roll out of
	part(folder, "Door", Vector3.new(0.5, 2.4, 2), at * CFrame.new(-out * S, 0.75 * S, -0.6) * CFrame.Angles(0, 0, 0.35), CORAL)

	-- Pedestal, standing pad and name sign
	part(folder, "Pedestal", Vector3.new(16, Layout.BASE_HEIGHT - 1.4, 5),
		at * CFrame.new(W / 2 * S, -Layout.BASE_HEIGHT / 2 - 0.7, -1.5), Color3.fromRGB(92, 62, 178))
	local pad = (at * CFrame.new(W / 2 * S, -Layout.BASE_HEIGHT, 14)).Position
	disc(folder, "Pad", 7, 0.6, pad + Vector3.new(0, 0.6, 0), GOLD)
	disc(folder, "PadTop", 6, 0.7, pad + Vector3.new(0, 0.7, 0), Color3.fromRGB(94, 72, 190))
	local signPart = part(folder, "Sign", Vector3.new(18, 3, 0.6), at * CFrame.new(W / 2 * S, -3.9, 1.4), CORAL)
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
	part(world, "LeaderboardsTop", Vector3.new(35, 1, 2.2), CFrame.new(0, 20.4, 0), RIM)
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
