--!strict
--[[
	BoardView: draws one board and plays its shots.

	Every player's device draws every nearby board itself: the server only says
	"this board shot at this aim and ended up like this", and the shared Sim
	plays the same shot here.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Sim = require(Shared.Sim)
local Rules = require(Shared.Rules)
local Layout = require(Shared.Layout)
local Skins = require(Shared.Skins)
local Format = require(Shared.Format)
local Sounds = require(Shared.Sounds)
local Types = require(Shared.Types)

local S = Layout.SCALE
local CELL = Sim.CELL * S
local WIDTH, HEIGHT = Layout.BOARD_WIDTH, Layout.BOARD_HEIGHT
local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local GOLD = Color3.fromRGB(255, 205, 70)
local MISSILE_RED = Color3.fromRGB(255, 70, 90)
local CHEST_TEAL = Color3.fromRGB(40, 190, 180)
local BALL_SIZE = Sim.RADIUS * 2 * S
local RACK_SIZE = 1.44
local RACK_STEP = 1.5
local RACK_ROW = 20
local RIDE_SPEED = 95 -- studs per second up the tubes
local MAX_STEPS_PER_FRAME = 24
local MERGE_PAUSE = 0.16 -- seconds between merges in the rack
local POPUPS = 24

-- Weak rocks are mint, tough ones run through amber and coral to violet.
local TOUGHNESS = {
	Color3.fromRGB(95, 215, 175),
	Color3.fromRGB(255, 190, 85),
	Color3.fromRGB(255, 125, 95),
	Color3.fromRGB(205, 85, 215),
}

type Piece = { part: BasePart, offset: CFrame, color: Color3 }

type RockView = {
	rock: Sim.Rock,
	pieces: { Piece },
	label: TextLabel,
	x: number,
	y: number,
	goal: number,
	flash: number,
	shown: number,
}

type BallView = {
	part: Part,
	label: TextLabel,
	gui: BillboardGui,
	trail: Trail?,
	level: number,
	x: number,
	y: number,
	size: number,
	goalX: number,
	goalY: number,
	goalSize: number,
	ride: { Vector2 }?, -- way points left on the trip back to the rack
	free: boolean, -- following the sim, not a goal
	faded: boolean,
}

type Popup = { part: BasePart, label: TextLabel, stroke: UIStroke, left: number, x: number, y: number }

export type Pending = { board: Types.Snapshot, message: Types.BoardMessage }

local BoardView = {}
BoardView.__index = BoardView

local folder = Instance.new("Folder")
folder.Name = "BoardViews"
folder.Parent = Workspace

local function newPart(class: string, size: Vector3, color: Color3, material: Enum.Material?): BasePart
	local p = Instance.new(class) :: BasePart
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	return p
end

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
	stroke.Color = Color3.fromRGB(35, 20, 70)
	stroke.Thickness = 1.6
	stroke.Parent = label
	label.Parent = gui
	gui.Parent = parent
	return gui, label
end

local function toughColor(rock: Sim.Rock, wave: number): Color3
	local ratio = rock.max / math.max(1, Rules.rockHp(wave))
	local t = math.clamp((ratio - 0.4) / 1.6, 0, 1) * (#TOUGHNESS - 1)
	local i = math.min(math.floor(t) + 1, #TOUGHNESS - 1)
	return TOUGHNESS[i]:Lerp(TOUGHNESS[i + 1], t - (i - 1))
end

-- The parts that make up each kind of rock.
local function buildRock(rock: Sim.Rock, wave: number, dropColor: Color3): { Piece }
	local pieces: { Piece } = {}
	local function add(class: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?): BasePart
		local p = newPart(class, size, color, material)
		table.insert(pieces, { part = p, offset = offset, color = color })
		return p
	end
	local function cylinder(size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?)
		(add("Part", size, offset, color, material) :: Part).Shape = Enum.PartType.Cylinder
	end
	local function ball(size: number, offset: CFrame, color: Color3, material: Enum.Material?): BasePart
		local p = add("Part", Vector3.one * size, offset, color, material) :: Part
		p.Shape = Enum.PartType.Ball
		return p
	end

	local color = if rock.g then GOLD else toughColor(rock, wave)
	local material = if rock.g then Enum.Material.Foil else Enum.Material.SmoothPlastic
	local light = color:Lerp(WHITE, 0.35)
	local k = rock.k
	if k == Sim.BOX then
		add("Part", Vector3.new(3.7, 3.7, 2.4), CFrame.new(), color, material)
		add("Part", Vector3.new(2.9, 2.9, 0.3), CFrame.new(0, 0, 1.3), light, material)
	elseif k == Sim.ROUND then
		cylinder(Vector3.new(2.4, 3.8, 3.8), CFrame.Angles(0, math.pi / 2, 0), color, material)
		cylinder(Vector3.new(0.3, 3, 3), CFrame.new(0, 0, 1.3) * CFrame.Angles(0, math.pi / 2, 0), light, material)
	elseif k == Sim.DIAMOND then
		add("Part", Vector3.new(2.8, 2.8, 2.4), CFrame.Angles(0, 0, math.pi / 4), color, material)
		add("Part", Vector3.new(2.1, 2.1, 0.3), CFrame.new(0, 0, 1.3) * CFrame.Angles(0, 0, math.pi / 4), light, material)
	elseif k == Sim.TRIANGLE then
		-- Two wedges, back to back
		add("WedgePart", Vector3.new(2.4, 3.6, 1.9), CFrame.new(-0.95, 0.1, 0) * CFrame.Angles(0, math.pi / 2, 0), color, material)
		add("WedgePart", Vector3.new(2.4, 3.6, 1.9), CFrame.new(0.95, 0.1, 0) * CFrame.Angles(0, -math.pi / 2, 0), light, material)
	elseif k == Sim.MISSILE then
		-- One colour from nose to fins
		cylinder(Vector3.new(2.3, 2.2, 2.2), CFrame.new(0, -0.1, 0) * CFrame.Angles(0, 0, math.pi / 2), MISSILE_RED)
		ball(2.2, CFrame.new(0, 1, 0), MISSILE_RED)
		add("Part", Vector3.new(3.6, 1.1, 0.5), CFrame.new(0, -1.3, 0), MISSILE_RED)
	elseif k == Sim.STAR then
		add("Part", Vector3.new(2.5, 2.5, 1.6), CFrame.new(), GOLD, Enum.Material.Neon)
		add("Part", Vector3.new(2.5, 2.5, 1.6), CFrame.Angles(0, 0, math.pi / 4), GOLD, Enum.Material.Neon)
	elseif k == Sim.CHEST then
		add("Part", Vector3.new(3.7, 2.2, 2.6), CFrame.new(0, -0.7, 0), CHEST_TEAL)
		add("Part", Vector3.new(3.7, 1.2, 2.6), CFrame.new(0, 1.15, 0), CHEST_TEAL:Lerp(WHITE, 0.25))
		add("Part", Vector3.new(3.8, 0.35, 2.8), CFrame.new(0, 0.45, 0), GOLD, Enum.Material.Foil)
	elseif k == Sim.BOMB then
		ball(3.6, CFrame.new(), Color3.fromRGB(60, 50, 85))
		ball(0.9, CFrame.new(0.9, 1.8, 0), Color3.fromRGB(255, 160, 60), Enum.Material.Neon)
	else -- ORB: a free ball in a bubble
		ball(1.6, CFrame.new(), dropColor)
		ball(2.7, CFrame.new(), WHITE, Enum.Material.Glass).Transparency = 0.65
	end
	return pieces
end

function BoardView.new(slot: number, isOwn: boolean)
	local home = Layout.slotCFrame(slot)
	local own = Instance.new("Folder")
	own.Name = "View" .. slot
	own.Parent = folder

	local spark = newPart("Part", Vector3.one * 0.2, WHITE)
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

	return setmetatable({
		slot = slot,
		isOwn = isOwn,
		home = home,
		folder = own,
		snapshot = nil :: Types.Snapshot?,
		rocks = {} :: { RockView },
		rockOf = {} :: { [Sim.Rock]: RockView },
		balls = {} :: { BallView },
		volley = nil :: Sim.Volley?,
		speed = 1,
		stepDebt = 0,
		arrived = 0,
		combo = 0,
		pending = nil :: Pending?,
		spark = spark,
		emitter = emitter,
		lastHitSound = 0,
		steps = nil :: { number }?, -- merges still to show in the rack
		stepAt = 1,
		stepWait = 0,
		popups = {} :: { Popup },
		popupAt = 0,
		onSettled = nil :: ((Types.BoardMessage) -> ())?, -- a shot finished and the new board is shown
		onCombo = nil :: ((number, number) -> ())?, -- combo, damage so far
		onMerge = nil :: ((number) -> ())?, -- a merge in the rack made this level
		onBreak = nil :: ((Sim.Rock, Vector3) -> ())?,
	}, BoardView)
end

export type BoardView = typeof(BoardView.new(1, false))

local function world(self: BoardView, x: number, y: number, z: number): Vector3
	return self.home * Vector3.new(x, y, z)
end

-- Effects -------------------------------------------------------------------------

local function burst(self: BoardView, x: number, y: number, color: Color3, count: number)
	self.spark.CFrame = self.home * CFrame.new(x, y, 1.5)
	self.emitter.Color = ColorSequence.new(color)
	self.emitter:Emit(count)
end

local function ring(self: BoardView, x: number, y: number, color: Color3, radius: number)
	local p = newPart("Part", Vector3.new(0.2, 1, 1), color, Enum.Material.Neon) :: Part
	p.Shape = Enum.PartType.Cylinder
	p.Transparency = 0.35
	p.CFrame = self.home * CFrame.new(x, y, -1) * CFrame.Angles(0, math.pi / 2, 0)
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

-- Little numbers that fly off a rock when it's hit. Only on your own board.
local function popup(self: BoardView, x: number, y: number, text: string)
	if not self.isOwn then
		return
	end
	self.popupAt = self.popupAt % POPUPS + 1
	local entry = self.popups[self.popupAt]
	if not entry then
		local p = newPart("Part", Vector3.one * 0.1, WHITE)
		p.Transparency = 1
		local _, label = newLabel(p, 2.6, 3.4)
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

-- Rocks ----------------------------------------------------------------------------

local function placeRock(self: BoardView, view: RockView)
	local wiggle = if view.flash > 0 then 0.5 else 0
	local at = self.home * CFrame.new(view.x, view.y, wiggle)
	for _, piece in view.pieces do
		piece.part.CFrame = at * piece.offset
		piece.part.Color = if view.flash > 0 then WHITE else piece.color
	end
end

local function rockHome(rock: Sim.Rock): (number, number)
	local x, y = Sim.cellCenter(rock.c, rock.r)
	return x * S, y * S
end

local function writeHp(view: RockView)
	local rock = view.rock
	if rock.hp ~= view.shown then
		view.shown = rock.hp
		view.label.Text = Format.short(math.max(1, math.ceil(rock.hp)), true)
	end
end

local function removeRock(self: BoardView, view: RockView)
	self.rockOf[view.rock] = nil
	local index = table.find(self.rocks, view)
	if index then
		table.remove(self.rocks, index)
	end
	for _, piece in view.pieces do
		piece.part:Destroy()
	end
end

-- A missile you didn't break in time flies away.
local function blastOff(self: BoardView, view: RockView)
	self.rockOf[view.rock] = nil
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
	local old: { [string]: RockView } = {}
	for _, view in self.rocks do
		old[`{view.rock.c},{view.rock.r}`] = view
	end
	local kept: { RockView } = {}
	self.rockOf = {}
	local dropColor = Skins.color(Skins.ById[snapshot.skin] or Skins.List[1], snapshot.drop)
	for _, rock in snapshot.rocks do
		local x, y = rockHome(rock)
		local view: RockView? = nil
		for _, from in { rock.r - 1, rock.r } do
			local key = `{rock.c},{from}`
			local match = old[key]
			if match and match.rock.max == rock.max and match.rock.k == rock.k then
				view = match
				old[key] = nil
				break
			end
		end
		if view then
			view.rock = rock
			view.goal = y
		else
			local pieces = buildRock(rock, snapshot.wave, dropColor)
			for _, piece in pieces do
				piece.part.Parent = self.folder
			end
			local _, label = newLabel(pieces[1].part, 3.5, 2.6)
			if rock.k == Sim.TRIANGLE then
				-- The first wedge is the left half; nudge the number to the middle.
				(label.Parent :: BillboardGui).StudsOffset = Vector3.new(0.95, -0.7, 2.6)
			elseif rock.k == Sim.CHEST then
				(label.Parent :: BillboardGui).StudsOffset = Vector3.new(0, 0.4, 2.6)
			end
			view = {
				rock = rock,
				pieces = pieces,
				label = label,
				x = x,
				y = y - CELL * 1.5,
				goal = y,
				flash = 0,
				shown = -1,
			}
		end
		local shown = view :: RockView
		if rock.k == Sim.ORB then
			shown.label.Text = Format.ball(snapshot.drop)
			shown.shown = rock.hp
		else
			writeHp(shown)
		end
		table.insert(kept, shown)
		self.rockOf[rock] = shown
		placeRock(self, shown)
	end
	for _, view in old do
		if view.rock.k == Sim.MISSILE and view.rock.hp > 0 then
			blastOff(self, view)
		else
			for _, piece in view.pieces do
				piece.part:Destroy()
			end
		end
	end
	self.rocks = kept
end

-- Balls -----------------------------------------------------------------------------

-- The rack is one long loop, so neighbours in line are neighbours on screen:
-- from the launcher to the right, back along the top row, and in from the left.
local function rackSpot(index: number): (number, number)
	local half = RACK_ROW / 2
	local i = math.clamp(index, 1, RACK_ROW * 2)
	local low, high = HEIGHT + 1.3, HEIGHT + 3.6
	if i <= half then
		return WIDTH / 2 + (i - 0.5) * RACK_STEP, low
	elseif i <= half + RACK_ROW then
		return WIDTH / 2 + (half + RACK_ROW - i - half + 0.5) * RACK_STEP, high
	end
	return WIDTH / 2 - (RACK_ROW * 2 - i + 0.5) * RACK_STEP, low
end

local function styleBall(view: BallView, skin: Skins.Skin, level: number)
	view.level = level
	view.part.Color = Skins.color(skin, level)
	view.part.Material = skin.material
	view.part.Reflectance = skin.reflect
	view.label.Text = Format.ball(level)
	if view.trail then
		view.trail.Color = ColorSequence.new(view.part.Color)
	end
end

local function newBall(self: BoardView, skin: Skins.Skin, level: number, x: number, y: number): BallView
	local p = newPart("Part", Vector3.one * RACK_SIZE, WHITE) :: Part
	p.Shape = Enum.PartType.Ball
	local gui, label = newLabel(p, BALL_SIZE * 1.15, BALL_SIZE * 0.62)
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
	local view: BallView = {
		part = p, label = label, gui = gui, trail = trail, level = level,
		x = x, y = y, size = RACK_SIZE,
		goalX = x, goalY = y, goalSize = RACK_SIZE,
		ride = nil, free = false, faded = false,
	}
	styleBall(view, skin, level)
	p.Parent = self.folder
	return view
end

local function placeBall(self: BoardView, view: BallView)
	view.part.CFrame = self.home * CFrame.new(view.x, view.y, 0)
	if view.part.Size.X ~= view.size then
		view.part.Size = Vector3.one * view.size
		view.gui.Size = UDim2.fromScale(view.size * 1.15, view.size * 0.69)
	end
end

local function setFaded(view: BallView, faded: boolean)
	if view.faded ~= faded then
		view.faded = faded
		view.part.Transparency = if faded then 0.55 else 0
	end
end

local function setBalls(self: BoardView, snapshot: Types.Snapshot, levels: { number })
	local skin = Skins.ById[snapshot.skin] or Skins.List[1]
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
			styleBall(view, skin, level)
		else
			view = newBall(self, skin, level, WIDTH / 2, HEIGHT + 1.4)
		end
		local ball = view :: BallView
		ball.goalX, ball.goalY = rackSpot(index)
		ball.goalSize = RACK_SIZE
		ball.free = false
		ball.ride = nil
		if ball.trail then
			ball.trail.Enabled = false
		end
		setFaded(ball, false)
		result[index] = ball
	end
	for _, view in spare do
		view.part:Destroy()
	end
	self.balls = result
end

-- Shots -----------------------------------------------------------------------------

local function onSimEvent(self: BoardView, kind: string, a: any, b: any)
	local snapshot = self.snapshot :: Types.Snapshot
	if kind == "hit" then
		local view = self.rockOf[a]
		if view then
			view.flash = 0.07
			writeHp(view)
			if a.k ~= Sim.ORB then
				popup(self, view.x, view.y, Format.short(b, true))
			end
		end
		if self.onCombo then
			self.onCombo(self.combo, (self.volley :: Sim.Volley).damage)
		end
		local now = os.clock()
		if now - self.lastHitSound > 0.05 then
			self.lastHitSound = now
			sound(self, "Hit", 0.9 + math.min(self.combo, 60) * 0.02)
		end
	elseif kind == "break" then
		local rock: Sim.Rock = a
		self.combo += 1
		local x, y = rockHome(rock)
		local view = self.rockOf[rock]
		local color = if view then view.pieces[1].color else WHITE
		if view then
			removeRock(self, view)
		end
		burst(self, x, y, color, 10)
		if rock.k == Sim.BOMB or rock.k == Sim.MISSILE then
			ring(self, x, y, Color3.fromRGB(255, 150, 70), CELL * 1.6)
			sound(self, "Item", 0.8)
		elseif rock.k == Sim.CHEST then
			ring(self, x, y, GOLD, CELL)
			sound(self, "Chest")
		else
			sound(self, "Break", 1 + math.min(self.combo, 40) * 0.015)
		end
		if self.onBreak then
			self.onBreak(rock, world(self, x, y, 3))
		end
	elseif kind == "merge" then
		self.combo += 1
		local keep: Sim.Ball, gone: Sim.Ball = a, b
		local skin = Skins.ById[snapshot.skin] or Skins.List[1]
		local view, lost = self.balls[keep.id], self.balls[gone.id]
		if view then
			styleBall(view, skin, keep.level)
			view.size = BALL_SIZE * 1.5 -- pops, then settles back
		end
		if lost then
			lost.part.Transparency = 1
			lost.gui.Enabled = false
		end
		ring(self, keep.x * S, keep.y * S, Skins.color(skin, keep.level), math.max(1.6, snapshot.blast) * S)
		sound(self, "Fuse", 1 + math.min(self.combo, 40) * 0.03)
		if self.onCombo then
			self.onCombo(self.combo, (self.volley :: Sim.Volley).damage)
		end
	elseif kind == "orb" then
		local view = self.rockOf[a]
		if view then
			burst(self, view.x, view.y, view.pieces[1].color, 8)
			removeRock(self, view)
		end
		sound(self, "Buy", 1.4)
	elseif kind == "launch" then
		local view = self.balls[a.id]
		if view then
			view.free = true
			view.size = BALL_SIZE
			-- Jump to the launcher first, so the trail doesn't streak across.
			view.x, view.y = a.x * S, a.y * S
			view.part.CFrame = self.home * CFrame.new(view.x, view.y, 0)
			if view.trail then
				view.trail:Clear()
				view.trail.Enabled = true
			end
		end
	elseif kind == "loot" then
		local ball: Sim.Ball = a
		local skin = Skins.ById[snapshot.skin] or Skins.List[1]
		local view = newBall(self, skin, ball.level, ball.x * S, ball.y * S)
		view.size = BALL_SIZE
		view.goalSize = BALL_SIZE
		view.free = true
		self.balls[ball.id] = view
	elseif kind == "return" then
		local ball: Sim.Ball = a
		local view = self.balls[ball.id]
		if view then
			-- Along the channel to the nearest tube, up it, and into the rack.
			local x = ball.x * S
			local side = if x < WIDTH / 2 then -Layout.TUBE / 2 - 0.3 else WIDTH + Layout.TUBE / 2 + 0.3
			self.arrived += 1
			local spotX, spotY = rackSpot(self.arrived)
			view.free = false
			view.goalSize = RACK_SIZE
			setFaded(view, false)
			view.ride = {
				Vector2.new(x, -Layout.GUTTER + 1.1),
				Vector2.new(side, -Layout.GUTTER + 1.1),
				Vector2.new(side, spotY),
				Vector2.new(spotX, spotY),
			}
		end
	end
end

function BoardView.idle(self: BoardView): boolean
	return self.volley == nil and self.snapshot ~= nil
end

-- Starts playing a shot from the board we're showing.
function BoardView.shoot(self: BoardView, aim: number, speed: number)
	local snapshot = self.snapshot
	if not snapshot or self.volley then
		return
	end
	local volley = Sim.newVolley({
		balls = snapshot.balls,
		rocks = snapshot.rocks,
		seed = snapshot.seed,
		aim = aim,
		bounces = snapshot.bounces,
		blast = snapshot.blast,
		drop = snapshot.drop,
		nova = snapshot.nova,
	})
	-- The volley works on copies of the rocks; point our pictures at those.
	local rockOf: { [Sim.Rock]: RockView } = {}
	for i, rock in snapshot.rocks do
		local view = self.rockOf[rock]
		if view then
			local copy = volley.rocks[i]
			view.rock = copy
			rockOf[copy] = view
		end
	end
	self.rockOf = rockOf
	volley.on = function(kind: string, a: any, b: any)
		onSimEvent(self, kind, a, b)
	end
	self.volley = volley
	self.speed = speed
	self.stepDebt = 0
	self.arrived = 0
	self.combo = 0
end

local function show(self: BoardView, snapshot: Types.Snapshot)
	self.steps = nil
	self.snapshot = snapshot
	setRocks(self, snapshot)
	setBalls(self, snapshot, snapshot.balls)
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
		for _, view in self.rocks do
			local still = false
			for _, rock in board.rocks do
				still = still or (rock.c == view.rock.c and rock.r == view.rock.r)
			end
			if not still then
				burst(self, view.x, view.y, view.pieces[1].color, 8)
				ring(self, view.x, view.y, Color3.fromRGB(255, 140, 90), CELL)
			end
		end
	elseif fx == "fuse" then
		ring(self, WIDTH / 2, HEIGHT + 2, GOLD, 16)
	elseif fx == "press" then
		ring(self, WIDTH / 2, CELL, Color3.fromRGB(120, 230, 220), 18)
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
		self:shoot(message.aim, message.speed or 1)
		self.pending = { board = board, message = message }
	else
		show(self, board)
	end
end

-- Shows the next merge in the rack.
local function mergeStep(self: BoardView)
	local steps = self.steps :: { number }
	local at = steps[self.stepAt]
	self.stepAt += 1
	local keep, gone = self.balls[at], self.balls[at + 1]
	if not keep or not gone then
		return
	end
	table.remove(self.balls, at + 1)
	gone.part:Destroy()
	local snapshot = self.snapshot :: Types.Snapshot
	local skin = Skins.ById[snapshot.skin] or Skins.List[1]
	styleBall(keep, skin, keep.level + 1)
	keep.size = RACK_SIZE * 2
	for index, view in self.balls do
		view.goalX, view.goalY = rackSpot(index)
	end
	ring(self, keep.x, keep.y, keep.part.Color, 3)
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
	local alive = {}
	for _, view in self.balls do
		if view.gui.Enabled then
			table.insert(alive, view)
		else
			view.part:Destroy()
		end
	end
	self.balls = alive
	setBalls(self, self.snapshot :: Types.Snapshot, line)
	self.steps = steps
	self.stepAt = 1
	self.stepWait = 0.22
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
	-- Pictures of fused balls are hidden; drop them before reusing the rest.
	local alive = {}
	for _, view in self.balls do
		if view.gui.Enabled then
			table.insert(alive, view)
		else
			view.part:Destroy()
		end
	end
	self.balls = alive
	show(self, pending.board)
	if self.onSettled then
		self.onSettled(pending.message)
	end
end

function BoardView.update(self: BoardView, dt: number)
	local volley = self.volley
	if volley and not volley.done then
		self.stepDebt = math.min(self.stepDebt + dt * Sim.STEPS_PER_SECOND * self.speed, MAX_STEPS_PER_FRAME)
		while self.stepDebt >= 1 and not volley.done do
			self.stepDebt -= 1
			Sim.step(volley)
		end
	end

	local riding = false
	local ease = 1 - math.exp(-dt * 14)
	for index, view in self.balls do
		if view.free and volley then
			local ball = volley.balls[index]
			if ball and ball.state ~= 3 then
				view.x, view.y = ball.x * S, ball.y * S
				view.size += (BALL_SIZE - view.size) * ease
				setFaded(view, ball.state == 2 and not ball.loot)
			end
		elseif view.ride then
			riding = true
			local budget = RIDE_SPEED * dt * self.speed
			local ride = view.ride :: { Vector2 }
			while budget > 0 and #ride > 0 do
				local offset = ride[1] - Vector2.new(view.x, view.y)
				local distance = offset.Magnitude
				if distance <= budget then
					view.x, view.y = ride[1].X, ride[1].Y
					budget -= distance
					table.remove(ride, 1)
				else
					local move = offset * (budget / distance)
					view.x += move.X
					view.y += move.Y
					budget = 0
				end
			end
			view.size += (view.goalSize - view.size) * ease
			if #ride == 0 then
				view.goalX, view.goalY = view.x, view.y
				view.ride = nil
			end
		else
			view.x += (view.goalX - view.x) * ease
			view.y += (view.goalY - view.y) * ease
			view.size += (view.goalSize - view.size) * ease
		end
		placeBall(self, view)
	end

	for _, view in self.rocks do
		local moving = math.abs(view.goal - view.y) > 0.01
		if moving or view.flash > 0 then
			view.y = if moving then view.y + (view.goal - view.y) * ease else view.goal
			view.flash -= dt
			placeRock(self, view)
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
			self.stepWait -= dt * self.speed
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

function BoardView.destroy(self: BoardView)
	self.folder:Destroy()
end

return BoardView
