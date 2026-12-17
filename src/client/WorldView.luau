--!strict
--[[
	WorldView: the parts of the world that are different for each player.
	  * Red glass walls with a "37/100 balls" counter. A wall opens when the
	    pit before it is cleared.
	  * Cast-iron refill pipes on both sides of every pit you have moved past.
	  * Sets the conveyor belt speed locally so it always carries you smoothly.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)
local Types = require(ReplicatedStorage.Shared.Types)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local ClientState = require(script.Parent.ClientState)

local WALL_COLOR = Color3.fromRGB(255, 40, 60)

local WorldView = {}

local folder = Instance.new("Folder")
folder.Name = "MyWorld"
folder.Parent = workspace

type Wall = { part: Part, labels: { TextLabel } }

local walls: { [number]: Wall } = {}
local pipes: { [number]: Model } = {}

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

local function buildWall(level: number): Wall
	local segment = Layout.Segments[level]
	local floorWidth = Layout.FLOOR_MAX_Z - Layout.FLOOR_MIN_Z
	local part = makePart({
		Name = "GlassWall" .. level,
		Size = Vector3.new(Layout.WALL_THICKNESS, Layout.WALL_HEIGHT, floorWidth),
		Position = Vector3.new(segment.wallX, Layout.WALL_HEIGHT / 2, (Layout.FLOOR_MAX_Z + Layout.FLOOR_MIN_Z) / 2),
		Color = WALL_COLOR,
		Material = Enum.Material.Glass,
		Transparency = 0.55,
		Parent = folder,
	})
	local labels = {}
	-- Left faces the player walking toward it; Right faces the next level.
	for _, face in { Enum.NormalId.Left, Enum.NormalId.Right } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 20
		gui.LightInfluence = 0
		gui.AlwaysOnTop = false
		local label = Instance.new("TextLabel")
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.5, 0.42)
		label.Size = UDim2.fromScale(0.8, 0.22)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextStrokeTransparency = 0.4
		label.Parent = gui
		local hint = Instance.new("TextLabel")
		hint.AnchorPoint = Vector2.new(0.5, 0.5)
		hint.Position = UDim2.fromScale(0.5, 0.58)
		hint.Size = UDim2.fromScale(0.8, 0.08)
		hint.BackgroundTransparency = 1
		hint.Font = Enum.Font.FredokaOne
		hint.TextScaled = true
		hint.TextColor3 = Color3.new(1, 1, 1)
		hint.TextStrokeTransparency = 0.6
		hint.Text = `Clear the level {level} pit to open`
		hint.Parent = gui
		gui.Parent = part
		table.insert(labels, label)
	end
	return { part = part, labels = labels }
end

-- Cast-iron refill pipe, like the reference picture: a dark grey riser
-- on a flanged foot with a little cage of struts, bolted clamp rings, a
-- flanged elbow at the top and a short arm with a bell mouth over the pit.
type PipeLook = { iron: Color3, dark: Color3, rust: Color3, bolt: Color3, metal: Enum.Material, worn: Enum.Material }
local CAST_IRON: PipeLook = {
	iron = Color3.fromRGB(78, 80, 86),
	dark = Color3.fromRGB(52, 54, 58),
	rust = Color3.fromRGB(128, 82, 52),
	bolt = Color3.fromRGB(28, 28, 30),
	metal = Enum.Material.Metal,
	worn = Enum.Material.CorrodedMetal,
}
-- The golden room's pipes: the same shape in polished gold.
local GOLD_PIPE: PipeLook = {
	iron = Color3.fromRGB(255, 200, 40),
	dark = Color3.fromRGB(214, 150, 20),
	rust = Color3.fromRGB(255, 232, 120),
	bolt = Color3.fromRGB(150, 100, 10),
	metal = Enum.Material.Foil,
	worn = Enum.Material.Foil,
}

local UP = CFrame.Angles(0, 0, math.rad(90)) -- cylinder axis X -> Y
local ALONG_Z = CFrame.Angles(0, math.rad(90), 0) -- cylinder axis X -> Z

