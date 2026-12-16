--!strict
--[[
	Balance: every number that decides how the game progresses lives here.

	The idea in one paragraph
	-------------------------
	There are 100 levels. Each pit has a few more balls than the last
	(PIT_GROWTH_PER_LEVEL), and each level's deposit pad pays a bit more than
	the last (MULTIPLIER_GROWTH, rounded to friendly numbers). Upgrade prices
	are NOT typed in by hand: each upgrade is assigned to the level where you
	are meant to buy it, and its price is a fixed share of what clearing that
	level's pit pays. That keeps prices, pit sizes and multipliers locked
	together: change any knob and every price follows.

	In each level you are meant to buy two bag upgrades and one vacuum upgrade,
	costing 20% + 35% (bags) and 35% (vacuum) of that level's clear payout. That
	is 90% in total, so the next upgrade is always in reach while you clear the
	pit, and a little is left over.

	Vacuums and bags are generated tiers (one vacuum and two bags per level).
	They improve a few percent per tier, a little faster than pits grow, so you
	slowly get quicker. Run tools/BalanceReport.luau to see the full table.

	This module is pure Luau (no Roblox APIs), so it can be run outside Studio.
]]

local Balance = {}

-- Base coin value of one ball. All balls are worth the same.
Balance.BALL_VALUE = 1

-- Levels -------------------------------------------------------------------

Balance.LEVEL_COUNT = 100
Balance.FIRST_PIT_SIZE = 2500 -- balls in the level 1 pit
Balance.PIT_GROWTH_PER_LEVEL = 25 -- each pit has this many more balls than the last
Balance.MULTIPLIER_GROWTH = 1.15 -- each deposit pad pays about this many times the last

-- Share of a level's first clear payout that each upgrade bought there costs.
Balance.BAG_PRICE_SHARE_FIRST = 0.20 -- first bag upgrade of a level
Balance.BAG_PRICE_SHARE_SECOND = 0.35 -- second bag upgrade of a level
Balance.VACUUM_PRICE_SHARE = 0.35 -- the vacuum upgrade of a level

-- Physical ball size (studs). A Roblox character is about 5 studs tall.
Balance.BALL_DIAMETER = 0.6

-- Each level's balls are one colour. Hues step around the colour wheel by
-- the golden ratio, so neighbouring levels always look clearly different.
Balance.COLOR_SATURATION = 0.75
Balance.COLOR_VALUE = 1

-- Upgrades ----------------------------------------------------------------

-- Vacuum tier 1 is what you start with. Tier N (N >= 2) is meant to be bought
-- during level N - 1.
Balance.VACUUM_START_SUCK_RATE = 50 -- balls per second the nozzle swallows
Balance.VACUUM_SUCK_GROWTH = 1.02 -- per tier
Balance.VACUUM_START_RANGE = 8 -- studs; balls closer than this get pulled
Balance.VACUUM_MAX_RANGE = 20 -- range at the last tier
Balance.VACUUM_START_PULL_SPEED = 22 -- studs/second balls fly toward you
Balance.VACUUM_MAX_PULL_SPEED = 50
-- Like the bags, every vacuum is an "<adjective> Vacuum", climbing a
-- ladder of adjectives with I, II, III ... inside each one. Each adjective
-- has its own colour (see VacuumModel) and later ones get fancier shapes.
Balance.VACUUM_STEPS = {
	"Dusty",
	"Trusty",
	"Zippy",
	"Speedy",
	"Turbo",
	"Hyper",
	"Mighty",
	"Blazing",
	"Electric",
	"Frosty",
	"Toxic",
	"Royal",
	"Crystal",
	"Shadow",
	"Cosmic",
	"Galactic",
	"Celestial",
	"Mythic",
	"Legendary",
	"Godly",
}

-- Bag tier 1 is what you start with. Tiers 2 and 3 are meant to be bought
-- during level 1, tiers 4 and 5 during level 2, and so on.
Balance.BAG_START_CAPACITY = 125
Balance.BAG_GROWTH = 1.012 -- per tier (two tiers per level)
-- Every bag is a "<size> Vacuum Bag". The sizes are spread evenly over
-- the tiers with I, II, III ... inside each size, ending on Titanic.
Balance.BAG_SIZES = {
	"Tiny",
	"Small",
	"Medium",
	"Big",
	"Large",
	"Huge",
	"Giant",
	"Jumbo",
	"Massive",
	"Enormous",
	"Colossal",
	"Gigantic",
	"Mammoth",
	"Monstrous",
	"Immense",
	"Mighty",
	"Gargantuan",
	"Monumental",
	"Legendary",
	"Titanic",
}

