--!strict
--[[
	Balance: every number that decides how the game progresses lives here.

	The idea in one paragraph
	-------------------------
	Every level has the same big pit with the same number of balls (each
	level in its own colour). What changes is the deposit multiplier: each
	level's pad pays 2x the last, so clearing a level pays 2x the last one.
	Upgrade prices are NOT typed in by hand: each upgrade is assigned to the
	level where you are meant to buy it, and its price is a fixed share of what
	clearing that level pays. That keeps prices, pit size and multipliers locked
	together: change FIRST_PIT_SIZE or MULTIPLIER_GROWTH and every price follows.

	In each level you are meant to buy two bag upgrades and one vacuum upgrade,
	costing 20% + 35% (bags) and 35% (vacuum) of that level's clear payout. That
	is 90% in total, so the next upgrade is always in reach while you clear the
	pit, and a little is left over.

	Because the pits don't grow, every upgrade makes you visibly faster: the
	first pit takes about 3 minutes and the last about 1. Run
	tools/BalanceReport.luau to see the full table.

	This module is pure Luau (no Roblox APIs), so it can be run outside Studio.
]]

local Balance = {}

-- Base coin value of one ball. All balls are worth the same.
Balance.BALL_VALUE = 1

-- Levels -------------------------------------------------------------------

Balance.LEVEL_COUNT = 7
-- Multiplies ball counts, bag sizes and vacuum speeds together, so pits look
-- full without changing how long anything takes. Prices follow too.
Balance.BALL_SCALE = 25
Balance.FIRST_PIT_SIZE = 100 * Balance.BALL_SCALE -- 2,500 balls
Balance.PIT_GROWTH = 1 -- every pit is the same size with the same ball count
Balance.MULTIPLIER_GROWTH = 2 -- each deposit pad pays this many times the last

-- Share of a level's first clear payout that each upgrade bought there costs.
Balance.BAG_PRICE_SHARE_FIRST = 0.20 -- first bag upgrade of a level
Balance.BAG_PRICE_SHARE_SECOND = 0.35 -- second bag upgrade of a level
Balance.VACUUM_PRICE_SHARE = 0.35 -- the vacuum upgrade of a level

-- Physical ball size (studs). A Roblox character is about 5 studs tall.
Balance.BALL_DIAMETER = 0.6

-- Each level's pit has its own ball colour (RGB). Add more if you add levels.
Balance.LEVEL_COLORS = {
	{ 255, 80, 90 }, -- 1 red
	{ 255, 150, 60 }, -- 2 orange
	{ 255, 215, 60 }, -- 3 yellow
	{ 120, 210, 70 }, -- 4 green
	{ 60, 170, 255 }, -- 5 blue
	{ 150, 100, 230 }, -- 6 purple
	{ 255, 120, 200 }, -- 7 pink
}

-- Upgrades ----------------------------------------------------------------

-- Vacuums: tier 1 is what you start with. suckRate and bag capacity below are
-- multiplied by BALL_SCALE. Tier N (N >= 2) is meant to be
-- bought during level N - 1.
--   suckRate: balls per second the nozzle can swallow
--   range: how far away (studs) balls start getting pulled in
--   pullSpeed: how fast pulled balls fly toward the nozzle (studs/second)
Balance.VACUUM_STATS = {
	{ name = "Dusty Mini", suckRate = 2.0, range = 8, pullSpeed = 22 },
	{ name = "Hand Vac", suckRate = 2.4, range = 9, pullSpeed = 25 },
	{ name = "Upright", suckRate = 2.9, range = 10, pullSpeed = 28 },
	{ name = "Canister", suckRate = 3.5, range = 11, pullSpeed = 31 },
	{ name = "Shop Vac", suckRate = 4.2, range = 12, pullSpeed = 34 },
	{ name = "Turbo Vac", suckRate = 5.0, range = 13, pullSpeed = 38 },
	{ name = "Cyclone 9000", suckRate = 6.0, range = 14, pullSpeed = 42 },
	{ name = "Black Hole", suckRate = 7.2, range = 16, pullSpeed = 46 },
}

