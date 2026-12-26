--!strict
--[[
	Board: what happens between shots. Balls line up in the tube and equal
	neighbours merge, the blocks climb a row and a new row arrives. Clear every
	block and a ring of stars appears. If a block reaches the top the board is
	"over": power-ups can't help any more. The run waits (for as long as you
	like) until you revive it or end it. Only the server uses this for real; clients get the result.
]]

local Sim = require("./Sim")
local Shapes = require("./Shapes")
local Rules = require("./Rules")

export type Mark = { y: number, row: number }

export type Board = {
	row: number, -- rows that have arrived so far
	turn: number, -- goes up with every change, so shots can't be repeated
	balls: { number }, -- levels, in launch order
	rocks: { Sim.Rock },
	marks: { Mark },
	seed: number,
	score: number,
	top: number, -- biggest ball level made this run
	over: boolean,
	ring: number, -- 1 while a star ring has just appeared
	bomb: number, -- 1: the next first ball carries a bomb
	big: number, -- the row that brings the next big block
	deep: number, -- the row that starts the next 3D event
	event: number, -- shots left in the 3D event (0 = not now)
	nextId: number,
	prize: number, -- a new biggest ball whose reward is waiting (0 = none)
}

export type Random = (low: number?, high: number?) -> number

local Board = {}

local ROW, FIRST_Y = Sim.ROW, Sim.FIRST_Y

local function bigger(a: number, b: number): boolean
	return a > b
end

function Board.drop(board: Board): number
	return Rules.dropLevel(board.top)
end

local function add(board: Board, k: number, x: number, y: number, hp: number): Sim.Rock
	local size = math.max(1, math.floor(hp))
	local rock: Sim.Rock = { id = board.nextId, x = x, y = y, hp = size, max = size, k = k, a = 1, w = 0, f = 1 }
	board.nextId += 1
	table.insert(board.rocks, rock)
	return rock
end

local SMALL = {
	Shapes.SQUARE, Shapes.SQUARE, Shapes.ROUND, Shapes.ROUND, Shapes.PENTAGON,
	Shapes.HEXAGON, Shapes.TRIANGLE, Shapes.KITE, Shapes.TRAPEZOID,
}

