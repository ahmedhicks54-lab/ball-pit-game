--!strict
--!native
--!optimize 2
--[[
	Sim: the whole ball game as plain maths, with no Roblox parts in it.

	One "volley" is one shot: every ball launches in turn, bounces off rocks,
	bumps other balls (and later fuses with them in the air) and finally drops
	out of the bottom. The same code runs in three places and gives the same answer:
	  * on your own device, so the shot starts the moment you let go,
	  * on the server, which decides what really happened (the player only ever
	    sends an aim, so there is nothing to cheat with),
	  * on everyone else's device, so they can watch your board live.

	To stay identical everywhere it only uses + - * / and sqrt, and its own
	random numbers. Please don't add sin/cos/math.random here.

	Board coordinates: x goes 0..WIDTH, y goes up from 0 (the drain).
]]

local Sim = {}

Sim.COLUMNS = 6
Sim.CELL = 2 -- board units per rock
Sim.FLOOR = 1 -- gap under the lowest row
Sim.ROWS = 10 -- a rock reaching this row overflows the board
Sim.WIDTH = Sim.COLUMNS * Sim.CELL
Sim.HEIGHT = Sim.FLOOR + Sim.ROWS * Sim.CELL + 1.5
Sim.LAUNCH_X = Sim.WIDTH / 2
Sim.LAUNCH_Y = Sim.HEIGHT - 0.8
Sim.RADIUS = 0.62
Sim.STEPS_PER_SECOND = 120
Sim.AIM_STEPS = 1000 -- aims are whole numbers from -AIM_STEPS to AIM_STEPS
Sim.GOLD_PAY = 5 -- how much extra the special rocks pay
Sim.MISSILE_PAY = 8
Sim.STAR_PAY = 6
Sim.CHEST_BALLS = 4
Sim.MAX_LEVEL = 1000 -- the number 2^1000; bigger ones stop being real numbers

Sim.BOX = 1
Sim.ROUND = 2
Sim.ORB = 3 -- free ball: fly through it to collect it
Sim.BOMB = 4 -- hurts everything around it when it breaks
Sim.CHEST = 5 -- pours out balls when it breaks
Sim.DIAMOND = 6
Sim.TRIANGLE = 7
Sim.MISSILE = 8 -- takes off after a couple of shots; clears its column if you break it first
Sim.STAR = 9 -- the bonus ring after a perfect clear

local COLUMNS, CELL, FLOOR, ROWS = Sim.COLUMNS, Sim.CELL, Sim.FLOOR, Sim.ROWS
local WIDTH, HEIGHT, RADIUS = Sim.WIDTH, Sim.HEIGHT, Sim.RADIUS
local MAX_LEVEL = Sim.MAX_LEVEL
local BOX, ORB, BOMB, CHEST, DIAMOND = Sim.BOX, Sim.ORB, Sim.BOMB, Sim.CHEST, Sim.DIAMOND
local TRIANGLE, MISSILE, STAR = Sim.TRIANGLE, Sim.MISSILE, Sim.STAR

local DT = 1 / Sim.STEPS_PER_SECOND
local GRAVITY = 27
local LAUNCH_SPEED = 27
local LAUNCH_GAP = 9 -- steps between balls
local HALF_BOX = 0.93
local HALF_DIAMOND = 0.7
local ROOT_HALF = 0.7071067811865476 -- a diamond is a box turned 45 degrees
local ROUND_RADIUS = 0.95
local ORB_REACH = 0.62
local WALL_BOUNCE = 0.88
local ROCK_BOUNCE = 0.72
local MIN_REBOUND = 8.5 -- rocks always kick balls away, so nothing comes to rest
local MAX_SPEED = 34
local MERGE_HOP = 9
local MAX_STEPS = 120 * 20 -- after this every ball drops straight out
local NOVA_DAMAGE = 10
local BOMB_DAMAGE = 3

