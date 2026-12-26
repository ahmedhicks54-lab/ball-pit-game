--!strict
--!native
--!optimize 2
--[[
	Sim: the whole ball game as plain maths, with no Roblox parts in it.

	One "volley" is one shot: every ball launches in turn, bounces off blocks
	(never off other balls), slides down the walls to the floor and rolls to the door on the left. The
	same code runs in three places and gives the same answer:
	  * on your own device, so the shot starts the moment you let go,
	  * on the server, which decides what really happened (the player only ever
	    sends an aim, so there is nothing to cheat with),
	  * on everyone else's device, so they can watch your board live.

	To stay identical everywhere it only uses + - * / and sqrt, and its own
	random numbers. Please don't add sin/cos/math.random here.

	Board coordinates: x goes 0..WIDTH, y goes up from 0 (the floor, at the door).
]]

local Shapes = require("./Shapes")

local Sim = {}

Sim.WIDTH = 10
Sim.HEIGHT = 18.6
Sim.ROW = 2.1 -- how far everything climbs per row
Sim.FIRST_Y = 2.75 -- the middle of the lowest row
Sim.DEAD_Y = Sim.FIRST_Y + Sim.ROW * 7 - 0.05 -- a block up here ends the run
Sim.DANGER_Y = Sim.DEAD_Y - Sim.ROW * 2 -- two rows to go: the warning
Sim.SLOPE = 0.09 -- the floor runs down to the door on the left
Sim.LAUNCH_X = 4.4
Sim.LAUNCH_Y = Sim.HEIGHT + 2.9
Sim.RADIUS = 0.5
Sim.STEPS_PER_SECOND = 120
Sim.AIM_STEPS = 1000 -- aims are whole numbers from -AIM_STEPS to AIM_STEPS
Sim.AIM_SPREAD = 0.5 -- the widest aim still goes in through the top of the board
Sim.LAYERS = 6 -- in a deep stack
Sim.DEPTH = 5 -- how far back balls can go during the 3D event (z: 0 is the front)
Sim.MAX_LEVEL = 1000 -- the number 2^1000; bigger ones stop being real numbers

-- What can be hidden inside a block.
Sim.BALLS = 1 -- a chest that pours out balls
Sim.SHARD = 2 -- a star shard; five of them open the vault
Sim.ITEM = 3 -- a chest with a power-up
Sim.ONE_BALL = 4

local WIDTH, HEIGHT, RADIUS, SLOPE = Sim.WIDTH, Sim.HEIGHT, Sim.RADIUS, Sim.SLOPE
local MAX_LEVEL, DEPTH = Sim.MAX_LEVEL, Sim.DEPTH
local CAPSULE, MISSILE = Shapes.CAPSULE, Shapes.MISSILE

local DT = 1 / Sim.STEPS_PER_SECOND
-- These speeds were measured from a recording of how the game should feel.
local GRAVITY = 40
local LAUNCH_SPEED = 23 -- in a straight line, until the ball touches something
local LAUNCH_GAP = 12 -- steps between balls
local WALL_BOUNCE = 0.1 -- walls are slippery: a ball that hits one just slides down it
local ROCK_BOUNCE = 0.88
local MIN_REBOUND = 7 -- blocks always kick balls away, so nothing comes to rest
local PATIENCE = 18 -- bounces
local MAX_SPEED = 30
local ROLL_SPEED = 23
local CHEST_OPENS = 38 -- steps until an opening chest lets its first ball out
local CHEST_GAP = 13 -- and between its balls
local LOOT_SPEED = 14.8 -- balls hop straight up out of a chest
local DRIFT = 9 -- 3D event: how fast balls fly towards the back
local MAX_STEPS = 120 * 60 -- only for a ball that is stuck forever: then it drops through everything
local SLIDE = 2.9 -- how far a giant star swings to each side
Sim.PHASES = 720 -- steps for one swing there and back
local PHASES = Sim.PHASES
local BLAST = 3.2 -- reach of a missile's explosion
local BOMB_BLAST = 3.2 -- and of a Nova Bomb's