-- Movement -------------------------------------------------------------------

Balance.CONVEYOR_SPEED = 60 -- studs/second; walking is 16

-- Derived values (do not edit below; change the knobs above) ---------------

export type LevelInfo = {
	index: number,
	pitSize: number,
	multiplier: number,
	clearPayout: number,
	hue: number, -- 0..1, the colour of this level's balls
}

export type VacuumInfo = {
	tier: number,
	name: string,
	price: number, -- 0 for tier 1
	boughtInLevel: number?, -- the level this upgrade is meant for
	suckRate: number,
	range: number,
	pullSpeed: number,
	step: number, -- index into VACUUM_STEPS; picks the model's colour and shape
	mark: number, -- I, II, III ... inside the step
}

export type BagInfo = {
	tier: number,
	name: string,
	price: number,
	boughtInLevel: number?,
	capacity: number,
}

-- Rounds to two significant figures (e.g. 2720 -> 2700, 1.234 -> 1.2).
local function twoFigures(value: number): number
	if value <= 0 then
		return 0
	end
	local magnitude = 10 ^ (math.floor(math.log10(value)) - 1)
	return math.floor(value / magnitude + 0.5) * magnitude
end

local function nicePrice(value: number): number
	if value < 100 then
		return math.max(5, math.floor(value / 5 + 0.5) * 5)
	end
	return twoFigures(value)
end

local function roundTo5(value: number): number
	return math.floor(value / 5 + 0.5) * 5
end

local ROMAN = {
	"I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X",
	"XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX", "XXI",
}

-- Which of `groups` names a tier belongs to, spreading the tiers evenly so
-- the first tier gets the first name and the last tier gets the last name.
local function groupOf(tier: number, tierCount: number, groups: number): (number, number)
	local index = math.floor((tier - 1) * groups / tierCount) + 1
	local firstTier = math.ceil((index - 1) * tierCount / groups) + 1
	return index, tier - firstTier + 1
end