-- c, r: column and row (row 1 is the lowest); k: kind; g: gold rock, pays
-- extra; t: shots left before a missile takes off
export type Rock = { c: number, r: number, hp: number, max: number, k: number, g: boolean?, t: number? }

export type Ball = {
	id: number,
	level: number,
	x: number,
	y: number,
	vx: number,
	vy: number,
	hits: number, -- rock bounces left; at 0 the ball fades and falls through
	state: number, -- 0 waiting, 1 flying, 2 faded, 3 gone
	nova: boolean,
	loot: boolean, -- fell out of a chest or star
	last: Rock?,
}

export type Shot = {
	balls: { number }, -- the level of each ball, in launch order
	rocks: { Rock },
	seed: number,
	aim: number,
	bounces: number,
	blast: number, -- air fusion: 0 = balls only bounce off each other, more = they
	-- also fuse in the air, with a shockwave this wide
	drop: number, -- smallest ball that chests pour out
	nova: boolean,
}

export type Volley = {
	balls: { Ball },
	rocks: { Rock },
	grid: { [number]: Rock },
	steps: number,
	queue: number, -- how many balls the launcher fires (loot balls come after)
	launched: number,
	flying: number,
	dirX: number,
	dirY: number,
	bounces: number,
	blast: number,
	drop: number,
	rng: number,
	done: boolean,
	-- results
	returned: { number },
	broken: number,
	damage: number,
	score: number, -- added-up size of every broken rock
	pay: number, -- the same, with gold rocks counting extra; this pays the coins
	merges: number,
	orbs: number,
	chests: number,
	top: number, -- highest level made
	-- the client sets this to draw effects
	on: ((kind: string, a: any, b: any, c: any) -> ())?,
}

function Sim.value(level: number): number
	return 2 ^ level
end

-- Turns a whole-number aim into a direction (always pointing downwards).
function Sim.direction(aim: number): (number, number)
	local t = aim / Sim.AIM_STEPS * 0.9
	local d = 1 + t * t
	return 2 * t / d, -(1 - t * t) / d
end

-- The nearest whole-number aim for a direction in board space.
function Sim.aimFor(dx: number, dy: number): number
	local length = math.sqrt(dx * dx + dy * dy)
	if length < 1e-6 then
		return 0
	end
	dx /= length
	dy = math.min(dy / length, -0.02)
	local t = dx / (1 - dy)
	return math.clamp(math.round(t / 0.9 * Sim.AIM_STEPS), -Sim.AIM_STEPS, Sim.AIM_STEPS)
end

function Sim.cellCenter(c: number, r: number): (number, number)
	return (c - 0.5) * CELL, FLOOR + (r - 0.5) * CELL
end

local function key(c: number, r: number): number
	return r * 16 + c
end

function Sim.copyRocks(rocks: { Rock }): { Rock }
	local copy: { Rock } = {}
	for i, rock in rocks do
		copy[i] = table.clone(rock) :: Rock
	end
	return copy
end

function Sim.newVolley(shot: Shot): Volley
	local rocks = Sim.copyRocks(shot.rocks)
	local grid: { [number]: Rock } = {}
	for _, rock in rocks do
		grid[key(rock.c, rock.r)] = rock
	end
	local dirX, dirY = Sim.direction(shot.aim)
	local balls: { Ball } = {}
	local top = 0
	for i, level in shot.balls do
		top = math.max(top, level)
		balls[i] = {
			id = i,
			level = level,
			x = Sim.LAUNCH_X,
			y = Sim.LAUNCH_Y,
			vx = 0,
			vy = 0,
			hits = shot.bounces,
			state = 0,
			nova = shot.nova and i == 1,
			loot = false,
			last = nil,
		}
	end
	return {
		balls = balls,
		rocks = rocks,
		grid = grid,
		steps = 0,
		queue = #balls,
		launched = 0,
		flying = 0,
		dirX = dirX,
		dirY = dirY,
		bounces = shot.bounces,
		blast = shot.blast,
		drop = shot.drop,
		rng = shot.seed % 2147483646 + 1,
		done = #balls == 0,
		returned = {},
		broken = 0,
		damage = 0,
		score = 0,
		pay = 0,
		merges = 0,
		orbs = 0,
		chests = 0,
		top = top,
		on = nil,
	}