local function buildOnePipe(model: Model, parts: { BasePart }, x: number, z: number, mouthZ: number, look: PipeLook)
	local IRON, IRON_DARK, RUST, BOLT = look.iron, look.dark, look.rust, look.bolt
	local r = Layout.PIPE_RADIUS
	local top = Layout.PIPE_HEIGHT
	local function add(props: { [string]: any }): Part
		props.Parent = model
		local part = makePart(props)
		table.insert(parts, part)
		return part
	end
	local function ring(y: number, diameter: number, height: number, color: Color3, material: Enum.Material)
		add({
			Name = "Ring",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(height, diameter, diameter),
			CFrame = CFrame.new(x, y, z) * UP,
			Color = color,
			Material = material,
		})
	end
	-- Bolt lugs sticking out of a clamp ring on both sides.
	local function lugs(y: number, angle: number)
		for _, side in { -1, 1 } do
			local offset = CFrame.new(x, y, z) * CFrame.Angles(0, angle, 0) * CFrame.new(side * r * 1.25, 0, 0)
			add({ Name = "Lug", Size = Vector3.new(0.35, 0.3, 0.28), CFrame = offset, Color = IRON_DARK, Material = look.metal })
			add({
				Name = "Bolt",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * 0.26,
				CFrame = offset * CFrame.new(side * 0.2, 0, 0),
				Color = BOLT,
				Material = look.metal,
			})
		end
	end

	-- Riser
	add({
		Name = "Riser",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(top, r * 2, r * 2),
		CFrame = CFrame.new(x, top / 2, z) * UP,
		Color = IRON,
		Material = look.metal,
	})
	-- Foot: two flanges and a cage of struts
	ring(0.18, r * 2.7, 0.36, IRON_DARK, look.metal)
	ring(0.42, r * 2.75, 0.08, RUST, look.worn)
	for i = 0, 2 do
		local angle = math.rad(30 + i * 120)
		add({
			Name = "Strut",
			Size = Vector3.new(0.18, 1.5, 0.18),
			CFrame = CFrame.new(x, 1.2, z) * CFrame.Angles(0, angle, 0) * CFrame.new(r * 1.12, 0, 0),
			Color = RUST,
			Material = look.worn,
		})
	end
	-- Lower clamp
	ring(2.05, r * 2.45, 0.4, IRON_DARK, look.metal)
	ring(2.3, r * 2.5, 0.07, RUST, look.worn)
	lugs(2.05, math.rad(90))
	-- Upper joint: flange pair with clamp bolts
	ring(top - 2.6, r * 2.5, 0.3, IRON_DARK, look.metal)
	ring(top - 2.05, r * 2.5, 0.3, IRON_DARK, look.metal)
	lugs(top - 2.05, 0)
	-- Flange under the elbow with a worn rusty edge
	ring(top - 1.15, r * 2.7, 0.35, IRON_DARK, look.metal)
	ring(top - 0.95, r * 2.75, 0.07, RUST, look.worn)
	-- Elbow
	add({
		Name = "Elbow",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * r * 2.15,
		Position = Vector3.new(x, top, z),
		Color = IRON,
		Material = look.metal,
	})
	-- Arm over the cushion: flange pair near the elbow, a narrow neck and a
	-- flared mouth.
	local direction = if mouthZ > z then 1 else -1
	local length = math.abs(z - mouthZ)
	add({
		Name = "Arm",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(length, r * 1.7, r * 1.7),
		CFrame = CFrame.new(x, top, (z + mouthZ) / 2) * ALONG_Z,
		Color = IRON,
		Material = look.metal,
	})
	for i, offset in { 1.15, 1.45 } do
		add({
			Name = "ArmFlange",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.22, r * (2.5 - i * 0.1), r * (2.5 - i * 0.1)),
			CFrame = CFrame.new(x, top, z + direction * offset) * ALONG_Z,
			Color = if i == 1 then IRON_DARK else RUST,
			Material = if i == 1 then look.metal else look.worn,
		})
	end
	add({
		Name = "Bell",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.7, r * 2.3, r * 2.3),
		CFrame = CFrame.new(x, top, mouthZ - direction * 0.35) * ALONG_Z,
		Color = IRON,
		Material = look.metal,
	})
	add({
		Name = "Mouth",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.25, r * 2.6, r * 2.6),
		CFrame = CFrame.new(x, top, mouthZ) * ALONG_Z,
		Color = IRON_DARK,
		Material = look.metal,
	})
	add({
		Name = "MouthRust",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.06, r * 2.65, r * 2.65),
		CFrame = CFrame.new(x, top, mouthZ + direction * 0.13) * ALONG_Z,
		Color = RUST,
		Material = look.worn,
	})
