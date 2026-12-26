--!strict
--[[
	BoardView: draws one board and plays its shots.

	Every player's device draws every nearby board itself: the server only says
	"this board shot at this aim and ended up like this", and the shared Sim
	plays the same shot here.

	Inside this file x and y are studs from the board's bottom-left corner.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Sim = require(Shared.Sim)
local Shapes = require(Shared.Shapes)
local Rules = require(Shared.Rules)
local Layout = require(Shared.Layout)
local Skins = require(Shared.Skins)
local Format = require(Shared.Format)
local Sounds = require(Shared.Sounds)
local Types = require(Shared.Types)
local Prism = require(script.Parent.Prism)
local Chest = require(script.Parent.Chest)

local S = Layout.SCALE
local ROW = Sim.ROW * S
local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(48, 20, 72)
local CREAM = Color3.fromRGB(255, 244, 224)
local GOLD = Color3.fromRGB(255, 200, 62)
local AMBER = Color3.fromRGB(240, 150, 20) -- neon looks much brighter than its colour
local CORAL = Color3.fromRGB(255, 104, 92)
local MISSILE_BLUE = Color3.fromRGB(64, 196, 255)
local BALL_SIZE = Sim.RADIUS * 2 * S
local RIDE_SPEED = 25 -- board units per second through the tube
local HELD_SIZE = 0.6 -- a ball that is still in its chest
local MAX_STEPS_PER_FRAME = 24
local MERGE_PAUSE = 0.2 -- seconds between merges in the tube
local POPUPS = 24
local LAYERS = Sim.LAYERS
local LAYER_STEP = Vector3.new(0, 0, -2) -- straight back; the leaning camera shows the depth

-- Fresh blocks are dark; they heat up and turn pale as they get weak.
local HEAT = {
	Color3.fromRGB(255, 226, 120),
	Color3.fromRGB(255, 168, 64),
	Color3.fromRGB(246, 96, 62),
	Color3.fromRGB(190, 38, 78),
	Color3.fromRGB(104, 22, 72),
	Color3.fromRGB(58, 18, 56),
}
-- Deep stacks: front and back colour
local STACKS = {
	{ Color3.fromRGB(255, 92, 100), Color3.fromRGB(255, 220, 196) },
	{ Color3.fromRGB(20, 160, 150), Color3.fromRGB(206, 255, 224) },
	{ Color3.fromRGB(255, 158, 36), Color3.fromRGB(255, 246, 196) },
}
local SLAB_COLORS = {
	Color3.fromRGB(255, 104, 92), Color3.fromRGB(255, 196, 52), Color3.fromRGB(46, 204, 160), Color3.fromRGB(64, 170, 255),
}

type Piece = Prism.Piece
type RockView = {
	rock: Sim.Rock,
	pieces: { Piece },
	caps: { Piece }, -- pieces that show the block's own colour
	sides: { Piece }, -- pieces in the darker shade
	shadow: Piece?,
	label: TextLabel,
	carrier: BasePart, -- holds the number
	x: number,
	y: number,
	goalX: number,
	goalY: number,
	flash: number,
	shown: number,
	look: string, -- everything that changes the shape; a new look is rebuilt
	length: number, -- capsules get shorter
}

type BallView = {
	part: Part,
	disc: BasePart, -- the light edge behind the ball
	fuse: { Piece }?, -- carries a Nova Bomb
	ring: BasePart?, -- big balls are ringed planets
	label: TextLabel,
	gui: BillboardGui,
	trail: Trail?,
	level: number,
	x: number, -- where it is now (units)
	y: number,
	z: number, -- how far back, during the 3D event
	size: number,
	along: number?, -- in the tube: how far back from the launcher (units)
	goal: number, -- the place in the tube it is heading for
	free: boolean, -- following the sim
}

type MarkView = { parts: { Piece }, y: number, goal: number, row: number }
type Opening = {
	model: Chest.Model,
	color: Color3,
	x: number, -- studs
	y: number,
	z: number,
	time: number,
	stay: number,
	kick: number, -- the chest jumps back a little when a ball pops out
	prize: boolean, -- a power-up flies out
	opened: boolean,
}
type Golden = { part: BasePart, color: Color3, halo: { BasePart } }
type Popup = { part: BasePart, label: TextLabel, stroke: UIStroke, left: number, x: number, y: number }

export type Pending = { board: Types.Snapshot, message: Types.BoardMessage }

local BoardView = {}
BoardView.__index = BoardView

local folder = Instance.new("Folder")
folder.Name = "BoardViews"
folder.Parent = Workspace

local function newLabel(parent: BasePart, studs: number, forward: number): (BillboardGui, TextLabel)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(studs, studs * 0.6)
	gui.StudsOffset = Vector3.new(0, 0, forward)
	gui.LightInfluence = 0
	gui.MaxDistance = 260
	gui.Adornee = parent
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = FONT
	label.TextScaled = true
	label.TextColor3 = WHITE
	label.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.Thickness = 2
	stroke.Parent = label
	label.Parent = gui
	gui.Parent = parent
	return gui, label
end

function BoardView.new(slot: number, isOwn: boolean)
	local home = Layout.slotCFrame(slot)
	local own = Instance.new("Folder")
	own.Name = "View" .. slot
	own.Parent = folder

	local spark = Prism.part("Part", Vector3.one * 0.2, WHITE)
	spark.Transparency = 1
	spark.CFrame = home
	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Speed = NumberRange.new(10, 22)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Lifetime = NumberRange.new(0.25, 0.55)
	emitter.Acceleration = Vector3.new(0, -40, 0)
	emitter.Size = NumberSequence.new(0.9, 0)
	emitter.LightEmission = 0.6
	emitter.Parent = spark
	spark.Parent = own

	-- The launcher: a ring that holds the next ball, with a nozzle that turns.
	local launcher: { Piece } = {}
	local function piece(part: BasePart, offset: CFrame)
		part.Parent = own
		table.insert(launcher, { part = part, offset = offset, color = part.Color })
	end
	piece(Prism.cylinder(3.7, 1.4, CORAL), CFrame.new(0, 0, -0.9) * Prism.FACING)
	piece(Prism.cylinder(2.9, 0.4, CREAM), CFrame.new(0, 0, -0.3) * Prism.FACING)
	piece(Prism.cylinder(2.3, 0.3, INK), CFrame.new(0, 0, -0.15) * Prism.FACING)
	piece(Prism.part("Part", Vector3.new(1.9, 1.2, 1.5), CORAL), CFrame.new(0, -2, -0.6))
	piece(Prism.part("Part", Vector3.new(2.7, 0.6, 1.9), CREAM), CFrame.new(0, -2.7, -0.6))

	return setmetatable({
		slot = slot,
		isOwn = isOwn,
		home = home,
		folder = own,
		snapshot = nil :: Types.Snapshot?,
		rocks = {} :: { RockView },
		rockOf = {} :: { [number]: RockView }, -- by rock id
		balls = {} :: { BallView },
		marks = {} :: { MarkView },
		volley = nil :: Sim.Volley?,
		speed = 1,
		seconds = 0, -- how long the shot has been going
		stepDebt = 0,
		arrived = 0,
		riders = {} :: { BallView }, -- balls in the tube, in the order they came home
		depth = Layout.FIELD_Z, -- how deep the tray is right now
		tray = nil :: { { part: BasePart, at: CFrame, size: Vector3 } }?,
		openings = {} :: { Opening }, -- chests opening right now
		chests = {} :: { [Color3]: { Chest.Model } }, -- and ones to use again
		golden = nil :: { Golden }?,
		pending = nil :: Pending?,
		spark = spark,
		emitter = emitter,
		launcher = launcher,
		lastHitSound = 0,
		hits = 0,
		steps = nil :: { number }?, -- merges still to show in the tube
		stepAt = 1,
		stepWait = 0,
		popups = {} :: { Popup },
		popupAt = 0,
		clock = 0,
		phase = 0, -- where the giant stars are in their swing (they never stop)
		onSettled = nil :: ((Types.BoardMessage) -> ())?, -- a shot finished and the new board is shown
		onDamage = nil :: ((number) -> ())?, -- damage so far this shot
		onMerge = nil :: ((number) -> ())?, -- a merge in the tube made this level
	}, BoardView)
end

export type BoardView = typeof(BoardView.new(1, false))

-- Turns the launcher (and nothing else) towards an aim.
function BoardView.pointLauncher(self: BoardView, aim: number)
	local dx, dy = Sim.direction(aim)
	local at = self.home * CFrame.new(Sim.LAUNCH_X * S, Sim.LAUNCH_Y * S, 0) * CFrame.Angles(0, 0, math.atan2(dx, -dy))
	for _, piece in self.launcher do
		piece.part.CFrame = at * piece.offset
	end
end

-- Effects -------------------------------------------------------------------------

local function burst(self: BoardView, x: number, y: number, color: Color3, count: number)
	self.spark.CFrame = self.home * CFrame.new(x, y, 1.5)
	self.emitter.Color = ColorSequence.new(color)
	self.emitter:Emit(count)
end

local function shockwave(self: BoardView, x: number, y: number, color: Color3, radius: number)
	local p = Prism.cylinder(1, 0.2, color, Enum.Material.Neon)
	p.Transparency = 0.35
	p.CFrame = self.home * CFrame.new(x, y, -1) * Prism.FACING
	p.Parent = self.folder
	local tween = TweenService:Create(p, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.2, radius * 2, radius * 2),
		Transparency = 1,
	})
	tween.Completed:Once(function()
		p:Destroy()
	end)
	tween:Play()
