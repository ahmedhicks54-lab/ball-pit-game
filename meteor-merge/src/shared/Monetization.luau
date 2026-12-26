--!strict
--[[
	Monetization: everything sold for Robux.

	TO DO (you): publish the game, then on create.roblox.com open the
	experience > Monetization and create the items below. Copy each ID here.
	While an ID is 0 that item says "Soon" in the live game and can't be bought.

	In Studio, items with no ID yet can be "bought" for free so you can try the
	whole flow (STUDIO_FREE_PRODUCTS).

	Everything here can also be earned by playing: power-ups drop from chests.
]]

local Monetization = {}

-- Passes (bought once). Suggested prices are only a starting point.
Monetization.DOUBLE_COINS_PASS_ID = 0 -- 2x coins for ever, about R$ 199
Monetization.HYPER_SPEED_PASS_ID = 0 -- 3x speed button, about R$ 149

export type Product = { key: string, id: number, name: string, suggested: number, gives: { [string]: number } }

-- Developer products (can be bought again and again).
Monetization.Products = {
	{ key = "bomb1", id = 0, name = "1 Star Bomb", suggested = 19, gives = { bomb = 1 } },
	{ key = "bomb5", id = 0, name = "5 Star Bombs", suggested = 75, gives = { bomb = 5 } },
	{ key = "press1", id = 0, name = "1 Gravity Press", suggested = 19, gives = { press = 1 } },
	{ key = "press5", id = 0, name = "5 Gravity Presses", suggested = 75, gives = { press = 5 } },
	{ key = "fuse1", id = 0, name = "1 Fusion", suggested = 25, gives = { fuse = 1 } },
	{ key = "fuse5", id = 0, name = "5 Fusions", suggested = 99, gives = { fuse = 5 } },
	{ key = "gold1", id = 0, name = "1 Gold Vein", suggested = 15, gives = { gold = 1 } },
	{ key = "gold5", id = 0, name = "5 Gold Veins", suggested = 59, gives = { gold = 5 } },
	{ key = "pack", id = 0, name = "Mega Pack: 5 of each", suggested = 249, gives = { bomb = 5, press = 5, fuse = 5, gold = 5 } },
} :: { Product }

Monetization.STUDIO_FREE_PRODUCTS = true -- Studio only
Monetization.STUDIO_GIVE_PASSES = false -- Studio only: try both passes

-- Player attributes the server sets when you own a pass.
Monetization.DOUBLE_ATTRIBUTE = "DoubleCoins"
Monetization.HYPER_ATTRIBUTE = "HyperSpeed"

function Monetization.byKey(key: string): Product?
	for _, product in Monetization.Products do
		if product.key == key then
			return product
		end
	end
	return nil
end

function Monetization.byId(id: number): Product?
	for _, product in Monetization.Products do
		if product.id ~= 0 and product.id == id then
			return product
		end
	end
	return nil
end

return Monetization
