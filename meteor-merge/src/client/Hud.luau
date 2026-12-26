--!strict
--[[
	Hud: everything on screen around the board. The whole game is one tall
	picture (the "canvas") that fits any screen: it fills a phone and sits in
	the middle of a PC screen. Play points the camera so that the 3D board
	lands exactly on the canvas, so things here are placed in board units.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Sim = require(Shared.Sim)
local Board = require(Shared.Board)
local Rules = require(Shared.Rules)
local Format = require(Shared.Format)
local Layout = require(Shared.Layout)
local Skins = require(Shared.Skins)
local Sounds = require(Shared.Sounds)
local Types = require(Shared.Types)
local ClientState = require(script.Parent.ClientState)
local Windows = require(script.Parent.Windows)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local NotifyRemote = Remotes:WaitForChild("Notify") :: RemoteEvent

local UNIT = 40 -- canvas pixels per board unit
local WIDTH = (Layout.RIGHT - Layout.LEFT) * UNIT
local HEIGHT = (Layout.TOP - Layout.BOTTOM) * UNIT
local TOP = Sim.HEIGHT

local Hud = {}

Hud.canvas = Rect.new(0, 0, 100, 100) -- where the canvas is, in pixels below the top bar
Hud.walking = false
Hud.onUse = nil :: ((string) -> ())?
Hud.onWalk = nil :: ((boolean) -> ())?
Hud.onFast = nil :: (() -> ())?

local gui: ScreenGui = Ui.make("ScreenGui", {
	Name = "MeteorMergeHud",
	ResetOnSpawn = false,
	IgnoreGuiInset = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
local canvas = Ui.frame({ Name = "Canvas", Size = UDim2.fromOffset(WIDTH, HEIGHT), BackgroundTransparency = 1, Parent = gui })
local canvasScale: UIScale = Ui.make("UIScale", { Parent = canvas })

-- A place on the canvas, from board units.
local function at(x: number, y: number): UDim2
	return UDim2.fromOffset(math.round((x - Layout.LEFT) * UNIT), math.round((Layout.TOP - y) * UNIT))
end
local function size(width: number, height: number): UDim2
	return UDim2.fromOffset(math.round(width * UNIT), math.round(height * UNIT))
end
local MIDDLE = Vector2.new(0.5, 0.5)

-- Red glow along the edges when blocks get close to the top ---------------------------------

local glow = Ui.frame({ Name = "Danger", Position = UDim2.fromOffset(0, -120), Size = UDim2.new(1, 0, 1, 120), BackgroundTransparency = 1, Visible = false, ZIndex = 0, Parent = gui })
for index, rotation in { 90, 270, 0, 180 } do
	local upright = index > 2
	local edge = Ui.frame({
		Size = if upright then UDim2.fromScale(0.16, 1) else UDim2.fromScale(1, 0.1),
		Position = if index == 2 then UDim2.fromScale(0, 0.9) elseif index == 4 then UDim2.fromScale(0.84, 0) else UDim2.new(),
		BackgroundColor3 = Color3.fromRGB(255, 40, 60),
		Parent = glow,
	})
	Ui.make("UIGradient", { Rotation = rotation, Transparency = NumberSequence.new(0.25, 1), Parent = edge })
end
local danger, event = false, false
local RED, GOLDEN = Color3.fromRGB(255, 40, 60), Color3.fromRGB(255, 190, 40)

-- Red when blocks get close to the top, golden during the 3D event
local function showGlow()
	glow.Visible = (danger or event) and not Hud.walking
	for _, edge in glow:GetChildren() do
		(edge :: Frame).BackgroundColor3 = if danger then RED else GOLDEN
	end
end

-- A shelf below the board. It hides your character and the plaza floor.
local shelf = Ui.frame({ Name = "Shelf", BackgroundColor3 = Color3.fromRGB(92, 48, 176), ZIndex = 0, Parent = gui })
Ui.shade(shelf, Ui.WHITE, Color3.fromRGB(150, 140, 200))
Ui.frame({ Size = UDim2.new(1, 0, 0, 5), BackgroundColor3 = Color3.fromRGB(196, 120, 220), Parent = shelf })

-- Top right: small buttons, score and this shot's damage ---------------------------------------

local function badge(parent: Instance): Frame
	local dot = Ui.frame({
		Size = UDim2.fromOffset(22, 22), Position = UDim2.new(1, -13, 0, -9), BackgroundColor3 = Color3.fromRGB(255, 52, 72),
		ZIndex = 5, Visible = false, Parent = parent,
	}, 11)
	Ui.outline(dot, Ui.WHITE, 2)
	Ui.label({ Size = UDim2.fromScale(1, 1), Text = "!", ZIndex = 6, Parent = dot }, 17)
	return dot
end

local function menuButton(x: number, icon: string, color: Color3, window: string): Ui.Button
	local button = Ui.button({ AnchorPoint = MIDDLE, Position = at(x, TOP + 3.1), Size = size(1.35, 1.35), Parent = canvas }, color, 13, function()
		Windows.open(window)
	end)
	Ui.icon(icon, UDim2.fromScale(0.08, 0.06), UDim2.fromScale(0.84, 0.88), button.face)
	return button
end
local tasksBadge = badge(menuButton(7.1, "tasks", Ui.VIOLET, "tasks").root)
menuButton(8.85, "league", Ui.VIOLET, "league")
menuButton(10.6, "gear", Ui.VIOLET, "settings")

local RIGHT = Enum.TextXAlignment.Right
local totalLabel = Ui.bold({
	Name = "Score",
	AnchorPoint = Vector2.new(1, 0.5), Position = at(11.4, TOP + 1.95), Size = size(5.5, 0.7), TextXAlignment = RIGHT, TextWrapped = false, Text = "0", Parent = canvas,
}, 24)
local shotLabel = Ui.bold({
	Name = "Combo",
	AnchorPoint = Vector2.new(1, 0.5), Position = at(11.4, TOP + 1.15), Size = size(6.5, 1.1), TextXAlignment = RIGHT, TextWrapped = false, Text = "", Parent = canvas,
}, 44, 3)
local shotCaption = Ui.bold({
	AnchorPoint = Vector2.new(1, 0.5), Position = at(11.4, TOP + 0.45), Size = size(3, 0.45), TextXAlignment = RIGHT, TextWrapped = false, Text = "", Parent = canvas,
}, 17, 2)

-- The shard strip under the tube -------------------------------------------------------------------

local strip = Ui.frame({ Position = at(-0.6, TOP + 2), Size = size(4.05, 0.82), BackgroundColor3 = Ui.INK, Parent = canvas }, 14)
Ui.outline(strip, Ui.WHITE, 2.5)
local shardIcons: { { full: ViewportFrame, empty: ViewportFrame } } = {}
for i = 1, Rules.SHARDS do
	local spot, box = UDim2.fromOffset(6 + (i - 1) * 23, 4), UDim2.fromOffset(25, 25)
	shardIcons[i] = { full = Ui.icon("shard", spot, box, strip), empty = Ui.icon("hollow", spot, box, strip) }
end
Ui.icon("chest", UDim2.new(1, -33, 0.5, -15), UDim2.fromOffset(30, 30), strip) -- fully inside the strip

-- Right side: VIP, shop and power-ups -----------------------------------------------------------------

local vip = Ui.button({ AnchorPoint = MIDDLE, Position = at(10.8, TOP - 1.9), Size = size(1.7, 1.7), Parent = canvas }, Ui.CORAL, 34, function()
	Windows.openShop(nil)
end)
Ui.icon("vip", UDim2.fromScale(0.12, -0.02), UDim2.fromScale(0.76, 0.76), vip.face)
vip.label.Text, vip.label.TextSize = "VIP", 17
vip.label.Position, vip.label.Size = UDim2.fromScale(0, 0.58), UDim2.fromScale(1, 0.36)

local shop = Ui.button({ AnchorPoint = MIDDLE, Position = at(10.8, TOP - 4.2), Size = size(1.8, 2), Parent = canvas }, Ui.VIOLET, 15, function()
	Windows.openShop(nil)
end)
Ui.icon("shop", UDim2.fromScale(0.09, 0), UDim2.fromScale(0.82, 0.74), shop.face)
shop.label.Text, shop.label.TextSize = "SHOP", 18
shop.label.Position, shop.label.Size = UDim2.fromScale(0, 0.66), UDim2.fromScale(1, 0.3)

local itemButtons: { [string]: Ui.Button } = {}
for index, item in Rules.Items do
	local button = Ui.button({
		AnchorPoint = MIDDLE, Position = at(10.8, TOP - 4.5 - index * 2.4), Size = size(1.8, 2), Parent = canvas,
	}, Ui.MINT, 15, function()
		local state = ClientState.state
		if not state then
			return
		end
		if state.items[item.id] > 0 then
			if Hud.onUse then
				Hud.onUse(item.id)
			end
		else
			Windows.openShop(item.id)
		end
	end)
	Ui.icon(item.id, UDim2.fromScale(0.07, 0), UDim2.fromScale(0.86, 0.74), button.face)
	button.label.TextSize = 21
	button.label.Position, button.label.Size = UDim2.fromScale(0, 0.64), UDim2.fromScale(1, 0.33)
	itemButtons[item.id] = button
end

-- Fast forward, shown while a shot takes long ------------------------------------------------------------

local fast = Ui.button({ Position = at(0.35, TOP - 0.6), Size = size(1.7, 1.25), Visible = false, Parent = canvas }, Ui.GOLD, 14, function()
	if Hud.onFast then
		Hud.onFast()
	end
end)
Ui.icon("fast", UDim2.fromScale(0.12, 0), UDim2.fromScale(0.76, 1), fast.face)

function Hud.setFast(visible: boolean, on: boolean)
	if fast.root.Visible ~= visible then
		fast.root.Visible = visible
		if visible then
			Ui.pop(fast.root, 0.5)
		end
	end
	fast.paint(if on then Ui.GREEN else Ui.GOLD)
end

-- Messages -------------------------------------------------------------------------------------------------

local mergeLabel = Ui.bold({
	AnchorPoint = MIDDLE, Position = at(3, TOP + 0.75), Size = size(6, 0.8), Text = "", TextColor3 = Ui.GOLD, TextWrapped = false, ZIndex = 6, Parent = canvas,
}, 27, 3)
local bigLabel = Ui.bold({
	AnchorPoint = MIDDLE, Position = at(5, TOP * 0.62), Size = size(9.5, 3), Text = "", TextColor3 = Ui.GOLD, ZIndex = 6, Parent = canvas,
}, 46, 4)
local tokens: { [string]: number } = { merge = 0, big = 0, quest = 0 }

local function flash(label: TextLabel, token: string, text: string, seconds: number)
	tokens[token] += 1
	local mine = tokens[token]
	label.Text = text
	Ui.pop(label, 0.6)
	task.delay(seconds, function()
		if tokens[token] == mine then
			label.Text = ""
		end
	end)
end

function Hud.showMerge(level: number)
	flash(mergeLabel, "merge", `Merged {Format.ball(level)}!`, 1)
end

function Hud.announce(text: string)
	flash(bigLabel, "big", text, 1.8)
end

-- A sandy bar at the top of the board: task progress, and other short news.
local quest = Ui.frame({ AnchorPoint = Vector2.new(0.5, 0), Position = at(4.7, TOP - 0.25), Size = size(6.4, 1.55), BackgroundColor3 = Ui.CARD, Visible = false, ZIndex = 7, Parent = canvas }, 14)
Ui.outline(quest, Ui.BROWN, 3)
local questLabel = Ui.label({ Size = UDim2.new(1, -16, 0, 26), Position = UDim2.fromOffset(8, 3), TextColor3 = Ui.BROWN, TextWrapped = false, Parent = quest }, 19)
local questBar = Ui.bar({ Size = UDim2.new(1, -60, 0, 18), Position = UDim2.fromOffset(30, 32), Parent = quest }, Ui.GREEN)

local toastLabel = Ui.bold({
	AnchorPoint = Vector2.new(0.5, 0), Size = size(9, 1.3), Position = at(4.7, TOP - 2.3), BackgroundColor3 = Ui.INK, BackgroundTransparency = 0.12, Visible = false, ZIndex = 20, Parent = canvas,
}, 20, 0)
Ui.corner(toastLabel, 16)
Ui.outline(toastLabel, Ui.WHITE, 3)
local toastQueue: { string } = {}
local toastBusy = false

function Hud.toast(text: string)
	if #toastQueue >= 4 then
		return
	end
	table.insert(toastQueue, text)
	if toastBusy then
		return
	end
	toastBusy = true
	task.spawn(function()
		while #toastQueue > 0 do
			toastLabel.Text = table.remove(toastQueue, 1) :: string
			toastLabel.Visible = true
			Ui.pop(toastLabel, 0.7)
			task.wait(if #toastQueue > 0 then 1.2 else 2.2)
		end
		toastLabel.Visible = false
		toastBusy = false
	end)
end

function Hud.showLoot(loot: Types.Loot)
	if loot.vault then
		Sounds.play("Clear")
		Hud.announce("STAR VAULT!")
	end
	local parts = {}
	for _, item in Rules.Items do
		if loot.items[item.id] then
			table.insert(parts, `+{loot.items[item.id]} {item.name}`)
			Ui.pop(itemButtons[item.id].root, 1.35)
		end
	end
	if loot.skin and Skins.ById[loot.skin] then
		table.insert(parts, `New planets: {Skins.ById[loot.skin].name}!`)
	end
	if #parts > 0 then
		Sounds.play("Item")
		Hud.toast(table.concat(parts, "   "))
	end
end

-- Shows the daily task that is closest to done, now and then.
local lastShare: { [string]: number } = {}
local function showQuest(state: Types.PlayerState)
	for _, entry in Rules.Tasks do
		local share = math.min(1, state.dayCounts[entry.count] / entry.goal)
		local step = math.floor(share * 4)
		local before = lastShare[entry.id]
		lastShare[entry.id] = step
		if before and step > before and not state.dayDone[entry.id] then
			questLabel.Text = entry.text
			questBar.set(share, if share >= 1 then "Done! Collect it" else `{state.dayCounts[entry.count]}/{entry.goal}`)
			quest.Visible = true
			Ui.pop(quest, 0.7)
			tokens.quest += 1
			local mine = tokens.quest
			task.delay(2.4, function()
				if tokens.quest == mine then
					quest.Visible = false
				end
			end)
			return
		end
	end
end

-- Walking around ----------------------------------------------------------------------------------------------

local playButton = Ui.button({
	AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -30), Size = UDim2.fromOffset(280, 62),
	Text = "BACK TO MY BOARD", TextSize = 22, Visible = false, Parent = gui,
}, Ui.CORAL, 18, function()
	Hud.setWalking(false)
end)

function Hud.setWalking(on: boolean)
	if Windows.isRescue and on then
		return
	end
	Hud.walking = on
	canvas.Visible = not on
	shelf.Visible = not on
	showGlow()
	playButton.root.Visible = on
	if on then
		Windows.close()
	end
	if Hud.onWalk then
		Hud.onWalk(on)
	end
end

-- Layout -----------------------------------------------------------------------------------------------------------

function Hud.layout()
	local screen = gui.AbsoluteSize
	if screen.X < 10 or screen.Y < 10 then
		return
	end
	local k = math.min(screen.X / (WIDTH + 8), screen.Y / (HEIGHT + 8))
	local x = (screen.X - WIDTH * k) / 2
	local y = (screen.Y - HEIGHT * k) * 0.35
	canvasScale.Scale = k
	canvas.Position = UDim2.fromOffset(math.round(x), math.round(y))
	shelf.Position = UDim2.fromOffset(0, math.round(y + HEIGHT * k))
	shelf.Size = UDim2.new(1, 0, 1, 0)
	Hud.canvas = Rect.new(x, y, x + WIDTH * k, y + HEIGHT * k)
	Windows.layout(k * 1.12, screen)
end

-- Refresh ------------------------------------------------------------------------------------------------------------

local eventLabel = Ui.label({ Name = "Event", AnchorPoint = MIDDLE, Position = at(4.8, -0.95), Size = size(9, 0.9), TextColor3 = Color3.fromRGB(255, 216, 90), Text = "", ZIndex = 6, Parent = canvas }, 26)

local liftBlocked = false
local bombReady = false
local urgent: { [string]: boolean } = {} -- power-ups that would help right now

function Hud.setBoard(board: Types.Snapshot)
	totalLabel.Text = Format.long(board.score)
	if board.score == 0 then
		Hud.setDamage(nil) -- a new run
	end
	local top = Board.highest(board :: any)
	danger = top >= Sim.DANGER_Y - 0.1 and not board.over
	for _, id in { "bomb", "press" } do
		urgent[id] = danger and Board.blocked(board :: any, id) == nil
	end
	event = board.event > 0
	eventLabel.Text = if event then `3D EVENT: {board.event} {if board.event == 1 then "SHOT" else "SHOTS"} LEFT` else ""
	showGlow()
	liftBlocked = top + Sim.ROW * Rules.LIFT_ROWS >= Sim.DEAD_Y
	bombReady = board.bomb > 0
	Hud.refresh()
end

-- Damage this shot. It turns red hot when it gets big for the current run.
function Hud.setDamage(damage: number?, hot: boolean?)
	shotLabel.Text = if damage then Format.long(damage) else ""
	shotCaption.Text = if damage then "combo" else ""
	local color = if hot then Ui.GOLD else Ui.WHITE
	shotLabel.TextColor3, shotCaption.TextColor3 = color, color
end

function Hud.refresh()
	local state = ClientState.state
	if not state then
		return
	end
	tasksBadge.Visible = ClientState.waiting() > 0
	vip.root.Visible = not state.vip
	for i, icons in shardIcons do
		icons.full.Visible = i <= state.shards
		icons.empty.Visible = i > state.shards
	end
	for _, item in Rules.Items do
		local amount = state.items[item.id]
		local button = itemButtons[item.id]
		button.label.Text = if amount > 0 then tostring(amount) else "+"
		if item.id == "bomb" and bombReady then
			button.label.Text = "ON"
			button.paint(Ui.CORAL)
		else
			button.paint(if item.id == "lift" and liftBlocked then Ui.GREY else Ui.MINT)
		end
	end
	showQuest(state)
end

local function onNotify(kind: string, data: any)
	if kind == "text" then
		Hud.toast(tostring(data))
	elseif kind == "loot" then
		Hud.showLoot(data)
	elseif kind == "league" then
		Windows.setLeague(data)
	elseif kind == "prize" then
		Windows.spinTo(data.pick, data.level)
	elseif kind == "runEnded" then
		Sounds.play("Clear")
		Windows.showResult(data)
	end
end

function Hud.start()
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	Windows.start(gui)
	Windows.onUse = function(id)
		if Hud.onUse then
			Hud.onUse(id)
		end
	end
	Windows.onWalk = function()
		Hud.setWalking(true)
	end
	Hud.layout()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(Hud.layout)
	ClientState.Changed:Connect(Hud.refresh)
	Hud.refresh()
	NotifyRemote.OnClientEvent:Connect(onNotify)
	-- Red means danger: the power-ups that can help swell and glow.
	local clock = 0
	local pulsing: { [string]: boolean } = {}
	RunService.Heartbeat:Connect(function(dt: number)
		clock += dt
		for id, on in urgent do
			local root = itemButtons[id].root
			if on or pulsing[id] then
				local wave = if on then 0.5 - 0.5 * math.cos(clock * 7) else 0
				local scale = root:FindFirstChildOfClass("UIScale") or Ui.make("UIScale", { Parent = root })
				scale.Scale = 1 + 0.16 * wave
				local edge = root:FindFirstChildOfClass("UIStroke") :: UIStroke
				edge.Color = Ui.WHITE:Lerp(Ui.GOLD, wave)
				edge.Thickness = 3 + 4 * wave
				root.ZIndex = if on then 5 else 1
				pulsing[id] = on
			end
		end
	end)
	-- The danger glow breathes.
	for _, edge in glow:GetChildren() do
		TweenService:Create(edge, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundTransparency = 0.6 }):Play()
	end
end

return Hud