end

-- Chunks of a broken block tumble down. Only on your own board.
local function shatter(self: BoardView, x: number, y: number, color: Color3, count: number)
	if not self.isOwn then
		return
	end
	for i = 1, count do
		local size = 0.5 + (i % 3) * 0.25
		local chunk = Prism.part("Part", Vector3.one * size, color:Lerp(INK, (i % 3) * 0.15))
		local at = self.home * CFrame.new(x + (math.random() - 0.5) * 2, y + (math.random() - 0.5) * 2, 0.6)
		chunk.CFrame = at
		chunk.Parent = self.folder
		local tween = TweenService:Create(chunk, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = at * CFrame.new((math.random() - 0.5) * 8, -9 - math.random() * 6, 2) * CFrame.Angles(math.random() * 6, 0, math.random() * 6),
			Size = Vector3.one * 0.1,
		})
		tween.Completed:Once(function()
			chunk:Destroy()
		end)
		tween:Play()
	end
end

-- Little numbers that fly off a block when it's hit. Only on your own board.
local function popup(self: BoardView, x: number, y: number, text: string)
	if not self.isOwn then
		return
	end
	self.popupAt = self.popupAt % POPUPS + 1
	local entry = self.popups[self.popupAt]
	if not entry then
		local p = Prism.part("Part", Vector3.one * 0.1, WHITE)
		p.Transparency = 1
		local _, label = newLabel(p, 1.9, 3.4)
		label.TextColor3 = Color3.fromRGB(255, 226, 140)
		p.Parent = self.folder
		entry = { part = p, label = label, stroke = label:FindFirstChildOfClass("UIStroke") :: UIStroke, left = 0, x = 0, y = 0 }
		self.popups[self.popupAt] = entry
	end
	entry.left = 0.5
	entry.x, entry.y = x, y + 0.8
	entry.label.Text = text
end

local function sound(self: BoardView, name: Sounds.SoundName, pitch: number?)
	if self.isOwn then
		Sounds.play(name, pitch)
	end
end

-- A glowing shape that flies out of a block to its place on the screen.
local function flyAway(self: BoardView, kind: number, from: CFrame, goal: CFrame)
	Prism.build(Shapes.Outlines[kind], 1.5, 0.7, 0, GOLD, Enum.Material.Neon, function(piece)
		piece.part.CFrame = from * piece.offset
		piece.part.Parent = self.folder
		local tween = TweenService:Create(piece.part, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = goal * piece.offset })
		tween.Completed:Once(function()
			piece.part:Destroy()
		end)
		tween:Play()
	end)
end

-- Opening chests: the lid rattles, swings open, and the balls (or a power-up)
-- jump out. The Sim holds the balls back until the lid is up.
local CHEST_SCALE = 1.35
local LID_AT, LID_TIME, LID_OPEN = 0.2, 0.2, 1.9 -- seconds, seconds, radians
local CHEST_FADE = 0.2

local function openChest(self: BoardView, x: number, y: number, z: number, color: Color3, balls: number, prize: boolean)
	local spare = self.chests[color]
	local model = if spare then table.remove(spare) else nil
	if not model then
		model = Chest.opening(color, CHEST_SCALE)
	end
	for _, list in { (model :: Chest.Model).body, (model :: Chest.Model).lid } do
		for _, piece in list do
			piece.part.Transparency = 0
			piece.part.Parent = self.folder
		end
	end
	table.insert(self.openings, {
		model = model :: Chest.Model, color = color, x = x, y = y, z = z, time = 0, stay = 0.85 + balls * 0.11,
		kick = 0, prize = prize, opened = false,
	})
	shockwave(self, x, y, color:Lerp(WHITE, 0.3), ROW * 0.8)