local function vacuumName(tier: number, tierCount: number): (string, number, number)
	local step, mark = groupOf(tier, tierCount, #Balance.VACUUM_STEPS)
	return `{Balance.VACUUM_STEPS[step]} Vacuum {ROMAN[mark] or tostring(mark)}`, step, mark
end

local function bagName(tier: number, tierCount: number): string
	local index, mark = groupOf(tier, tierCount, #Balance.BAG_SIZES)
	return `{Balance.BAG_SIZES[index]} Vacuum Bag {ROMAN[mark] or tostring(mark)}`
end

local GOLDEN = 0.618033988749895

Balance.Levels = {} :: { LevelInfo }
for index = 1, Balance.LEVEL_COUNT do
	local pitSize = Balance.FIRST_PIT_SIZE + Balance.PIT_GROWTH_PER_LEVEL * (index - 1)
	local multiplier = twoFigures(Balance.MULTIPLIER_GROWTH ^ (index - 1))
	if multiplier >= 10 then
		multiplier = math.floor(multiplier + 0.5)
	end
	table.insert(Balance.Levels, {
		index = index,
		pitSize = pitSize,
		multiplier = multiplier,
		clearPayout = pitSize * multiplier * Balance.BALL_VALUE,
		hue = ((index - 1) * GOLDEN) % 1,
	})
end

local function payoutOf(level: number): number
	return Balance.Levels[math.clamp(level, 1, Balance.LEVEL_COUNT)].clearPayout
end

-- One vacuum per level, plus the starting one.
local vacuumCount = Balance.LEVEL_COUNT + 1
Balance.Vacuums = {} :: { VacuumInfo }
for tier = 1, vacuumCount do
	local level = if tier >= 2 then tier - 1 else nil
	local t = (tier - 1) / (vacuumCount - 1)
	local name, step, mark = vacuumName(tier, vacuumCount)
	table.insert(Balance.Vacuums, {
		tier = tier,
		name = name,
		price = if level then nicePrice(payoutOf(level) * Balance.VACUUM_PRICE_SHARE) else 0,
		boughtInLevel = level,
		suckRate = math.floor(Balance.VACUUM_START_SUCK_RATE * Balance.VACUUM_SUCK_GROWTH ^ (tier - 1) + 0.5),
		range = math.floor(
			(Balance.VACUUM_START_RANGE + (Balance.VACUUM_MAX_RANGE - Balance.VACUUM_START_RANGE) * t) * 10 + 0.5
		) / 10,
		pullSpeed = Balance.VACUUM_START_PULL_SPEED
			+ (Balance.VACUUM_MAX_PULL_SPEED - Balance.VACUUM_START_PULL_SPEED) * t,
		step = step,
		mark = mark,
	})
end

-- Two bags per level, plus the starting one.
local bagCount = Balance.LEVEL_COUNT * 2 + 1
Balance.Bags = {} :: { BagInfo }
for tier = 1, bagCount do
	local level = if tier >= 2 then tier // 2 else nil
	local price = 0
	if level then
		local share = if tier % 2 == 0 then Balance.BAG_PRICE_SHARE_FIRST else Balance.BAG_PRICE_SHARE_SECOND
		price = nicePrice(payoutOf(level) * share)
	end
	table.insert(Balance.Bags, {
		tier = tier,
		name = bagName(tier, bagCount),
		price = price,
		boughtInLevel = level,
		capacity = roundTo5(Balance.BAG_START_CAPACITY * Balance.BAG_GROWTH ^ (tier - 1)),
	})
end

-- Creator items (sold for Robux, see Monetization). Owning one replaces
-- your normal vacuum or bag; the shop ladder still works underneath.
Balance.HEAVENLY_VACUUM = (function(): VacuumInfo
	local top = Balance.Vacuums[#Balance.Vacuums]
	return {
		tier = top.tier,
		name = "Heavenly Vacuum",
		price = 0,
		boughtInLevel = nil,
		suckRate = top.suckRate * 2,
		range = top.range + 6,
		pullSpeed = top.pullSpeed * 1.3,
		step = top.step,
		mark = top.mark,
	}
end)()
Balance.INFINITE_BAG_CAPACITY = 1e12 -- "infinite": shown as ∞

-- The vacuum you actually use: the Heavenly Vacuum if you own it.
function Balance.vacuumFor(tier: number, heavenly: boolean?): VacuumInfo
	return if heavenly then Balance.HEAVENLY_VACUUM else Balance.getVacuum(tier)
end

function Balance.bagCapacityFor(tier: number, infinite: boolean?): number
	return if infinite then Balance.INFINITE_BAG_CAPACITY else Balance.getBag(tier).capacity
end

function Balance.getLevel(index: number): LevelInfo?
	return Balance.Levels[index]
end

function Balance.getVacuum(tier: number): VacuumInfo
	return Balance.Vacuums[math.clamp(tier, 1, #Balance.Vacuums)]
end

function Balance.getBag(tier: number): BagInfo
	return Balance.Bags[math.clamp(tier, 1, #Balance.Bags)]
end

-- Short, readable numbers: 950, 12,400, 1.2M, 35B ...
local SUFFIXES = { "K", "M", "B", "T", "Qa", "Qi" }
function Balance.formatNumber(n: number): string
	n = math.floor(n)
	if n < 100000 then
		local s = tostring(n)
		local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
		if formatted:sub(1, 1) == "," then
			formatted = formatted:sub(2)
		end
		return formatted
	end
	local index = 0
	local value = n
	while value >= 1000 and index < #SUFFIXES do
		value /= 1000
		index += 1
	end
	local text = if value >= 100 then string.format("%d", math.floor(value)) else string.format("%.1f", value)
	text = (text:gsub("%.0$", ""))
	return text .. SUFFIXES[index]
end

function Balance.formatMultiplier(m: number): string
	if m >= 1000 then
		return "x" .. Balance.formatNumber(m)
	end
	local text = string.format("%.2f", m):gsub("0+$", ""):gsub("%.$", "")
	return "x" .. text
end

return Balance
