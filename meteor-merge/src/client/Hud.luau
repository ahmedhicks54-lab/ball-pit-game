--!strict
--[[
	Hud: everything on screen around the board. Two layouts:
	  * wide (PC, tablet, phone on its side): info left, upgrades right,
	  * tall (phone upright): info on top, power-ups and upgrades below.
	Hud.boardArea says how much room is left for the board; Play points the
	camera so the board fills it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Rules = require(Shared.Rules)
local Format = require(Shared.Format)
local Skins = require(Shared.Skins)
local Sounds = require(Shared.Sounds)
local Types = require(Shared.Types)
local ClientState = require(script.Parent.ClientState)
local Windows = require(script.Parent.Windows)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ActionRemote = Remotes:WaitForChild("Action") :: RemoteEvent
local NotifyRemote = Remotes:WaitForChild("Notify") :: RemoteEvent

local Hud = {}

Hud.boardArea = Rect.new(0, 0, 100, 100) -- in pixels, below the top bar
Hud.auto = false
Hud.speed = 1
Hud.walking = false
Hud.onUse = nil :: ((string) -> ())?
Hud.onWalk = nil :: ((boolean) -> ())?

local gui: ScreenGui = Ui.make("ScreenGui", {
	Name = "MeteorMergeHud",
	ResetOnSpawn = false,
	IgnoreGuiInset = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})

type Region = { frame: Frame, scale: UIScale }

local function region(name: string): Region
	local frame = Ui.frame({ Name = name, BackgroundTransparency = 1, Parent = gui })
	return { frame = frame, scale = Ui.make("UIScale", { Parent = frame }) }
end

local info = region("Info")
local menu = region("Menu")
local items = region("Items")
local upgrades = region("Upgrades")
local toasts = region("Toasts")
local comboRegion = region("Combo")
local bossRegion = region("Boss")
local walkBar = region("WalkBar")

-- Info: wave, score, coins, stars, chest and nova meters ---------------------------------

local waveLabel = Ui.label({ TextXAlignment = Enum.TextXAlignment.Left, Parent = info.frame }, 26)
local bestLabel = Ui.label({ TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Ui.MUTED, Parent = info.frame }, 15)
local scoreLabel = Ui.label({ TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Ui.GOLD, TextWrapped = false, Parent = info.frame }, 34)

local function pill(icon: string): (Frame, TextLabel)
	local frame = Ui.frame({ BackgroundColor3 = Ui.PANEL, Parent = info.frame }, 14)
	Ui.label({ Size = UDim2.fromOffset(34, 34), Text = icon, Parent = frame }, 20)
	local label = Ui.label({
		Size = UDim2.new(1, -44, 1, 0), Position = UDim2.fromOffset(36, 0),
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = false, Parent = frame,
	}, 20)
	return frame, label
end
local coinPill, coinLabel = pill("💰")
local starPill, starLabel = pill("⭐")

local function meter(icon: string, color: Color3): (Frame, Frame, TextLabel)
	local frame = Ui.frame({ BackgroundColor3 = Ui.INK, Parent = info.frame }, 10)
	local fill = Ui.frame({ Size = UDim2.fromScale(0, 1), BackgroundColor3 = color, Parent = frame }, 10)
	local label = Ui.label({ Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(6, 0), Text = icon, Parent = frame }, 14)
	return frame, fill, label
end
local chestMeter, chestFill, chestLabel = meter("", Ui.TEAL)
local novaMeter, novaFill, novaLabel = meter("", Ui.CORAL)

-- Menu buttons -----------------------------------------------------------------------------

local menuGrid: UIGridLayout = Ui.make("UIGridLayout", {
	CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = menu.frame,
})
local menuCount = 0
local function menuButton(icon: string, text: string, color: Color3, onClick: () -> ()): TextLabel
	menuCount += 1
	local button = Ui.button({ BackgroundColor3 = color, LayoutOrder = menuCount, Parent = menu.frame }, 14, onClick)
	Ui.label({ Size = UDim2.fromScale(1, 0.62), Text = icon, Parent = button }, 21)
	return Ui.label({ Size = UDim2.fromScale(1, 0.4), Position = UDim2.fromScale(0, 0.57), Text = text, TextWrapped = false, Parent = button }, 12)
end

menuButton("🛒", "Shop", Ui.TEAL, function()
	Windows.openShop(nil)
end)
menuButton("⭐", "Perks", Ui.CORAL, function()
	Windows.open("perks")
end)
menuButton("🎨", "Skins", Ui.CARD, function()
	Windows.open("skins")
end)
local dailyLabel = menuButton("🎁", "Daily", Ui.CARD, function()
	Windows.open("daily")
end)

local autoLabel: TextLabel
autoLabel = menuButton("🤖", "Auto", Ui.CARD, function()
	local state = ClientState.state
	if state and state.best < Rules.AUTO_WAVE then
		Hud.toast(`Auto-fire unlocks at wave {Rules.AUTO_WAVE}`)
		return
	end
	Hud.auto = not Hud.auto
	Hud.refresh()
end)
local speedLabel: TextLabel
speedLabel = menuButton("⏩", "1x", Ui.CARD, function()
	local state = ClientState.state
	if not state then
		return
	end
	if state.best < Rules.FAST_WAVE and not state.hyperSpeed then
		Hud.toast(`2x speed unlocks at wave {Rules.FAST_WAVE}`)
		return
	end
	local fastest = if state.hyperSpeed then Rules.PASS_SPEED else 2
	Hud.speed = if Hud.speed >= fastest then 1 else Hud.speed + 1
	if Hud.speed == 2 and state.best < Rules.FAST_WAVE then
		Hud.speed = fastest
	end
	Hud.refresh()
end)
menuButton("🚶", "Explore", Ui.CARD, function()
	Hud.setWalking(true)
end)

-- Power-ups ----------------------------------------------------------------------------------

local itemGrid: UIGridLayout = Ui.make("UIGridLayout", {
	CellPadding = UDim2.fromOffset(8, 8), CellSize = UDim2.fromOffset(74, 78), SortOrder = Enum.SortOrder.LayoutOrder, Parent = items.frame,
})
local itemCounts: { [string]: TextLabel } = {}
for index, item in Rules.Items do
	local button = Ui.button({ BackgroundColor3 = Ui.CORAL, LayoutOrder = index, Parent = items.frame }, 20, function()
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
	Ui.make("UIStroke", { Color = Ui.WHITE, Thickness = 2, Transparency = 0.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = button })
	Ui.label({ Size = UDim2.new(1, 0, 0, 40), Position = UDim2.fromOffset(0, 5), Text = item.icon, Parent = button }, 30)
	Ui.label({ Size = UDim2.new(1, 0, 0, 14), Position = UDim2.fromOffset(0, 44), Text = item.name, TextWrapped = false, Parent = button }, 10)
	itemCounts[item.id] = Ui.label({ Size = UDim2.new(1, 0, 0, 18), Position = UDim2.fromOffset(0, 57), Text = "0", Parent = button }, 16)
end

-- Upgrades -----------------------------------------------------------------------------------

local upgradeGrid: UIGridLayout = Ui.make("UIGridLayout", {
	CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = upgrades.frame,
})
type Card = { button: TextButton, icon: TextLabel, name: TextLabel, blurb: TextLabel, price: TextLabel }
local cards: { [string]: Card } = {}
for index, upgrade in Rules.Upgrades do
	local button = Ui.button({ BackgroundColor3 = Ui.CARD, LayoutOrder = index, Parent = upgrades.frame }, 14, function()
		ActionRemote:FireServer("upgrade", upgrade.id)
	end)
	cards[upgrade.id] = {
		button = button,
		icon = Ui.label({ Text = upgrade.icon, Parent = button }, 24),
		name = Ui.label({ Text = upgrade.name, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = false, Parent = button }, 17),
		blurb = Ui.label({ TextColor3 = Ui.MUTED, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Parent = button }, 13),
		price = Ui.label({ Parent = button }, 17),
	}
end

-- Messages -------------------------------------------------------------------------------------

local toastLabel = Ui.label({
	Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.INK, BackgroundTransparency = 0.15, Visible = false, ZIndex = 20, Parent = toasts.frame,
}, 19)
Ui.corner(toastLabel, 16)
local toastQueue: { { text: string, color: Color3 } } = {}
local toastBusy = false

function Hud.toast(text: string, color: Color3?)
	if #toastQueue >= 4 then
		return
	end
	table.insert(toastQueue, { text = text, color = color or Ui.WHITE })
	if toastBusy then
		return
	end
	toastBusy = true
	task.spawn(function()
		while #toastQueue > 0 do
			local nextToast = table.remove(toastQueue, 1) :: { text: string, color: Color3 }
			toastLabel.Text = nextToast.text
			toastLabel.TextColor3 = nextToast.color
			toastLabel.Visible = true
			Ui.pop(toastLabel, 0.7)
			task.wait(if #toastQueue > 0 then 1.2 else 2.4)
		end
		toastLabel.Visible = false
		toastBusy = false
	end)
end

local function lootText(loot: any): string?
	local parts = {}
	for _, item in Rules.Items do
		if loot.items and loot.items[item.id] then
			table.insert(parts, `{item.icon} +{loot.items[item.id]} {item.name}`)
		end
	end
	if loot.skin and Skins.ById[loot.skin] then
		table.insert(parts, `🎨 New skin: {Skins.ById[loot.skin].name}!`)
	end
	return if #parts > 0 then table.concat(parts, "   ") else nil
end

function Hud.showLoot(loot: any)
	local text = lootText(loot)
	if text then
		Sounds.play("Item")
		Hud.toast(text, Ui.GOLD)
	end
end

local comboLabel = Ui.label({
	Size = UDim2.fromScale(1, 1), Text = "", TextColor3 = Ui.GOLD, ZIndex = 5, Parent = comboRegion.frame,
}, 40)
Ui.make("UIStroke", { Color = Ui.INK, Thickness = 3, Parent = comboLabel })
local comboToken = 0

function Hud.flash(text: string, color: Color3)
	if Hud.walking then
		return
	end
	comboToken += 1
	local token = comboToken
	comboLabel.Text = text
	comboLabel.TextColor3 = color
	comboLabel.TextTransparency = 0
	task.delay(1.2, function()
		if comboToken == token then
			comboLabel.Text = ""
		end
	end)
end

-- Damage so far this shot; warmer colours the longer the combo.
function Hud.showCombo(combo: number, damage: number)
	local color = if combo >= 25 then Ui.CORAL elseif combo >= 10 then Ui.GOLD else Ui.WHITE
	Hud.flash(Format.short(damage) .. (if combo >= 3 then `  x{combo}` else ""), color)
end

function Hud.showMerge(level: number)
	Hud.flash(`Merged {Format.ball(level)}!`, Ui.GOLD)
	Ui.pop(comboLabel, 1.2)
end

-- Boss bar ---------------------------------------------------------------------------------------

local bossBar = Ui.frame({ Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.INK, Visible = false, Parent = bossRegion.frame }, 12)
local bossFill = Ui.frame({ Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.CORAL, Parent = bossBar }, 12)
local bossLabel = Ui.label({ Size = UDim2.fromScale(1, 1), Parent = bossBar }, 15)

function Hud.setBoss(hp: number, maxHp: number, seconds: number)
	bossBar.Visible = hp > 0
	if hp > 0 then
		bossFill.Size = UDim2.fromScale(math.clamp(hp / math.max(1, maxHp), 0.04, 1), 1)
		bossLabel.Text = `☄️ MEGA METEOR  {math.ceil(hp)}  -  {Format.time(seconds)}  -  break rocks to hit it!`
	end
end

-- Walking around -----------------------------------------------------------------------------------

local playButton = Ui.button({
	Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.CORAL, Text = "▶  BACK TO MY BOARD", TextSize = 22, Visible = false, Parent = walkBar.frame,
}, 18, function()
	Hud.setWalking(false)
end)

function Hud.setWalking(on: boolean)
	if Windows.isRescue and on then
		return
	end
	Hud.walking = on
	for _, part in { info, menu, items, upgrades, comboRegion } do
		part.frame.Visible = not on
	end
	playButton.Visible = on
	if Hud.onWalk then
		Hud.onWalk(on)
	end
end

-- Layout ----------------------------------------------------------------------------------------------

local function place(target: Region, x: number, y: number, width: number, height: number, scale: number)
	target.frame.Position = UDim2.fromOffset(math.round(x), math.round(y))
	target.frame.Size = UDim2.fromOffset(width, height)
	target.scale.Scale = scale
end

local function put(object: GuiObject, x: number, y: number, width: number, height: number)
	object.Position = UDim2.fromOffset(x, y)
	object.Size = UDim2.fromOffset(width, height)
end

local function layoutCard(card: Card, tall: boolean)
	if tall then
		put(card.icon, 4, 4, 30, 28)
		put(card.name, 36, 5, 96, 26)
		card.name.TextSize = 15
		card.blurb.Visible = false
		put(card.price, 6, 31, 122, 26)
	else
		put(card.icon, 8, 0, 38, 68)
		put(card.name, 50, 7, 130, 22)
		card.name.TextSize = 17
		card.blurb.Visible = true
		put(card.blurb, 50, 29, 134, 34)
		put(card.price, 186, 0, 78, 68)
	end
end

function Hud.layout()
	local size = gui.AbsoluteSize
	local w, h = size.X, size.Y
	if w < 10 or h < 10 then
		return
	end
	local tall = w < h
	for _, card in cards do
		layoutCard(card, tall)
	end
	if tall then
		local k = math.min(w / 420, h / 700)
		local left = (w - 420 * k) / 2
		place(info, left + 8 * k, 4 * k, 404, 92, k)
		put(waveLabel, 0, 0, 150, 26)
		put(bestLabel, 0, 24, 150, 16)
		put(scoreLabel, 0, 38, 190, 32)
		scoreLabel.TextSize = 28
		put(coinPill, 176, 0, 128, 34)
		put(starPill, 310, 0, 94, 34)
		put(chestMeter, 196, 42, 100, 20)
		put(novaMeter, 304, 42, 100, 20)
		menuGrid.CellSize = UDim2.fromOffset(51, 44)
		menuGrid.CellPadding = UDim2.fromOffset(7, 0)
		place(menu, left + 8 * k, 74 * k, 404, 44, k)
		upgradeGrid.CellSize = UDim2.fromOffset(134, 60)
		upgradeGrid.CellPadding = UDim2.fromOffset(4, 6)
		place(upgrades, left + 5 * k, h - 132 * k, 412, 126, k)
		itemGrid.CellSize = UDim2.fromOffset(94, 78)
		place(items, left + 11 * k, h - 216 * k, 400, 78, k)
		Hud.boardArea = Rect.new(4 * k, 122 * k, w - 4 * k, h - 220 * k)
		place(toasts, left + 20 * k, 150 * k, 380, 46, k)
		place(comboRegion, left + 20 * k, 200 * k, 380, 60, k)
		place(bossRegion, left + 20 * k, 122 * k, 380, 24, k)
		place(walkBar, w / 2 - 140 * k, h - 80 * k, 280, 60, k)
		Windows.layout(k, size)
	else
		local k = math.min(h / 640, w / 1080)
		place(info, 12 * k, 8 * k, 230, 230, k)
		put(waveLabel, 4, 0, 226, 32)
		put(bestLabel, 4, 30, 226, 18)
		put(scoreLabel, 4, 48, 226, 40)
		scoreLabel.TextSize = 34
		put(coinPill, 0, 94, 226, 36)
		put(starPill, 0, 136, 226, 36)
		put(chestMeter, 0, 180, 226, 22)
		put(novaMeter, 0, 208, 226, 22)
		menuGrid.CellSize = UDim2.fromOffset(70, 62)
		menuGrid.CellPadding = UDim2.fromOffset(8, 8)
		place(menu, 12 * k, 250 * k, 228, 210, k)
		upgradeGrid.CellSize = UDim2.fromOffset(272, 68)
		upgradeGrid.CellPadding = UDim2.fromOffset(6, 6)
		place(upgrades, w - 284 * k, 60 * k, 272, 440, k)
		itemGrid.CellSize = UDim2.fromOffset(74, 78)
		place(items, w - 370 * k, 60 * k, 74, 340, k)
		Hud.boardArea = Rect.new(250 * k, 6 * k, w - 378 * k, h - 6 * k)
		local middle = (250 * k + w - 378 * k) / 2
		place(toasts, middle - 190 * k, 96 * k, 380, 46, k)
		place(comboRegion, middle - 190 * k, 150 * k, 380, 60, k)
		place(bossRegion, w - 370 * k, 16 * k, 358, 30, k)
		place(walkBar, w / 2 - 150 * k, h - 90 * k, 300, 60, k)
		Windows.layout(k, size)
	end
end

-- Refresh -----------------------------------------------------------------------------------------------

local lastScore = 0

function Hud.setBoard(board: Types.Snapshot)
	waveLabel.Text = if board.ring > 0 then `⭐ STAR RING  ({board.ring})` else `Wave {board.wave}`
	scoreLabel.Text = Format.short(board.score)
	if board.score > lastScore and lastScore > 0 then
		Ui.pop(scoreLabel, 1.12)
	end
	lastScore = board.score
	chestFill.Size = UDim2.fromScale(math.clamp(board.meter / board.meterMax, 0, 1), 1)
	chestLabel.Text = `Chest {board.meter}/{board.meterMax}`
	novaFill.Size = UDim2.fromScale(math.clamp(board.charge / Rules.NOVA_CHARGE, 0, 1), 1)
	novaLabel.Text = if board.nova then "NOVA BALL READY!" else "Nova ball"
end

function Hud.refresh()
	local state = ClientState.state
	if not state then
		return
	end
	local coins = ClientState.coins()
	coinLabel.Text = Format.short(coins)
	starLabel.Text = Format.short(state.stars)
	bestLabel.Text = `Best wave {state.best}` .. (if state.friends > 0 then `   +{math.min(state.friends, Rules.MAX_FRIENDS) * 10}% friends` else "")
	dailyLabel.Text = if state.dailyReady then "CLAIM!" else "Daily"
	dailyLabel.TextColor3 = if state.dailyReady then Ui.GOLD else Ui.WHITE
	autoLabel.Text = if state.best < Rules.AUTO_WAVE then `Wave {Rules.AUTO_WAVE}` elseif Hud.auto then "Auto ON" else "Auto";
	(autoLabel.Parent :: TextButton).BackgroundColor3 = if Hud.auto then Ui.TEAL else Ui.CARD
	speedLabel.Text = if state.best < Rules.FAST_WAVE and not state.hyperSpeed then `Wave {Rules.FAST_WAVE}` else `{Hud.speed}x`
	for _, item in Rules.Items do
		local count = state.items[item.id]
		itemCounts[item.id].Text = if count > 0 then `x{count}` else "+";
		(itemCounts[item.id].Parent :: TextButton).BackgroundColor3 = if count > 0 then Ui.CORAL else Ui.GREY
	end
	for _, upgrade in Rules.Upgrades do
		local card = cards[upgrade.id]
		local level = state.up[upgrade.id]
		local full = level >= upgrade.max
		local price = Rules.price(upgrade, level)
		local canBuy = not full and coins >= price
		card.name.Text = `{upgrade.name} {level}`
		card.blurb.Text = upgrade.describe(if full or upgrade.id == "power" then level else level + 1)
		card.price.Text = if full then "MAX" else Format.short(price)
		card.price.TextColor3 = if canBuy then Ui.INK else Ui.MUTED
		card.button.BackgroundColor3 = if canBuy then Ui.TEAL else Ui.CARD
		card.blurb.TextColor3 = if canBuy then Ui.INK else Ui.MUTED
	end
end

local function onNotify(kind: string, data: any)
	if kind == "text" then
		Hud.toast(tostring(data))
	elseif kind == "loot" then
		Hud.showLoot(data)
	elseif kind == "offline" then
		Hud.toast(`Welcome back! Your board earned 💰 {Format.short(data)}`, Ui.GOLD)
	elseif kind == "runEnded" then
		Sounds.play("Clear")
		Hud.toast(`Run over at wave {data.wave}: +⭐ {data.stars}`, Ui.GOLD)
		if data.stars > 0 then
			Windows.open("perks")
		end
	elseif kind == "boss" then
		Sounds.play("Clear")
		Hud.toast(`Mega Meteor smashed! +⭐ {data.stars}  {Rules.ItemById[data.item].icon} {Rules.ItemById[data.item].name}`, Ui.GOLD)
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
	Hud.layout()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(Hud.layout)
	ClientState.Changed:Connect(Hud.refresh)
	Hud.refresh()
	NotifyRemote.OnClientEvent:Connect(onNotify)

	local boss = Workspace:WaitForChild("Boss")
	task.spawn(function()
		while true do
			local hp = (boss:GetAttribute("Hp") or 0) :: number
			local ends = (boss:GetAttribute("EndsAt") or 0) :: number
			Hud.setBoss(hp, (boss:GetAttribute("MaxHp") or 1) :: number, ends - Workspace:GetServerTimeNow())
			task.wait(0.25)
		end
	end)
end

return Hud