end

local function updateChests(self: BoardView, dt: number)
	for i = #self.openings, 1, -1 do
		local chest = self.openings[i]
		chest.time += dt
		local time = chest.time
		local early = math.clamp(time / LID_AT, 0, 1)
		local roll = if early < 1 then math.sin(time * 50) * 0.12 * early else 0
		local hop = math.sin(early * math.pi) * 0.7
		chest.kick *= math.exp(-dt * 14)
		-- The lid swings a bit too far and settles
		local t = math.clamp((time - LID_AT) / LID_TIME, 0, 1) - 1
		local angle = if time > LID_AT then LID_OPEN * (1 + 2.7 * t * t * t + 1.7 * t * t) else 0
		local at = self.home * CFrame.new(chest.x, chest.y + hop - chest.kick * 0.5, chest.z) * CFrame.Angles(0, 0, roll)
		Chest.place(chest.model, at, CHEST_SCALE, angle)
		if not chest.opened and time > LID_AT then
			chest.opened = true
			burst(self, chest.x, chest.y + 1, GOLD, 12)
			sound(self, "Chest")
			if chest.prize then
				flyAway(self, Shapes.STAR, self.home * CFrame.new(chest.x, chest.y + 1, chest.z), self.home * CFrame.new(10.6 * S, 8 * S, 3))
			end
		end
		local fade = (time - chest.stay) / CHEST_FADE
		if fade > 0 then
			local done = fade >= 1
			for _, list in { chest.model.body, chest.model.lid } do
				for _, piece in list do
					piece.part.Transparency = math.min(fade, 1)
					if done then
						piece.part.Parent = nil
					end
				end
			end
			if done then
				table.remove(self.openings, i)
				local spare = self.chests[chest.color] or {}
				self.chests[chest.color] = spare
				table.insert(spare, chest.model)
			end
		end
	end
end

-- Whatever was hidden in the block shows itself: a chest that opens, or a star
-- shard that flies to the strip under the tube.
local function reveal(self: BoardView, rock: Sim.Rock, balls: number)
	local x, y = rock.x * S, rock.y * S
	if rock.c == Sim.SHARD then
		flyAway(self, Shapes.KITE, self.home * CFrame.new(x, y, 3), self.home * CFrame.new(2 * S, (Sim.HEIGHT + 1.6) * S, 3))
		sound(self, "Item", 1.3)
	elseif rock.c == Sim.ITEM then
		openChest(self, x, y, 0, Chest.PURPLE, 0, true)
	elseif rock.c == Sim.BALLS then
		-- The balls are already inside; they tell how far back the chest is.
		openChest(self, x, y, 0, if balls >= 3 then Chest.BLUE else Chest.GREEN, balls, false)
	end
end

-- Blocks ----------------------------------------------------------------------------