-- Bags: tier 1 is what you start with. Tiers 2 and 3 are meant to be bought
-- during level 1, tiers 4 and 5 during level 2, and so on.
Balance.BAG_STATS = {
	{ name = "Paper Bag", capacity = 5 },
	{ name = "Lunch Sack", capacity = 5.75 },
	{ name = "Tote", capacity = 6.5 },
	{ name = "Backpack", capacity = 7.5 },
	{ name = "Duffel", capacity = 8.5 },
	{ name = "Laundry Bag", capacity = 9.75 },
	{ name = "Hiking Pack", capacity = 11.25 },
	{ name = "Big Sack", capacity = 13 },
	{ name = "Barrel Bag", capacity = 15 },
	{ name = "Giant Sack", capacity = 17 },
	{ name = "Tank Bag", capacity = 19.5 },
	{ name = "Silo Bag", capacity = 22.5 },
	{ name = "Mega Silo", capacity = 26 },
	{ name = "Pocket Dimension", capacity = 30 },
	{ name = "Bag of Holding", capacity = 35 },
}

-- Movement -------------------------------------------------------------------

Balance.CONVEYOR_SPEED = 40 -- studs/second; walking is 16

-- Derived values (do not edit below; change the knobs above) ---------------

export type LevelInfo = {
	index: number,
	pitSize: number,
	multiplier: number,
	clearPayout: number,
}

export type UpgradeInfo = {
	tier: number,
	name: string,
	price: number, -- 0 for tier 1
	boughtInLevel: number?, -- the level this upgrade is meant for
}

-- Rounds to a "nice" price: two significant figures (e.g. 2720 -> 2700).
local function nicePrice(value: number): number
	if value < 100 then
		return math.max(1, math.floor(value / 5 + 0.5) * 5)
	end
	local magnitude = 10 ^ (math.floor(math.log10(value)) - 1)
	return math.floor(value / magnitude + 0.5) * magnitude
end

local function roundTo5(value: number): number
	return math.floor(value / 5 + 0.5) * 5
end

Balance.Levels = {} :: { LevelInfo }
for index = 1, Balance.LEVEL_COUNT do
	local pitSize = roundTo5(Balance.FIRST_PIT_SIZE * Balance.PIT_GROWTH ^ (index - 1) / Balance.BALL_SCALE)
		* Balance.BALL_SCALE
	local multiplier = Balance.MULTIPLIER_GROWTH ^ (index - 1)
	table.insert(Balance.Levels, {
		index = index,
		pitSize = pitSize,
		multiplier = multiplier,
		clearPayout = pitSize * multiplier * Balance.BALL_VALUE,
	})
end

Balance.Vacuums = {} :: { UpgradeInfo & { suckRate: number, range: number, pullSpeed: number } }
for tier, stats in Balance.VACUUM_STATS do
	local level = if tier >= 2 then tier - 1 else nil
	local price = 0
	if level then
		local payoutLevel = math.min(level, Balance.LEVEL_COUNT)
		price = nicePrice(Balance.Levels[payoutLevel].clearPayout * Balance.VACUUM_PRICE_SHARE)
	end
	table.insert(Balance.Vacuums, {
		tier = tier,
		name = stats.name,
		price = price,
		boughtInLevel = level,
		suckRate = stats.suckRate * Balance.BALL_SCALE,
		range = stats.range,
		pullSpeed = stats.pullSpeed,
	})
end

Balance.Bags = {} :: { UpgradeInfo & { capacity: number } }
for tier, stats in Balance.BAG_STATS do
	local level = if tier >= 2 then tier // 2 else nil
	local price = 0
	if level then
		local share = if tier % 2 == 0 then Balance.BAG_PRICE_SHARE_FIRST else Balance.BAG_PRICE_SHARE_SECOND
		local payoutLevel = math.min(level, Balance.LEVEL_COUNT)
		price = nicePrice(Balance.Levels[payoutLevel].clearPayout * share)
	end
	table.insert(Balance.Bags, {
		tier = tier,
		name = stats.name,
		price = price,
		boughtInLevel = level,
		capacity = roundTo5(stats.capacity * Balance.BALL_SCALE),
	})
end

function Balance.getLevel(index: number): LevelInfo?
	return Balance.Levels[index]
end

function Balance.getVacuum(tier: number)
	return Balance.Vacuums[math.clamp(tier, 1, #Balance.Vacuums)]
end

function Balance.getBag(tier: number)
	return Balance.Bags[math.clamp(tier, 1, #Balance.Bags)]
end

return Balance