export type Rock = {
	id: number,
	x: number,
	y: number,
	hp: number,
	max: number,
	k: number, -- see Shapes
	a: number, -- which way it is turned, see Shapes.TURNS
	w: number, -- half length of capsules and slabs
	f: number, -- 1, or less when the press flattened it
	c: number?, -- what is inside
	p: boolean?, -- prism: changes colour, tougher, always full
	u: boolean?, -- deep: a tall stack of layers
	t: number?, -- shots left before a missile takes off
	m: number?, -- slides from side to side (giant stars); see Sim.slideX
}

export type Ball = {
	id: number,
	level: number,
	x: number,
	y: number,
	vx: number,
	vy: number,
	z: number, -- how far back it is; always 0 outside the 3D event
	vz: number,
	touched: number, -- how many times it bounced off a block
	state: number, -- 0 waiting, 1 flying, 2 rolling to the door, 3 gone, 4 still in its chest
	wait: number, -- steps until it leaves the chest
	ghost: boolean, -- out of time: falls past the blocks
	loot: boolean, -- fell out of a block
	straight: boolean, -- just launched: flies in a line until it touches something
	bomb: boolean, -- carries a Nova Bomb: the first thing it touches blows up
}

type Body = { rock: Rock, corners: Shapes.Outline, far: number, cos: number, sin: number }

export type Shot = {
	balls: { number }, -- the level of each ball, in launch order
	rocks: { Rock },
	seed: number,
	aim: number,
	drop: number, -- smallest ball that chests pour out
	bomb: boolean, -- the first ball carries a Nova Bomb
	phase: number, -- where the giant stars are in their swing, 0..PHASES - 1
	deep: boolean, -- the 3D event is on: balls also fly towards the back
}

export type Volley = {
	balls: { Ball },
	rocks: { Rock },
	bodies: { Body },
	steps: number,
	queue: number, -- how many balls the launcher fires (loot balls come after)
	launched: number,
	flying: number,
	dirX: number,
	dirY: number,
	drop: number,
	rng: number,
	phase: number,
	deep: boolean,
	done: boolean,
	-- results
	returned: { number },
	broken: number,
	damage: number,
	shards: number,
	items: number,
	chests: number,
	-- the client sets this to draw effects
	on: ((kind: string, a: any, b: any) -> ())?,
}

function Sim.value(level: number): number
	return 2 ^ level
end

-- Turns a whole-number aim into a direction (always pointing downwards).
function Sim.direction(aim: number): (number, number)
	local t = aim / Sim.AIM_STEPS * Sim.AIM_SPREAD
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
	return math.clamp(math.round(t / Sim.AIM_SPREAD * Sim.AIM_STEPS), -Sim.AIM_STEPS, Sim.AIM_STEPS)
end

local function body(rock: Rock): Body
	local cos, sin = Shapes.turn(rock.a)
	return { rock = rock, corners = Shapes.corners(rock), far = (Shapes.reach(rock)), cos = cos, sin = sin * rock.f }
end

-- The giant stars never stop: they swing from side to side while you aim too.
-- Works out where they are at this moment of the swing (without sin, see above).
function Sim.slideX(phase: number): number
	local t = phase % PHASES / PHASES * 2 -- 0..2: to the right, then to the left
	local side = if t < 1 then 1 else -1
	t = t % 1
	return WIDTH / 2 + side * 4 * t * (1 - t) * SLIDE
end

local function slide(bodies: { Body }, phase: number)
	for _, target in bodies do
		if target.rock.m then
			target.rock.x = Sim.slideX(phase)
		end
	end
end

