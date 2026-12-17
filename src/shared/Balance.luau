--!strict
--[[
	Balance: every number that decides how the game progresses lives here.

	The idea in one paragraph
	-------------------------
	There are 100 levels. Each pit has a few more balls than the last
	(set by LEVEL_SECONDS_*), and each level's deposit pad pays a bit more than
	the last (MULTIPLIER_GROWTH, rounded to friendly numbers). Upgrade prices
	are NOT typed in by hand: each upgrade is assigned to the level where you
	are meant to buy it, and its price is a fixed share of what clearing that
	level's pit pays. That keeps prices, pit sizes and multipliers locked
	together: change any knob and every price follows.

	To open a level's red wall you empty its pit once (its "goal" is its
	pit size).

	Each level opens one vacuum and one bag. Each costs UPGRADE_SHARE of what
	you earn in that level, so by the time the wall opens you can afford both.
	The first few upgrades are big jumps (EARLY_BONUS) to hook new players;
	after that every tier is still a clear step up. Vacuums also add a coin
	boost, so every new vacuum makes each ball worth more.
	Run tools/BalanceReport.luau to see the full table.

	This module is pure Luau (no Roblox APIs), so it can be run outside Studio.
]]

local Balance = {}

-- Base coin value of one ball. All balls are worth the same.
Balance.BALL_VALUE = 1

-- Levels -------------------------------------------------------------------

Balance.LEVEL_COUNT = 100
Balance.FIRST_PIT_SIZE = 2500 -- balls in the level 1 pit
-- A level's red wall opens when you have emptied its pit once: the pit
-- holds exactly the balls you need. Bigger pits sink deeper into the floor
-- (see Layout), and only the top few layers are real balls until you dig
-- down to the rest (see BallManager), so huge pits don't lag.

-- Pacing (seconds of play): level 1 takes about 2.5 minutes, level 100
-- about 8. Each pit holds as many balls as you vacuum in that time with the
-- gear you should own by then.
Balance.LEVEL_SECONDS_FIRST = 150
Balance.LEVEL_SECONDS_LAST = 480
Balance.MULTIPLIER_GROWTH = 1.15 -- each deposit pad pays about this many times the last

-- There are 100 vacuums and 100 bags (tier 1 of each is free). Tier N needs
-- you to have reached level N - UPGRADE_LEAD, so three of each are open at
-- level 1 and one more opens with every level you reach.
Balance.UPGRADE_COUNT = 100
Balance.UPGRADE_LEAD = 2
-- Price = this share of the clear payout of the level that unlocks it.
-- Each upgrade costs this share of what a level earns (two per level).
Balance.UPGRADE_SHARE = 0.45
-- Tier 2 shares level 1 with tier 3, so it costs less.
Balance.FIRST_UPGRADE_DISCOUNT = 0.45

-- Rough seconds for one walk to the deposit pad and back, used for pacing only.
Balance.TRIP_SECONDS = 10

-- The first upgrades jump much more than later ones: extra growth that
-- fades over about EARLY_TIERS tiers.
Balance.EARLY_BONUS = 0.30
Balance.EARLY_TIERS = 6

-- Physical ball size (studs). A Roblox character is about 5 studs tall.
Balance.BALL_DIAMETER = 0.6

-- Each level's balls are one colour. Hues step around the colour wheel by
-- the golden ratio, so neighbouring levels always look clearly different.
Balance.COLOR_SATURATION = 0.75
Balance.COLOR_VALUE = 1

-- Upgrades ----------------------------------------------------------------

-- Vacuum stats grow a little every tier, alongside the pits.
Balance.VACUUM_START_SUCK_RATE = 50 -- balls per second the nozzle swallows
Balance.VACUUM_SUCK_GROWTH = 1.02 -- per tier
Balance.VACUUM_START_RANGE = 8 -- studs; balls closer than this get pulled
Balance.VACUUM_MAX_RANGE = 20 -- range at the last tier
Balance.VACUUM_START_PULL_SPEED = 22 -- studs/second balls fly toward you
Balance.VACUUM_MAX_PULL_SPEED = 50
-- Coin boost: every ball you deposit is worth this many times more.
Balance.VACUUM_BOOST_GROWTH = 1.06 -- per tier (plus the early bonus)
Balance.VACUUM_BOOST_EARLY = 0.25

