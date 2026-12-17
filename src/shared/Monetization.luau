--!strict
--[[
	Monetization: your creator items, sold for Robux as game passes.

	TO DO (you): create the two game passes on Roblox, then paste their IDs
	below. Until an ID is filled in, that button says "Coming soon" and
	nothing can be bought.

	  1. Publish the game (File > Publish to Roblox).
	  2. Go to create.roblox.com > Creations > this experience > Monetization
	     > Passes > Create a Pass.
	  3. Make "Heavenly Vacuum" and "Infinite Bag", set each one On Sale with
	     a price, and copy each pass's ID (the number in its URL).
	  4. Paste the IDs here, rebuild, and test.
]]

local Monetization = {}

Monetization.HEAVENLY_VACUUM_PASS_ID = 0 -- TODO: paste the Heavenly Vacuum game pass ID
Monetization.INFINITE_BAG_PASS_ID = 0 -- TODO: paste the Infinite Bag game pass ID
Monetization.GOLDEN_PIT_PASS_ID = 0 -- TODO: paste the Infinite Golden Ball Pit game pass ID

-- In Studio only: set true to try both items without buying them.
Monetization.STUDIO_GIVE_ALL = false

-- Player attributes the server sets when you own an item.
Monetization.HEAVENLY_ATTRIBUTE = "HeavenlyVacuum"
Monetization.INFINITE_ATTRIBUTE = "InfiniteBag"
Monetization.GOLDEN_ATTRIBUTE = "GoldenPit"

return Monetization