function Sim.newVolley(shot: Shot): Volley
	local rocks: { Rock } = {}
	local bodies: { Body } = {}
	for i, rock in shot.rocks do
		rocks[i] = table.clone(rock) :: Rock
		bodies[i] = body(rocks[i])
	end
	slide(bodies, shot.phase)
	local dirX, dirY = Sim.direction(shot.aim)
	local balls: { Ball } = {}
	for i, level in shot.balls do
		balls[i] = {
			id = i, level = level, x = Sim.LAUNCH_X, y = Sim.LAUNCH_Y, vx = 0, vy = 0, z = 0, vz = 0, touched = 0,
			state = 0, wait = 0, ghost = false, loot = false, bomb = shot.bomb and i == 1, straight = true,
		}
	end
	return {
		balls = balls,
		rocks = rocks,
		bodies = bodies,
		steps = 0,
		queue = #balls,
		launched = 0,
		flying = 0,
		dirX = dirX,
		dirY = dirY,
		drop = shot.drop,
		rng = shot.seed % 2147483646 + 1,
		phase = shot.phase,
		deep = shot.deep,
		done = #balls == 0,
		returned = {},
		broken = 0,
		damage = 0,
		shards = 0,
		items = 0,
		chests = 0,
		on = nil,
	}
end

-- 0..1, the same sequence on every device
local function random(v: Volley): number
	v.rng = (v.rng * 16807) % 2147483647
	return v.rng / 2147483647
end

-- The size of a ball from a chest: mostly the smallest, sometimes the next two.
function Sim.lootLevel(drop: number, roll: number): number
	return math.min(drop + (if roll < 0.5 then 0 elseif roll < 0.82 then 1 else 2), MAX_LEVEL)
end

-- Balls jump out of a broken block, bounce around like the others and join the tube.
-- A chest opens first, and then lets them out one by one.
local function pour(v: Volley, rock: Rock, count: number)
	local chest = rock.c == Sim.BALLS
	local z = if v.deep then random(v) * DEPTH else 0
	for i = 1, count do
		local ball: Ball = {
			id = #v.balls + 1,
			level = Sim.lootLevel(v.drop, random(v)),
			x = math.clamp(rock.x, RADIUS, WIDTH - RADIUS),
			y = rock.y,
			vx = (random(v) - 0.5) * 6,
			vy = LOOT_SPEED,
			z = z,
			vz = 0,
			touched = 0,
			state = if chest then 4 else 1,
			wait = if chest then CHEST_OPENS + (i - 1) * CHEST_GAP else 0,
			ghost = false,
			loot = true,
			bomb = false,
			straight = false,
		}
		table.insert(v.balls, ball)
		v.flying += 1
		if v.on then
			v.on("loot", ball, rock)
		end
	end
end

function Sim.ballsInside(rock: Rock, roll: number): number
	return if rock.c == Sim.ONE_BALL then 1 elseif rock.p then 3 elseif roll < 0.6 then 2 else 3
end

local hurt: (Volley, Body, number, Ball?) -> ()

local function breakRock(v: Volley, from: Body)
	local rock = from.rock
	v.broken += 1
	local index = table.find(v.bodies, from)
	if index then
		table.remove(v.bodies, index)
	end
	local inside = rock.c
	local balls = if inside == Sim.BALLS or inside == Sim.ONE_BALL then Sim.ballsInside(rock, random(v)) else 0
	if v.on then
		v.on("break", rock, balls)
	end
	if balls > 0 then
		v.chests += if inside == Sim.BALLS then 1 else 0
		pour(v, rock, balls)
	elseif inside == Sim.SHARD then
		v.shards += 1
	elseif inside == Sim.ITEM then
		v.chests += 1
		v.items += 1
	end
	if rock.k == MISSILE then
		for _, other in table.clone(v.bodies) do
			local dx, dy = other.rock.x - rock.x, other.rock.y - rock.y
			local reach = BLAST + other.far
			if dx * dx + dy * dy < reach * reach then
				hurt(v, other, rock.max, nil)
			end
		end
	end
end

function hurt(v: Volley, target: Body, damage: number, ball: Ball?)
	local rock = target.rock
	if rock.hp <= 0 then
		return
	end
	v.damage = math.min(v.damage + damage, 1e300)
	rock.hp = math.max(0, rock.hp - damage)
	if v.on then
		v.on("hit", rock, damage)
	end
	if rock.hp <= 0 then
		breakRock(v, target)
	end
end

