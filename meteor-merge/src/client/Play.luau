--!strict
--[[
	Play: turns drags into shots and points the camera at your board.
	Drag anywhere on the board to aim, let go to fire. Space or a gamepad's A
	button fires too; the gamepad stick or the A/D keys move the aim.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Sim = require(Shared.Sim)
local Layout = require(Shared.Layout)
local Sounds = require(Shared.Sounds)
local Types = require(Shared.Types)
local Format = require(Shared.Format)
local Boards = require(script.Parent.Boards)
local BoardView = require(script.Parent.BoardView)
local ClientState = require(script.Parent.ClientState)
local Hud = require(script.Parent.Hud)
local Windows = require(script.Parent.Windows)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local FireRemote = Remotes:WaitForChild("Fire") :: RemoteEvent
local ActionRemote = Remotes:WaitForChild("Action") :: RemoteEvent

local S = Layout.SCALE
local FIELD_OF_VIEW = 40
local DOTS = 26
local AUTO_PAUSE = 0.45

local Play = {}

local player = Players.LocalPlayer
local aiming: InputObject? = nil
local aim = 0
local stick = 0
local idleFor = 0
local shotsFired = 0
local dots: { Part } = {}
local dotsShown = 0
local hint: BillboardGui? = nil

-- Camera -----------------------------------------------------------------------------

-- Puts the camera where the whole board exactly fills the free part of the screen.
local function frameBoard(view: BoardView.BoardView)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local screen = camera.ViewportSize
	local inset = game:GetService("GuiService"):GetGuiInset()
	local area = Hud.boardArea
	local left, right = -Layout.TUBE - 1.2, Layout.BOARD_WIDTH + Layout.TUBE + 1.2
	local bottom, top = -Layout.GUTTER - 1.4, Layout.BOARD_HEIGHT + Layout.RACK + 1.4
	local pixels = math.min(area.Width / (right - left), area.Height / (top - bottom)) -- per stud
	if pixels <= 0 then
		return
	end
	local distance = screen.Y / 2 / (math.tan(math.rad(FIELD_OF_VIEW / 2)) * pixels)
	local centerX = (area.Min.X + area.Max.X) / 2 + inset.X
	local centerY = (area.Min.Y + area.Max.Y) / 2 + inset.Y
	local x = (left + right) / 2 + (screen.X / 2 - centerX) / pixels
	local y = (bottom + top) / 2 - (screen.Y / 2 - centerY) / pixels
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = FIELD_OF_VIEW
	camera.CFrame = view.home * CFrame.new(x, y, distance)
end

local function setControls(on: boolean)
	task.spawn(function()
		pcall(function()
			local scripts = player:WaitForChild("PlayerScripts")
			local module = require(scripts:WaitForChild("PlayerModule") :: ModuleScript) :: any
			local controls = module:GetControls()
			if on then
				controls:Enable()
			else
				controls:Disable()
			end
		end)
	end)
end

local function onWalk(walking: boolean)
	Boards.watching = walking
	setControls(walking)
	local camera = Workspace.CurrentCamera
	if walking and camera then
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = 70
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
			humanoid.WalkSpeed = 26
		end
	end
end

-- Aiming ------------------------------------------------------------------------------

local function hideDots()
	for i = 1, dotsShown do
		dots[i].Transparency = 1
	end
	dotsShown = 0
end

local function showDots(view: BoardView.BoardView)
	local snapshot = view.snapshot
	if not snapshot then
		return
	end
	local path = Sim.preview(snapshot.rocks, aim, DOTS, 7)
	for i = 1, DOTS do
		local dot = dots[i]
		if not dot then
			dot = Instance.new("Part")
			dot.Shape = Enum.PartType.Ball
			dot.Anchored = true
			dot.CanCollide = false
			dot.CanQuery = false
			dot.CanTouch = false
			dot.CastShadow = false
			dot.Material = Enum.Material.Neon
			dot.Color = Color3.fromRGB(255, 240, 190)
			dot.Parent = view.folder
			dots[i] = dot
		end
		local point = path[i]
		if point then
			dot.Size = Vector3.one * (if i == #path then 1.3 else 0.85 - i * 0.015)
			dot.CFrame = CFrame.new(Layout.toWorld(view.home, point.X, point.Y, 0))
			dot.Transparency = 0.15
		else
			dot.Transparency = 1
		end
	end
	dotsShown = DOTS
end

local function aimAt(view: BoardView.BoardView, screenPosition: Vector3)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local ray = camera:ScreenPointToRay(screenPosition.X, screenPosition.Y)
	local origin = view.home:PointToObjectSpace(ray.Origin)
	local direction = view.home:VectorToObjectSpace(ray.Direction)
	if math.abs(direction.Z) < 1e-4 then
		return
	end
	local hit = origin + direction * (-origin.Z / direction.Z)
	aim = Sim.aimFor(hit.X / S - Sim.LAUNCH_X, hit.Y / S - Sim.LAUNCH_Y)
end

local function canShoot(): BoardView.BoardView?
	local view = Boards.own
	if not view or Hud.walking or not view:idle() or Windows.isOpen() then
		return nil
	end
	local snapshot = view.snapshot :: Types.Snapshot
	return if snapshot.over then nil else view
end

local function fire()
	local view = canShoot()
	if not view then
		return
	end
	local snapshot = view.snapshot :: Types.Snapshot
	shotsFired += 1
	if hint and shotsFired >= 2 then
		hint:Destroy()
		hint = nil
	end
	FireRemote:FireServer(aim, snapshot.turn, Hud.speed)
	view:shoot(aim, Hud.speed)
	hideDots()
end

local function onBegan(input: InputObject, processed: boolean)
	if processed or Hud.walking then
		return
	end
	local kind = input.UserInputType
	if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
		local view = Boards.own
		if view and not aiming and not Windows.isOpen() then
			aiming = input
			aimAt(view, input.Position)
		end
	elseif input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
		fire()
	end
end

local function onChanged(input: InputObject)
	local view = Boards.own
	if input.KeyCode == Enum.KeyCode.Thumbstick1 then
		stick = if math.abs(input.Position.X) > 0.15 then input.Position.X else 0
	elseif aiming and view then
		if input == aiming or (input.UserInputType == Enum.UserInputType.MouseMovement and aiming.UserInputType == Enum.UserInputType.MouseButton1) then
			aimAt(view, input.Position)
		end
	end
end

local function onEnded(input: InputObject)
	if aiming == input then
		aiming = nil
		fire()
	end
end

-- Every frame ----------------------------------------------------------------------------

local function onFrame(dt: number)
	local view = Boards.own
	if not view then
		return
	end
	if not Hud.walking then
		frameBoard(view)
	end
	local ready = canShoot()
	if not ready then
		idleFor = 0
		hideDots()
		return
	end
	idleFor += dt
	local keys = stick
	if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then
		keys -= 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then
		keys += 1
	end
	if keys ~= 0 then
		aim = math.clamp(math.round(aim + keys * dt * 900), -Sim.AIM_STEPS, Sim.AIM_STEPS)
	end
	if Hud.auto and not aiming then
		if idleFor > AUTO_PAUSE then
			aim = math.random(-750, 750)
			fire()
		end
		return
	end
	showDots(view)
end

local function addHint(view: BoardView.BoardView)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(24, 5)
	gui.StudsOffsetWorldSpace = Vector3.zero
	gui.AlwaysOnTop = true
	gui.Adornee = view.spark
	gui.StudsOffset = Vector3.new(0, 0, 0)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = "Drag to aim, let go to fire!"
	label.Parent = gui
	view.spark.CFrame = view.home * CFrame.new(Layout.BOARD_WIDTH / 2, Layout.BOARD_HEIGHT * 0.55, 2)
	gui.Parent = view.folder
	hint = gui
end

local function onOwnBoard(view: BoardView.BoardView)
	local function showBoard()
		local snapshot = view.snapshot :: Types.Snapshot
		Hud.setBoard(snapshot)
		if snapshot.over and not Windows.isRescue then
			Sounds.play("Over")
		end
		Windows.setRescue(snapshot.over)
	end
	view.onSettled = function(message: Types.BoardMessage)
		ClientState.release(1)
		showBoard()
		if message.bigBall then
			Hud.toast(`New biggest ball: {Format.ball(message.bigBall)}!`, Color3.fromRGB(255, 205, 70))
		end
		if message.loot then
			Hud.showLoot(message.loot)
		end
		if message.cleared then
			Sounds.play("Clear")
			Hud.toast("BOARD CLEARED! Star ring!", Color3.fromRGB(255, 205, 70))
		end
	end
	view.onCombo = Hud.showCombo
	view.onMerge = Hud.showMerge
	view.onBreak = function()
		ClientState.release(0.12)
	end
	-- Boards that change without a shot (power-ups, upgrades, a new run)
	local shown: Types.Snapshot? = nil
	RunService.Heartbeat:Connect(function()
		if view.snapshot ~= shown and not view.volley then
			shown = view.snapshot
			showBoard()
		end
	end)
	local state = ClientState.state
	if state and state.best <= 3 then
		addHint(view)
	end
	onWalk(false)
end

function Play.start()
	Hud.onWalk = onWalk
	Hud.onUse = function(id: string)
		local view = Boards.own
		if not view or not view:idle() then
			Hud.toast("Wait for your balls to come back first")
			return
		end
		Sounds.play("Item")
		ActionRemote:FireServer("use", id)
	end
	Boards.OwnReady:Connect(onOwnBoard)
	UserInputService.InputBegan:Connect(onBegan)
	UserInputService.InputChanged:Connect(onChanged)
	UserInputService.InputEnded:Connect(onEnded)
	RunService:BindToRenderStep("MeteorMergePlay", Enum.RenderPriority.Camera.Value + 1, onFrame)
	player.CharacterAdded:Connect(function()
		if not Hud.walking then
			setControls(false)
		end
	end)
end

return Play