local function heat(rock: Sim.Rock, row: number): Color3
	local ratio = rock.hp / math.max(1, Rules.rockHp(row))
	local t = math.clamp(ratio / 1.7, 0, 1) * (#HEAT - 1)
	local i = math.min(math.floor(t) + 1, #HEAT - 1)
	return HEAT[i]:Lerp(HEAT[i + 1], t - (i - 1))
end

local function colorOf(rock: Sim.Rock, row: number, clock: number): Color3
	if rock.k == Shapes.MISSILE then
		return MISSILE_BLUE
	elseif rock.k == Shapes.STAR then
		return GOLD
	elseif rock.k == Shapes.SLAB then
		return SLAB_COLORS[rock.id % #SLAB_COLORS + 1]
	elseif rock.k == Shapes.CAPSULE then
		return Color3.fromRGB(46, 214, 150)
	elseif rock.u then
		return STACKS[rock.id % #STACKS + 1][1]
	elseif rock.p then
		return Color3.fromHSV((clock * 0.3 + rock.id * 0.17) % 1, 0.7, 1)
	end
	return heat(rock, row)
end

local function paintRock(view: RockView, row: number, clock: number)
	local color = if view.flash > 0 then WHITE else colorOf(view.rock, row, clock)
	for _, piece in view.caps do
		piece.part.Color = color
	end
	local side = if view.flash > 0 then CREAM else color:Lerp(INK, 0.42)
	for _, piece in view.sides do
		piece.part.Color = side
	end
end

local function placeRock(self: BoardView, view: RockView)
	if view.shadow then
		view.shadow.offset = CFrame.new(0.9, -1.1, self.depth + 0.25) * Prism.FACING
	end
	local at = self.home * CFrame.new(view.x, view.y, if view.flash > 0 then 0.5 else 0)
	for _, piece in view.pieces do
		piece.part.CFrame = at * piece.offset
	end
end

-- deep: the 3D event is on, and every block reaches all the way back
local function lookOf(rock: Sim.Rock, deep: boolean): string
	return `{deep},{rock.k},{rock.a},{rock.w},{rock.f},{rock.u == true},{rock.c ~= nil}`
end

local function writeHp(view: RockView)
	local rock = view.rock
	if rock.hp ~= view.shown then
		view.shown = rock.hp
		view.label.Text = Format.health(math.max(1, math.ceil(rock.hp)))
	end
end

-- Capsules burn down like a fuse.
local function fitCapsule(view: RockView)
	local rock = view.rock
	local half = Shapes.capsuleHalf(rock)
	if rock.k ~= Shapes.CAPSULE or half == view.length then
		return
	end
	view.length = half
	local cos, sin = Shapes.turn(rock.a)
	local turn = CFrame.Angles(0, 0, math.atan2(sin * rock.f, cos))
	local reach = math.sqrt(cos * cos + sin * sin * rock.f * rock.f) * half * S
	for i, piece in view.pieces do
		if (i - 1) % 3 == 0 then
			piece.part.Size = Vector3.new(reach * 2, piece.part.Size.Y, piece.part.Size.Z)
			piece.offset = turn * CFrame.new(0, 0, piece.offset.Z)
		else
			piece.offset = turn * CFrame.new(if (i - 1) % 3 == 1 then -reach else reach, 0, piece.offset.Z)
		end
	end
end

local function buildRock(self: BoardView, rock: Sim.Rock, deep: boolean): RockView
	local pieces: { Piece }, caps: { Piece }, sides: { Piece } = {}, {}, {}
	local function into(list: { Piece }?): (Piece) -> ()
		return function(piece)
			table.insert(pieces, piece)
			if list then
				table.insert(list, piece)
			end
			piece.part.Parent = self.folder
		end
	end
	local corners = if rock.k == Shapes.CAPSULE then {} else Shapes.corners(rock)
	local function smaller(by: number): Shapes.Outline
		local points = {}
		for i, p in corners do
			points[i] = { x = p.x * by, y = p.y * by }
		end
		return points
	end
	if rock.k == Shapes.CAPSULE then
		local wide = Shapes.CAPSULE_RADIUS * 2 * rock.f * S
		-- 0 is the capsule, 1 its lighter front; the rest reach back in the 3D event
		for layer = 0, if deep then 6 else 1 do
			local size = if layer == 1 then wide * 0.74 else wide
			local add = into(if layer == 1 then caps else sides)
			local depth = if layer == 0 then 0 elseif layer == 1 then wide * 0.2 else (1 - layer) * 2
			local rod = Prism.part("Part", Vector3.new(1, size, size), WHITE) :: Part
			rod.Shape = Enum.PartType.Cylinder
			add({ part = rod, offset = CFrame.new(0, 0, depth), color = WHITE })
			add({ part = Prism.ball(size, WHITE), offset = CFrame.new(0, 0, depth), color = WHITE })
			add({ part = Prism.ball(size, WHITE), offset = CFrame.new(0, 0, depth), color = WHITE })
		end
	elseif rock.k == Shapes.ROUND and rock.f == 1 then
		into(sides)({ part = Prism.cylinder(1.86 * S, 2.4, WHITE), offset = Prism.FACING, color = WHITE })
		into(caps)({ part = Prism.cylinder(1.56 * S, 0.5, WHITE), offset = CFrame.new(0, 0, 1.2) * Prism.FACING, color = WHITE })
	else
		local material = if rock.k == Shapes.STAR then Enum.Material.Neon else nil
		-- The bricks of a wall reach all the way to the back of the tray, and
		-- during the 3D event so does every block
		local depth = if deep and not rock.u then 1.2 - Layout.DEEP_Z elseif rock.k == Shapes.SLAB then 1.2 - Layout.FIELD_Z else 2.4
		Prism.build(corners, S, depth, 1.2 - depth / 2, WHITE, nil, into(sides))
		Prism.build(smaller(0.84), S, 0.5, 1.2, WHITE, material, into(caps))
	end
	if rock.u then
		-- A deep stack: the same shape again and again, paler and further back
		local stack = STACKS[rock.id % #STACKS + 1]
		for i = 1, LAYERS - 1 do
			Prism.build(corners, S, 1.85, -0.2, stack[1]:Lerp(stack[2], i / (LAYERS - 1)), nil, function(piece)
				piece.offset = CFrame.new(LAYER_STEP * i) * piece.offset
				table.insert(pieces, piece)
				piece.part.Parent = self.folder
			end)
		end
	end
	local shade: Piece? = nil
	if self.isOwn then
		-- A soft shadow on the floor of the tray
		local far: number = (Shapes.reach(rock))
		if rock.k ~= Shapes.CAPSULE and rock.k ~= Shapes.SLAB then
			local shadow = Prism.cylinder(far * 1.9 * S, 0.1, INK)
			shadow.Transparency = 0.72
			local piece: Piece = { part = shadow, offset = CFrame.new(), color = INK }
			shade = piece
			into(nil)(piece)
		end
	end

	local carrier = Prism.part("Part", Vector3.one * 0.1, WHITE)
	carrier.Transparency = 1
	into(nil)({ part = carrier, offset = CFrame.new(), color = WHITE })
	local big = rock.k == Shapes.GIANT_STAR or rock.k == Shapes.BOULDER or rock.k == Shapes.CAPSULE
	local _, label = newLabel(carrier, if big then 4 elseif rock.k == Shapes.SLAB then 2.8 else 3, 2.6)
	if rock.k == Shapes.TRIANGLE or rock.k == Shapes.TRAPEZOID then
		(label.Parent :: BillboardGui).StudsOffset = Vector3.new(0, -0.4 * rock.f, 2.6)
	end
	if rock.c then
		-- Something is hidden in here: it twinkles.
		local twinkle = Instance.new("ParticleEmitter")
		twinkle.Rate = 4
		twinkle.Speed = NumberRange.new(0.5, 1.5)
		twinkle.SpreadAngle = Vector2.new(180, 180)
		twinkle.Lifetime = NumberRange.new(0.5, 0.9)
		twinkle.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.8), NumberSequenceKeypoint.new(1, 0),
		})
		twinkle.Color = ColorSequence.new(CREAM)
		twinkle.LightEmission = 1
		twinkle.ZOffset = 3
		twinkle.Parent = pieces[1].part
	end
	local view: RockView = {
		rock = rock, pieces = pieces, caps = caps, sides = sides, shadow = shade, label = label, carrier = carrier,
		x = rock.x * S, y = rock.y * S, goalX = rock.x * S, goalY = rock.y * S,
		flash = 0, shown = -1, look = lookOf(rock, deep), length = -1,
	}
	fitCapsule(view)
	return view
end

local function dropView(view: RockView)
	for _, piece in view.pieces do
		piece.part:Destroy()
	end
end

-- A missile you didn't break in time flies away.
local function blastOff(self: BoardView, view: RockView)
	burst(self, view.x, view.y - 2, Color3.fromRGB(255, 170, 60), 14)
	sound(self, "Boss", 1.6)
	for _, piece in view.pieces do
		TweenService:Create(piece.part, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = self.home * CFrame.new(view.x, view.y + 90, 3) * piece.offset,
		}):Play()
		task.delay(0.95, piece.part.Destroy, piece.part)
	end
end

local function setRocks(self: BoardView, snapshot: Types.Snapshot)
	local old = self.rockOf
	local before = self.snapshot
	local newRun = before ~= nil and snapshot.row < before.row
	local deep = snapshot.event > 0
	self.rockOf, self.rocks = {}, {}
	for _, rock in snapshot.rocks do
		local view = if newRun then nil else old[rock.id]
		local goalX, goalY = (if rock.m then Sim.slideX(self.phase) else rock.x) * S, rock.y * S
		if view and view.look ~= lookOf(rock, deep) then
			-- Flattened, or turned into a deep stack
			local x, y = view.x, view.y
			dropView(view)
			old[rock.id] = nil
			view = buildRock(self, rock, deep);
			(view :: RockView).x, (view :: RockView).y = x, y
			burst(self, x, y, CREAM, 6)
		elseif view then
			old[rock.id] = nil
			view.rock = rock
		else
			view = buildRock(self, rock, deep)
			-- New blocks slide in from below; the star ring pops up in place.
			if snapshot.ring == 0 then
				(view :: RockView).y = goalY - ROW * 2.5
			end
		end
		local shown = view :: RockView
		shown.goalX, shown.goalY = goalX, goalY
		if rock.m then
			shown.x = goalX
		end
		fitCapsule(shown)
		writeHp(shown)
		self.rockOf[rock.id] = shown
		table.insert(self.rocks, shown)
		placeRock(self, shown)
		paintRock(shown, snapshot.row, self.clock)
	end
	for _, view in old do
		if not newRun and view.rock.k == Shapes.MISSILE and view.rock.hp > 0 then
			blastOff(self, view)
		else
			dropView(view)
		end
	end
end

-- The dotted line with a chest that rides up every ten rows
local function setMarks(self: BoardView, snapshot: Types.Snapshot)
	local old = self.marks
	self.marks = {}
	for _, mark in snapshot.marks do
		local view: MarkView? = nil
		for i, candidate in old do
			if candidate.row == mark.row then
				view = table.remove(old, i)
				break
			end
		end
		local shown: MarkView
		if view then
			shown = view
			shown.goal = mark.y * S
		else
			local parts = Chest.pieces(Chest.PURPLE, 0.8)
			for _, piece in parts do
				piece.offset = CFrame.new(2.7, -1.4, 0.6) * piece.offset
			end
			for i = 0, 12 do
				local dash = Prism.part("Part", Vector3.new(0.9, 0.14, 0.1), CREAM, Enum.Material.Neon)
				dash.Transparency = 0.35
				table.insert(parts, { part = dash, offset = CFrame.new(1.4 + i * 1.5, 0, -2), color = CREAM })
			end
			local _, label = newLabel(parts[1].part, 2.2, 1)
			label.Text = tostring(mark.row);
			(label.Parent :: BillboardGui).StudsOffset = Vector3.new(0, 2.3, 1)
			for _, piece in parts do
				piece.part.Parent = self.folder
			end
			shown = { parts = parts, y = mark.y * S - ROW * 2.5, goal = mark.y * S, row = mark.row }
		end
		table.insert(self.marks, shown)
	end
	for _, view in old do
		if self.snapshot and snapshot.row >= view.row then
			-- It reached the top: the chest gives its power-up.
			openChest(self, 2.9, view.y - 1.4, 0.6, Chest.PURPLE, 0, true)
		end
		for _, piece in view.parts do
			piece.part:Destroy()
		end
	end
end

-- Balls -----------------------------------------------------------------------------

local function tubePlace(index: number): number
	return math.min((index - 1) * Layout.BALL_GAP, Layout.TUBE_LENGTH)
end

local function setRing(view: BallView, parent: Instance)
	local wanted = view.level >= 7 -- 128 and up
	if wanted and not view.ring then
		local ring = Prism.cylinder(1, 0.12, CREAM)
		ring.Parent = parent
		view.ring = ring
	elseif not wanted and view.ring then
		view.ring:Destroy()
		view.ring = nil
	end
	if view.ring then
		view.ring.Color = Color3.fromHSV(view.level * 0.29 % 1, 0.45, 1)
	end
end

local function styleBall(view: BallView, skin: Skins.Skin, level: number, parent: Instance)
	view.level = level
	view.part.Color = Skins.color(skin, level)
	view.part.Material = skin.material
	view.part.Reflectance = skin.reflect
	view.label.Text = Format.ball(level)
	setRing(view, parent)
	if view.trail then
		view.trail.Color = ColorSequence.new(view.part.Color)
	end
end

-- The ball that carries a Nova Bomb: dark, with a glowing fuse
local function setFuse(view: BallView, on: boolean, parent: Instance)
	local fuse = view.fuse
	if fuse then
		for _, piece in fuse do
			piece.part:Destroy()
		end
		view.fuse = nil
	end
	if on then
		view.part.Color = INK
		view.disc.Color = CORAL
		local pieces: { Piece } = {
			{ part = Prism.part("Part", Vector3.new(0.7, 0.5, 0.7), CREAM), offset = CFrame.new(0, 1.05, 0.2), color = CREAM },
			{ part = Prism.ball(0.75, GOLD, Enum.Material.Neon), offset = CFrame.new(0, 1.6, 0.2), color = GOLD },
		}
		for _, piece in pieces do
			piece.part.Parent = parent
		end
		view.fuse = pieces
	else
		view.disc.Color = WHITE
	end
end

local function dropBall(view: BallView)
	setFuse(view, false, view.part)
	view.part:Destroy()
	view.disc:Destroy()
	if view.ring then
		view.ring:Destroy()
	end
end

local function newBall(self: BoardView, skin: Skins.Skin, level: number, x: number, y: number): BallView
	local p = Prism.ball(BALL_SIZE, WHITE) :: Part
	local gui, label = newLabel(p, BALL_SIZE * 0.95, BALL_SIZE * 0.7)
	local trail: Trail? = nil
	if self.isOwn then
		local a, b = Instance.new("Attachment"), Instance.new("Attachment")
		a.Position, b.Position = Vector3.new(0, 0.7, -0.4), Vector3.new(0, -0.7, -0.4)
		a.Parent, b.Parent = p, p
		local t = Instance.new("Trail")
		t.Attachment0, t.Attachment1 = a, b
		t.FaceCamera = true
		t.Lifetime = 0.14
		t.Transparency = NumberSequence.new(0.45, 1)
		t.WidthScale = NumberSequence.new(1, 0.1)
		t.LightEmission = 0.4
		t.Enabled = false
		t.Parent = p
		trail = t
	end
	local disc = Prism.cylinder(BALL_SIZE * 1.14, 0.2, WHITE)
	disc.Parent = self.folder
	local view: BallView = {
		part = p, disc = disc, fuse = nil, ring = nil, label = label, gui = gui, trail = trail, level = level,
		x = x, y = y, z = 0, size = BALL_SIZE, along = nil, goal = 0, free = false,
	}
	styleBall(view, skin, level, self.folder)
	p.Parent = self.folder
	return view
end

local function placeBall(self: BoardView, view: BallView)
	local at = self.home * CFrame.new(view.x * S, view.y * S, -view.z * S)
	view.part.CFrame = at
	view.disc.CFrame = at * CFrame.new(0, 0, -0.5) * Prism.FACING
	if view.ring then
		view.ring.CFrame = at * CFrame.Angles(1.15, 0, 0.35) * CFrame.Angles(0, 0, math.pi / 2)
	end
	if view.fuse then
		for _, piece in view.fuse do
			piece.part.CFrame = at * CFrame.Angles(0, 0, -0.5) * piece.offset
		end
	end
	if view.part.Size.X ~= view.size then
		view.part.Size = Vector3.one * view.size
		view.disc.Size = Vector3.new(0.2, view.size * 1.14, view.size * 1.14)
		view.gui.Size = UDim2.fromScale(view.size * 0.95, view.size * 0.57)
	end
	if view.ring then
		view.ring.Size = Vector3.new(0.12, view.size * 1.5, view.size * 1.5)
	end
end

local function skinOf(self: BoardView): Skins.Skin
	local snapshot = self.snapshot
	return if snapshot then Skins.ById[snapshot.skin] or Skins.List[1] else Skins.List[1]
end

local function setBalls(self: BoardView, levels: { number })
	local skin = skinOf(self)
	local spare = self.balls
	local result: { BallView } = {}
	for index, level in levels do
		local pick: number? = nil
		for i, view in spare do
			if view.level == level then
				pick = i
				break
			end
		end
		local view = if pick then table.remove(spare, pick) :: BallView else nil
		if view then
			setFuse(view, false, self.folder)
			view.gui.Enabled = true
			styleBall(view, skin, level, self.folder)
		else
			view = newBall(self, skin, level, 0, 0);
			(view :: BallView).size = 0.2 -- pops up
			;(view :: BallView).along = tubePlace(index)
		end
		local ball = view :: BallView
		ball.goal = tubePlace(index)
		ball.along = ball.along or ball.goal
		ball.free = false
		if ball.trail then
			ball.trail.Enabled = false
		end
		result[index] = ball
	end
	for _, view in spare do
		dropBall(view)
	end
	self.balls = result
end

-- Shots -----------------------------------------------------------------------------

local function onSimEvent(self: BoardView, kind: string, a: any, b: any)
	local volley = self.volley :: Sim.Volley
	if kind == "hit" then
		local rock: Sim.Rock = a
		local view = self.rockOf[rock.id]
		if view then
			view.flash = 0.07
			writeHp(view)
			fitCapsule(view)
			popup(self, view.x, view.y, Format.short(b, true))
		end
		self.hits += 1
		if self.onDamage then
			self.onDamage(volley.damage)
		end
		local now = os.clock()
		if now - self.lastHitSound > 0.05 then
			self.lastHitSound = now
			sound(self, "Hit", 0.9 + math.min(self.hits, 80) * 0.012)
		end
	elseif kind == "break" then
		local rock: Sim.Rock = a
		local x, y = rock.x * S, rock.y * S
		local view = self.rockOf[rock.id]
		local color = colorOf(rock, 1, self.clock)
		if view then
			self.rockOf[rock.id] = nil
			local index = table.find(self.rocks, view)
			if index then
				table.remove(self.rocks, index)
			end
			dropView(view)
		end
		local big = rock.k == Shapes.GIANT_STAR or rock.k == Shapes.BOULDER or rock.k == Shapes.MISSILE
		burst(self, x, y, color, if big then 26 else 10)
		shatter(self, x, y, color, if big then 12 else 5)
		if big then
			shockwave(self, x, y, color, ROW * 1.6)
			sound(self, "Item", 0.8)
		end
		sound(self, "Break", 1 + math.min(volley.broken, 30) * 0.02)
		reveal(self, rock, b)
	elseif kind == "launch" then
		local view = self.balls[a.id]
		if view then
			view.free = true
			view.along = nil
			-- Jump to the launcher first, so the trail doesn't streak across.
			view.x, view.y = a.x, a.y
			view.size = BALL_SIZE
			placeBall(self, view)
			if view.trail then
				view.trail:Clear()
				view.trail.Enabled = true
			end
		end
		-- The rest of the queue moves up.
		for i = a.id + 1, volley.queue do
			self.balls[i].goal = tubePlace(i - a.id)
		end
	elseif kind == "bomb" then
		local ball: Sim.Ball = a
		local view = self.balls[ball.id]
		if view then
			setFuse(view, false, self.folder)
			styleBall(view, skinOf(self), ball.level, self.folder)
		end
		burst(self, ball.x * S, ball.y * S, Color3.fromRGB(255, 170, 60), 40)
		shockwave(self, ball.x * S, ball.y * S, Color3.fromRGB(255, 170, 90), 8)
		shockwave(self, ball.x * S, ball.y * S, CREAM, 5)
		sound(self, "Boss")
	elseif kind == "loot" then
		local ball: Sim.Ball = a
		local view = newBall(self, skinOf(self), ball.level, ball.x, ball.y)
		view.z = ball.z
		view.size = if ball.state == 4 then HELD_SIZE else 0.5
		view.gui.Enabled = ball.state ~= 4 -- no number shining through the chest
		view.free = true
		self.balls[ball.id] = view
		-- Its chest stands as far back as the ball
		local chest = self.openings[#self.openings]
		if ball.state == 4 and chest then
			chest.z = -ball.z * S
		end
	elseif kind == "pop" then
		local ball: Sim.Ball = a
		local view = self.balls[ball.id]
		if view then
			view.gui.Enabled = true
			if view.trail then
				view.trail.Enabled = true
			end
		end
		for _, chest in self.openings do
			if math.abs(chest.x - ball.x * S) < 1.1 and math.abs(chest.y - ball.y * S) < 0.1 then
				chest.kick = 1
			end
		end
		burst(self, ball.x * S, ball.y * S + 1.5, GOLD, 5)
		sound(self, "Fuse", 1.5 + ball.id % 4 * 0.12)
	elseif kind == "return" then
		local view = self.balls[(a :: Sim.Ball).id]
		if view then
			-- Through the door, up the tube and into line
			self.arrived += 1
			view.free = false
			view.along = Layout.TUBE_LENGTH
			view.goal = tubePlace(self.arrived)
			self.riders[self.arrived] = view
		end
	end
end

function BoardView.idle(self: BoardView): boolean
	return self.volley == nil and self.snapshot ~= nil
end

-- Starts playing a shot from the board we're showing.
function BoardView.shoot(self: BoardView, aim: number, phase: number)
	local snapshot = self.snapshot
	if not snapshot or self.volley then
		return
	end
	local volley = Sim.newVolley({
		balls = snapshot.balls,
		rocks = snapshot.rocks,
		seed = snapshot.seed,
		aim = aim,
		drop = snapshot.drop,
		bomb = snapshot.bomb > 0,
		phase = phase,
		deep = snapshot.event > 0,
	})
	-- The volley works on copies of the blocks; point our pictures at those.
	for _, rock in volley.rocks do
		local view = self.rockOf[rock.id]
		if view then
			view.rock = rock
		end
	end
	volley.on = function(kind: string, a: any, b: any)
		onSimEvent(self, kind, a, b)
	end
	self:pointLauncher(aim)
	self.volley = volley
	self.speed = 1
	self.seconds = 0
	self.stepDebt = 0
	self.arrived = 0
	self.riders = {}
	self.hits = 0
end

local function show(self: BoardView, snapshot: Types.Snapshot)
	self.steps = nil
	setRocks(self, snapshot)
	setMarks(self, snapshot)
	self.snapshot = snapshot
	for i, piece in self.launcher do
		if i % 3 == 1 then -- the coloured parts; gold for VIPs
			piece.part.Color = if snapshot.gold then GOLD else CORAL
		end
	end
	setBalls(self, snapshot.balls)
	if snapshot.bomb > 0 and self.balls[1] then
		setFuse(self.balls[1], true, self.folder)
	end
end

-- The press comes down on its pole and squashes everything.
local function dropPress(self: BoardView)
	local parts: { Piece } = {}
	local function add(size: Vector3, offset: CFrame, color: Color3)
		table.insert(parts, { part = Prism.part("Part", size, color), offset = offset, color = color })
	end
	add(Vector3.new(19, 2, 3.4), CFrame.new(), CORAL)
	add(Vector3.new(19.2, 0.5, 3.6), CFrame.new(0, 0.9, 0), CREAM)
	add(Vector3.new(4, 3, 3), CFrame.new(0, 2.2, 0), CORAL)
	add(Vector3.new(1.6, 44, 1.6), CFrame.new(0, 24, 0), GOLD)
	local top = 0
	for _, view in self.rocks do
		top = math.max(top, view.goalY)
	end
	local high, low = self.home * CFrame.new(10, Sim.HEIGHT * S + 6, 1), self.home * CFrame.new(10, top + 2.5, 1)
	for _, piece in parts do
		piece.part.CFrame = high * piece.offset
		piece.part.Parent = self.folder
		TweenService:Create(piece.part, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = low * piece.offset }):Play()
	end
	task.delay(0.5, function()
		for _, piece in parts do
			TweenService:Create(piece.part, TweenInfo.new(0.3), { CFrame = high * CFrame.new(0, 12, 0) * piece.offset }):Play()
			task.delay(0.35, piece.part.Destroy, piece.part)
		end
	end)
end

-- A new state of the board. While a shot is playing it waits its turn.
function BoardView.receive(self: BoardView, message: Types.BoardMessage)
	local board = message.board :: Types.Snapshot
	local waiting = self.pending
	if self.volley then
		if waiting and message.kind == "set" then
			-- Bought something mid-shot: keep the shot's news, use the newer board.
			self.pending = { board = board, message = waiting.message }
		else
			self.pending = { board = board, message = message }
		end
		return
	end
	local fx = message.fx
	if fx == "bomb" then
		shockwave(self, Sim.LAUNCH_X * S, Sim.LAUNCH_Y * S, CORAL, 5)
	elseif fx == "sort" then
		shockwave(self, Sim.LAUNCH_X * S - 6, Sim.LAUNCH_Y * S, GOLD, 9)
	elseif fx == "press" then
		dropPress(self)
	elseif fx == "revive" then
		-- A golden blast takes the top rows away
		for _, view in self.rocks do
			if view.rock.y >= Sim.FIRST_Y + Sim.ROW * (Rules.REVIVE_ROWS - 0.5) then
				burst(self, view.x, view.y, GOLD, 10)
				shatter(self, view.x, view.y, colorOf(view.rock, board.row, self.clock), 4)
			end
		end
		shockwave(self, Sim.WIDTH / 2 * S, (Sim.HEIGHT - 5) * S, GOLD, 14)
		sound(self, "Clear")
	end
	show(self, board)
end

-- Someone else's shot: play it if we can see it, or skip to the end.
function BoardView.spectate(self: BoardView, message: Types.BoardMessage, visible: boolean)
	local board = message.board :: Types.Snapshot
	if self.volley then
		self:finish()
	end
	if visible and self.snapshot and message.aim then
		self:shoot(message.aim, message.phase or 0)
		self.pending = { board = board, message = message }
	else
		show(self, board)
	end
end

-- Shows the next merge in the tube.
local function mergeStep(self: BoardView)
	local steps = self.steps :: { number }
	local at = steps[self.stepAt]
	self.stepAt += 1
	local keep, gone = self.balls[at], self.balls[at + 1]
	if not keep or not gone then
		return
	end
	table.remove(self.balls, at + 1)
	dropBall(gone)
	styleBall(keep, skinOf(self), keep.level + 1, self.folder)
	keep.size = BALL_SIZE * 2.1 -- swells up, then settles back
	for index, view in self.balls do
		view.goal = tubePlace(index)
	end
	burst(self, keep.x * S, keep.y * S, keep.part.Color, 12)
	shockwave(self, keep.x * S, keep.y * S, keep.part.Color, 3.4)
	sound(self, "Fuse", 1 + math.min(self.stepAt, 15) * 0.07)
	if self.onMerge then
		self.onMerge(keep.level)
	end
end

-- The balls are home: line them up and start merging neighbours. Returns
-- false when there is nothing to merge.
local function startMerging(self: BoardView): boolean
	local message = (self.pending :: Pending).message
	local line, steps = message.line, message.steps
	if not line or not steps or #steps == 0 then
		return false
	end
	setBalls(self, line)
	self.steps = steps
	self.stepAt = 1
	self.stepWait = 0.2
	return true
end

-- Ends the shot on screen and shows the board that came out of it.
function BoardView.finish(self: BoardView)
	local pending = self.pending
	if not pending then
		return
	end
	self.pending = nil
	self.volley = nil
	show(self, pending.board)
	if self.onSettled then
		self.onSettled(pending.message)
	end
end

function BoardView.update(self: BoardView, dt: number)
	self.clock += dt
	updateChests(self, dt * (if self.volley then self.speed else 1))
	local volley = self.volley
	if volley and not volley.done then
		self.seconds += dt
		self.stepDebt = math.min(self.stepDebt + dt * Sim.STEPS_PER_SECOND * self.speed, MAX_STEPS_PER_FRAME)
		while self.stepDebt >= 1 and not volley.done do
			self.stepDebt -= 1
			Sim.step(volley)
		end
	end

	-- In the tube balls do touch: nobody overtakes the ball in front.
	for i = 2, #self.riders do
		local front, view = self.riders[i - 1].along, self.riders[i].along
		if volley and not self.steps and front and view then
			self.riders[i].along = math.min(math.max(view, front + Layout.BALL_GAP), Layout.TUBE_LENGTH)
		end
	end
	local riding = false
	local ease = 1 - math.exp(-dt * 14)
	for index, view in self.balls do
		local along = view.along
		if view.free and volley then
			local ball = volley.balls[index]
			if ball and ball.state ~= 3 then
				view.x, view.y, view.z = ball.x, ball.y, ball.z
			end
		elseif along then
			local gap = view.goal - along
			local move = RIDE_SPEED * dt * (if volley then self.speed else 1)
			if math.abs(gap) > move then
				along += math.sign(gap) * move
				riding = riding or gap < -0.1
			else
				along = view.goal
			end
			view.along = along
			view.x, view.y = Layout.tubePoint(along)
			view.z = 0
		end
		local ball = if view.free and volley then volley.balls[index] else nil
		if not ball or ball.state ~= 4 then
			view.size += (BALL_SIZE - view.size) * ease
		end
		placeBall(self, view)
	end

	-- The giant stars keep swinging between shots, from wherever they are.
	if volley and not volley.done then
		self.phase = volley.phase
	else
		self.phase = (self.phase + dt * Sim.STEPS_PER_SECOND) % Sim.PHASES
	end
	local slideX = Sim.slideX(self.phase) * S
	local row = if self.snapshot then self.snapshot.row else 1
	for _, view in self.rocks do
		if view.rock.m then
			view.x = slideX
			view.goalX = slideX
			placeRock(self, view)
		end
		local moving = math.abs(view.goalY - view.y) > 0.01 or math.abs(view.goalX - view.x) > 0.01
		if moving or view.flash > 0 then
			view.x += (view.goalX - view.x) * ease
			view.y += (view.goalY - view.y) * ease
			view.flash -= dt
			placeRock(self, view)
			paintRock(view, row, self.clock)
		elseif view.rock.p then
			paintRock(view, row, self.clock)
		end
	end
	for _, view in self.marks do
		if math.abs(view.goal - view.y) > 0.01 then
			view.y += (view.goal - view.y) * ease
			for _, piece in view.parts do
				piece.part.CFrame = self.home * CFrame.new(0, view.y, 0) * piece.offset
			end
		end
	end

	for _, entry in self.popups do
		if entry.left > 0 then
			entry.left -= dt
			entry.y += dt * 5
			entry.part.CFrame = self.home * CFrame.new(entry.x, entry.y, 0)
			entry.label.TextTransparency = math.clamp(1 - entry.left * 4, 0, 1)
			entry.stroke.Transparency = entry.label.TextTransparency
		end
	end

	if volley and volley.done and not riding and self.pending then
		local steps = self.steps
		if not steps then
			if not startMerging(self) then
				self:finish()
			end
		else
			self.stepWait -= dt * math.min(self.speed, 2)
			if self.stepWait <= 0 then
				self.stepWait = MERGE_PAUSE
				if self.stepAt > #steps then
					self:finish()
				else
					mergeStep(self)
				end
			end
		end
	end
end

-- The 3D event is on.
function BoardView.isDeep(self: BoardView): boolean
	return self.snapshot ~= nil and self.snapshot.event > 0
end

-- The 3D event makes the pipes around your own box glow like gold (0 = off, 1 = on).
function BoardView.setGolden(self: BoardView, amount: number)
	local golden = self.golden
	if amount < 0.02 then
		if golden then
			for _, entry in golden do
				entry.part.Color = entry.color
				entry.part.Material = Enum.Material.SmoothPlastic
				for _, strip in entry.halo do
					strip:Destroy()
				end
			end
			self.golden = nil
		end
		return
	end
	if not golden then
		local world = Workspace:FindFirstChild("World")
		local board = world and world:FindFirstChild("Board" .. self.slot)
		if not board then
			return
		end
		local found: { Golden } = {}
		for _, part in board:GetChildren() do
			if part:IsA("BasePart") and (part.Name == "Rim" or part.Name == "Joint") then
				local halo: { BasePart } = {}
				if part.Name == "Rim" then
					-- Three flat strips through the pipe, each wider and fainter
					for i = 1, 3 do
						local strip = Prism.part("Part", Vector3.new(part.Size.X + 0.12 + i * 0.08, part.Size.Y + i * 0.6, 0.05), AMBER, Enum.Material.Neon)
						strip.CFrame = part.CFrame * CFrame.new(0, 0, -0.1 * i)
						strip.Parent = self.folder
						halo[i] = strip
					end
				end
				table.insert(found, { part = part, color = part.Color, halo = halo })
			end
		end
		self.golden = found
		golden = found
	end
	local pulse = 0.5 + 0.5 * math.sin(self.clock * 4)
	for _, entry in golden :: { Golden } do
		entry.part.Color = entry.color:Lerp(AMBER:Lerp(GOLD, pulse * 0.6), amount)
		entry.part.Material = if amount > 0.4 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		for _, strip in entry.halo do
			strip.Transparency = 1 - amount * (0.14 + 0.16 * pulse)
		end
	end
end

-- Pushes the back of your own tray further away, so deep blocks fit inside.
function BoardView.setDepth(self: BoardView, z: number)
	if math.abs(z - self.depth) < 0.01 then
		return
	end
	local tray = self.tray
	if not tray then
		local world = Workspace:FindFirstChild("World")
		local board = world and world:FindFirstChild("Board" .. self.slot)
		if not board then
			return
		end
		local found = {}
		for _, part in board:GetChildren() do
			if part:IsA("BasePart") and (part.Name == "Field" or (part.Name == "Wall" and part.Size.Z > 3)) then
				table.insert(found, { part = part, at = self.home:ToObjectSpace(part.CFrame), size = part.Size })
			end
		end
		self.tray = found
		tray = found
	end
	self.depth = z
	for _, entry in tray :: { { part: BasePart, at: CFrame, size: Vector3 } } do
		local part = entry.part
		local further = z - Layout.FIELD_Z -- negative
		if part.Name == "Field" then
			part.CFrame = self.home * CFrame.new(0, 0, further) * entry.at
		else
			-- The front stays where it is.
			part.Size = entry.size + Vector3.new(0, 0, -further)
			part.CFrame = self.home * CFrame.new(0, 0, further / 2) * entry.at
		end
	end
	for _, view in self.rocks do
		placeRock(self, view)
	end
end

function BoardView.setShown(self: BoardView, on: boolean)
	self.folder.Parent = if on then folder else nil
end

function BoardView.destroy(self: BoardView)
	self.folder:Destroy()
end

return BoardView