end

-- 0..1, the same sequence on every device
local function random(v: Volley): number
	v.rng = (v.rng * 16807) % 2147483647
	return v.rng / 2147483647
end

-- What a broken rock pays, as a multiple of its size.
function Sim.payFor(rock: Rock): number
	local pay = rock.max
	if rock.k == MISSILE then
		pay *= Sim.MISSILE_PAY
	elseif rock.k == STAR then
		pay *= Sim.STAR_PAY
	end
	return if rock.g then pay * Sim.GOLD_PAY else pay
end

-- Balls that pop out of a chest or star, tumble down and join the rack.
local function pour(v: Volley, rock: Rock, count: number)
	local x, y = (rock.c - 0.5) * CELL, FLOOR + (rock.r - 0.5) * CELL
	for _ = 1, count do
		local ball: Ball = {
			id = #v.balls + 1,
			level = math.min(v.drop + math.floor(random(v) * 3), MAX_LEVEL),
			x = x,
			y = y,
			vx = (random(v) - 0.5) * 14,
			vy = 9 + random(v) * 7,
			hits = 0,
			state = 2,
			nova = false,
			loot = true,
			last = nil,
		}
		table.insert(v.balls, ball)
		v.flying += 1
		if v.on then
			v.on("loot", ball, rock, nil)
		end
	end
end

local hurt: (Volley, Rock, number, Ball?) -> ()

local function breakRock(v: Volley, rock: Rock)
	v.grid[key(rock.c, rock.r)] = nil
	v.broken += 1
	v.score += rock.max
	v.pay += Sim.payFor(rock)
	if rock.k == CHEST then
		v.chests += 1
	end
	if v.on then
		v.on("break", rock, nil, nil)
	end
	if rock.k == CHEST then
		pour(v, rock, Sim.CHEST_BALLS)
	elseif rock.k == STAR then
		pour(v, rock, 1)
	elseif rock.k == MISSILE then
		for r = 1, ROWS + 4 do
			local other = v.grid[key(rock.c, r)]
			if other and other.k ~= ORB then
				hurt(v, other, rock.max * BOMB_DAMAGE, nil)
			end
		end
	elseif rock.k == BOMB then
		for r = rock.r - 1, rock.r + 1 do
			for c = rock.c - 1, rock.c + 1 do
				local other = v.grid[key(c, r)]
				if other and other.k ~= ORB then
					hurt(v, other, rock.max * BOMB_DAMAGE, nil)
				end
			end
		end
	end
end

function hurt(v: Volley, rock: Rock, damage: number, ball: Ball?)
	if rock.hp <= 0 then
		return
	end
	v.damage += math.min(damage, rock.hp)
	rock.hp -= damage
	if v.on then
		v.on("hit", rock, damage, ball)
	end
	if rock.hp <= 0 then
		rock.hp = 0
		breakRock(v, rock)
	end
end

-- Triangle, point up: the three corners, going round anticlockwise.
local TRI_X = { -0.95, 0.95, 0 }
local TRI_Y = { -0.85, -0.85, 0.95 }