-- A Nova Bomb goes off: every block close to the ball is gone.
local function explode(v: Volley, ball: Ball)
	ball.bomb = false
	if v.on then
		v.on("bomb", ball, nil)
	end
	for _, other in table.clone(v.bodies) do
		local dx, dy = other.rock.x - ball.x, other.rock.y - ball.y
		local reach = BOMB_BLAST + other.far
		if dx * dx + dy * dy < reach * reach then
			hurt(v, other, other.rock.hp, nil)
		end
	end
end

-- Which way and how far to push a ball out of a block (depth 0 = not touching).
local function touch(target: Body, dx: number, dy: number): (number, number, number)
	local rock = target.rock
	if rock.k == CAPSULE then
		local reach = Shapes.capsuleHalf(rock)
		local ax, ay = target.cos * reach, target.sin * reach
		local along = math.clamp((dx * ax + dy * ay) / (ax * ax + ay * ay), -1, 1)
		local ox, oy = dx - ax * along, dy - ay * along
		local d = math.sqrt(ox * ox + oy * oy)
		local depth = Shapes.CAPSULE_RADIUS * rock.f + RADIUS - d
		if depth <= 0 then
			return 0, 0, 0
		elseif d < 1e-6 then
			return 0, 1, depth
		end
		return ox / d, oy / d, depth
	end
	local corners = target.corners
	local count = #corners
	local bestD2, bestX, bestY = math.huge, 0, 0
	local inside = false
	local a = corners[count]
	for i = 1, count do
		local b = corners[i]
		local ex, ey = b.x - a.x, b.y - a.y
		local px, py = dx - a.x, dy - a.y
		if (a.y > dy) ~= (b.y > dy) and dx < ex * py / ey + a.x then
			inside = not inside
		end
		local along = math.clamp((px * ex + py * ey) / (ex * ex + ey * ey), 0, 1)
		local ox, oy = px - ex * along, py - ey * along
		local d2 = ox * ox + oy * oy
		if d2 < bestD2 then
			bestD2, bestX, bestY = d2, ox, oy
		end
		a = b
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

local function land(v: Volley, ball: Ball, target: Body)
	ball.straight = false
	ball.touched += 1
	if ball.bomb then
		explode(v, ball)
	else
		hurt(v, target, 2 ^ ball.level, ball)
	end
end

local function collide(v: Volley, ball: Ball, target: Body)
	local rock = target.rock
	if rock.hp <= 0 then
		return -- a blast took it a moment ago
	end
	local dx, dy = ball.x - rock.x, ball.y - rock.y
	local reach = target.far + RADIUS
	if dx * dx + dy * dy >= reach * reach then
		return
	end
	local nx, ny, depth = touch(target, dx, dy)
	if depth <= 0 then
		return
	end
	ball.straight = false
	ball.x += nx * depth
	ball.y += ny * depth
	local along = ball.vx * nx + ball.vy * ny
	if along < 0 then
		local rebound = math.max(-along * ROCK_BOUNCE, MIN_REBOUND)
		-- A tiny random nudge stops a ball from bouncing on one spot forever.
		local nudge = (random(v) - 0.5) * 2
		ball.vx += (rebound - along) * nx - ny * nudge
		ball.vy += (rebound - along) * ny + nx * nudge
		if ball.touched > PATIENCE then
			-- Caught on the same blocks for long: it hops off to the other side,
			-- further every time, until it gets away.
			local push = math.min((ball.touched - PATIENCE) * 0.7, 14)
			ball.vx += if ball.x < WIDTH / 2 then push else -push
		end
		if v.deep then
			ball.vz = (random(v) - 0.5) * DRIFT
		end
		land(v, ball, target)
	end
end

