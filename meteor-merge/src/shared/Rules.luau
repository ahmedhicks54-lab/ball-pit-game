--!strict
--[[
	Rules: every number that decides how the game feels and how fast you
	progress. Change things here, then run  luau tools/Pacing.luau  to see how
	long each part takes.
]]

local Rules = {}

export type Upgrade = {
	id: string,
	name: string,
	icon: string,
	max: number,
	base: number, -- first price
	growth: number, -- each level costs this many times more
	describe: (level: number) -> string,
}

Rules.START_BALLS = 7

-- Rocks ----------------------------------------------------------------------

-- Average rock size at a wave. Each wave is a bit tougher than the last, for
-- ever: wave 130 is already in the trillions.
Rules.ROCK_BASE = 5
Rules.ROCK_GROWTH = 1.22
Rules.CLEAR_SKIP = 2 -- waves skipped when you clear the whole board
Rules.RING_SHOTS = 3 -- shots you get at the star ring that follows a clear
Rules.RING_HP = 3 -- star size, compared to a normal rock
Rules.MISSILE_SHOTS = 2 -- a missile takes off after this many shots

function Rules.rockHp(wave: number): number
	return math.min(Rules.ROCK_BASE * Rules.ROCK_GROWTH ^ (wave - 1), 1e290)
end

-- Upgrades -------------------------------------------------------------------

function Rules.bounces(level: number): number
	return 4 + level
end

function Rules.maxBalls(level: number): number
	return 12 + level * 2
end

function Rules.blast(level: number): number
	return if level == 0 then 0 else 1 + level * 0.35
end

function Rules.showerChance(level: number): number
	return level * 0.05
end

function Rules.greed(level: number): number
	return 1 + level * 0.15
end

local function percent(x: number): string
	return `{math.round(x * 100)}%`
end

Rules.Upgrades = {
	{
		id = "power",
		name = "Power",
		icon = "⚡",
		max = 900,
		base = 60,
		growth = 2.4,
		describe = function(_level)
			return "Doubles every ball, now and later"
		end,
	},
	{
		id = "slots",
		name = "Ball Rack",
		icon = "🎱",
		max = 14,
		base = 90,
		growth = 2.6,
		describe = function(level: number)
			return `Hold up to {Rules.maxBalls(level)} balls`
		end,
	},
	{
		id = "bounce",
		name = "Bounce",
		icon = "🏀",
		max = 10,
		base = 120,
		growth = 5,
		describe = function(level: number)
			return `{Rules.bounces(level)} rock hits per ball`
		end,
	},
	{
		id = "blast",
		name = "Air Fusion",
		icon = "💥",
		max = 8,
		base = 200,
		growth = 6,
		describe = function(level: number)
			return if level <= 1 then "Balls fuse in the air and go boom" else `Bigger air fusion blast ({level})`
		end,
	},
	{
		id = "shower",
		name = "Extra Ball",
		icon = "🎁",
		max = 12,
		base = 150,
		growth = 4,
		describe = function(level: number)
			return `{percent(Rules.showerChance(level))} chance of a bonus ball`
		end,
	},
	{
		id = "greed",
		name = "Coins",
		icon = "💰",
		max = 200,
		base = 100,
		growth = 1.9,
		describe = function(level: number)
			return `+{percent(Rules.greed(level) - 1)} coins`
		end,
	},
} :: { Upgrade }

Rules.UpgradeById = {} :: { [string]: Upgrade }
for _, upgrade in Rules.Upgrades do
	Rules.UpgradeById[upgrade.id] = upgrade
end

function Rules.price(upgrade: Upgrade, level: number): number
	return math.min(math.floor(upgrade.base * upgrade.growth ^ level), 1e300)
end

-- Runs and stars ----------------------------------------------------------------

-- A run goes on until rocks cross the line and you don't save it. Then the wave,
-- balls, coins and upgrades start over, and the wave you reached pays stars.
-- Stars buy perks, which are kept for ever.
local function starScore(wave: number): number
	return math.floor((wave / 10) ^ 1.4)
end

-- Waves you skipped with Head Start don't pay.
function Rules.starsFor(wave: number, startedAt: number): number
	return math.max(0, starScore(wave) - starScore(startedAt))
end

export type Perk = {
	id: string,
	name: string,
	icon: string,
	max: number,
	base: number,
	growth: number,
	describe: (level: number) -> string,
}

Rules.HEAD_START_WAVES = 5

function Rules.startWave(headStart: number): number
	return 1 + headStart * Rules.HEAD_START_WAVES
end

-- Free Power upgrades that go with a head start, so the rocks are a fair fight.
function Rules.startPower(headStart: number): number
	return math.floor((Rules.startWave(headStart) - 1) * math.log(Rules.ROCK_GROWTH, 2))
end

