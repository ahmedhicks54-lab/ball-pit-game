--!strict
--[[
	Rules: every number that decides how the game feels and how hard it is.
	Change things here, then run  luau tools/Pacing.luau  to see what it does to
	a run.
]]

local Rules = {}

-- Blocks ----------------------------------------------------------------------

-- Average block size on a row. It starts with single digits, passes 100 around
-- row 12 and 400 around row 40, and from there every row is a few percent
-- tougher than the last, for ever.
Rules.CURVE_ROWS = 40
Rules.LATE_GROWTH = 1.045

function Rules.rockHp(row: number): number
	local r = math.min(row, Rules.CURVE_ROWS)
	local hp = 3.9 * r + 0.125 * r * r
	return math.min(hp * Rules.LATE_GROWTH ^ math.max(0, row - Rules.CURVE_ROWS), 1e290)
end

-- The three rows every run starts with (top row first): place and size.
Rules.FIRST_ROWS = {
	{ { 2, 5 }, { 5.6, 5 }, { 8.4, 5 } },
	{ { 1.2, 8 }, { 3.8, 10 }, { 7.4, 12 } },
	{ { 2.4, 10 }, { 5.8, 15 }, { 8.8, 7 } },
}
Rules.FIRST_BALLS = { 1, 2, 3 } -- 2, 4 and 8

-- How full the rows are
Rules.ROW_OF_TWO = 0.45
Rules.ROW_OF_FOUR = 0.08
Rules.CROOKED = 0.5 -- how far a block can be out of line

Rules.BALL_CHEST = 0.165 -- chance that a block hides balls
Rules.SHARD = 0.045 -- chance that it hides a star shard
Rules.ITEM_CHEST = 0.012 -- chance that it hides a power-up
Rules.PRISM = 0.05 -- chance of a colour-changing block
Rules.PRISM_HP = 2.5
Rules.MISSILE = 0.03 -- chance per block
Rules.MISSILE_HP = 2.5
Rules.MISSILE_SHOTS = 2 -- it takes off after this many shots
Rules.SPECIAL_FROM = 8 -- first row with prisms and missiles

Rules.BIG_FIRST = 9 -- first row with a big block
Rules.BIG_EVERY = 8 -- and one more every so many rows
Rules.BIG_HP = 6 -- compared to a normal block

-- The 3D event: for a few shots every block turns into a deep stack of layers.
Rules.DEEP_FIRST = 18 -- the row that starts the first one
Rules.DEEP_EVERY = 25 -- rows until the next one, plus 0 to DEEP_EXTRA
Rules.DEEP_EXTRA = 10
Rules.DEEP_SHOTS = 5 -- how long it lasts
Rules.DEEP_HP = 1.4
Rules.DEEP_BALL = 0.3 -- chance that an empty one gets a ball inside

Rules.MARK_EVERY = 10 -- a marker with a power-up chest rides up every so many rows
Rules.SHARDS = 5 -- this many open the vault

-- After you clear the whole board: a circle of tough stars.
Rules.RING_HP = 2

-- Balls -----------------------------------------------------------------------

Rules.MAX_BALLS = 20

-- The smallest ball chests give: always about 1/64 of your biggest one, so
-- small balls keep mattering when your numbers get huge.
function Rules.dropLevel(top: number): number
	return math.max(1, top - 7)
end

-- Making a new biggest ball gives a spin on the reward dial.
Rules.PRIZE_FROM = 5 -- from 32 up
Rules.PRIZE_STEPS = { -5, -3, 0, -3, -5 } -- compared to the new ball
Rules.PRIZE_ODDS = { 30, 16, 8, 16, 30 } -- percent

-- Power-ups --------------------------------------------------------------------

export type Item = { id: string, name: string, blurb: string, weight: number, rescue: boolean }

-- weight: how often a chest gives it. rescue: can save a run that is over.
Rules.Items = {
	{ id = "bomb", name = "Nova Bomb", blurb = "Your first ball blows up what it hits", weight = 18, rescue = true },
	{ id = "lift", name = "Block Lift", blurb = "Pushes 2 rows full of chests in from below", weight = 30, rescue = false },
	{ id = "press", name = "Star Press", blurb = "Squashes blocks to half height, once each", weight = 26, rescue = true },
	{ id = "sort", name = "Orbit Sort", blurb = "Lines up your balls so the matching ones merge", weight = 26, rescue = false },
} :: { Item }

Rules.ItemById = {} :: { [string]: Item }
for _, item in Rules.Items do
	Rules.ItemById[item.id] = item
end

Rules.LIFT_ROWS = 2
Rules.STARTING_ITEMS = { bomb = 1, lift = 1, press = 1, sort = 1 }

-- The vault, opened with star shards
Rules.VAULT_ITEMS = 1
Rules.VAULT_BALLS = 2
Rules.VAULT_SKIN = 0.35 -- chance of a ball skin

-- Fast forward: shows up when a shot takes long
Rules.FAST_AFTER = 4 -- seconds
Rules.FAST_SPEED = 3

-- Daily tasks and achievements ----------------------------------------------------

-- count: which counter it follows (see PlayerData). points fill the gift track.
export type Task = { id: string, text: string, count: string, goal: number, points: number }

Rules.Tasks = {
	{ id = "shots", text = "Fire 20 shots", count = "shots", goal = 20, points = 5 },
	{ id = "merge", text = "Merge 25 balls", count = "merges", goal = 25, points = 5 },
	{ id = "chest", text = "Open 10 chests", count = "chests", goal = 10, points = 10 },
	{ id = "items", text = "Use 4 power-ups", count = "used", goal = 4, points = 10 },
	{ id = "break", text = "Break 200 blocks", count = "broken", goal = 200, points = 20 },
} :: { Task }

Rules.Gifts = {
	{ points = 10, items = { lift = 1 } },
	{ points = 30, items = { press = 1, sort = 1 } },
	{ points = 50, items = { bomb = 1, press = 1, lift = 1 } },
} :: { { points: number, items: { [string]: number } } }

-- Each achievement has steps; every step pays one power-up.
export type Goal = { id: string, text: string, first: number, growth: number, item: string }

Rules.Goals = {
	{ id = "score", text = "Score %s in one run", first = 10000, growth = 10, item = "bomb" },
	{ id = "top", text = "Make a %s ball", first = 128, growth = 4, item = "sort" },
	{ id = "row", text = "Reach row %s", first = 25, growth = 2, item = "press" },
	{ id = "broken", text = "Break %s blocks", first = 250, growth = 3, item = "lift" },
	{ id = "merges", text = "Merge %s balls", first = 100, growth = 3, item = "sort" },
} :: { Goal }

function Rules.goalAt(goal: Goal, step: number): number
	return goal.first * goal.growth ^ step
end

return Rules