-- Each vacuum is named after its colour, and its glowing wires are that
-- colour: "Crimson Vacuum" has red wires, "Cobalt Vacuum" blue ones. After
-- the 20 colours come round, each comes back with a power word in front
-- ("Turbo Crimson Vacuum"), a sleeker body and fancier parts. Neighbouring
-- tiers are always different colours.
-- (Colours are plain RGB numbers so the CLI balance report can load this.)
export type VacuumColor = { name: string, rgb: { number } }
Balance.VACUUM_COLORS = {
	{ name = "Crimson", rgb = { 235, 20, 40 } },
	{ name = "Tangerine", rgb = { 255, 120, 10 } },
	{ name = "Lemon", rgb = { 255, 235, 30 } },
	{ name = "Lime", rgb = { 150, 255, 30 } },
	{ name = "Emerald", rgb = { 0, 215, 90 } },
	{ name = "Teal", rgb = { 0, 205, 185 } },
	{ name = "Aqua", rgb = { 0, 235, 255 } },
	{ name = "Cobalt", rgb = { 25, 95, 255 } },
	{ name = "Violet", rgb = { 145, 60, 255 } },
	{ name = "Magenta", rgb = { 255, 30, 200 } },
	{ name = "Rose", rgb = { 255, 105, 150 } },
	{ name = "Amber", rgb = { 255, 170, 0 } },
	{ name = "Mint", rgb = { 120, 255, 190 } },
	{ name = "Sky", rgb = { 100, 190, 255 } },
	{ name = "Indigo", rgb = { 80, 45, 220 } },
	{ name = "Ruby", rgb = { 200, 0, 70 } },
	{ name = "Toxic", rgb = { 190, 255, 0 } },
	{ name = "Frost", rgb = { 200, 245, 255 } },
	{ name = "Lava", rgb = { 255, 70, 0 } },
	{ name = "Pearl", rgb = { 255, 255, 255 } },
} :: { VacuumColor }
Balance.VACUUM_RANKS = { "", "Turbo", "Hyper", "Mega", "Ultra" }

-- Bag tier 1 is what you start with.
Balance.BAG_START_CAPACITY = 125
Balance.BAG_GROWTH = 1.045 -- per tier (plus the early bonus)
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
	goal: number, -- balls to vacuum here to open the red wall
	hue: number, -- 0..1, the colour of this level's balls
}

export type VacuumInfo = {
	tier: number,
	name: string,
	price: number, -- 0 for tier 1
	requiredLevel: number, -- the level you must have reached to buy it
	suckRate: number,
	range: number,
	pullSpeed: number,
	coinBoost: number, -- deposits are worth this many times more
	colorIndex: number, -- index into VACUUM_COLORS: the wire colour
	rank: number, -- index into VACUUM_RANKS: body and shape fanciness
}