Rules.Perks = {
	{
		id = "head",
		name = "Head Start",
		icon = "🚀",
		max = 60,
		base = 3,
		growth = 1.35,
		describe = function(level: number)
			return `Runs start at wave {Rules.startWave(level)}`
		end,
	},
	{
		id = "coins",
		name = "Star Coins",
		icon = "💰",
		max = 50,
		base = 2,
		growth = 1.35,
		describe = function(level: number)
			return `+{level * 20}% coins, always`
		end,
	},
	{
		id = "strong",
		name = "Strong Balls",
		icon = "💪",
		max = 20,
		base = 8,
		growth = 2,
		describe = function(level: number)
			return `New balls are {level} doubling{if level == 1 then "" else "s"} bigger`
		end,
	},
	{
		id = "lucky",
		name = "Chest Finder",
		icon = "🧰",
		max = 10,
		base = 4,
		growth = 1.7,
		describe = function(level: number)
			return `A chest every {Rules.chestRocks(level)} rocks`
		end,
	},
} :: { Perk }

Rules.PerkById = {} :: { [string]: Perk }
for _, perk in Rules.Perks do
	Rules.PerkById[perk.id] = perk
end

function Rules.perkPrice(perk: Perk, level: number): number
	return math.floor(perk.base * perk.growth ^ level)
end

function Rules.starCoins(level: number): number
	return 1 + level * 0.2
end

-- Level of the balls you get each turn (level 1 is a "2").
function Rules.dropLevel(power: number, strong: number): number
	return math.min(1 + power + strong, 990)
end

-- Power-ups --------------------------------------------------------------------

export type Item = { id: string, icon: string, name: string, blurb: string, weight: number, rescue: boolean }

-- weight: how often a chest gives it. rescue: can save a run that overflowed.
Rules.Items = {
	{ id = "bomb", icon = "💣", name = "Star Bomb", blurb = "Blows up your 3 highest rows", weight = 30, rescue = true },
	{ id = "press", icon = "🔨", name = "Gravity Press", blurb = "Squashes each column into one rock at the bottom", weight = 22, rescue = true },
	{ id = "fuse", icon = "🔮", name = "Fusion", blurb = "Fuses matching balls, then doubles them all", weight = 20, rescue = false },
	{ id = "gold", icon = "⛏️", name = "Gold Vein", blurb = "Slides a row of 5x coin rocks in under yours", weight = 28, rescue = false },
} :: { Item }

Rules.ItemById = {} :: { [string]: Item }
for _, item in Rules.Items do
	Rules.ItemById[item.id] = item
end

Rules.BOMB_ROWS = 3
Rules.STARTING_ITEMS = { bomb = 2, press = 1, fuse = 1, gold = 1 }

-- Making a bigger ball than any so far this run is celebrated, and every few
-- sizes it also gives a power-up.
Rules.BIG_BALL_EVERY = 4

-- Chests ------------------------------------------------------------------------

-- Break this many rocks and the next row brings a chest. Its balls pour out on
-- the board and ride up the tubes like any other ball.
function Rules.chestRocks(lucky: number): number
	return 22 - lucky
end

Rules.CHEST_COINS = 5 -- coins inside, counted in average rocks
Rules.CHEST_ITEM = 0.3 -- chance of a power-up as well
Rules.CHEST_SKIN = 0.05 -- chance of a ball skin as well

-- Coins ------------------------------------------------------------------------

function Rules.comboBonus(combo: number): number
	return 1 + math.min(combo, 100) * 0.02
end

-- Offline: roughly this many average rocks per second, for up to 8 hours.
Rules.OFFLINE_ROCKS_PER_SECOND = 0.01
Rules.OFFLINE_MAX_SECONDS = 8 * 3600
Rules.OFFLINE_MIN_SECONDS = 300

Rules.FRIEND_BONUS = 0.1 -- extra coins per friend in your server
Rules.MAX_FRIENDS = 5

-- One reward per day. After day 7 it starts again.
Rules.Daily = {
	{ bomb = 1 },
	{ gold = 2 },
	{ press = 1, fuse = 1 },
	{ bomb = 2 },
	{ fuse = 2 },
	{ press = 2, gold = 2 },
	{ bomb = 3, press = 1, fuse = 1, gold = 1 },
} :: { { [string]: number } }

-- Ball skins --------------------------------------------------------------------

-- Every skin you own adds this much to your coins, whichever one you wear.
Rules.SKIN_COINS = 0.03

-- Nova shot --------------------------------------------------------------------

-- Fill this with combo points and your next first ball is a nova ball: it
-- ploughs straight through rocks for 10x damage.
Rules.NOVA_CHARGE = 90

-- Unlocks (by best wave ever) ----------------------------------------------------

Rules.AUTO_WAVE = 10 -- auto-fire
Rules.FAST_WAVE = 15 -- 2x speed
Rules.PASS_SPEED = 3

-- Mega Meteor (shared boss) -------------------------------------------------------

Rules.BOSS_EVERY = 240 -- seconds between bosses
Rules.BOSS_FIRST = 100
Rules.BOSS_SECONDS = 90
Rules.BOSS_HP_PER_PLAYER = 130 -- counted in combo points, so new players help as much as old ones
Rules.BOSS_MIN_HITS = 5 -- to share the reward
Rules.BOSS_STARS = 3 -- plus a power-up

return Rules