local function fly(v: Volley, ball: Ball)
	local vx, vy = ball.vx, ball.vy - (if ball.straight then 0 else GRAVITY * DT)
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
		ball.straight = false
	elseif x > WIDTH - RADIUS then
		x = WIDTH - RADIUS
		vx = -math.abs(vx) * WALL_BOUNCE
		ball.straight = false
	end
	if v.deep then
		ball.z += ball.vz * DT
		if ball.z < 0 then
			ball.z, ball.vz = 0, math.abs(ball.vz)
		elseif ball.z > DEPTH then
			ball.z, ball.vz = DEPTH, -math.abs(ball.vz)
		end
	end
	if vy > 0 and y > HEIGHT - RADIUS then
		y = HEIGHT - RADIUS
		vy = -vy * WALL_BOUNCE
	end
	local ground = RADIUS + x * SLOPE
	if y < ground then
		y = ground
		ball.state = 2
		vx = -ROLL_SPEED
		vy = 0
		if ball.bomb then
			explode(v, ball)
		end
	end
	ball.x, ball.y, ball.vx, ball.vy = x, y, vx, vy
	if ball.state == 1 and not ball.ghost then
		-- Backwards, because blocks disappear from the list as they break
		local bodies = v.bodies
		for i = #bodies, 1, -1 do
			local target = bodies[i]
			if target then
				collide(v, ball, target)
			end
		end
	end
end

local function roll(v: Volley, ball: Ball)
	local before = ball.x
	ball.x += ball.vx * DT
	ball.z *= math.max(0, ball.x) / math.max(before, 1e-3) -- the door is at the front
	ball.y = RADIUS + ball.x * SLOPE
	if ball.x < 0 then
		ball.state = 3
		v.flying -= 1
		table.insert(v.returned, ball.level)
		if v.on then
			v.on("return", ball, nil)
		end
	end
end

function Sim.step(v: Volley)
	if v.done then
		return
	end
	local balls = v.balls
	if v.launched < v.queue and v.steps % LAUNCH_GAP == 0 then
		v.launched += 1
		v.flying += 1
		local ball = balls[v.launched]
		ball.state = 1
		local wobble = (random(v) - 0.5) * 0.03
		ball.vx = (v.dirX - v.dirY * wobble) * LAUNCH_SPEED
		ball.vy = (v.dirY + v.dirX * wobble) * LAUNCH_SPEED
		if v.deep then
			ball.vz = random(v) * DRIFT
		end
		if v.on then
			v.on("launch", ball, nil)
		end
	end
	v.steps += 1
	local timeUp = v.steps > MAX_STEPS

	v.phase = (v.phase + 1) % PHASES
	slide(v.bodies, v.phase)

	for i = 1, #balls do
		local ball = balls[i]
		if ball.state == 1 then
			ball.ghost = ball.ghost or timeUp
			fly(v, ball)
		elseif ball.state == 2 then
			roll(v, ball)
		elseif ball.state == 4 then
			ball.wait -= 1
			if ball.wait <= 0 then
				ball.state = 1
				if v.on then
					v.on("pop", ball, nil)
				end
			end
		end
	end
	if v.launched >= v.queue and v.flying <= 0 then
		v.done = true
	end
end

-- The tube merges like a line of beads: two balls with the same number next to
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

-- Where the first ball will really go, for the aiming dots: the way to the
-- first block, and then how it bounces off that block (until it lands again).
-- z is how far back the ball is. This plays the start of the real shot.
function Sim.preview(shot: Shot, points: number, bouncePoints: number, stepsApart: number): ({ Vector3 }, { Vector3 })
	local v = Sim.newVolley(shot)
	local path: { Vector3 }, bounce: { Vector3 } = {}, {}
	local ball = v.balls[1]
	local step = 0
	while ball and step < points * stepsApart and not v.done do
		Sim.step(v)
		step += 1
		local here = Vector3.new(ball.x, ball.y, ball.z)
		if ball.touched > 0 then
			table.insert(path, here)
			break
		elseif ball.state ~= 1 then
			return path, bounce
		elseif step % stepsApart == 0 then
			table.insert(path, here)
		end
	end
	step = 0
	while ball and ball.touched == 1 and ball.state == 1 and step < bouncePoints * stepsApart do
		Sim.step(v)
		step += 1
		if step % stepsApart == 0 or ball.touched > 1 then
			table.insert(bounce, Vector3.new(ball.x, ball.y, ball.z))
		end
	end
	return path, bounce
end

return Sim