export type BagInfo = {
	tier: number,
	name: string,
	price: number,
	requiredLevel: number,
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

local function vacuumLook(tier: number): (number, number)
	local colors = #Balance.VACUUM_COLORS
	local colorIndex = (tier - 1) % colors + 1
	local rank = math.min(#Balance.VACUUM_RANKS, (tier - 1) // colors + 1)
	return colorIndex, rank
end

local function vacuumName(tier: number): string
	local colorIndex, rank = vacuumLook(tier)
	local prefix = Balance.VACUUM_RANKS[rank]
	local colorName = Balance.VACUUM_COLORS[colorIndex].name
	return if prefix == "" then `{colorName} Vacuum` else `{prefix} {colorName} Vacuum`
end

local function bagName(tier: number, tierCount: number): string
	local index, mark = groupOf(tier, tierCount, #Balance.BAG_SIZES)
	return `{Balance.BAG_SIZES[index]} Vacuum Bag {ROMAN[mark] or tostring(mark)}`
end

local GOLDEN = 0.618033988749895

local function earlyBonus(tier: number, bonus: number): number
	return bonus * math.exp(-(tier - 2) / Balance.EARLY_TIERS)
end

-- Raw (unrounded) stats per tier, used for both the tables and pacing.
local upgradeCount = Balance.UPGRADE_COUNT
local rawCapacity = { Balance.BAG_START_CAPACITY }
local rawBoost = { 1 }
local rawSuck = { Balance.VACUUM_START_SUCK_RATE }
for tier = 2, upgradeCount do
	rawCapacity[tier] = rawCapacity[tier - 1] * (Balance.BAG_GROWTH + earlyBonus(tier, Balance.EARLY_BONUS))
	rawBoost[tier] = rawBoost[tier - 1] * (Balance.VACUUM_BOOST_GROWTH + earlyBonus(tier, Balance.VACUUM_BOOST_EARLY))
	rawSuck[tier] = Balance.VACUUM_START_SUCK_RATE * Balance.VACUUM_SUCK_GROWTH ^ (tier - 1)
end

-- Balls per second you bring home with vacuum tier v and bag tier b.
local function throughput(v: number, b: number): number
	local capacity = rawCapacity[b]
	return capacity / (capacity / rawSuck[v] + Balance.TRIP_SECONDS)
end

local function levelSeconds(level: number): number
	local t = (level - 1) / (Balance.LEVEL_COUNT - 1)
	return Balance.LEVEL_SECONDS_FIRST + (Balance.LEVEL_SECONDS_LAST - Balance.LEVEL_SECONDS_FIRST) * t
end

-- Balls in a level's pit: what you vacuum in levelSeconds with the gear you
-- should own by then (about tier level + 1 of each).
local function pitSizeOf(level: number): number
	local gear = math.min(Balance.UPGRADE_COUNT, level + 1)
	local size = levelSeconds(level) * throughput(gear, gear)
	return math.max(Balance.FIRST_PIT_SIZE, math.floor(size / 25 + 0.5) * 25)
end

local function nice(value: number): number
	return if value < 100 then roundTo5(value) else twoFigures(value)
end

Balance.Levels = {} :: { LevelInfo }
for index = 1, Balance.LEVEL_COUNT do
	local pitSize = pitSizeOf(index)
	local multiplier = twoFigures(Balance.MULTIPLIER_GROWTH ^ (index - 1))
	if multiplier >= 10 then
		multiplier = math.floor(multiplier + 0.5)
	end
	local goal = pitSize
	table.insert(Balance.Levels, {
		index = index,
		pitSize = pitSize,
		multiplier = multiplier,
		clearPayout = pitSize * multiplier * Balance.BALL_VALUE,
		goal = goal,
		hue = ((index - 1) * GOLDEN) % 1,
	})
end

-- The Infinite Golden Ball Pit: a Robux-only bonus room (see Monetization).
-- It is "level" GOLDEN_LEVEL so the ball and pit code can treat it like any
-- other pit. Its deposit pad pays GOLDEN_DEPOSIT_BOOST times your best
-- level's multiplier, and its pit refills almost at once.
Balance.GOLDEN_LEVEL = Balance.LEVEL_COUNT + 1
Balance.GOLDEN_PIT_SIZE = 6000
Balance.GOLDEN_DEPOSIT_BOOST = 3
Balance.GOLDEN_REFILL_DELAY = 0.4
Balance.Levels[Balance.GOLDEN_LEVEL] = {
	index = Balance.GOLDEN_LEVEL,
	pitSize = Balance.GOLDEN_PIT_SIZE,
	multiplier = Balance.GOLDEN_DEPOSIT_BOOST,
	clearPayout = 0,
	goal = math.huge,
	hue = 0.12,
}

local function requiredLevelOf(tier: number): number
	return math.clamp(tier - Balance.UPGRADE_LEAD, 1, Balance.LEVEL_COUNT)
end
Balance.requiredLevelOf = requiredLevelOf

-- Price = a share of what one level earns with the gear you have just before
-- this tier (coins per second x the level's seconds).
local function upgradePrice(tier: number): number
	if tier <= 1 then
		return 0
	end
	local level = requiredLevelOf(tier)
	local income = throughput(tier - 1, tier - 1) * Balance.Levels[level].multiplier * rawBoost[tier - 1]
	local discount = if tier == 2 then Balance.FIRST_UPGRADE_DISCOUNT else 1
	return nicePrice(Balance.UPGRADE_SHARE * levelSeconds(level) * income * discount)
end

local function niceBoost(value: number): number
	if value < 10 then
		return math.floor(value * 100 + 0.5) / 100
	end
	return twoFigures(value)
end

Balance.Vacuums = {} :: { VacuumInfo }
for tier = 1, upgradeCount do
	local t = (tier - 1) / (upgradeCount - 1)
	local colorIndex, rank = vacuumLook(tier)
	table.insert(Balance.Vacuums, {
		tier = tier,
		name = vacuumName(tier),
		price = upgradePrice(tier),
		requiredLevel = requiredLevelOf(tier),
		suckRate = math.floor(rawSuck[tier] + 0.5),
		range = math.floor(
			(Balance.VACUUM_START_RANGE + (Balance.VACUUM_MAX_RANGE - Balance.VACUUM_START_RANGE) * t) * 10 + 0.5
		) / 10,
		pullSpeed = Balance.VACUUM_START_PULL_SPEED
			+ (Balance.VACUUM_MAX_PULL_SPEED - Balance.VACUUM_START_PULL_SPEED) * t,
		coinBoost = niceBoost(rawBoost[tier]),
		colorIndex = colorIndex,
		rank = rank,
	})
end

Balance.Bags = {} :: { BagInfo }
for tier = 1, upgradeCount do
	table.insert(Balance.Bags, {
		tier = tier,
		name = bagName(tier, upgradeCount),
		price = upgradePrice(tier),
		requiredLevel = requiredLevelOf(tier),
		capacity = nice(rawCapacity[tier]),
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
		requiredLevel = 1,
		suckRate = top.suckRate * 2,
		range = top.range + 6,
		pullSpeed = top.pullSpeed * 1.3,
		coinBoost = top.coinBoost * 2,
		colorIndex = top.colorIndex,
		rank = top.rank,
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
