--!strict
--[[
	Monetization: everything sold for Robux.

	TO DO (you): publish the game, then on create.roblox.com open the
	experience > Monetization and create the items below. Copy each ID here.
	While an ID is 0 that item says "Soon" in the live game and can't be bought.

	In Studio, items with no ID yet can be "bought" for free so you can try the
	whole flow (STUDIO_FREE_PRODUCTS).

	Every power-up here can also be earned by playing. Only the revive can't.
]]

local Monetization = {}

-- Pass (bought once): twice the gifts from daily tasks and achievements, and a
-- golden launcher. Suggested price about R$ 199.
Monetization.VIP_PASS_ID = 0

export type Product = {
	key: string,
	id: number,
	name: string,
	suggested: number, -- Robux
	gives: { [string]: number },
	strongBalls: number?, -- balls as big as your biggest one
	revives: number?, -- brings a run that is over back to life
}

-- Developer products (can be bought again and again).
Monetization.Products = {
	{ key = "ball", id = 0, name = "Twin Planet", suggested = 49, gives = {}, strongBalls = 1 },
	{ key = "pack", id = 0, name = "Mega Pack", suggested = 249, gives = { bomb = 5, lift = 5, press = 5, sort = 5 } },
	{ key = "bomb1", id = 0, name = "1 Nova Bomb", suggested = 25, gives = { bomb = 1 } },
	{ key = "bomb5", id = 0, name = "5 Nova Bombs", suggested = 99, gives = { bomb = 5 } },
	{ key = "press1", id = 0, name = "1 Star Press", suggested = 19, gives = { press = 1 } },
	{ key = "press5", id = 0, name = "5 Star Presses", suggested = 75, gives = { press = 5 } },
	{ key = "lift1", id = 0, name = "1 Block Lift", suggested = 15, gives = { lift = 1 } },
	{ key = "lift5", id = 0, name = "5 Block Lifts", suggested = 59, gives = { lift = 5 } },
	{ key = "sort1", id = 0, name = "1 Orbit Sort", suggested = 15, gives = { sort = 1 } },
	{ key = "sort5", id = 0, name = "5 Orbit Sorts", suggested = 59, gives = { sort = 5 } },
	{ key = "revive", id = 0, name = "Revive", suggested = 39, gives = {}, revives = 1 },
} :: { Product }

Monetization.STUDIO_FREE_PRODUCTS = true -- Studio only
Monetization.STUDIO_GIVE_PASSES = false -- Studio only: try the pass

-- Player attribute the server sets when you own the pass.
Monetization.VIP_ATTRIBUTE = "VIP"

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
