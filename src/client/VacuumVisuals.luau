--!strict
--[[
	VacuumVisuals: the eye candy around the vacuum. Nothing here affects the
	game; it only shows what VacuumController and ClientState already know.

	1. Glass chamber: every swallowed ball is shown as a small ball that
	   shoots in from the nozzle and swirls around inside the vacuum's clear
	   chamber for a moment before it drops into the bag.
	2. Vacuum bag: a clear bag on your back that fills up with balls of the
	   colour you're collecting. It fills as fast as your vacuum swallows, so a
	   better vacuum fills it faster, and drains when you deposit. Bigger bag
	   tiers are a little bigger on your back.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local ClientState = require(script.Parent.ClientState)
local VacuumController = require(script.Parent.VacuumController)

local VacuumVisuals = {}

local player = Players.LocalPlayer

local folder = Instance.new("Folder")
folder.Name = "VacuumVisuals"

local function decor(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
end

---------------------------------------------------------------------------
-- 1. Balls swirling in the glass chamber
---------------------------------------------------------------------------

local CHAMBER_BALL_SIZE = 0.2
local MAX_CHAMBER_BALLS = 24
local MAX_SPAWNS_PER_SECOND = 30
local FLIGHT_TIME = 0.12

type ChamberBall = {
	part: Part,
	from: Vector3, -- world position the ball was swallowed at
	born: number,
	life: number, -- seconds it swirls before dropping into the bag
	angle: number,
	spin: number, -- radians per second around the chamber
	along: number, -- 0 = wide end (body), 1 = narrow end (nozzle)
	drift: number,
	radius: number, -- 0..1 of the chamber's radius at that point
}

local chamberBalls: { ChamberBall } = {}
local spare: { Part } = {}
local spawnBudget = 0

local function getPart(color: Color3): Part
	local part = table.remove(spare)
	if not part then
		local made = Instance.new("Part")
		made.Name = "ChamberBall"
		made.Shape = Enum.PartType.Ball
		made.Size = Vector3.one * CHAMBER_BALL_SIZE
		made.Material = Enum.Material.SmoothPlastic
		made.Reflectance = 0.28
		decor(made)
		made.Anchored = true
		part = made
	end
	local ball = part :: Part
	ball.Color = color
	ball.Transparency = 0
	ball.Parent = folder
	return ball
end

local function freePart(part: Part)
	part.Parent = nil
	table.insert(spare, part)
end

type Chamber = { handle: BasePart, center: Attachment, tip: Attachment }

local function findChamber(): Chamber?
	local character = player.Character
	local tool = character and character:FindFirstChild("Vacuum")
	local handle = tool and tool:FindFirstChild("Handle")
	if not handle or not handle:IsA("BasePart") then
		return nil
	end
	local center = handle:FindFirstChild("ChamberCenter")
	local tip = handle:FindFirstChild("NozzleTip")
	if center and center:IsA("Attachment") and tip and tip:IsA("Attachment") then
		return { handle = handle, center = center, tip = tip }
	end
	return nil
end

local function numberAttribute(instance: Instance, name: string, default: number): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

local function onSucked(from: Vector3, color: Color3)
	if spawnBudget < 1 or not findChamber() then
		return
	end
	spawnBudget -= 1
	if #chamberBalls >= MAX_CHAMBER_BALLS then
		local oldest = table.remove(chamberBalls, 1)
		if oldest then
			freePart(oldest.part)
		end
	end
	table.insert(chamberBalls, {
		part = getPart(color),
		from = from,
		born = os.clock(),
		life = 0.9 + math.random() * 0.9,
		angle = math.random() * math.pi * 2,
		spin = 9 + math.random() * 6,
		along = 0.55 + math.random() * 0.4,
		drift = -(0.4 + math.random() * 0.5),
		radius = 0.45 + math.random() * 0.45,
	})
end

local function updateChamber(dt: number)
	spawnBudget = math.min(4, spawnBudget + dt * MAX_SPAWNS_PER_SECOND)
	if #chamberBalls == 0 then
		return
	end
	local chamber = findChamber()
	if not chamber then
		for _, ball in chamberBalls do
			freePart(ball.part)
		end
		table.clear(chamberBalls)
		return
	end

	local center = chamber.center
	local length = numberAttribute(center, "Length", 1.7)
	local wide = numberAttribute(center, "Wide", 1)
	local narrow = numberAttribute(center, "Narrow", 0.56)
	local frame = chamber.handle.CFrame
	local now = os.clock()

	local index = 1
	while index <= #chamberBalls do
		local ball = chamberBalls[index]
		local age = now - ball.born
		if age > FLIGHT_TIME + ball.life then
			freePart(ball.part)
			table.remove(chamberBalls, index)
			continue
		end

		ball.angle += ball.spin * dt
		if age > FLIGHT_TIME then
			-- Swirl back toward the body end, where it heads into the bag.
			ball.along = math.max(0, ball.along + ball.drift * dt)
		end
		local diameter = wide + (narrow - wide) * ball.along
		local r = math.max(0, diameter / 2 - CHAMBER_BALL_SIZE * 0.8) * ball.radius
		-- Chamber runs along the handle's Z axis; along = 1 is nearer the nozzle.
		local z = center.Position.Z - length / 2 + length * (1 - ball.along)
		local inside = frame * Vector3.new(math.cos(ball.angle) * r, math.sin(ball.angle) * r, z)

		local position = inside
		if age < FLIGHT_TIME then
			local t = age / FLIGHT_TIME
			-- From where it was swallowed, through the nozzle, into the glass.
			local tip = chamber.tip.WorldPosition
			position = if t < 0.5 then ball.from:Lerp(tip, t * 2) else tip:Lerp(inside, (t - 0.5) * 2)
		end
		ball.part.CFrame = CFrame.new(position)

		local remaining = FLIGHT_TIME + ball.life - age
		ball.part.Transparency = if remaining < 0.2 then 1 - remaining / 0.2 else 0
		index += 1
	end
end

---------------------------------------------------------------------------
-- 2. The clear vacuum bag on your back
---------------------------------------------------------------------------

local BAG_BASE_SIZE = Vector3.new(1.5, 1.9, 0.85)
local BAG_GROWTH_AT_TOP_TIER = 0.55 -- the last bag is 55% bigger
local TOP_BALLS = 6
local EMPTY_COLOR = Color3.fromRGB(235, 235, 240)

type Bag = {
	model: Model,
	glass: BasePart,
	fill: Part,
	fillWeld: Weld,
	topBalls: { { part: Part, weld: Weld, x: number, z: number, phase: number } },
	inner: Vector3,
	tier: number,
	gold: boolean,
}

local bag: Bag? = nil
local shownFraction = 0
local fillColor = EMPTY_COLOR
local targetColor = EMPTY_COLOR

local function hasInfiniteBag(): boolean
	return player:GetAttribute(Monetization.INFINITE_ATTRIBUTE) == true
end

-- The Infinite Bag is the biggest bag, in gold.
local function bagTier(): number
	if hasInfiniteBag() then
		return #Balance.Bags
	end
	local tier = player:GetAttribute("BagTier")
	return if typeof(tier) == "number" then tier else 1
end

local function makeBagPart(model: Model, name: string, size: Vector3, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	decor(part)
	part.Parent = model
	return part
end

local function weldTo(part0: BasePart, part1: BasePart, offset: CFrame): Weld
	local weld = Instance.new("Weld")
	weld.Part0 = part0
	weld.Part1 = part1
	weld.C0 = offset
	weld.Parent = part1
	return weld
end

local function destroyBag()
	if bag then
		bag.model:Destroy()
		bag = nil
	end
end

local function buildBag(character: Model)
	destroyBag()
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if not torso or not torso:IsA("BasePart") then
		return
	end

	local tier = bagTier()
	local progress = (tier - 1) / math.max(1, #Balance.Bags - 1)
	local scale = 1 + BAG_GROWTH_AT_TOP_TIER * progress
	local size = BAG_BASE_SIZE * scale
	local wall = 0.08
	local inner = size - Vector3.new(wall * 2, wall * 2 + 0.3, wall * 2)

	local model = Instance.new("Model")
	model.Name = "VacuumBag"

	local gold = hasInfiniteBag()
	local black = if gold then Color3.fromRGB(255, 196, 40) else Color3.fromRGB(22, 22, 26)
	local red = if gold then Color3.fromRGB(255, 236, 140) else Color3.fromRGB(215, 28, 40)
	local frameMaterial = if gold then Enum.Material.Foil else Enum.Material.SmoothPlastic

	-- Clear body. Sits on your back, a little above the waist.
	local glass = makeBagPart(model, "Glass", size, if gold then Color3.fromRGB(255, 230, 160) else Color3.fromRGB(215, 228, 240), Enum.Material.Glass)
	glass.Transparency = 0.62
	glass.Reflectance = 0.1
	local back = torso.Size.Z / 2 + size.Z / 2 + 0.03
	weldTo(torso, glass, CFrame.new(0, size.Y / 2 - torso.Size.Y / 2 + 0.05, back))

	-- Black frame with red trim: top and bottom caps and corner posts.
	local cap = Vector3.new(size.X + 0.1, 0.18, size.Z + 0.1)
	local top = makeBagPart(model, "TopCap", cap, black, frameMaterial)
	weldTo(glass, top, CFrame.new(0, size.Y / 2 + 0.06, 0))
	local stripe = makeBagPart(model, "TopStripe", Vector3.new(cap.X + 0.02, 0.06, cap.Z + 0.02), red, frameMaterial)
	weldTo(glass, stripe, CFrame.new(0, size.Y / 2 + 0.02, 0))
	local bottom = makeBagPart(model, "BottomCap", cap, black, frameMaterial)
	weldTo(glass, bottom, CFrame.new(0, -size.Y / 2 - 0.06, 0))
	for _, corner in { Vector2.new(-1, -1), Vector2.new(-1, 1), Vector2.new(1, -1), Vector2.new(1, 1) } do
		local post = makeBagPart(model, "Post", Vector3.new(0.09, size.Y, 0.09), black, frameMaterial)
		weldTo(glass, post, CFrame.new(corner.X * size.X / 2, 0, corner.Y * size.Z / 2))
	end
	-- Intake nozzle on top where the balls come in.
	local intake = makeBagPart(model, "Intake", Vector3.new(0.3, 0.4, 0.4), red, frameMaterial)
	intake.Shape = Enum.PartType.Cylinder
	weldTo(glass, intake, CFrame.new(size.X * 0.22, size.Y / 2 + 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)))

	if gold then
		-- Infinite Bag: a glowing infinity sign on the back and sparkles.
		for _, side in { -1, 1 } do
			for i = 0, 9 do
				local a = i / 10 * math.pi * 2
				local dot = makeBagPart(model, "Infinity", Vector3.one * 0.13 * scale, Color3.fromRGB(255, 240, 150), Enum.Material.Neon)
				dot.Shape = Enum.PartType.Ball
				weldTo(glass, dot, CFrame.new(side * size.X * 0.2 + math.cos(a) * size.X * 0.17, math.sin(a) * size.X * 0.13, size.Z / 2 + 0.05))
			end
		end
		local sparkleAt = Instance.new("Attachment")
		sparkleAt.Parent = glass
		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkles.Color = ColorSequence.new(Color3.fromRGB(255, 225, 120))
		sparkles.LightEmission = 1
		sparkles.Size = NumberSequence.new(0.2, 0)
		sparkles.Lifetime = NumberRange.new(0.5, 0.9)
		sparkles.Rate = 8
		sparkles.Speed = NumberRange.new(0.4, 1)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Parent = sparkleAt
	end

	-- Shoulder straps on the front of the torso.
	for _, side in { -1, 1 } do
		local strap = makeBagPart(model, "Strap", Vector3.new(0.22, torso.Size.Y * 0.95, 0.06), black, Enum.Material.Fabric)
		weldTo(torso, strap, CFrame.new(side * torso.Size.X * 0.27, 0.02, -torso.Size.Z / 2 - 0.03))
		local over = makeBagPart(model, "StrapTop", Vector3.new(0.22, 0.06, torso.Size.Z + 0.1), black, Enum.Material.Fabric)
		weldTo(torso, over, CFrame.new(side * torso.Size.X * 0.27, torso.Size.Y / 2 + 0.03, 0))
	end

	-- The fill: a block of colour that rises inside the glass, topped with
	-- a few loose balls so it reads as "full of balls".
	local fill = makeBagPart(model, "Fill", Vector3.new(inner.X, 0.05, inner.Z), fillColor, Enum.Material.SmoothPlastic)
	fill.Transparency = 1
	local fillWeld = weldTo(glass, fill, CFrame.new(0, -inner.Y / 2, 0))

	local topBalls = {}
	local ballSize = 0.32 * scale
	for i = 1, TOP_BALLS do
		local ball = makeBagPart(model, "TopBall", Vector3.one * ballSize, fillColor, Enum.Material.SmoothPlastic)
		ball.Shape = Enum.PartType.Ball
		ball.Reflectance = 0.28
		ball.Transparency = 1
		local x = ((i - 1) % 3 - 1) * (inner.X - ballSize) / 2.4
		local z = (if i <= 3 then -1 else 1) * (inner.Z - ballSize) / 4
		local weld = weldTo(glass, ball, CFrame.new(x, -inner.Y / 2, z))
		table.insert(topBalls, { part = ball, weld = weld, x = x, z = z, phase = math.random() * math.pi * 2 })
	end

	model.Parent = character
	bag = {
		model = model,
		glass = glass,
		fill = fill,
		fillWeld = fillWeld,
		topBalls = topBalls,
		inner = inner,
		tier = tier,
		gold = gold,
	}
end

local function updateBag(dt: number)
	local current = bag
	local state = ClientState.state
	if not current or not state or not current.model.Parent then
		return
	end
	if current.tier ~= bagTier() or current.gold ~= hasInfiniteBag() then
		local character = player.Character
		if character then
			buildBag(character)
		end
		return
	end

	-- Fill no faster than the vacuum swallows (so a better vacuum visibly
	-- fills it faster), and drain quickly when you deposit.
	-- The Infinite Bag never fills, so show it against your normal bag size.
	local capacity = math.max(1, if state.infiniteBag then Balance.getBag(state.bagTier).capacity else state.bagCapacity)
	local target = math.clamp(VacuumController.bagEstimate() / capacity, 0, 1)
	local vacuum = Balance.vacuumFor(state.vacuumTier, state.heavenlyVacuum)
	local fillRate = vacuum.suckRate / capacity * 1.15
	local change = target - shownFraction
	shownFraction += math.clamp(change, -1.6 * dt, fillRate * dt)
	if math.abs(target - shownFraction) < 0.0005 then
		shownFraction = target
	end

	fillColor = fillColor:Lerp(targetColor, math.min(1, dt * 3))
	if shownFraction <= 0.001 then
		fillColor = targetColor
	end

	local inner = current.inner
	local height = inner.Y * shownFraction
	local visible = height > 0.02
	current.fill.Size = Vector3.new(inner.X, math.max(0.05, height), inner.Z)
	current.fillWeld.C0 = CFrame.new(0, -inner.Y / 2 + height / 2, 0)
	current.fill.Transparency = if visible then 0 else 1
	current.fill.Color = fillColor

	local now = os.clock()
	local tumbling = VacuumController.isActive()
	for _, ball in current.topBalls do
		local bob = if tumbling then math.sin(now * 9 + ball.phase) * 0.05 else 0
		local y = -inner.Y / 2 + height + bob
		ball.weld.C0 = CFrame.new(ball.x, math.min(y, inner.Y / 2 - ball.part.Size.Y / 2), ball.z)
		ball.part.Transparency = if visible then 0 else 1
		ball.part.Color = fillColor:Lerp(Color3.new(1, 1, 1), 0.12)
	end
end

---------------------------------------------------------------------------

function VacuumVisuals.start()
	folder.Parent = workspace

	VacuumController.Sucked:Connect(function(from: Vector3, color: Color3)
		targetColor = color
		onSucked(from, color)
	end)

	local function onCharacter(character: Model)
		shownFraction = 0
		task.spawn(function()
			local humanoid = character:WaitForChild("Humanoid", 10)
			character:WaitForChild("HumanoidRootPart", 10)
			if humanoid and character.Parent then
				-- Wait a beat so the rig's parts are in place.
				task.wait(0.2)
				buildBag(character)
			end
		end)
	end
	player.CharacterAdded:Connect(onCharacter)
	player.CharacterRemoving:Connect(destroyBag)
	if player.Character then
		onCharacter(player.Character)
	end

	RunService.RenderStepped:Connect(function(dt: number)
		updateChamber(dt)
		updateBag(dt)
	end)
end

return VacuumVisuals
