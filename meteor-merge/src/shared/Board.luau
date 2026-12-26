--!strict
--[[
	Board: what happens between shots. Balls go back in the rack, the rocks move
	up a row and a new row arrives. Clear every rock and a star ring appears. If a rock crosses the line the board is
	"over": the run waits (for as long as you like) until a power-up saves it or
	you end the run. Only the server uses this for real; clients get the result.
]]

local Sim = require("./Sim")
local Rules = require("./Rules")

export type Board = {
	wave: number,
	turn: number, -- goes up with every change, so shots can't be repeated
	balls: { number }, -- levels, in launch order
	rocks: { Sim.Rock },
	seed: number,
	charge: number, -- towards the next nova ball
	score: number,
	top: number, -- biggest ball level made this run
	over: boolean,
	ring: number, -- shots left at the bonus star ring (0 = normal play)
	meter: number, -- rocks broken towards the next chest
	chest: boolean, -- the next row brings a chest
}

-- The upgrades and perks that change how a board plays.
export type Gear = {
	power: number,
	slots: number,
	bounce: number,
	blast: number,
	shower: number,
	strong: number, -- perk
	head: number, -- perk
	lucky: number, -- perk
}

export type Random = (low: number?, high: number?) -> number

local Board = {}

local function bigger(a: number, b: number): boolean
	return a > b
end

