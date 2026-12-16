--!strict
--[[
	VacuumTool: gives each player the vacuum for their tier (built by
	VacuumModel) and keeps it in their hands. When the player buys a vacuum
	the tool is rebuilt.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local VacuumModel = require(ReplicatedStorage.Shared.VacuumModel)

local VacuumTool = {}

local function currentTier(player: Player): number
	local tier = player:GetAttribute("VacuumTier")
	return if typeof(tier) == "number" then tier else 1
end

local function giveTool(player: Player, character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not humanoid or not backpack then
		return
	end
	local gold = player:GetAttribute(Monetization.HEAVENLY_ATTRIBUTE) == true
	-- The Heavenly Vacuum is the top model in gold.
	local tier = if gold then #Balance.Vacuums else currentTier(player)

	-- Swap out an older vacuum.
	for _, container in { character, backpack } do
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and child.Name == "Vacuum" then
				if child:GetAttribute("Tier") == tier and child:GetAttribute("Gold") == gold then
					return
				end
				child:Destroy()
			end
		end
	end

	local ok, built = pcall(VacuumModel.build, tier, gold)
	if not ok then
		warn(`[VacuumTool] building vacuum tier {tier} failed: {built}`)
		ok, built = pcall(VacuumModel.build, 1, false)
	end
	if not ok then
		warn(`[VacuumTool] building the starter vacuum failed too: {built}`)
		return
	end
	local tool = built :: Tool
	tool.Parent = backpack
	print(`[VacuumTool] gave {player.Name} the {tool.ToolTip}`)
	task.defer(function()
		if humanoid.Parent and tool.Parent == backpack then
			humanoid:EquipTool(tool)
		end
	end)
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	-- Roblox swaps in a fresh Backpack around spawning; give it a moment so
	-- the vacuum doesn't land in the old one that's about to be removed.
	task.wait(0.1)
	local backpack = player:WaitForChild("Backpack", 10)
	if humanoid and backpack and character.Parent then
		giveTool(player, character)
	end
end

-- Safety net: every couple of seconds make sure every living character has
-- a vacuum, in hand or in the backpack, and hand one out if not.
local function ensureEveryoneHasOne()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and character.Parent and humanoid and humanoid.Health > 0 then
			giveTool(player, character)
		end
	end
end

function VacuumTool.start()
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		for _, attribute in { "VacuumTier", Monetization.HEAVENLY_ATTRIBUTE } do
			player:GetAttributeChangedSignal(attribute):Connect(function()
				local character = player.Character
				if character and character.Parent then
					giveTool(player, character)
				end
			end)
		end
		if player.Character then
			task.spawn(onCharacterAdded, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	task.spawn(function()
		while true do
			task.wait(2)
			ensureEveryoneHasOne()
		end
	end)
end

return VacuumTool
