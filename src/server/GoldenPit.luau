--!strict
--[[
	GoldenPit: the golden doors and the Infinite Golden Ball Pit room.

	Walking up to a golden door (every level after level 1) and pressing
	"Enter":
	  * if you own the Infinite Golden Ball Pit game pass, you are taken to
	    the golden room;
	  * otherwise you are asked to buy it (once its ID is filled in, see
	    Shared/Monetization).
	The room's exit door takes you back to the level you came from.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)
local Monetization = require(ReplicatedStorage.Shared.Monetization)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent

local GoldenPit = {}

local function teleport(player: Player, target: CFrame)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not root then
		return
	end
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(target)
end

local function enter(player: Player, fromLevel: number)
	if player:GetAttribute(Monetization.GOLDEN_ATTRIBUTE) == true then
		player:SetAttribute("GoldenReturnLevel", fromLevel)
		local golden = Layout.Golden
		local stand = Vector3.new(golden.startX + 5, 3.5, 0)
		teleport(player, CFrame.lookAt(stand, stand + Vector3.new(1, 0, 0)))
	elseif Monetization.GOLDEN_PIT_PASS_ID ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, Monetization.GOLDEN_PIT_PASS_ID)
	else
		Notify:FireClient(player, "Message", "The Infinite Golden Ball Pit is coming soon!")
	end
end

local function leave(player: Player)
	local level = player:GetAttribute("GoldenReturnLevel")
	local index = if typeof(level) == "number" then math.clamp(level, 1, Balance.LEVEL_COUNT) else 1
	local segment = Layout.Segments[index]
	local stand = Vector3.new(segment.pitEndX + Layout.EXIT_LENGTH / 2, 3.5, Layout.FLOOR_MAX_Z - 4)
	teleport(player, CFrame.lookAt(stand, stand + Vector3.new(1, 0, 0)))
end

function GoldenPit.start()
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		if prompt.Name == "GoldenDoorPrompt" then
			local parent = prompt.Parent
			local level = parent and parent:GetAttribute("Level")
			enter(player, if typeof(level) == "number" then level else 2)
		elseif prompt.Name == "GoldenExitPrompt" then
			leave(player)
		end
	end)
	-- Bought the pass at the door: go straight in.
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
		if purchased and passId ~= 0 and passId == Monetization.GOLDEN_PIT_PASS_ID then
			task.wait(0.2)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local level = if root then Layout.levelAtX(root.Position.X) else 2
			enter(player, math.clamp(level, 1, Balance.LEVEL_COUNT))
		end
	end)
end

return GoldenPit
