--!strict
--[[
	WorldView: the parts of the world that are different for each player.
	  * Red glass walls with a "37/100 balls" counter. A wall opens when the
	    pit before it is cleared.
	  * Big refill pipes on both sides of every pit you have moved past.
	  * Sets the conveyor belt speed locally so it always carries you smoothly.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)
local Types = require(ReplicatedStorage.Shared.Types)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local ClientState = require(script.Parent.ClientState)

local WALL_COLOR = Color3.fromRGB(255, 40, 60)
local PIPE_COLOR = Color3.fromRGB(205, 210, 218) -- polished chrome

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

local function buildPipes(level: number, animate: boolean)
	local segment = Layout.Segments[level]
	local model = Instance.new("Model")
	model.Name = "Pipes" .. level
	local radius = Layout.PIPE_RADIUS
	local parts = {}
	for _, x in Layout.pipeXs(segment) do
		for _, side in { -1, 1 } do
			local z = side * segment.pipeZ
			local mouthZ = side * segment.mouthZ
			local top = Layout.PIPE_HEIGHT
			-- Vertical pipe
			table.insert(parts, makePart({
				Name = "Riser",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(top, radius * 2, radius * 2),
				CFrame = CFrame.new(x, top / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
				Color = PIPE_COLOR,
				Material = Enum.Material.Metal,
				Parent = model,
			}))
			-- Elbow
			table.insert(parts, makePart({
				Name = "Elbow",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * radius * 2.1,
				Position = Vector3.new(x, top, z),
				Color = PIPE_COLOR,
				Material = Enum.Material.Metal,
				Parent = model,
			}))
			-- Horizontal pipe reaching over the rim
			local length = math.abs(z - mouthZ)
			table.insert(parts, makePart({
				Name = "Arm",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(length, radius * 2, radius * 2),
				CFrame = CFrame.new(x, top, (z + mouthZ) / 2) * CFrame.Angles(0, math.rad(90), 0),
				Color = PIPE_COLOR,
				Material = Enum.Material.Metal,
				Parent = model,
			}))
			-- Red mouth ring, matching the cushions
			table.insert(parts, makePart({
				Name = "Mouth",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.6, radius * 2.3, radius * 2.3),
				CFrame = CFrame.new(x, top, mouthZ) * CFrame.Angles(0, math.rad(90), 0),
				Color = Color3.fromRGB(200, 20, 34),
				Material = Enum.Material.SmoothPlastic,
				Parent = model,
			}))
			-- Black foot where the pipe meets the tiles
			table.insert(parts, makePart({
				Name = "Foot",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.5, radius * 2.6, radius * 2.6),
				CFrame = CFrame.new(x, 0.25, z) * CFrame.Angles(0, 0, math.rad(90)),
				Color = Color3.fromRGB(22, 22, 26),
				Material = Enum.Material.SmoothPlastic,
				Parent = model,
			}))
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
			if not pipes[level] then
				buildPipes(level, not firstTime)
			end
		elseif walls[level] then
			local pitSize = Balance.Levels[level].pitSize
			local collected = if level == state.unlockedLevel then state.frontierCollected else 0
			for _, label in walls[level].labels do
				label.Text = `{collected}/{pitSize} balls`
			end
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
	ClientState.Changed:Connect(refresh)
	if ClientState.state then
		refresh(ClientState.state, nil)
	end
	task.spawn(setupConveyors)
end

return WorldView
