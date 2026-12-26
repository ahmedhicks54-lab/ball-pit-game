-- Plays the real game rules with a bot and prints how runs go.
--   luau -O2 --codegen tools/Pacing.luau
--   luau -O2 --codegen tools/Pacing.luau -a careful 2     (one kind of player, one seed)
local Sim = require("../src/shared/Sim")
local Rules = require("../src/shared/Rules")
local Board = require("../src/shared/Board")

local HOURS = 1.5
local AIMING_SECONDS = 1.5 -- how long a person takes to line up a shot

local function newUp()
	return { power = 0, slots = 0, bounce = 0, blast = 0, shower = 0, greed = 0 }
end

-- tries: 1 = shoots anywhere (small kid / auto), more = a careful player
local function play(name: string, seed: number, tries: number, usesItems: boolean)
	math.randomseed(seed)
	local up, perks = newUp(), { head = 0, coins = 0, strong = 0, lucky = 0 }
	local coins, time, best, stars, chests, rings = 0, 0, 0, 0, 0, 0
	local items: { [string]: number } = table.clone(Rules.STARTING_ITEMS) :: any
	local function gear(): any
		local g: any = table.clone(up)
		g.strong, g.head, g.lucky = perks.strong, perks.head, perks.lucky
		return g
	end
	local board = Board.new(gear(), math.random)
	local runStart, saves, log = 0, 0, {}
	local turns, seconds, longest, ballSum, early = 0, 0, 0, 0, 0

	local function openChest()
		chests += 1
		coins += Rules.CHEST_COINS * Rules.rockHp(board.wave)
		if math.random() > Rules.CHEST_ITEM and chests > 1 then
			return
		end
		local roll = math.random(1, 100)
		for _, item in Rules.Items do
			roll -= item.weight
			if roll <= 0 then
				items[item.id] += 1
				break
			end
		end
	end
	local function broke(opened: number)
		for _ = 1, opened do
			openChest()
		end
	end

	while time < HOURS * 3600 do
		local v, bestScore = nil, -1
		for _ = 1, tries do
			local try = Sim.finish(Sim.newVolley(Board.shot(board, math.random(-800, 800), gear())))
			local score = 0
			for i, rock in try.rocks do
				score += (board.rocks[i].hp - rock.hp) / rock.max * rock.r
			end
			if score > bestScore then
				v, bestScore = try, score
			end
		end
		local volley = v :: Sim.Volley
		local s = volley.steps / Sim.STEPS_PER_SECOND
		seconds += s
		longest = math.max(longest, s)
		turns += 1
		ballSum += #board.balls
		if turns == 20 then
			early = ballSum / turns
		end
		time += s / (if best >= Rules.FAST_WAVE then 2 else 1) + AIMING_SECONDS
		coins += volley.pay * Rules.greed(up.greed) * Rules.starCoins(perks.coins) * Rules.comboBonus(Board.combo(volley))
		if Board.advance(board, volley, gear(), math.random).cleared then
			rings += 1
		end
		broke(volley.chests)
		best = math.max(best, board.wave)

		if usesItems then
			for _, id in { "fuse", "gold" } do
				if items[id] > 0 and not Board.blocked(board, id) and #board.balls > 6 and math.random() < 0.2 then
					items[id] -= 1
					Board.use(board, id, gear(), math.random)
				end
			end
			if board.over then
				for _, id in { "press", "bomb" } do
					if board.over and items[id] > 0 then
						items[id] -= 1
						saves += 1
						local r = Board.use(board, id, gear(), math.random)
						coins += r.pay
						broke(r.chests)
					end
				end
			end
		end
		if board.over then
			local won = Rules.starsFor(board.wave, Rules.startWave(perks.head))
			stars += won
			table.insert(log, `w{board.wave}/{math.ceil((time - runStart) / 60)}m/{won}*`)
			runStart = time
			while true do
				local pick: any, cost = nil, stars + 1
				for _, perk in Rules.Perks do
					local level = (perks :: any)[perk.id]
					if level < perk.max and Rules.perkPrice(perk, level) < cost then
						pick, cost = perk, Rules.perkPrice(perk, level)
					end
				end
				if not pick then
					break
				end
				stars -= cost;
				(perks :: any)[pick.id] += 1
			end
			up = newUp()
			up.power = Rules.startPower(perks.head)
			coins = 0
			board = Board.new(gear(), math.random)
		end
		while true do
			local pick: any, cost = nil, math.huge
			for _, u in Rules.Upgrades do
				local level = (up :: any)[u.id]
				if level < u.max and Rules.price(u, level) < cost then
					pick, cost = u, Rules.price(u, level)
				end
			end
			if not pick or cost > coins then
				break
			end
			coins -= cost;
			(up :: any)[pick.id] += 1
			if pick.id == "power" then
				Board.double(board, gear())
			else
				Board.tidy(board, gear())
			end
		end
	end
	print(`{name} #{seed}: best wave {best} (rocks {string.format("%.1e", Rules.rockHp(best))}), {turns} shots, {string.format("%.1f", ballSum / turns)} balls ({string.format("%.1f", early)} early), volley {string.format("%.1f", seconds / turns)}s avg {string.format("%.1f", longest)}s max, {chests} chests, {rings} clears, {saves} rescues, now p{up.power} s{up.slots} b{up.bounce} x{up.blast} e{up.shower} g{up.greed}`)
	print("   runs: " .. table.concat(log, " ", 1, math.min(#log, 14)) .. (if board.wave > 1 then `  still going at w{board.wave}` else ""))
end

local kinds = {
	casual = function(seed) play("casual ", seed, 1, true) end,
	careful = function(seed) play("careful", seed, 5, true) end,
	noitems = function(seed) play("casual, no power-ups", seed, 1, false) end,
}
local kind, seed = ...
if kind then
	kinds[kind](tonumber(seed) or 1)
else
	for _, run in kinds do
		run(1)
	end
end
