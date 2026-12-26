-- Plays the real game rules with a bot and prints how runs go.
--   luau -O2 --codegen tools/Pacing.luau
--   luau -O2 --codegen tools/Pacing.luau -a careful 2 10    (kind of player, seed, runs)
local Sim = require("../src/shared/Sim")
local Rules = require("../src/shared/Rules")
local Board = require("../src/shared/Board")

local AIMING_SECONDS = 3 -- lining up a shot, balls riding home and merging
local MAX_SHOTS = 700

local function rollItem(items: any)
	local at = math.random() * 100
	for _, item in Rules.Items do
		at -= item.weight
		if at <= 0 then
			items[item.id] += 1
			return
		end
	end
end

-- tries: 1 = shoots anywhere (small kid), more = a careful player
local function play(seed: number, tries: number, usesItems: boolean)
	math.randomseed(seed)
	local items: any = table.clone(Rules.STARTING_ITEMS)
	local board = Board.new(math.random)
	local time, shots, ballSum, steps, shards, saves, clears, used, hits, value, longest = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	local log = {}
	local function got(result: any)
		for _ = 1, result.items do
			rollItem(items)
		end
		shards += result.shards
		if shards >= Rules.SHARDS then
			shards -= Rules.SHARDS
			for _ = 1, Rules.VAULT_ITEMS do
				rollItem(items)
			end
			Board.give(board, { Board.drop(board) + 2, Board.drop(board) + 2 }, math.random)
		end
	end
	local function use(id: string): boolean
		if items[id] < 1 or Board.blocked(board, id) then
			return false
		end
		items[id] -= 1
		used += 1
		Board.use(board, id, math.random)
		return true
	end
	while shots < MAX_SHOTS do
		local best, bestScore = nil, -1
		for _ = 1, tries do
			local try = Sim.finish(Sim.newVolley(Board.shot(board, math.random(-1000, 1000), math.random(0, Sim.PHASES - 1))))
			local score = 0
			for i, rock in try.rocks do
				score += (board.rocks[i].hp - rock.hp) / rock.max * rock.y
			end
			if score > bestScore then
				best, bestScore = try, score
			end
		end
		local v = best :: Sim.Volley
		shots += 1
		ballSum += #board.balls
		steps += v.steps
		longest = math.max(longest, v.steps)
		for _, level in board.balls do
			value += 2 ^ level
		end
		hits += v.damage
		time += v.steps / Sim.STEPS_PER_SECOND + AIMING_SECONDS
		local outcome = Board.advance(board, v, math.random)
		got({ shards = v.shards, items = v.items + outcome.marks })
		clears += if outcome.cleared then 1 else 0
		if board.prize > 0 then
			local at, pick = math.random() * 100, 1
			for i, odds in Rules.PRIZE_ODDS do
				at -= odds
				if at <= 0 then
					pick = i
					break
				end
			end
			Board.give(board, { math.max(1, board.prize + Rules.PRIZE_STEPS[pick]) }, math.random)
			board.prize = 0
		end
		if shots % 10 == 0 and shots <= 60 then
			table.insert(log, `{shots}:r{board.row}/{#board.balls}b/{2 ^ board.top}`)
		end
		if usesItems then
			if #board.balls >= 7 then
				use("sort")
			end
			if Board.highest(board) < Sim.FIRST_Y + Sim.ROW * 2 then
				use("lift")
			end
			if Board.highest(board) >= Sim.DANGER_Y - 0.1 and (use("press") or use("bomb")) then
				saves += 1
			end
		end
		if board.over then
			break
		end
	end
	return {
		minutes = time / 60, shots = shots, row = board.row, score = board.score, top = 2 ^ board.top,
		text = `row {board.row} after {shots} shots, {string.format("%.1f", time / 60)} min{if board.over then "" else " (STILL GOING)"}, score {string.format("%.3g", board.score)}, top ball {string.format("%.3g", 2 ^ board.top)}, {string.format("%.1f", ballSum / shots)} balls, {string.format("%.1f", hits / value)} hits per ball, shot {string.format("%.1f", steps / shots / 120)}s (longest {string.format("%.0f", longest / 120)}s), {clears} clears, {saves} times saved, {used} power-ups\n      {table.concat(log, " ")}`,
	}
end

local kinds: any = {
	random = { 1, true },
	casual = { 2, true },
	careful = { 6, true },
	noitems = { 2, false },
}
local kind, seed, runs = ...
local function report(name: string, first: number, count: number)
	local rows = {}
	print(name)
	for i = first, first + count - 1 do
		local result = play(i, kinds[name][1], kinds[name][2])
		table.insert(rows, result.minutes)
		print("   " .. result.text)
	end
	table.sort(rows)
	print(`   middle run: {string.format("%.1f", rows[(#rows + 1) // 2])} min`)
end
if kind then
	report(kind, tonumber(seed) or 1, tonumber(runs) or 5)
else
	for name in kinds do
		report(name, 1, 5)
	end
end
