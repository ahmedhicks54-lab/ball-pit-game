--!strict
--[[
	Passes: checks who owns the creator items (game passes, IDs in
	Shared/Monetization) and marks them with player attributes, which
	GameService, VacuumTool and the client read. Also handles buying one
	in game.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Monetization = require(ReplicatedStorage.Shared.Monetization)
local Testing = require(script.Parent.Testing)

local Passes = {}

local PASSES = {
	{ id = Monetization.HEAVENLY_VACUUM_PASS_ID, attribute = Monetization.HEAVENLY_ATTRIBUTE },
	{ id = Monetization.INFINITE_BAG_PASS_ID, attribute = Monetization.INFINITE_ATTRIBUTE },
	{ id = Monetization.GOLDEN_PIT_PASS_ID, attribute = Monetization.GOLDEN_ATTRIBUTE },
}

local function owns(player: Player, passId: number): boolean
	if RunService:IsStudio() and Monetization.STUDIO_GIVE_ALL then
		return true
	end
	if Testing.TESTER_GETS_PASSES and Testing.isTester(player) then
		return true
	end
	if passId == 0 then
		return false
	end
	for attempt = 1, 3 do
		local ok, result = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, passId)
		if ok then
			return result == true
		end
		task.wait(attempt)
	end
	return false
end

local function check(player: Player)
	for _, pass in PASSES do
		if owns(player, pass.id) then
			player:SetAttribute(pass.attribute, true)
		end
	end
end

function Passes.start()
	Players.PlayerAdded:Connect(check)
	for _, player in Players:GetPlayers() do
		task.spawn(check, player)
	end
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
		if not purchased then
			return
		end
		for _, pass in PASSES do
			if pass.id ~= 0 and pass.id == passId then
				player:SetAttribute(pass.attribute, true)
			end
		end
	end)
end

return Passes
