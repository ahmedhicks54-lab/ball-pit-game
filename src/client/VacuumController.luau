--!strict
--[[
	VacuumController: hold the vacuum (click / tap and hold) to pull nearby
	balls toward you. Balls that reach the nozzle are swallowed and reported to
	the server in small batches.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local ClientState = require(script.Parent.ClientState)
local BallManager = require(script.Parent.BallManager)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Collect = Remotes:WaitForChild("Collect") :: RemoteEvent

local SUCK_DISTANCE = 3 -- balls closer than this to the nozzle get swallowed
local FLUSH_INTERVAL = 0.15
local MAX_BATCH = 120

local VacuumController = {}

local bagFullEvent = Instance.new("BindableEvent")
VacuumController.BagFull = bagFullEvent.Event -- the HUD shows a hint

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

local function hookTool(tool: Tool)
	tool.Activated:Connect(function()
		setActive(true)
	end)
	tool.Deactivated:Connect(function()
		setActive(false)
	end)
	tool.Unequipped:Connect(function()
		setActive(false)
	end)
end

local function onCharacter(character: Model)
	setActive(false)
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

local function step(dt: number)
	local state = ClientState.state
	if not active or not state then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end

	local vacuum = Balance.getVacuum(state.vacuumTier)
	tokens = math.min(math.max(2, vacuum.suckRate * 0.5), tokens + dt * vacuum.suckRate)

	local bag = ClientState.predictedBag() + queuedCount()
	if bag >= state.bagCapacity then
		local now = os.clock()
		if now - lastBagFullHint > 2.5 then
			lastBagFullHint = now
			Sounds.play("BagFull")
			bagFullEvent:Fire()
		end
		return
	end

	local look = root.CFrame.LookVector
	local nozzle = root.Position + Vector3.new(look.X, 0, look.Z).Unit * 2 - Vector3.new(0, 1.5, 0)
	local parts = workspace:GetPartBoundsInRadius(nozzle, vacuum.range, overlap)
	for _, part in parts do
		local info = BallManager.getInfo(part)
		if not info then
			continue
		end
		local offset = nozzle - part.Position
		local distance = offset.Magnitude
		if distance < SUCK_DISTANCE then
			if tokens >= 1 and bag < state.bagCapacity then
				tokens -= 1
				bag += 1
				BallManager.consume(part)
				queue(info.level, info.id)
				Sounds.play("BallPop", 0.9 + math.random() * 0.3)
			end
		else
			BallManager.release(part)
			local direction = offset / distance
			-- Pull harder the closer it gets, and lift low balls so they clear
			-- the pit rim when you vacuum from outside the pit.
			local speed = vacuum.pullSpeed * (0.5 + 0.5 * (1 - distance / vacuum.range))
			local lift = 4 + math.max(0, Layout.RIM_HEIGHT + 1 - part.Position.Y) * 4
			part.AssemblyLinearVelocity = direction * speed + Vector3.new(0, lift, 0)
		end
	end
end

function VacuumController.start()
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