end

local function buildPipes(level: number, animate: boolean)
	local segment = Layout.Segments[level]
	local look = if level == Balance.GOLDEN_LEVEL then GOLD_PIPE else CAST_IRON
	local model = Instance.new("Model")
	model.Name = "Pipes" .. level
	local parts: { BasePart } = {}
	for _, x in Layout.pipeXs(segment) do
		for _, side in { -1, 1 } do
			buildOnePipe(model, parts, x, side * segment.pipeZ, side * segment.mouthZ, look)
		end
	end
	model.Parent = folder
	pipes[level] = model

	if animate then
		-- Rise out of the floor.
		local drop = Layout.PIPE_HEIGHT + 3
		for _, part in parts do
			local target = part.CFrame
			part.CFrame = target - Vector3.new(0, drop, 0)
			TweenService:Create(part, TweenInfo.new(1.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				CFrame = target,
			}):Play()
		end
	end
end

-- Only show pipes near you: dozens of pits' worth would be a lot of parts.
local PIPE_SHOW_LEVELS = 2
local function cullPipes()
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local here = Layout.levelAtX(root.Position.X)
	for level, model in pipes do
		local near = math.abs(level - here) <= PIPE_SHOW_LEVELS
		local parent = if near then folder else nil
		if model.Parent ~= parent then
			model.Parent = parent
		end
	end
end

local function openWall(level: number, animate: boolean)
	local wall = walls[level]
	if not wall then
		return
	end
	walls[level] = nil
	if not animate then
		wall.part:Destroy()
		return
	end
	Sounds.play("WallOpen")
	wall.part.CanCollide = false
	local tween = TweenService:Create(wall.part, TweenInfo.new(2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Position = wall.part.Position - Vector3.new(0, Layout.WALL_HEIGHT + 1, 0),
		Transparency = 1,
	})
	tween.Completed:Once(function()
		wall.part:Destroy()
	end)
	tween:Play()
end

local function isPitDone(level: number, state: Types.PlayerState): boolean
	return level < state.unlockedLevel or (level == Balance.LEVEL_COUNT and state.completed)
end

local function refresh(state: Types.PlayerState, old: Types.PlayerState?)
	local firstTime = old == nil
	for level = 1, Balance.LEVEL_COUNT do
		local done = isPitDone(level, state)
		if done then
			if walls[level] then
				openWall(level, not firstTime)
			end
		elseif walls[level] then
			local goal = Balance.Levels[level].goal
			local collected = if level == state.unlockedLevel then state.frontierCollected else 0
			for _, label in walls[level].labels do
				label.Text = `{Balance.formatNumber(collected)}/{Balance.formatNumber(goal)} balls`
			end
		end
		-- Pits you can play in refill from their pipes.
		if level <= state.unlockedLevel and not pipes[level] then
			buildPipes(level, not firstTime)
		end
	end
end

local function setupConveyors()
	local world = workspace:WaitForChild("World")
	local function apply(part: Instance)
		if part:IsA("BasePart") then
			local direction = part:GetAttribute("ConveyorDirection")
			if typeof(direction) == "number" then
				part.AssemblyLinearVelocity = Vector3.new(Balance.CONVEYOR_SPEED * direction, 0, 0)
			end
		end
	end
	for _, descendant in world:GetDescendants() do
		apply(descendant)
	end
	world.DescendantAdded:Connect(apply)
end

function WorldView.start()
	for level = 1, Balance.LEVEL_COUNT do
		walls[level] = buildWall(level)
	end
	buildPipes(Balance.GOLDEN_LEVEL, false)
	ClientState.Changed:Connect(refresh)
	if ClientState.state then
		refresh(ClientState.state, nil)
	end
	task.spawn(setupConveyors)
	task.spawn(function()
		while true do
			task.wait(0.5)
			cullPipes()
		end
	end)
end

return WorldView
