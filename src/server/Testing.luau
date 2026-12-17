--!strict
--[[
	Testing: perks for you (the game's owner) while you play-test.

	Who counts as a tester:
	  * anyone playing in Roblox Studio (only you can open your place there),
	  * the game's owner in a live server (the account that published it),
	  * any extra Roblox UserIds you add to TESTER_USER_IDS.
	Nobody else gets these perks.

	Turn everything off before launch by setting OWNER_COINS = 0 and
	TESTER_GETS_PASSES = false.
]]

local RunService = game:GetService("RunService")

local Testing = {}

-- Testers are topped up to this many coins every time they join (0 = off).
-- Spending works normally; you just get back up to this amount next join.
Testing.OWNER_COINS = 1_000_000

-- Testers own every creator item (Heavenly Vacuum, Infinite Bag and the
-- Infinite Golden Ball Pit) without buying them.
Testing.TESTER_GETS_PASSES = true

-- Extra testers by Roblox UserId, e.g. { 123456789 }.
Testing.TESTER_USER_IDS = {} :: { number }

function Testing.isTester(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	return table.find(Testing.TESTER_USER_IDS, player.UserId) ~= nil
end

return Testing
