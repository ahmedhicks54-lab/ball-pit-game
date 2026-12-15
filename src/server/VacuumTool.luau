--!strict
-- Gives every character a simple vacuum tool and equips it. The client
-- (VacuumController) decides what it does; this only builds the model.

local Players = game:GetService("Players")

local VacuumTool = {}

local function buildTool(): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Vacuum"
	tool.ToolTip = "Hold to vacuum balls"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	-- Hold it by the back end; the nozzle (-Z) points forward.
	tool.Grip = CFrame.new(0, 0, 0.6)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(1, 1, 2.4)
	handle.Color = Color3.fromRGB(90, 150, 255)
	handle.Material = Enum.Material.SmoothPlastic
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool

	local nozzle = Instance.new("Part")
	nozzle.Name = "Nozzle"
	nozzle.Shape = Enum.PartType.Cylinder
	nozzle.Size = Vector3.new(2.2, 0.7, 0.7)
	nozzle.Color = Color3.fromRGB(60, 60, 70)
	nozzle.Material = Enum.Material.SmoothPlastic
	nozzle.CanCollide = false
	nozzle.Massless = true
	-- Cylinders run along X; turn it to run along the handle (-Z).
	nozzle.CFrame = handle.CFrame * CFrame.new(0, -0.2, -2.1) * CFrame.Angles(0, math.rad(90), 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = nozzle
	weld.Parent = nozzle
	nozzle.Parent = tool

	return tool
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	local backpack = player:WaitForChild("Backpack", 10)
	if not backpack then
		return
	end
	local tool = buildTool()
	tool.Parent = backpack
	task.defer(function()
		if humanoid.Parent and tool.Parent then
			humanoid:EquipTool(tool)
		end
	end)
end

function VacuumTool.start()
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		if player.Character then
			task.spawn(onCharacterAdded, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
end

return VacuumTool