-- Which way and how far to push a ball out of a triangle (0 = not touching).
local function touchTriangle(dx: number, dy: number): (number, number, number)
	local bestD2, bestX, bestY = math.huge, 0, 0
	local inside = true
	for i = 1, 3 do
		local j = if i == 3 then 1 else i + 1
		local ax, ay = TRI_X[i], TRI_Y[i]
		local ex, ey = TRI_X[j] - ax, TRI_Y[j] - ay
		local px, py = dx - ax, dy - ay
		if ex * py - ey * px < 0 then
			inside = false
		end
		local along = math.clamp((px * ex + py * ey) / (ex * ex + ey * ey), 0, 1)
		local ox, oy = px - ex * along, py - ey * along
		local d2 = ox * ox + oy * oy
		if d2 < bestD2 then
			bestD2, bestX, bestY = d2, ox, oy
		end
	end
	local d = math.sqrt(bestD2)
	if d < 1e-6 then
		return 0, 1, RADIUS
	elseif inside then
		return -bestX / d, -bestY / d, d + RADIUS
	elseif d < RADIUS then
		return bestX / d, bestY / d, RADIUS - d
	end
	return 0, 0, 0
end

local function strike(v: Volley, ball: Ball, rock: Rock)
	hurt(v, rock, 2 ^ ball.level, ball)
	ball.hits -= 1
	if ball.hits <= 0 then
		ball.state = 2
		if v.on then
			v.on("fade", ball, nil, nil)
		end
	end
end

local function touchRock(v: Volley, ball: Ball, rock: Rock)
	local cx, cy = (rock.c - 0.5) * CELL, FLOOR + (rock.r - 0.5) * CELL
	local dx, dy = ball.x - cx, ball.y - cy
	local nx, ny, depth
	if rock.k == ORB then
		local reach = RADIUS + ORB_REACH
		if dx * dx + dy * dy < reach * reach then
			v.grid[key(rock.c, rock.r)] = nil
			rock.hp = 0
			v.orbs += 1
			if v.on then
				v.on("orb", rock, nil, nil)
			end
		end
		return
	elseif rock.k == BOX or rock.k == CHEST or rock.k == DIAMOND then
		local half = HALF_BOX
		local turned = rock.k == DIAMOND
		if turned then
			half = HALF_DIAMOND
			dx, dy = (dx + dy) * ROOT_HALF, (dy - dx) * ROOT_HALF
		end
		local px, py = math.clamp(dx, -half, half), math.clamp(dy, -half, half)
		local ox, oy = dx - px, dy - py
		local d2 = ox * ox + oy * oy
		if d2 >= RADIUS * RADIUS then
			return
		end
		if d2 > 1e-9 then
			local d = math.sqrt(d2)
			nx, ny, depth = ox / d, oy / d, RADIUS - d
		else
			nx, ny, depth = 0, 1, half - dy + RADIUS
		end
		if turned then
			nx, ny = (nx - ny) * ROOT_HALF, (nx + ny) * ROOT_HALF
		end
	elseif rock.k == TRIANGLE then
		nx, ny, depth = touchTriangle(dx, dy)
		if depth <= 0 then
			return
		end
	else
		local reach = RADIUS + ROUND_RADIUS
		local d2 = dx * dx + dy * dy
		if d2 >= reach * reach then
			return
		end
		local d = math.sqrt(d2)
		if d > 1e-6 then
			nx, ny, depth = dx / d, dy / d, reach - d
		else
			nx, ny, depth = 0, 1, reach
		end
	end

	if ball.nova then
		-- A nova ball ploughs straight through and hurts each rock once per pass.
		if ball.last ~= rock then
			ball.last = rock
			hurt(v, rock, 2 ^ ball.level * NOVA_DAMAGE, ball)
		end
		return
	end

	ball.x += nx * depth
	ball.y += ny * depth
	local along = ball.vx * nx + ball.vy * ny
	if along < 0 then
		local rebound = math.max(-along * ROCK_BOUNCE, MIN_REBOUND)
		-- A tiny random nudge stops a ball from bouncing on one spot forever.
		local nudge = (random(v) - 0.5) * 3
		ball.vx += (rebound - along) * nx - ny * nudge
		ball.vy += (rebound - along) * ny + nx * nudge
		strike(v, ball, rock)
	end
end

