--!strict
-- Purchases: opens Roblox's own buy prompts, and shows prices.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Monetization = require(ReplicatedStorage.Shared.Monetization)
local ActionRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Action") :: RemoteEvent

local Purchases = {}

local freeInStudio = RunService:IsStudio() and Monetization.STUDIO_FREE_PRODUCTS
local prices: { [number]: string } = {}

-- Calls back with the button text for something sold for Robux.
local function priceText(id: number, kind: Enum.InfoType, show: (string) -> ())
	if id == 0 then
		show(if freeInStudio and kind == Enum.InfoType.Product then "Free test" else "Soon")
		return
	end
	if prices[id] then
		show(prices[id])
		return
	end
	show("...")
	task.spawn(function()
		local ok, info = pcall(MarketplaceService.GetProductInfoAsync, MarketplaceService, id, kind)
		local price = ok and typeof(info) == "table" and (info :: any).PriceInRobux
		if price then
			prices[id] = `R$ {price}`
		end
		show(prices[id] or "Buy")
	end)
end

function Purchases.productPrice(product: Monetization.Product, show: (string) -> ())
	priceText(product.id, Enum.InfoType.Product, show)
end

function Purchases.passPrice(id: number, show: (string) -> ())
	priceText(id, Enum.InfoType.GamePass, show)
end

function Purchases.buyProduct(product: Monetization.Product)
	if product.id ~= 0 then
		MarketplaceService:PromptProductPurchase(Players.LocalPlayer, product.id)
	elseif freeInStudio then
		ActionRemote:FireServer("studioBuy", product.key)
	end
end

function Purchases.buyPass(id: number)
	if id ~= 0 then
		MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, id)
	end
end

return Purchases
