--!strict
--[[
	VacuumController: hold the vacuum (click / tap and hold) to pull nearby
	balls toward you. Balls that reach the nozzle are swallowed and reported to
	the server in small batches.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local Layout = require(ReplicatedStorage.Shared.Layout)
local ClientState = require(script.Parent.ClientState)
local BallManager = require(script.Parent.BallManager)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Collect = Remotes:WaitForChild("Collect") :: RemoteEvent

local FLUSH_INTERVAL = 0.15
local MAX_BATCH = 120

local VacuumController = {}

local bagFullEvent = Instance.new("BindableEvent")
VacuumController.BagFull = bagFullEvent.Event -- the HUD shows a hint
local suckedEvent = Instance.new("BindableEvent")
-- (from: Vector3, color: Color3) for each swallowed ball; VacuumVisuals
-- shows it flying into the glass chamber and filling the bag.
VacuumController.Sucked = suckedEvent.Event

local player = Players.LocalPlayer
local active = false
local loopSound: Sound? = nil
local tokens = 0
local lastBagFullHint = 0

type Batch = { generation: number, ids: { number } }
local batches: { [number]: Batch } = {} -- level -> batch

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include
overlap.FilterDescendantsInstances = { BallManager.Folder }
overlap.MaxParts = 250

local function setActive(on: boolean)
	if active == on then
		return
	end
	active = on
	if on then
		loopSound = Sounds.loop("VacuumLoop")
	elseif loopSound then
		loopSound:Destroy()
		loopSound = nil
	end
end

-- On phones and tablets a tap on the 3D world is often eaten by the camera
-- or the thumbstick, so Tool.Activated is unreliable there. Touch players get
-- an on-screen button instead that switches the vacuum on and off.
local touchOn = false
local touchButton: TextButton? = nil

local function refreshTouchButton()
	local button = touchButton
	if not button then
		return
	end
	button.Text = if touchOn then "STOP" else "VACUUM"
	button.BackgroundColor3 = if touchOn then Color3.fromRGB(235, 70, 80) else Color3.fromRGB(60, 190, 110)
end

local function setTouch(on: boolean)
	touchOn = on
	setActive(on)
	refreshTouchButton()
	if on then
		-- Make sure the vacuum is in your hands.
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local backpack = player:FindFirstChild("Backpack")
		local tool = backpack and backpack:FindFirstChild("Vacuum")
		if humanoid and tool and tool:IsA("Tool") then
			humanoid:EquipTool(tool)
		end
	end
end

local function buildTouchButton()
	if touchButton or not UserInputService.TouchEnabled then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "VacuumTouch"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	local button = Instance.new("TextButton")
	button.Name = "VacuumButton"
	button.AnchorPoint = Vector2.new(1, 1)
	-- Sits just above Roblox's jump button.
	button.Position = UDim2.new(1, -24, 1, -175)
	button.Size = UDim2.fromOffset(96, 96)
	button.Font = Enum.Font.FredokaOne
	button.TextScaled = true
	button.TextColor3 = Color3.new(1, 1, 1)
	button.AutoButtonColor = true
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.new(1, 1, 1)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = button
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = button
	button.Activated:Connect(function()
		setTouch(not touchOn)
	end)
	button.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	touchButton = button
	refreshTouchButton()
end

local function hookTool(tool: Tool)
	tool.Activated:Connect(function()
		setActive(true)
	end)
	tool.Deactivated:Connect(function()
		-- A screen tap ends straight away; don't let it cancel the touch button.
		if not touchOn then
			setActive(false)
		end
	end)
	tool.Unequipped:Connect(function()
		setActive(false)
		if touchOn then
			touchOn = false
			refreshTouchButton()
		end
	end)
end

local function onCharacter(character: Model)
	setActive(false)
	touchOn = false
	refreshTouchButton()
	local function check(child: Instance)
		if child:IsA("Tool") and child.Name == "Vacuum" and not child:GetAttribute("Hooked") then
			child:SetAttribute("Hooked", true)
			hookTool(child)
		end
	end
	character.ChildAdded:Connect(check)
	for _, child in character:GetChildren() do
		check(child)
	end

	-- Make sure you start holding the vacuum (the server also tries).
	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		local backpack = player:WaitForChild("Backpack", 10)
		if not humanoid or not backpack then
			return
		end
		local tool = backpack:WaitForChild("Vacuum", 10)
		task.wait(0.5)
		if tool and tool:IsA("Tool") and tool.Parent == backpack and character.Parent then
			humanoid:EquipTool(tool)
		end
	end)
end

local function queue(level: number, id: number)
	local generation = BallManager.getGeneration(level)
	local batch = batches[level]
	if not batch or batch.generation ~= generation then
		if batch then
			-- Generation changed under us; send what we had first.
			local seq = ClientState.addPending(#batch.ids)
			Collect:FireServer(seq, level, batch.generation, batch.ids)
		end
		batch = { generation = generation, ids = {} }
		batches[level] = batch
	end
	local current = batch :: Batch
	table.insert(current.ids, id)
end

local function flush()
	for level, batch in batches do
		while #batch.ids > 0 do
			local chunk = {}
			for i = 1, math.min(MAX_BATCH, #batch.ids) do
				chunk[i] = batch.ids[i]
			end
			local rest = {}
			for i = #chunk + 1, #batch.ids do
				table.insert(rest, batch.ids[i])
			end
			batch.ids = rest
			local seq = ClientState.addPending(#chunk)
			Collect:FireServer(seq, level, batch.generation, chunk)
		end
		batches[level] = nil
	end
end

local function queuedCount(): number
	local total = 0
	for _, batch in batches do
		total += #batch.ids
	end
	return total
end

-- Where balls fly to: the tip of the vacuum's nozzle when you hold it,
-- otherwise a point in front of your chest.
local function nozzleTip(character: Model, root: BasePart): Vector3
	local tool = character:FindFirstChild("Vacuum")
	local handle = tool and tool:FindFirstChild("Handle")
	local tip = handle and handle:FindFirstChild("NozzleTip")
	if tip and tip:IsA("Attachment") then
		return tip.WorldPosition
	end
	local look = root.CFrame.LookVector
	return root.Position + Vector3.new(look.X, 0, look.Z).Unit * 2.5
end

-- Balls in the bag right now as far as this client knows, including ones
-- swallowed in the last moment that haven't been sent yet.
function VacuumController.bagEstimate(): number
	return ClientState.predictedBag() + queuedCount()
end

function VacuumController.isActive(): boolean
	return active
end

-- A ball on its way into the nozzle. It is out of physics (anchored, no
-- collisions) and flies on a smooth curve, so it can't snag on the cushion
-- or other balls and always arrives.
type Flight = {
	part: BasePart,
	from: Vector3,
	started: number,
	duration: number,
	lift: number,
}
local flights: { Flight } = {}
local lastTip = Vector3.zero
local lastPop = 0
local MAX_IN_FLIGHT = 160
local MIN_FLIGHT, MAX_FLIGHT = 0.16, 0.55
local POP_INTERVAL = 0.05 -- at most 20 pop sounds a second

local function arrive(flight: Flight)
	local part = flight.part
	local info = BallManager.capturedInfo(part)
	if info then
		suckedEvent:Fire(lastTip, part.Color)
		queue(info.level, info.id)
		local now = os.clock()
		if now - lastPop > POP_INTERVAL then
			lastPop = now
			Sounds.play("BallPop", 0.9 + math.random() * 0.3)
		end
	end
	BallManager.consume(part)
end

local function updateFlights(now: number)
	local index = 1
	while index <= #flights do
		local flight = flights[index]
		local p = math.min(1, (now - flight.started) / flight.duration)
		if p >= 1 then
			arrive(flight)
			table.remove(flights, index)
			continue
		end
		-- Starts gently, then whooshes in faster and faster like real
		-- suction. The lift arcs it up over the cushion wall.
		local eased = p * p * (2 - p) * 0.35 + p ^ 2.2 * 0.65
		local position = flight.from:Lerp(lastTip, eased) + Vector3.new(0, math.sin(p * math.pi) * flight.lift, 0)
		local part = flight.part
		part.CFrame = CFrame.new(position)
		local shrink = 1 - 0.45 * eased
		part.Size = Vector3.one * Balance.BALL_DIAMETER * shrink
		index += 1
	end
end

local function step(dt: number)
	local now = os.clock()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		lastTip = nozzleTip(character :: Model, root)
	end
	-- Balls already flying finish their trip even if you let go.
	updateFlights(now)

	local state = ClientState.state
	if not active or not state or not root then
		return
	end

	local vacuum = Balance.vacuumFor(state.vacuumTier, state.heavenlyVacuum)
	tokens = math.min(math.max(3, vacuum.suckRate * 0.25), tokens + dt * vacuum.suckRate)

	local bag = ClientState.predictedBag() + queuedCount() + #flights
	if bag >= state.bagCapacity then
		if #flights == 0 and now - lastBagFullHint > 2.5 then
			lastBagFullHint = now
			Sounds.play("BagFull")
			bagFullEvent:Fire()
		end
		return
	end
	if tokens < 1 or #flights >= MAX_IN_FLIGHT then
		return
	end

	local nozzle = lastTip
	local found = workspace:GetPartBoundsInRadius(nozzle, vacuum.range, overlap)

	-- Nearest balls first, and only as many as the bag has room for.
	type Candidate = { part: BasePart, distance: number }
	local candidates: { Candidate } = {}
	for _, part in found do
		if BallManager.getInfo(part) then
			table.insert(candidates, { part = part, distance = (nozzle - part.Position).Magnitude })
		end
	end
	table.sort(candidates, function(a: Candidate, b: Candidate): boolean
		return a.distance < b.distance
	end)

	for _, candidate in candidates do
		if tokens < 1 or bag >= state.bagCapacity or #flights >= MAX_IN_FLIGHT then
			break
		end
		local part = candidate.part
		if BallManager.capture(part) then
			tokens -= 1
			bag += 1
			local from = part.Position
			local flat = Vector3.new(nozzle.X - from.X, 0, nozzle.Z - from.Z).Magnitude
			table.insert(flights, {
				part = part,
				from = from,
				started = now,
				duration = math.clamp(candidate.distance / vacuum.pullSpeed, MIN_FLIGHT, MAX_FLIGHT),
				-- Low balls far away arc higher so they clear the cushion.
				lift = if from.Y < Layout.RIM_HEIGHT + 0.6 then math.clamp(flat * 0.25, 0.3, 2.5) else 0.2,
			})
		end
	end
end

function VacuumController.start()
	buildTouchButton()
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		onCharacter(player.Character)
	end
	RunService.Heartbeat:Connect(step)
	task.spawn(function()
		while true do
			task.wait(FLUSH_INTERVAL)
			flush()
		end
	end)
end

return VacuumController