-- A new ball: usually the smallest size, sometimes one or two sizes up, and
-- never the same as its neighbour, so the rack stays full of different balls.
local function dropBall(balls: { number }, drop: number, random: Random)
	local chance = random()
	local level = drop + (if chance < 0.5 then 0 elseif chance < 0.8 then 1 else 2)
	if level == balls[#balls] then
		level = if level == drop then drop + 1 else drop
	end
	table.insert(balls, math.min(level, Sim.MAX_LEVEL))
end

local function spawnRow(board: Board, random: Random, gold: boolean?)
	local wave = board.wave
	local hp = Rules.rockHp(wave)
	local columns = {}
	for c = 1, Sim.COLUMNS do
		columns[c] = c
	end
	for i = Sim.COLUMNS, 2, -1 do
		local j = random(1, i)
		columns[i], columns[j] = columns[j], columns[i]
	end
	local function add(kind: number, scale: number)
		local c = table.remove(columns) :: number
		local size = math.max(1, math.floor(hp * scale))
		table.insert(board.rocks, { c = c, r = 1, hp = size, max = size, k = kind, g = gold })
	end
	if gold then
		for _ = 1, 4 do
			add(Sim.DIAMOND, 1)
		end
		return
	end
	if board.chest then
		board.chest = false
		add(Sim.CHEST, 1)
	end
	if wave > 10 and random() < 0.1 then
		add(Sim.MISSILE, 2)
		board.rocks[#board.rocks].t = Rules.MISSILE_SHOTS
	end
	-- A free ball in many rows, and always in the first few.
	if wave <= 5 or random() < 0.45 then
		local c = table.remove(columns) :: number
		table.insert(board.rocks, { c = c, r = 1, hp = 1, max = 1, k = Sim.ORB })
	end
	if wave > 6 and random() < 0.16 then
		add(Sim.BOMB, 0.8)
	end
	local count = if wave <= 3 then 2 else random(2, 4)
	for _ = 1, math.min(count, #columns - 1) do
		local scale = 0.6 + random() * 0.8
		if wave > 8 and random() < 0.12 then
			scale *= 2.2
		end
		local shape = random()
		add(
			if shape < 0.25 then Sim.ROUND elseif shape < 0.45 then Sim.DIAMOND elseif shape < 0.65 then Sim.TRIANGLE else Sim.BOX,
			scale
		)
	end
end

-- The bonus after a perfect clear: a circle of tough stars that pay a lot.
local RING = { { 0, 2 }, { 1, 2 }, { 2, 1 }, { 2, 0 }, { 2, -1 }, { 1, -2 }, { 0, -2 }, { -1, -2 }, { -2, -1 }, { -2, 0 }, { -2, 1 }, { -1, 2 } }

local function spawnRing(board: Board)
	local hp = math.floor(Rules.rockHp(board.wave) * Rules.RING_HP)
	for _, at in RING do
		table.insert(board.rocks, { c = 3 + at[1], r = 4 + at[2], hp = hp, max = hp, k = Sim.STAR })
	end
	board.ring = Rules.RING_SHOTS
end

local function countBroken(board: Board, broken: number, gear: Gear)
	board.meter += broken
	local need = Rules.chestRocks(gear.lucky)
	if board.meter >= need and not board.chest then
		board.meter = math.min(board.meter - need, need - 1)
		board.chest = true
	end
end

local function rise(board: Board)
	local kept = {}
	for _, rock in board.rocks do
		rock.r += 1
		if not (rock.k == Sim.ORB and rock.r >= Sim.ROWS) then
			table.insert(kept, rock)
		end
	end
	board.rocks = kept
end

local function checkOver(board: Board)
	board.over = false
	for _, rock in board.rocks do
		if rock.r >= Sim.ROWS then
			board.over = true
			return
		end
	end
end

local function changed(board: Board, random: Random)
	board.turn += 1
	board.seed = random(1, 2 ^ 30)
end

-- Lifts old small balls to today's ball level, and makes room when the rack is
-- too full.
function Board.tidy(board: Board, gear: Gear)
	local low = Rules.dropLevel(gear.power, gear.strong)
	local balls = board.balls
	for i, level in balls do
		balls[i] = math.clamp(level, low, Sim.MAX_LEVEL)
	end
	local limit = Rules.maxBalls(gear.slots)
	while #balls > limit do
		-- Fuse the smallest pair, wherever it is; no pair: let the smallest go.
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
	for _, level in balls do
		board.top = math.max(board.top, level)
	end
end

-- Power upgrades double every ball you have, not just new ones.
function Board.double(board: Board, gear: Gear)
	for i, level in board.balls do
		board.balls[i] = math.min(level + 1, Sim.MAX_LEVEL)
	end
	Board.tidy(board, gear)
end

function Board.new(gear: Gear, random: Random): Board
	local board: Board = {
		wave = Rules.startWave(gear.head),
		turn = 1,
		balls = {},
		rocks = {},
		seed = random(1, 2 ^ 30),
		charge = 0,
		score = 0,
		top = Rules.dropLevel(gear.power, gear.strong) + 2,
		over = false,
		ring = 0,
		meter = 0,
		chest = false,
	}
	for _ = 1, Rules.START_BALLS do
		dropBall(board.balls, Rules.dropLevel(gear.power, gear.strong), random)
	end
	for _ = 1, 3 do
		rise(board)
		spawnRow(board, random)
	end
	return board
end

function Board.shot(board: Board, aim: number, gear: Gear): Sim.Shot
	return {
		balls = board.balls,
		rocks = board.rocks,
		seed = board.seed,
		aim = aim,
		bounces = Rules.bounces(gear.bounce),
		blast = Rules.blast(gear.blast),
		drop = Rules.dropLevel(gear.power, gear.strong),
		nova = board.charge >= Rules.NOVA_CHARGE,
	}
end

function Board.combo(v: Sim.Volley): number
	return v.broken + v.merges
end

export type Outcome = {
	cleared: boolean, -- perfect clear
	line: { number }, -- the rack before it merged
	steps: { number }, -- each merge, see Sim.mergeLine
}

-- Applies a finished volley.
function Board.advance(board: Board, v: Sim.Volley, gear: Gear, random: Random): Outcome
	local drop = Rules.dropLevel(gear.power, gear.strong)
	if board.charge >= Rules.NOVA_CHARGE then
		board.charge = 0
	end
	board.score = math.min(board.score + v.score, 1e300)

	local balls = table.clone(v.returned)
	local gained = 1 + v.orbs
	if random() < Rules.showerChance(gear.shower) then
		gained += 1
	end
	for _ = 1, gained do
		dropBall(balls, drop, random)
	end
	for i, level in balls do
		balls[i] = math.max(level, drop)
	end
	local line = table.clone(balls)
	local steps = Sim.mergeLine(balls)
	board.balls = balls
	Board.tidy(board, gear)
	board.charge = math.min(board.charge + Board.combo(v) + #steps, Rules.NOVA_CHARGE)
	local outcome: Outcome = { cleared = false, line = line, steps = steps }

	countBroken(board, v.broken, gear)

	local rocks = {}
	local cleared = true
	for _, rock in v.rocks do
		if rock.hp > 0 then
			if rock.t then
				rock.t -= 1
				if rock.t <= 0 then
					continue -- the missile takes off
				end
			end
			table.insert(rocks, rock)
			if rock.k ~= Sim.ORB then
				cleared = false
			end
		end
	end
	board.rocks = rocks
	changed(board, random)

	if board.ring > 0 then
		-- Nothing rises while the stars are out.
		board.ring -= 1
		if not cleared and board.ring > 0 then
			return outcome
		end
		board.ring = 0
		board.rocks = {}
		for _ = 1, 4 do
			board.wave += 1
			rise(board)
			spawnRow(board, random)
		end
		return outcome
	elseif cleared then
		board.wave += Rules.CLEAR_SKIP
		board.rocks = {}
		spawnRing(board)
		outcome.cleared = true
		return outcome
	end
	board.wave += 1
	rise(board)
	spawnRow(board, random)
	checkOver(board)
	return outcome
end

-- Power-ups ---------------------------------------------------------------------

-- Why a power-up can't be used right now, or nil if it can.
function Board.blocked(board: Board, id: string): string?
	if board.over and not Rules.ItemById[id].rescue then
		return "That can't save this run. Try a Star Bomb or Gravity Press!"
	end
	local solid, top = 0, 0
	for _, rock in board.rocks do
		if rock.k ~= Sim.ORB then
			solid += 1
			top = math.max(top, rock.r)
		end
	end
	if board.ring > 0 and id ~= "fuse" then
		return "Save it! The star ring can't hurt you."
	end
	if solid == 0 and (id == "bomb" or id == "press") then
		return "There are no rocks to hit!"
	end
	if id == "gold" and top >= Sim.ROWS - 1 then
		return "No room! Your rocks are too close to the line."
	end
	if id == "press" and top <= 1 then
		return "Your rocks are already at the bottom!"
	end
	return nil
end

export type ItemResult = { broken: number, pay: number, chests: number }

-- Uses a power-up. Check Board.blocked first.
function Board.use(board: Board, id: string, gear: Gear, random: Random): ItemResult
	local result: ItemResult = { broken = 0, pay = 0, chests = 0 }
	if id == "bomb" then
		local rows: { [number]: boolean } = {}
		local left = Rules.BOMB_ROWS
		for r = Sim.ROWS + 1, 1, -1 do
			local solid = false
			for _, rock in board.rocks do
				solid = solid or (rock.r == r and rock.k ~= Sim.ORB)
			end
			if solid and left > 0 then
				rows[r] = true
				left -= 1
			end
		end
		local kept = {}
		for _, rock in board.rocks do
			if rows[rock.r] and rock.k ~= Sim.ORB then
				result.broken += 1
				result.pay += Sim.payFor(rock)
				board.score = math.min(board.score + rock.max, 1e300)
				if rock.k == Sim.CHEST then
					result.chests += 1
					for _ = 1, Sim.CHEST_BALLS do
						table.insert(board.balls, Rules.dropLevel(gear.power, gear.strong))
					end
				end
			else
				table.insert(kept, rock)
			end
		end
		board.rocks = kept
		countBroken(board, result.broken, gear)
		Board.tidy(board, gear)
	elseif id == "press" then
		-- One rock per column, holding everything that was in it. Chests stay chests.
		local columns: { [number]: Sim.Rock } = {}
		local orbs = {}
		for _, rock in board.rocks do
			if rock.k == Sim.ORB then
				table.insert(orbs, rock)
				continue
			end
			local base = columns[rock.c]
			if base then
				base.hp += rock.hp
				base.max += rock.max
				base.k = if base.k == Sim.CHEST or rock.k == Sim.CHEST then Sim.CHEST else base.k
				base.g = base.g or rock.g
				base.t = nil
				if base.k == Sim.MISSILE then
					base.k = Sim.BOX
				end
			else
				rock.r = 1
				columns[rock.c] = rock
			end
		end
		board.rocks = {}
		for _, rock in columns do
			table.insert(board.rocks, rock)
		end
		for _, orb in orbs do
			if orb.r > 1 or not columns[orb.c] then
				table.insert(board.rocks, orb)
			end
		end
	elseif id == "fuse" then
		local balls = board.balls
		table.sort(balls, bigger)
		local i = #balls
		while i > 1 do
			if balls[i] == balls[i - 1] then
				table.remove(balls, i)
				balls[i - 1] += 1
				table.sort(balls, bigger)
				i = #balls
			else
				i -= 1
			end
		end
		for index in balls do
			balls[index] += 1
		end
		Board.tidy(board, gear)
	elseif id == "gold" then
		rise(board)
		spawnRow(board, random, true)
	end
	changed(board, random)
	checkOver(board)
	return result
end

return Board