local function fuse(v: Volley, a: Ball, b: Ball)
	a.level = math.min(a.level + 1, MAX_LEVEL)
	a.x, a.y = (a.x + b.x) / 2, (a.y + b.y) / 2
	a.vx = (a.vx + b.vx) / 2 + (random(v) - 0.5) * 8
	a.vy = math.max((a.vy + b.vy) / 2, MERGE_HOP)
	a.hits = v.bounces
	a.nova = a.nova or b.nova
	a.last = nil
	b.state = 3
	v.flying -= 1
	v.merges += 1
	v.top = math.max(v.top, a.level)
	if v.on then
		v.on("merge", a, b, nil)
	end
	-- Shockwave
	local blast = v.blast
	if blast > 0 then
		local damage = 2 ^ a.level
		local c0, c1 = math.floor((a.x - blast) / CELL) + 1, math.floor((a.x + blast) / CELL) + 1
		local r0, r1 = math.floor((a.y - blast - FLOOR) / CELL) + 1, math.floor((a.y + blast - FLOOR) / CELL) + 1
		for r = math.max(r0, 1), math.min(r1, ROWS) do
			for c = math.max(c0, 1), math.min(c1, COLUMNS) do
				local rock = v.grid[key(c, r)]
				if rock and rock.k ~= ORB then
					local dx, dy = (c - 0.5) * CELL - a.x, FLOOR + (r - 0.5) * CELL - a.y
					local reach = blast + 0.6
					if dx * dx + dy * dy < reach * reach then
						hurt(v, rock, damage, nil)
					end
				end
			end
		end
	end
end

function Sim.step(v: Volley)
	if v.done then
		return
	end
	local balls = v.balls
	local count = v.queue

	if v.launched < count and v.steps % LAUNCH_GAP == 0 then
		v.launched += 1
		v.flying += 1
		local ball = balls[v.launched]
		ball.state = 1
		local wobble = (random(v) - 0.5) * 0.03
		ball.vx = (v.dirX - v.dirY * wobble) * LAUNCH_SPEED
		ball.vy = (v.dirY + v.dirX * wobble) * LAUNCH_SPEED
		if v.on then
			v.on("launch", ball, nil, nil)
		end
	end
	v.steps += 1
	local timeUp = v.steps > MAX_STEPS

	for i = 1, #balls do
		local ball = balls[i]
		local state = ball.state
		if state == 1 or state == 2 then
			if timeUp and state == 1 then
				ball.state = 2
				state = 2
			end
			local vx, vy = ball.vx, ball.vy - GRAVITY * DT
			local speed2 = vx * vx + vy * vy
			if speed2 > MAX_SPEED * MAX_SPEED then
				local scale = MAX_SPEED / math.sqrt(speed2)
				vx *= scale
				vy *= scale
			end
			local x, y = ball.x + vx * DT, ball.y + vy * DT
			if x < RADIUS then
				x = RADIUS
				vx = math.abs(vx) * WALL_BOUNCE
			elseif x > WIDTH - RADIUS then
				x = WIDTH - RADIUS
				vx = -math.abs(vx) * WALL_BOUNCE
			end
			if y > HEIGHT - RADIUS then
				y = HEIGHT - RADIUS
				vy = -math.abs(vy) * WALL_BOUNCE
			end
			ball.x, ball.y, ball.vx, ball.vy = x, y, vx, vy

			if y < -RADIUS then
				ball.state = 3
				v.flying -= 1
				table.insert(v.returned, ball.level)
				if v.on then
					v.on("return", ball, nil, nil)
				end
			elseif state == 1 then
				local c0, c1 = math.floor((x - RADIUS) / CELL) + 1, math.floor((x + RADIUS) / CELL) + 1
				local r0 = math.floor((y - RADIUS - FLOOR) / CELL) + 1
				local r1 = math.floor((y + RADIUS - FLOOR) / CELL) + 1
				for r = r0, r1 do
					for c = c0, c1 do
						local rock = v.grid[r * 16 + c]
						if rock and ball.state == 1 then
							touchRock(v, ball, rock)
						end
					end
				end
			end
		end
	end

	-- Ball against ball
	local touch = RADIUS * 2
	for i = 1, v.launched - 1 do
		local a = balls[i]
		if a.state == 1 then
			for j = i + 1, v.launched do
				local b = balls[j]
				if b.state == 1 and a.state == 1 then
					local dx = b.x - a.x
					if dx < touch and dx > -touch then
						local dy = b.y - a.y
						local d2 = dx * dx + dy * dy
						if d2 < touch * touch then
							if v.blast > 0 and a.level == b.level then
								fuse(v, a, b)
							elseif d2 > 1e-9 and not a.nova and not b.nova then
								local d = math.sqrt(d2)
								local nx, ny = dx / d, dy / d
								local push = (touch - d) / 2
								a.x -= nx * push
								a.y -= ny * push
								b.x += nx * push
								b.y += ny * push
								local closing = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny
								if closing > 0 then
									local impulse = closing * 0.95
									a.vx -= impulse * nx
									a.vy -= impulse * ny
									b.vx += impulse * nx
									b.vy += impulse * ny
								end
							end
						end
					end
				end
			end
		end
	end

	if v.launched >= count and v.flying <= 0 then
		v.done = true
	end
