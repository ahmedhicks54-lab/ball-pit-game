--!strict
--[[
	Shop: passes and Robux purchases (IDs in Shared/Monetization).
	A purchase is only confirmed to Roblox once it is in the player's save, and
	each purchase ID is remembered, so nobody pays without getting the item and
	nobody gets it twice.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Monetization = require(ReplicatedStorage.Shared.Monetization)
local PlayerData = require(script.Parent.PlayerData)
local GameService = require(script.Parent.GameService)

local ActionRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Action") :: RemoteEvent

local MAX_RECEIPTS = 100

local Shop = {}

local PASSES = {
	{ id = Monetization.DOUBLE_COINS_PASS_ID, attribute = Monetization.DOUBLE_ATTRIBUTE },
	{ id = Monetization.HYPER_SPEED_PASS_ID, attribute = Monetization.HYPER_ATTRIBUTE },
}

local function owns(player: Player, passId: number): boolean
	if RunService:IsStudio() and Monetization.STUDIO_GIVE_PASSES then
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

local function checkPasses(player: Player)
	for _, pass in PASSES do
		if owns(player, pass.id) then
			player:SetAttribute(pass.attribute, true)
			GameService.refresh(player)
		end
	end
end

local function onReceipt(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local later = Enum.ProductPurchaseDecision.NotProcessedYet
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local product = Monetization.byId(receipt.ProductId)
	local profile = player and PlayerData.get(player)
	if not player or not product or not profile then
		return later -- Roblox asks again when they rejoin
	end
	local id = tostring(receipt.PurchaseId)
	local receipts = profile.data.receipts
	if not table.find(receipts, id) then
		if not GameService.give(player, product.gives) then
			return later
		end
		table.insert(receipts, id)
		while #receipts > MAX_RECEIPTS do
			table.remove(receipts, 1)
		end
	end
	if PlayerData.save(profile, false) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return later
end

function Shop.start()
	Players.PlayerAdded:Connect(checkPasses)
	for _, player in Players:GetPlayers() do
		task.spawn(checkPasses, player)
	end
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
		for _, pass in PASSES do
			if purchased and pass.id ~= 0 and pass.id == passId then
				player:SetAttribute(pass.attribute, true)
				GameService.refresh(player)
			end
		end
	end)
	MarketplaceService.ProcessReceipt = onReceipt

	-- Studio only: try products that don't have an ID yet, for free.
	if RunService:IsStudio() and Monetization.STUDIO_FREE_PRODUCTS then
		ActionRemote.OnServerEvent:Connect(function(player: Player, name: any, key: any)
			if name == "studioBuy" and typeof(key) == "string" then
				local product = Monetization.byKey(key)
				if product and product.id == 0 then
					GameService.give(player, product.gives)
				end
			end
		end)
	end
end

return Shop