local function dress(rock: Sim.Rock, random: Random)
	rock.k = SMALL[random(1, #SMALL)]
	rock.a = random(1, 5)
	if rock.k == Shapes.KITE or rock.k == Shapes.TRIANGLE then
		rock.a = random(1, 3)
	end
end

-- Rows alternate between 5 places and 4 places in between them.
local function places(row: number): { number }
	return if row % 2 == 0 then { 1, 3, 5, 7, 9 } else { 2, 4, 6, 8 }
end

local function fill(board: Board, rock: Sim.Rock, random: Random, rich: boolean?)
	local chance = random()
	local boost = if rich then 3 else 1
	if chance < Rules.BALL_CHEST * boost then
		rock.c = Sim.BALLS
	elseif chance < (Rules.BALL_CHEST + Rules.SHARD) * boost then
		rock.c = Sim.SHARD
	elseif chance < (Rules.BALL_CHEST + Rules.SHARD + Rules.ITEM_CHEST) * boost then
		rock.c = Sim.ITEM
	end
end

local function small(board: Board, x: number, random: Random, rich: boolean?)
	local hp = Rules.rockHp(board.row) * (0.4 + random() * 1.2)
	local special = if board.row >= Rules.SPECIAL_FROM then random() else 1
	local rock = add(board, Shapes.SQUARE, x, FIRST_Y, hp)
	if special < Rules.MISSILE then
		rock.k, rock.t, rock.c = Shapes.MISSILE, Rules.MISSILE_SHOTS, Sim.ITEM
		rock.max = math.floor(Rules.rockHp(board.row) * Rules.MISSILE_HP)
		rock.hp = rock.max
		return
	end
	dress(rock, random)
	if special < Rules.MISSILE + Rules.PRISM then
		rock.p, rock.c = true, Sim.BALLS
		rock.max = math.floor(Rules.rockHp(board.row) * Rules.PRISM_HP)
		rock.hp = rock.max
	else
		fill(board, rock, random, rich)
	end
end

local function rise(board: Board, by: number)
	for _, rock in board.rocks do
		rock.y += by
	end
	for _, mark in board.marks do
		mark.y += by
	end
end

-- The big ones need two rows of space.
local function bigRow(board: Board, random: Random)
	local hp = Rules.rockHp(board.row) * Rules.BIG_HP
	local kind = random(1, 5)
	local y = FIRST_Y + ROW / 2
	if kind == 1 then
		-- Capsule across the board
		local rock = add(board, Shapes.CAPSULE, 5, FIRST_Y + 0.1, hp)
		rock.w, rock.c = 4, Sim.SHARD
		rock.y += 0.2
	elseif kind == 2 then
		-- Leaning capsule with a small block on each side
		local rock = add(board, Shapes.CAPSULE, 4.6, y, hp)
		rock.w, rock.a, rock.c = 3.2, 7, Sim.BALLS
		small(board, 9, random)
	elseif kind == 3 then
		-- A wall of layers: 1 on top of 2 on top of 4
		local slab = hp * 1.4 / 20
		for layer = 0, 2 do
			local count = 4 / 2 ^ layer
			for i = 1, count do
				local w = 10 / count / 2
				local rock = add(board, Shapes.SLAB, (i - 0.5) * w * 2, FIRST_Y - 0.5 + layer * 0.96, slab * 4 ^ layer)
				rock.w = w - 0.03
				if layer == 1 or (layer == 0 and i % 2 == 1) then
					rock.c = Sim.ONE_BALL
				elseif layer == 2 then
					rock.c = Sim.SHARD
				end
			end
		end
	elseif kind == 4 then
		local rock = add(board, Shapes.GIANT_STAR, 5, y, hp)
		rock.m, rock.c = 1, Sim.ITEM
	else
		local rock = add(board, Shapes.BOULDER, random(2, 4), y, hp)
		rock.c = Sim.BALLS
		small(board, 7, random)
		small(board, 9, random)
	end
end

-- Everything climbs and one new row slides in.
local function nextRow(board: Board, random: Random, rich: boolean?)
	board.row += 1
	local big = not rich and board.event == 0 and board.row >= board.big and Board.highest(board) + ROW * 2 < Sim.DEAD_Y
	rise(board, if big then ROW * 2 else ROW)
	if board.row % Rules.MARK_EVERY == 0 then
		table.insert(board.marks, { y = FIRST_Y + ROW / 2, row = board.row })
	end
	if big then
		board.big = board.row + Rules.BIG_EVERY
		bigRow(board, random)
		return
	end
	local spots = places(board.row)
	for i = #spots, 2, -1 do
		local j = random(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	-- Two or three blocks a row leave lanes to aim through; four is rare.
	local chance = random()
	local count = if rich then 4 elseif chance < Rules.ROW_OF_TWO then 2 elseif chance < 1 - Rules.ROW_OF_FOUR then 3 else 4
	for i = 1, count do
		-- Never quite in line, so every gap is a bit different
		small(board, spots[i] + (random() - 0.5) * Rules.CROOKED, random, rich)
	end
end

-- The bonus after a perfect clear: a circle of tough stars that give a lot. It
-- starts at the bottom and climbs like everything else, with new rows under it.
local RING_X = { 0, 1.9, 3.1, 3.1, 1.9, 0, -1.9, -3.1, -3.1, -1.9 }
local RING_Y = { 2.9, 2.3, 0.9, -0.9, -2.3, -2.9, -2.3, -0.9, 0.9, 2.3 }
local RING_GIFTS = { Sim.BALLS, 0, Sim.SHARD, Sim.ONE_BALL, 0, Sim.ITEM, Sim.ONE_BALL, 0, Sim.SHARD, 0 }

local function starRing(board: Board)
	local hp = Rules.rockHp(board.row) * Rules.RING_HP
	for i, x in RING_X do
		local rock = add(board, Shapes.STAR, 5 + x, FIRST_Y + 2.9 + RING_Y[i], hp)
		if RING_GIFTS[i] > 0 then
			rock.c = RING_GIFTS[i]
		end
	end
	board.ring = 1
end

-- The blocks stretch out into deep, colourful stacks.
local function deepen(board: Board, random: Random): boolean
	local any = false
	for _, rock in board.rocks do
		if rock.k <= Shapes.TRAPEZOID and not rock.u then
			any = true
			rock.u = true
			rock.p = nil
			rock.max = math.floor(rock.max * Rules.DEEP_HP)
			rock.hp = math.floor(rock.hp * Rules.DEEP_HP)
			if not rock.c and random() < Rules.DEEP_BALL then
				rock.c = Sim.ONE_BALL
			end
		end
	end
	return any
end

-- The event is over: what is left of the stacks turns into normal blocks again.
local function flatten(board: Board)
	for _, rock in board.rocks do
		if rock.u then
			rock.u = nil
			rock.max = math.max(1, math.ceil(rock.max / Rules.DEEP_HP))
			rock.hp = math.clamp(math.ceil(rock.hp / Rules.DEEP_HP), 1, rock.max)
		end
	end
	board.event = 0
end

function Board.highest(board: Board): number
	local top = 0
	for _, rock in board.rocks do
		local y = rock.y
		if rock.k == Shapes.GIANT_STAR or rock.k == Shapes.BOULDER then
			y += 0.8 * rock.f -- its top half is a row higher
		end
		top = math.max(top, y)
	end
	return top
end

local function checkOver(board: Board)
	board.over = Board.highest(board) >= Sim.DEAD_Y
end

local function changed(board: Board, random: Random)
	board.turn += 1
	board.seed = random(1, 2 ^ 30)
	checkOver(board)
end

-- Lifts leftover tiny balls to the smallest size chests give, and makes room
-- when the tube is full.
local function tidy(board: Board)
	local balls = board.balls
	for _, level in balls do
		board.top = math.max(board.top, level)
	end
	local low = Board.drop(board)
	for i, level in balls do
		balls[i] = math.clamp(level, low, Sim.MAX_LEVEL)
	end
	while #balls > Rules.MAX_BALLS do
		-- Merge the smallest pair, wherever it is; no pair: let the smallest go.
		local seen: { [number]: number } = {}
		local first, second, smallest = 0, 0, 1
		for i, level in balls do
			local before = seen[level]
			if before and level < Sim.MAX_LEVEL and (first == 0 or level < balls[first]) then
				first, second = before, i
			end
			seen[level] = i
			if level < balls[smallest] then
				smallest = i
			end
		end
		if first > 0 then
			balls[first] += 1
			table.remove(balls, second)
		else
			table.remove(balls, smallest)
		end
	end
end

-- After the balls changed: notices a new biggest ball and offers its reward.
local function settle(board: Board, topBefore: number)
	tidy(board)
	if board.top > topBefore and board.top >= Rules.PRIZE_FROM then
		board.prize = board.top
	end
end

function Board.new(random: Random): Board
	local board: Board = {
		row = 0,
		turn = 1,
		balls = table.clone(Rules.FIRST_BALLS),
		rocks = {},
		marks = {},
		seed = random(1, 2 ^ 30),
		score = 0,
		top = Rules.FIRST_BALLS[#Rules.FIRST_BALLS],
		over = false,
		ring = 0,
		bomb = 0,
		big = Rules.BIG_FIRST,
		deep = Rules.DEEP_FIRST,
		event = 0,
		nextId = 1,
		prize = 0,
	}
	for _, blocks in Rules.FIRST_ROWS do
		board.row += 1
		rise(board, ROW)
		for _, block in blocks do
			dress(add(board, Shapes.SQUARE, block[1], FIRST_Y, block[2]), random)
		end
	end
	-- The very first chest is always there, so everyone sees one right away.
	board.rocks[5].c = Sim.BALLS
	return board
end

-- phase: where the giant stars were when the ball was let go
function Board.shot(board: Board, aim: number, phase: number): Sim.Shot
	return {
		balls = board.balls,
		rocks = board.rocks,
		seed = board.seed,
		aim = aim,
		drop = Board.drop(board),
		bomb = board.bomb > 0,
		phase = phase,
		deep = board.event > 0,
	}
end

export type Outcome = {
	cleared: boolean, -- perfect clear
	deep: boolean, -- the 3D event just started
	marks: number, -- marker chests that reached the top
	line: { number }, -- the tube before it merged
	steps: { number }, -- each merge, see Sim.mergeLine
}

-- Applies a finished volley.
function Board.advance(board: Board, v: Sim.Volley, random: Random): Outcome
	board.score = math.min(board.score + v.damage, 1e300)
	local topBefore = board.top
	local balls = table.clone(v.returned)
	local line = table.clone(balls)
	local steps = Sim.mergeLine(balls)
	board.balls = balls
	settle(board, topBefore)
	local outcome: Outcome = { cleared = false, deep = false, marks = 0, line = line, steps = steps }

	local rocks: { Sim.Rock } = {}
	for _, rock in v.rocks do
		if rock.hp > 0 then
			if rock.t then
				rock.t -= 1
				if rock.t <= 0 then
					continue -- the missile takes off
				end
			end
			table.insert(rocks, rock)
		end
	end
	board.rocks = rocks

	local afterRing = board.ring > 0
	board.bomb, board.ring = 0, 0
	if #rocks == 0 then
		board.event = 0
		if afterRing then
			for _ = 1, 3 do
				nextRow(board, random)
			end
		else
			starRing(board)
			outcome.cleared = true
		end
	else
		-- An almost empty board gets more than one row.
		local rows = 1
		if #rocks <= 2 and Board.highest(board) < FIRST_Y + ROW * 2.5 then
			rows = 2
		end
		for _ = 1, rows do
			nextRow(board, random)
		end
		if board.event > 1 then
			board.event -= 1
			deepen(board, random)
		elseif board.event == 1 then
			flatten(board)
		elseif board.row >= board.deep and #board.rocks >= 5 and deepen(board, random) then
			outcome.deep = true
			board.event = Rules.DEEP_SHOTS
			board.deep = board.row + Rules.DEEP_EVERY + random(0, Rules.DEEP_EXTRA)
		end
	end
	for i = #board.marks, 1, -1 do
		if board.marks[i].y >= Sim.DEAD_Y - ROW - 0.5 then
			table.remove(board.marks, i)
			outcome.marks += 1
		end
	end
	changed(board, random)
	return outcome
end

-- Adds balls to the end of the tube (vault, reward dial, bought balls).
function Board.give(board: Board, levels: { number }, random: Random)
	local topBefore = board.top
	for _, level in levels do
		table.insert(board.balls, math.min(level, Sim.MAX_LEVEL))
	end
	Sim.mergeLine(board.balls)
	settle(board, topBefore)
	changed(board, random)
end

-- Where the press would put every block. Each block can be squashed only once,
-- so the board never turns into one solid lump.
local function pressed(board: Board): { [Sim.Rock]: number }
	local order = table.clone(board.rocks)
	table.sort(order, function(a: Sim.Rock, b: Sim.Rock): boolean
		return if a.y == b.y then a.id < b.id else a.y < b.y
	end)
	local heights: { [Sim.Rock]: number } = {}
	local before, y = FIRST_Y - 1, FIRST_Y - 1
	for _, rock in order do
		y += (rock.y - before) * (if rock.f == 1 then 0.5 else 1)
		before = rock.y
		heights[rock] = y
	end
	return heights
end

-- Power-ups ---------------------------------------------------------------------

-- Why a power-up can't be used right now, or nil if it can.
function Board.blocked(board: Board, id: string): string?
	if board.over then
		return "This run is over. Only a revive can bring it back!"
	end
	if id == "sort" then
		return if #board.balls < 2 then "You need at least two balls for that!" else nil
	end
	if id == "bomb" then
		return if board.bomb > 0 then "Your bomb is ready. Take your shot!" else nil
	end
	local top = Board.highest(board)
	if top == 0 then
		return "There are no blocks to use it on!"
	end
	if id == "lift" and top + ROW * Rules.LIFT_ROWS >= Sim.DEAD_Y then
		return "No room! Your blocks are too close to the top."
	end
	if id == "press" then
		if top < FIRST_Y + 0.5 then
			return "Your blocks are already at the bottom!"
		end
		local after = 0
		for _, y in pressed(board) do
			after = math.max(after, y)
		end
		if after > top - ROW * 0.4 or after >= Sim.DEAD_Y then
			return "Your blocks are squashed already. A Nova Bomb would help!"
		end
	end
	return nil
end

-- Brings a run that is over back to life: everything near the top is cleared.
function Board.revive(board: Board, random: Random)
	local low: { Sim.Rock } = {}
	for _, rock in board.rocks do
		if rock.y < FIRST_Y + ROW * (Rules.REVIVE_ROWS - 0.5) then
			table.insert(low, rock)
		end
	end
	board.rocks = low
	if #low == 0 then
		nextRow(board, random)
	end
	changed(board, random)
end

-- Uses a power-up. Check Board.blocked first.
function Board.use(board: Board, id: string, random: Random)
	if id == "bomb" then
		board.bomb = 1 -- the next first ball carries it
	elseif id == "press" then
		local heights = pressed(board)
		for _, mark in board.marks do
			-- A marker stays just above the block it was above.
			local under: Sim.Rock? = nil
			for _, rock in board.rocks do
				if rock.y <= mark.y and (not under or rock.y > under.y) then
					under = rock
				end
			end
			if under then
				mark.y = heights[under] + (mark.y - under.y) * 0.5
			end
		end
		for rock, y in heights do
			rock.y = y
			if rock.f == 1 then
				rock.f = 0.55
			end
		end
	elseif id == "lift" then
		for _ = 1, Rules.LIFT_ROWS do
			nextRow(board, random, true)
		end
		if board.event > 0 then
			deepen(board, random)
		end
	elseif id == "sort" then
		local topBefore = board.top
		table.sort(board.balls, bigger)
		Sim.mergeLine(board.balls)
		settle(board, topBefore)
	end
	changed(board, random)
end

return Board