end

-- The rack merges like a line of beads: two balls with the same number next to
-- each other become one, over and over. Changes the list and returns the
-- position of each merge in order, so it can be shown one by one.
function Sim.mergeLine(balls: { number }): { number }
	local steps = {}
	local i = 1
	while i < #balls do
		if balls[i] == balls[i + 1] and balls[i] < MAX_LEVEL then
			balls[i] += 1
			table.remove(balls, i + 1)
			table.insert(steps, i)
			i = math.max(1, i - 1)
		else
			i += 1
		end
	end
	return steps
end

-- Runs a volley to the end in one go (tools and tests).
function Sim.finish(v: Volley): Volley
	while not v.done do
		Sim.step(v)
	end
	return v
end

-- Where the first ball will fly, for the aiming dots. Stops at the first rock.
function Sim.preview(rocks: { Rock }, aim: number, points: number, stepsApart: number): { Vector2 }
	local grid: { [number]: Rock } = {}
	for _, rock in rocks do
		grid[key(rock.c, rock.r)] = rock
	end
	local dx, dy = Sim.direction(aim)
	local x, y, vx, vy = Sim.LAUNCH_X, Sim.LAUNCH_Y, dx * LAUNCH_SPEED, dy * LAUNCH_SPEED
	local path = {}
	for step = 1, points * stepsApart do
		vy -= GRAVITY * DT
		x += vx * DT
		y += vy * DT
		if x < RADIUS then
			x = RADIUS
			vx = math.abs(vx) * WALL_BOUNCE
		elseif x > WIDTH - RADIUS then
			x = WIDTH - RADIUS
			vx = -math.abs(vx) * WALL_BOUNCE
		end
		if y < 0 then
			break
		end
		for r = math.floor((y - RADIUS - FLOOR) / CELL) + 1, math.floor((y + RADIUS - FLOOR) / CELL) + 1 do
			for c = math.floor((x - RADIUS) / CELL) + 1, math.floor((x + RADIUS) / CELL) + 1 do
				local rock = grid[key(c, r)]
				if rock and rock.k ~= ORB then
					local cx, cy = Sim.cellCenter(c, r)
					local px = math.clamp(x - cx, -HALF_BOX, HALF_BOX)
					local py = math.clamp(y - cy, -HALF_BOX, HALF_BOX)
					local ox, oy = x - cx - px, y - cy - py
					if ox * ox + oy * oy < RADIUS * RADIUS then
						table.insert(path, Vector2.new(x, y))
						return path
					end
				end
			end
		end
		if step % stepsApart == 0 then
			table.insert(path, Vector2.new(x, y))
		end
	end
	return path
end

return Sim
