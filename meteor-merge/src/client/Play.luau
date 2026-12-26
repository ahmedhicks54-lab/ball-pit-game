--!strict
--[[
	Play: turns drags into shots and points the camera at your board.
	Drag anywhere to aim, let go to fire. Space or a gamepad's A button fires
	too; the gamepad stick or the A/D keys move the aim.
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
local Rules = require(Shared.Rules)
local Boards = require(script.Parent.Boards)
local BoardView = require(script.Parent.BoardView)
local ClientState = require(script.Parent.ClientState)
local Prism = require(script.Parent.Prism)
local Hud = require(script.Parent.Hud)
local Windows = require(script.Parent.Windows)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local FireRemote = Remotes:WaitForChild("Fire") :: RemoteEvent
local ActionRemote = Remotes:WaitForChild("Action") :: RemoteEvent

local S = Layout.SCALE
local FIELD_OF_VIEW = 30
local PITCH, YAW = 4, 5 -- degrees: see the board a little from above and the side
local DEEP_PITCH, DEEP_YAW = 13, -25 -- the whole box swings round to the other side while it holds deep blocks
local SWAY = 2.5 -- and keeps moving a little
local DOTS = 30 -- to the first block
local BOUNCE_DOTS = 22 -- and after it bounces off
local LOST_AFTER = 8 -- seconds to wait for the server before asking again

local Play = {}

local player = Players.LocalPlayer
local aiming: InputObject? = nil
local aim = 0
local stick = 0
local waited = 0
local shotsFired = 0
local dots: { Part } = {}
local target: BasePart? = nil -- the crosshair
local landing: BasePart? = nil -- and a small one where the bounce lands
local backdrop: BasePart? = nil
local dotsShown = 0
local lean = 0 -- 0 is straight, 1 is swung round for deep blocks
local sway = 0
local swayAt = 0
-- The colours behind the box: a dark night during the 3D event, so its gold glows
local SKY_TOP, SKY_LOW = Color3.fromRGB(255, 120, 130), Color3.fromRGB(84, 44, 190)
local EVENT_TOP, EVENT_LOW = Color3.fromRGB(96, 40, 110), Color3.fromRGB(30, 14, 74)
local skyGradient: UIGradient? = nil
local skyLean = 0
local hint: BillboardGui? = nil

-- Camera -----------------------------------------------------------------------------

local placeBackdrop: (Camera, number) -> ()

-- Puts the camera where the board lands exactly on the Hud's canvas.
local function frameBoard(view: BoardView.BoardView, dt: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local screen = camera.ViewportSize
	local inset = game:GetService("GuiService"):GetGuiInset()
	local area = Hud.canvas
	local pixels = area.Width / ((Layout.RIGHT - Layout.LEFT) * S) -- per stud
	if pixels <= 0 then
		return
	end
	local distance = screen.Y / 2 / (math.tan(math.rad(FIELD_OF_VIEW / 2)) * pixels)
	-- The board's middle, and how far it is from the middle of the screen
	local x, y = (Layout.LEFT + Layout.RIGHT) / 2 * S, (Layout.BOTTOM + Layout.TOP) / 2 * S
	local offX = ((area.Min.X + area.Max.X) / 2 + inset.X - screen.X / 2) / pixels
	local offY = ((area.Min.Y + area.Max.Y) / 2 + inset.Y - screen.Y / 2) / pixels
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = FIELD_OF_VIEW
	local deep = view:isDeep()
	lean += ((if deep then 1 else 0) - lean) * (1 - math.exp(-dt * 3.5))
	sway += ((if deep and not aiming then 1 else 0) - sway) * (1 - math.exp(-dt * 3))
	swayAt += dt * sway -- stands still under your finger
	view:setGolden(lean)
	if skyGradient and math.abs(lean - skyLean) > 0.002 then
		skyLean = lean
		skyGradient.Color = ColorSequence.new(SKY_TOP:Lerp(EVENT_TOP, lean), SKY_LOW:Lerp(EVENT_LOW, lean))
	end
	view:setDepth(Layout.FIELD_Z + (Layout.DEEP_Z - Layout.FIELD_Z) * lean)
	local yaw = YAW + (DEEP_YAW - YAW) * lean + math.sin(swayAt * 1.1) * SWAY * lean
	local tilt = CFrame.Angles(math.rad(-PITCH - (DEEP_PITCH - PITCH) * lean), 0, 0)
	tilt = CFrame.Angles(0, math.rad(-yaw), 0) * tilt
	camera.CFrame = view.home * CFrame.new(x, y, 0) * tilt * CFrame.new(-offX, offY, distance)
	placeBackdrop(camera, distance)
end

-- Only the box itself is on screen while you play: the plaza, its floor and the
-- other boards are hidden on this device, and a calm wall fills the picture.
local BOX = { Field = true, Wall = true, Rim = true, Joint = true, Trough = true, Door = true }
local plazaHidden = false

local function hidePiece(thing: Instance)
	local view = Boards.own
	local mine = view ~= nil and thing:FindFirstAncestor("Board" .. view.slot) ~= nil
	if thing:IsA("BasePart") then
		local keep = mine and BOX[thing.Name]
		thing.LocalTransparencyModifier = if plazaHidden and not keep then 1 else 0
	elseif thing:IsA("SurfaceGui") then
		local parent = thing.Parent
		thing.Enabled = not plazaHidden or (mine and parent ~= nil and parent.Name == "Field")
	end
end

local function hidePlaza(on: boolean)
	plazaHidden = on
	Boards.showOthers(not on)
	local world = Workspace:FindFirstChild("World")
	if world then
		for _, thing in world:GetDescendants() do
			hidePiece(thing)
		end
	end
end

local function setBackdrop(view: BoardView.BoardView, on: boolean)
	if on and not backdrop then
		local wall = Prism.part("Part", Vector3.new(100, 100, 1), Color3.fromRGB(64, 40, 160))
		wall.Name = "Backdrop"
		wall.Transparency = 1
		local surface = Instance.new("SurfaceGui")
		surface.Face = Enum.NormalId.Back
		surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		surface.PixelsPerStud = 3
		surface.LightInfluence = 0
		local paint = Instance.new("Frame")
		paint.Size = UDim2.fromScale(1, 1)
		paint.BorderSizePixel = 0
		paint.BackgroundColor3 = Color3.new(1, 1, 1)
		local gradient = Instance.new("UIGradient")
		gradient.Color = ColorSequence.new(SKY_TOP, SKY_LOW)
		gradient.Rotation = 90
		gradient.Parent = paint
		paint.Parent = surface
		surface.Parent = wall
		backdrop = wall
		skyGradient = gradient
	end
	if backdrop then
		backdrop.Parent = if on then view.folder else nil
	end
	hidePlaza(on)
end

-- The wall always faces the camera, so it fills the screen at every angle.
function placeBackdrop(camera: Camera, distance: number)
	local wall = backdrop
	if not wall then
		return
	end
	local far = distance + 45
	local tall = math.ceil(2 * far * math.tan(math.rad(FIELD_OF_VIEW / 2)) * 1.04)
	local wide = math.ceil(tall * camera.ViewportSize.X / camera.ViewportSize.Y)
	if wall.Size.X ~= wide or wall.Size.Y ~= tall then
		wall.Size = Vector3.new(wide, tall, 1)
	end
	wall.CFrame = camera.CFrame * CFrame.new(0, 0, -far)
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
	if Boards.own then
		setBackdrop(Boards.own, not walking)
	end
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
	if target then
		target.Transparency = 1
	end
	if landing then
		landing.Transparency = 1
	end
end

local function placeRing(view: BoardView.BoardView, ring: BasePart?, at: Vector3?, wide: number, color: Color3): BasePart?
	if not at then
		if ring then
			ring.Transparency = 1
		end
		return ring
	end
	local shown = ring
	if not shown then
		shown = Prism.cylinder(wide, 0.15, color, Enum.Material.Neon);
		(shown :: BasePart).Parent = view.folder
	end
	local disc = shown :: BasePart
	disc.Transparency = 0.45
	disc.CFrame = view.home * CFrame.new(at.X * S, at.Y * S, 0.8 - at.Z * S) * Prism.FACING
	return disc
end

local AIM_COLOR, BOUNCE_COLOR = Color3.fromRGB(255, 248, 230), Color3.fromRGB(255, 206, 70)
local shownFor: Types.Snapshot? = nil
local shownAim = 0

local function showDots(view: BoardView.BoardView)
	local snapshot = view.snapshot
	if not snapshot then
		return
	end
	-- The same aim at the same board looks the same, unless a giant star moves.
	local moving = false
	for _, rock in snapshot.rocks do
		moving = moving or rock.m ~= nil
	end
	if dotsShown > 0 and not moving and shownFor == snapshot and shownAim == aim then
		return
	end
	shownFor, shownAim = snapshot, aim
	local path, bounce = Sim.preview({
		balls = snapshot.balls,
		rocks = snapshot.rocks,
		seed = snapshot.seed,
		aim = aim,
		drop = snapshot.drop,
		bomb = snapshot.bomb > 0,
		phase = math.floor(view.phase),
		deep = snapshot.event > 0,
	}, DOTS, BOUNCE_DOTS, 6)
	for i = 1, DOTS + BOUNCE_DOTS do
		local second = i > DOTS
		local dot = dots[i]
		if not dot then
			dot = Prism.ball(if second then 0.42 else 0.55, if second then BOUNCE_COLOR else AIM_COLOR, Enum.Material.Neon) :: Part
			dot.Parent = view.folder
			dots[i] = dot
		end
		local point = if second then bounce[i - DOTS] else path[i]
		if point then
			dot.CFrame = view.home * CFrame.new(point.X * S, point.Y * S, -point.Z * S)
			-- The bounce fades out along the way
			dot.Transparency = if second then 0.1 + 0.6 * (i - DOTS) / BOUNCE_DOTS else 0.15
		else
			dot.Transparency = 1
		end
	end
	dotsShown = DOTS + BOUNCE_DOTS
	target = placeRing(view, target, path[#path], 2.2, AIM_COLOR)
	landing = placeRing(view, landing, bounce[#bounce], 1.3, BOUNCE_COLOR)
	view:pointLauncher(aim)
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
	local phase = math.floor(view.phase)
	FireRemote:FireServer(aim, snapshot.turn, phase)
	view:shoot(aim, phase)
	Hud.setDamage(0)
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
		frameBoard(view, dt)
	end
	-- Fast forward shows up when a shot takes long.
	Hud.setFast(view.volley ~= nil and (view.seconds > Rules.FAST_AFTER or view.speed > 1), view.speed > 1)
	-- If the server's answer got lost, ask for the board again.
	if view.volley and view.volley.done and not view.pending then
		waited += dt
		if waited > LOST_AFTER then
			waited = 0
			ActionRemote:FireServer("sync")
		end
	else
		waited = 0
	end
	local ready = canShoot()
	if not ready then
		hideDots()
		return
	end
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
	showDots(view)
end

local function addHint(view: BoardView.BoardView)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(17, 4)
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
	view.spark.CFrame = view.home * CFrame.new(Layout.BOARD_WIDTH / 2, Layout.BOARD_HEIGHT * 0.68, 2)
	gui.Parent = view.folder
	hint = gui
end

local function onOwnBoard()
	local view = Boards.own :: BoardView.BoardView
	local function showBoard()
		local snapshot = view.snapshot :: Types.Snapshot
		Hud.setBoard(snapshot)
		if snapshot.over and not Windows.isRescue then
			Sounds.play("Over")
		end
		Windows.setRescue(snapshot.over)
		Windows.setPrize(snapshot.prize)
	end
	view.onSettled = function(message: Types.BoardMessage)
		showBoard()
		if message.loot then
			Hud.showLoot(message.loot)
		end
		if message.cleared then
			Sounds.play("Clear")
			Hud.announce("BOARD CLEARED!")
		elseif message.deep then
			Sounds.play("Clear", 1.2)
			Hud.announce("3D EVENT!")
		end
	end
	view.onDamage = function(damage: number)
		local sum = 0
		for _, level in (view.snapshot :: Types.Snapshot).balls do
			sum += 2 ^ level
		end
		Hud.setDamage(damage, damage > sum * 12)
	end
	view.onMerge = Hud.showMerge
	-- Boards that change without a shot (power-ups, rewards, a new run)
	local shown: Types.Snapshot? = nil
	RunService.Heartbeat:Connect(function()
		if view.snapshot ~= shown and not view.volley then
			shown = view.snapshot
			showBoard()
		end
	end)
	local state = ClientState.state
	if state and state.best == 0 then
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
	Hud.onFast = function()
		local view = Boards.own
		if view and view.volley then
			view.speed = if view.speed > 1 then 1 else Rules.FAST_SPEED
		end
	end
	Boards.OwnReady:Connect(onOwnBoard)
	-- Boards that get built, or stream in, while you play
	Workspace:WaitForChild("World").DescendantAdded:Connect(function(thing)
		if plazaHidden then
			hidePiece(thing)
		end
	end)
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
