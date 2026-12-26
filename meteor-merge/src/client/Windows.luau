--!strict
-- Windows: every pop-up (tasks, league, shop, settings, save your run, the
-- reward dial for a new ball, and the end of a run).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Rules = require(Shared.Rules)
local Skins = require(Shared.Skins)
local Format = require(Shared.Format)
local Sounds = require(Shared.Sounds)
local Monetization = require(Shared.Monetization)
local ClientState = require(script.Parent.ClientState)
local Purchases = require(script.Parent.Purchases)
local Ui = require(script.Parent.Ui)

local ActionRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Action") :: RemoteEvent

local WIDTH, HEIGHT = 470, 700
local INSIDE = WIDTH - 40 -- the list, minus its scroll bar

local Windows = {}

local shade: Frame
local holder: Frame
local scaler: UIScale
local banner: Ui.Button
local tabButtons: { Ui.Button } = {}
local closeButton: Ui.Button
local list: ScrollingFrame
local stage: Frame -- the reward dial, without a window around it
local stageScale: UIScale
local openName: string? = nil
local tab = 1
local shopFocus: string? = nil
local prizeLevel = 0
local league: { { name: string, score: string } }? = nil
local result: any = nil
local builders: { [string]: () -> () } = {}

Windows.onUse = nil :: ((string) -> ())? -- set by the Hud: use a power-up
Windows.onWalk = nil :: (() -> ())?
Windows.isRescue = false -- the run is over until it is revived or ended

local TABS: { [string]: { string } } = {
	tasks = { "Daily Tasks", "Goals" },
	shop = { "Shop", "Planets" },
	league = { "League" },
	settings = { "Settings" },
	rescue = { "Game over!" },
	result = { "Run over" },
}

-- Short windows; the others use the full height.
local HEIGHTS: { [string]: number } = { rescue = 424, result = 430, settings = 590, league = 620 }

local order = 0
local function row(height: number, color: Color3?): Frame
	order += 1
	local frame = Ui.frame({ Size = UDim2.new(1, -4, 0, height), BackgroundColor3 = color or Ui.CARD, LayoutOrder = order, Parent = list }, 16)
	Ui.outline(frame, Ui.BROWN, 3)
	return frame
end

local function note(text: string, height: number)
	order += 1
	Ui.bold({ Size = UDim2.new(1, -4, 0, height), Text = text, LayoutOrder = order, Parent = list }, 18, 2)
end

local LEFT = Enum.TextXAlignment.Left

local function dark(props: { [string]: any }, size: number): TextLabel
	props.TextColor3 = Ui.BROWN
	return Ui.label(props, size)
end

-- Tasks and goals -------------------------------------------------------------------

local function progressRow(icon: string, badgeText: string, text: string, now: number, goal: number, done: boolean, onCollect: () -> ())
	local frame = row(84, if done then Ui.SAND else nil)
	Ui.icon(icon, UDim2.fromOffset(8, 8), UDim2.fromOffset(60, 60), frame)
	Ui.bold({ Size = UDim2.fromOffset(60, 24), Position = UDim2.fromOffset(8, 54), Text = badgeText, ZIndex = 3, TextWrapped = false, Parent = frame }, 19)
	dark({ Size = UDim2.fromOffset(222, 34), Position = UDim2.fromOffset(78, 8), Text = text, TextXAlignment = LEFT, Parent = frame }, 19)
	local bar = Ui.bar({ Size = UDim2.fromOffset(214, 24), Position = UDim2.fromOffset(78, 48), Parent = frame }, Ui.GREEN)
	local full = now >= goal
	bar.set(now / goal, if done then "Completed!" else `{Format.short(math.min(now, goal))}/{Format.short(goal)}`)
	if done then
		Ui.bold({ Size = UDim2.fromOffset(110, 60), Position = UDim2.fromOffset(302, 12), Text = "✓", TextColor3 = Ui.GREEN, Parent = frame }, 50, 3)
	else
		Ui.button({ Position = UDim2.fromOffset(304, 16), Size = UDim2.fromOffset(108, 52), Text = if full then "COLLECT" else "...", TextSize = 19, Parent = frame },
			if full then Ui.GREEN else Ui.GREY, 14, function()
				if full then
					onCollect()
				end
			end)
	end
end

function builders.tasks()
	local state = ClientState.state :: any
	if tab == 2 then
		for _, goal in Rules.Goals do
			local target = Rules.goalAt(goal, state.goals[goal.id])
			progressRow(goal.item, "x1", string.format(goal.text, Format.short(target)), ClientState.reached(goal), target, false, function()
				ActionRemote:FireServer("goal", goal.id)
			end)
		end
		return
	end
	-- The gift track
	local points = 0
	for _, entry in Rules.Tasks do
		points += if state.dayDone[entry.id] then entry.points else 0
	end
	local most = Rules.Gifts[#Rules.Gifts].points
	local track = row(118, Ui.GOLD)
	Ui.bold({
		Size = UDim2.new(1, 0, 0, 24), Position = UDim2.fromOffset(0, 6),
		Text = `New tasks in {math.max(0, math.ceil((state.dayEnds - os.time()) / 3600))}h`, Parent = track,
	}, 17, 2)
	local bar = Ui.bar({ Size = UDim2.fromOffset(INSIDE - 70, 20), Position = UDim2.fromOffset(20, 62), Parent = track }, Ui.GREEN)
	bar.set(points / most, "")
	for i, gift in Rules.Gifts do
		local x = 20 + (INSIDE - 70) * gift.points / most
		local open = i <= state.dayGifts
		Ui.icon(if open then "star" else "gift", UDim2.fromOffset(x - 32, 32), UDim2.fromOffset(64, 64), track)
		Ui.bold({ Size = UDim2.fromOffset(64, 22), Position = UDim2.fromOffset(x - 32, 90), Text = if open then "Open" else tostring(gift.points), ZIndex = 3, Parent = track }, 18)
	end
	for _, entry in Rules.Tasks do
		progressRow("star", tostring(entry.points), entry.text, state.dayCounts[entry.count], entry.goal, state.dayDone[entry.id], function()
			ActionRemote:FireServer("task", entry.id)
		end)
	end
end

-- League ---------------------------------------------------------------------------------

function builders.league()
	local state = ClientState.state :: any
	local rows = league or {}
	if #rows == 0 then
		note(if league then "Nobody is on the list yet. Finish a shot and be the first!" else "Loading...", 70)
	else
		local podium = row(230, Ui.PANEL)
		for place, spot in { { 2, 145, 118 }, { 1, 14, 84 }, { 3, 276, 66 } } do
			local rank, x, height = place, spot[2], spot[3]
			local entry = rows[rank]
			local color = if rank == 1 then Ui.GOLD elseif rank == 2 then Color3.fromRGB(110, 190, 255) else Ui.CORAL
			local step = Ui.frame({ Size = UDim2.fromOffset(126, height), Position = UDim2.new(0, x, 1, -height - 8), BackgroundColor3 = color, Parent = podium }, 12)
			Ui.outline(step, Ui.INK, 3)
			Ui.bold({ Size = UDim2.fromScale(1, 1), Text = tostring(rank), Parent = step }, 44, 3)
			Ui.bold({
				Size = UDim2.fromOffset(130, 24), Position = UDim2.new(0, x - 2, 1, -height - 58), Text = if entry then entry.name else "-",
				TextTruncate = Enum.TextTruncate.AtEnd, TextWrapped = false, Parent = podium,
			}, 17)
			Ui.bold({
				Size = UDim2.fromOffset(130, 24), Position = UDim2.new(0, x - 2, 1, -height - 36), Text = if entry then entry.score else "",
				TextColor3 = Ui.GOLD, TextWrapped = false, Parent = podium,
			}, 19)
		end
		for rank = 4, #rows do
			local frame = row(50)
			dark({ Size = UDim2.fromOffset(46, 50), Position = UDim2.fromOffset(6, 0), Text = tostring(rank), Parent = frame }, 24)
			dark({
				Size = UDim2.fromOffset(200, 50), Position = UDim2.fromOffset(58, 0), Text = rows[rank].name, TextXAlignment = LEFT,
				TextTruncate = Enum.TextTruncate.AtEnd, TextWrapped = false, Parent = frame,
			}, 20)
			dark({ Size = UDim2.fromOffset(140, 50), Position = UDim2.fromOffset(268, 0), Text = rows[rank].score, TextXAlignment = Enum.TextXAlignment.Right, TextWrapped = false, Parent = frame }, 21)
		end
	end
	local mine = row(58, Ui.GOLD)
	Ui.bold({ Size = UDim2.new(1, -24, 1, 0), Position = UDim2.fromOffset(12, 0), Text = `Your best: {Format.long(state.best)}`, Parent = mine }, 22)
end

function Windows.setLeague(rows: any)
	league = rows
	if openName == "league" then
		Windows.open("league")
	end
end

-- Shop ----------------------------------------------------------------------------------------

local function priceButton(parent: Instance, position: UDim2, size: UDim2, onClick: () -> ()): (string) -> ()
	local button = Ui.button({ Position = position, Size = size, Text = "", TextSize = 22, Parent = parent }, Ui.GREEN, 14, onClick)
	return function(text: string)
		button.label.Text = text
		button.paint(if text == "Soon" or text == "Owned" then Ui.GREY else Ui.GREEN)
	end
end

-- A wide card with a coloured banner on top.
local function deal(title: string, blurb: string, icon: string, color: Color3, onClick: () -> ()): (string) -> ()
	local card = row(158)
	local top = Ui.frame({ Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = color, Parent = card }, 14)
	Ui.shade(top, Ui.WHITE, Color3.fromRGB(215, 205, 230))
	Ui.bold({ Size = UDim2.fromScale(1, 1), Text = title, Parent = top }, 25)
	Ui.icon(icon, UDim2.fromOffset(14, 46), UDim2.fromOffset(104, 104), card)
	dark({ Size = UDim2.fromOffset(276, 48), Position = UDim2.fromOffset(130, 44), Text = blurb, Parent = card }, 18)
	return priceButton(card, UDim2.fromOffset(178, 96), UDim2.fromOffset(180, 52), onClick)
end

local function productsFor(id: string): { Monetization.Product }
	local found = {}
	for _, product in Monetization.Products do
		if product.gives[id] and not product.strongBalls and product.key ~= "pack" then
			table.insert(found, product)
		end
	end
	return found
end

local function itemCard(item: Rules.Item)
	local card = row(150)
	Ui.bold({ Size = UDim2.new(1, 0, 0, 30), Position = UDim2.fromOffset(0, 5), Text = item.name, Parent = card }, 23)
	Ui.icon(item.id, UDim2.fromOffset(10, 34), UDim2.fromOffset(88, 88), card)
	dark({ Size = UDim2.fromOffset(100, 24), Position = UDim2.fromOffset(4, 120), Text = `You have {(ClientState.state :: any).items[item.id]}`, TextWrapped = false, Parent = card }, 15)
	dark({ Size = UDim2.fromOffset(300, 42), Position = UDim2.fromOffset(110, 36), Text = item.blurb, Parent = card }, 17)
	for i, product in productsFor(item.id) do
		local x = 112 + (i - 1) * 152
		Ui.bold({ Size = UDim2.fromOffset(44, 48), Position = UDim2.fromOffset(x, 84), Text = `x{product.gives[item.id]}`, TextWrapped = false, Parent = card }, 23)
		Purchases.productPrice(product, priceButton(card, UDim2.fromOffset(x + 46, 84), UDim2.fromOffset(100, 50), function()
			Purchases.buyProduct(product)
		end))
	end
end

local function skinRows()
	local state = ClientState.state :: any
	local total = 0
	for _, skin in Skins.List do
		total += skin.weight
	end
	note(`New planets come out of the star vault ({math.round(Rules.VAULT_SKIN * 100)}% of the time).`, 48)
	for _, skin in Skins.List do
		local owned = state.skins[skin.id] == true
		local wearing = state.skin == skin.id
		local frame = row(74, if owned then nil else Ui.SAND)
		for i = 1, 3 do
			local dot = Ui.frame({ Size = UDim2.fromOffset(38, 38), Position = UDim2.fromOffset(10 + (i - 1) * 26, 18), BackgroundColor3 = Skins.color(skin, i), ZIndex = i, Parent = frame }, 19)
			Ui.outline(dot, Ui.WHITE, 2)
			Ui.shade(dot, Ui.WHITE, Color3.fromRGB(190, 180, 200))
		end
		dark({ Size = UDim2.fromOffset(180, 30), Position = UDim2.fromOffset(112, 8), Text = skin.name, TextXAlignment = LEFT, TextWrapped = false, Parent = frame }, 22)
		local odds = if skin.weight > 0 then `{skin.rarity}, {string.format("%.1f", skin.weight / total * 100)}%` else skin.rarity
		dark({ Size = UDim2.fromOffset(180, 24), Position = UDim2.fromOffset(112, 38), Text = odds, TextXAlignment = LEFT, TextWrapped = false, Parent = frame }, 16)
		Ui.button({ Position = UDim2.fromOffset(302, 11), Size = UDim2.fromOffset(108, 50), Text = if wearing then "ON" elseif owned then "USE" else "LOCKED", TextSize = 18, Parent = frame },
			if wearing then Ui.GREEN elseif owned then Ui.VIOLET else Ui.GREY, 14, function()
				if owned then
					ActionRemote:FireServer("skin", skin.id)
				end
			end)
	end
end

function builders.shop()
	if tab == 2 then
		skinRows()
		return
	end
	local state = ClientState.state :: any
	if shopFocus then
		itemCard(Rules.ItemById[shopFocus])
	end
	for _, product in Monetization.Products do
		if product.strongBalls then
			local set = deal(product.name, `A ball as strong as your biggest one: {Format.ball(state.top)} at your best`, "ball", Ui.VIOLET, function()
				Purchases.buyProduct(product)
			end)
			Purchases.productPrice(product, set)
		elseif product.key == "pack" then
			local set = deal(product.name, "5 of every power-up. The best deal!", "chest", Ui.CORAL, function()
				Purchases.buyProduct(product)
			end)
			Purchases.productPrice(product, set)
		end
	end
	local setVip = deal("VIP", "Double task gifts for ever and a golden launcher", "vip", Ui.GOLD, function()
		if not state.vip then
			Purchases.buyPass(Monetization.VIP_PASS_ID)
		end
	end)
	if state.vip then
		setVip("Owned")
	else
		Purchases.passPrice(Monetization.VIP_PASS_ID, setVip)
	end
	for _, item in Rules.Items do
		if item.id ~= shopFocus then
			itemCard(item)
		end
	end
	note("Every power-up also comes out of chests while you play.", 44)
end

-- Settings ----------------------------------------------------------------------------------------

local musicOn = true

local function wideButton(text: string, color: Color3, onClick: (Ui.Button) -> ())
	order += 1
	local button: Ui.Button
	button = Ui.button({ Size = UDim2.new(1, -4, 0, 62), Text = text, TextSize = 24, LayoutOrder = order, Parent = list }, color, 18, function()
		onClick(button)
	end)
end

local function endRunButton(text: string)
	local sure = false
	wideButton(text, Ui.CORAL, function(button)
		if sure then
			ActionRemote:FireServer("endRun")
		else
			sure = true
			button.label.Text = "Tap again to end this run"
		end
	end)
end

function builders.settings()
	wideButton(`Sounds: {if Sounds.effects then "ON" else "OFF"}`, if Sounds.effects then Ui.MINT else Ui.GREY, function()
		Sounds.effects = not Sounds.effects
		Windows.open("settings")
	end)
	wideButton(`Music: {if musicOn then "ON" else "OFF"}`, if musicOn then Ui.MINT else Ui.GREY, function()
		musicOn = not musicOn
		Sounds.setMusic(musicOn)
		Windows.open("settings")
	end)
	wideButton("Walk around and watch others", Ui.VIOLET, function()
		if Windows.onWalk then
			Windows.onWalk()
		end
	end)
	endRunButton("Start a new run")
	local help = row(196)
	dark({
		Size = UDim2.new(1, -28, 1, -12), Position = UDim2.fromOffset(14, 6),
		Text = "Drag to aim, let go to fire. Two equal balls next to each other in the tube merge into one twice as big. Every shot the blocks climb. Sparkling blocks hide chests and star shards. Don't let the blocks reach the top!",
		Parent = help,
	}, 19)
end

-- Reviving a run, and the end of one -------------------------------------------------------------------

function builders.rescue()
	local state = ClientState.state :: any
	note("Your blocks crossed the line, so this run is over.", 50)
	local card = row(196)
	Ui.icon("heart", UDim2.fromOffset(14, 14), UDim2.fromOffset(92, 92), card)
	Ui.bold({ Size = UDim2.fromOffset(290, 34), Position = UDim2.fromOffset(120, 18), Text = "Revive", TextXAlignment = LEFT, TextWrapped = false, Parent = card }, 28)
	dark({
		Size = UDim2.fromOffset(290, 48), Position = UDim2.fromOffset(120, 54), Text = "Clears all the blocks near the top. Your score, balls and row stay!",
		TextXAlignment = LEFT, TextYAlignment = Enum.TextYAlignment.Top, Parent = card,
	}, 18)
	local product = Monetization.byKey("revive") :: Monetization.Product
	local button = Ui.button({ Position = UDim2.fromOffset(16, 116), Size = UDim2.new(1, -32, 0, 66), TextSize = 28, Parent = card }, Ui.GREEN, 18, function()
		if state.revives > 0 then
			ActionRemote:FireServer("revive")
		else
			Purchases.buyProduct(product)
		end
	end)
	if state.revives > 0 then
		button.label.Text = `REVIVE ({state.revives})`
	else
		Purchases.productPrice(product, function(text: string)
			button.label.Text = `REVIVE  {text}`
		end)
	end
	endRunButton("End this run")
end

function builders.result()
	local card = row(250, Ui.PANEL)
	Ui.bold({ Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 16), Text = "Score", Parent = card }, 24)
	Ui.bold({ Size = UDim2.new(1, 0, 0, 62), Position = UDim2.fromOffset(0, 48), Text = Format.long(result.score), TextColor3 = Ui.GOLD, TextWrapped = false, Parent = card }, 58, 4)
	Ui.bold({
		Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 118),
		Text = if result.score >= result.best then "NEW BEST!" else `Best: {Format.long(result.best)}`, Parent = card,
	}, 26)
	Ui.bold({ Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 164), Text = `Row {result.row}`, Parent = card }, 24)
	Ui.bold({ Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 200), Text = `Biggest ball {Format.ball(result.top)}`, Parent = card }, 24)
	wideButton("PLAY", Ui.GREEN, function()
		Windows.close()
	end)
end

function Windows.showResult(data: any)
	result = data
	Windows.open("result")
end

-- The reward dial -----------------------------------------------------------------------------------------

local dialSpots: { UDim2 } = {}
local dialNeedle: Frame? = nil
local dialSpin: Tween? = nil
local claimButton: Ui.Button? = nil

local function ballChip(level: number, position: UDim2, size: number, parent: Instance): Frame
	local skin = Skins.ById[(ClientState.state :: any).skin] or Skins.List[1]
	local chip = Ui.frame({
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(size, size), Position = position,
		BackgroundColor3 = Skins.color(skin, level), ZIndex = 3, Parent = parent,
	}, size / 2)
	Ui.shade(chip, Ui.WHITE, Color3.fromRGB(196, 180, 210))
	Ui.outline(chip, Ui.WHITE, math.max(2, size / 28))
	Ui.frame({
		Size = UDim2.fromScale(0.28, 0.18), Position = UDim2.fromScale(0.2, 0.13), BackgroundColor3 = Ui.WHITE, BackgroundTransparency = 0.35, Parent = chip,
	}, size / 8)
	Ui.bold({ Size = UDim2.fromScale(1, 1), Text = Format.ball(level), TextWrapped = false, ZIndex = 4, Parent = chip }, size * 0.4, math.max(2, size / 34))
	return chip
end

function builders.prize()
	Ui.clear(stage)
	-- Light beams behind the ball
	for i = 0, 5 do
		Ui.frame({
			AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(560, 46), Position = UDim2.fromOffset(250, 190), Rotation = i * 30,
			BackgroundColor3 = Ui.GOLD, BackgroundTransparency = 0.82, Parent = stage,
		}, 23)
	end
	Ui.bold({ Size = UDim2.new(1, 0, 0, 50), Position = UDim2.fromOffset(0, 10), Text = "New biggest ball!", TextColor3 = Ui.GOLD, ZIndex = 3, Parent = stage }, 42, 4)
	Ui.pop(ballChip(prizeLevel, UDim2.fromOffset(250, 190), 200, stage), 0.3)

	local box = Ui.frame({ Size = UDim2.fromOffset(440, 246), Position = UDim2.fromOffset(30, 326), BackgroundColor3 = Ui.INK, BackgroundTransparency = 0.25, Parent = stage }, 24)
	Ui.outline(box, Ui.WHITE, 3)
	Ui.bold({ Size = UDim2.new(1, 0, 0, 36), Position = UDim2.fromOffset(0, 10), Text = "Your reward:", Parent = box }, 28)
	local colors = { Ui.CORAL, Ui.GOLD, Ui.GREEN, Ui.GOLD, Ui.CORAL }
	table.clear(dialSpots)
	for i, step in Rules.PRIZE_STEPS do
		-- Five fields in an arc
		local off = i - 3
		local x, y = 220 + off * 80, 104 + off * off * 7
		local field = Ui.frame({
			AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(84, 72), Position = UDim2.fromOffset(x, y), Rotation = off * 9,
			BackgroundColor3 = colors[i], Parent = box,
		}, 14)
		Ui.outline(field, Ui.WHITE, 3)
		Ui.bold({ Size = UDim2.fromOffset(84, 18), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(x, y + 38), Text = `{Rules.PRIZE_ODDS[i]}%`, ZIndex = 5, Parent = box }, 14, 1.5)
		ballChip(math.max(1, prizeLevel + step), UDim2.fromOffset(x, y), 54, box)
		dialSpots[i] = UDim2.fromOffset(x, 214)
	end
	local needle = Ui.frame({
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(34, 34), Position = dialSpots[1], Rotation = 45, BackgroundColor3 = Ui.WHITE, ZIndex = 5, Parent = box,
	}, 8)
	Ui.outline(needle, Ui.CORAL, 4)
	dialNeedle = needle
	local spin = TweenService:Create(needle, TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = dialSpots[5] })
	spin:Play()
	dialSpin = spin
	local claimed = false
	claimButton = Ui.button({ Position = UDim2.fromOffset(125, 590), Size = UDim2.fromOffset(250, 78), Text = "Claim", TextSize = 36, Parent = stage }, Ui.VIOLET, 22, function()
		if not claimed then
			claimed = true
			ActionRemote:FireServer("prize")
		end
	end)
end

-- The server picked a reward: the needle stops there.
function Windows.spinTo(pick: number, level: number)
	if openName ~= "prize" or not dialNeedle then
		return
	end
	if dialSpin then
		dialSpin:Cancel()
	end
	local needle, button = dialNeedle :: Frame, claimButton :: Ui.Button
	TweenService:Create(needle, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = dialSpots[pick] }):Play()
	button.label.Text = `+{Format.ball(level)}`
	button.paint(Ui.GREEN)
	Sounds.play("Item")
	local shown = needle
	task.delay(1.3, function()
		if openName == "prize" and dialNeedle == shown then
			Windows.close()
		end
	end)
end

-- Opening and closing ---------------------------------------------------------------------------------

local function rebuild()
	if not openName or not ClientState.state then
		return
	end
	order = 0
	Ui.clear(list)
	local tabs = TABS[openName]
	if tabs then
		banner.root.Visible = #tabs == 1
		banner.label.Text = tabs[1]
		for i, button in tabButtons do
			button.root.Visible = #tabs == 2
			button.label.Text = tabs[i] or ""
			button.paint(if i == tab then Ui.GOLD else Ui.GREY)
		end
	end
	builders[openName]()
end

function Windows.open(name: string)
	if not ClientState.state then
		return
	end
	if name == "league" and openName ~= name then
		ActionRemote:FireServer("league")
	end
	local fresh = openName ~= name
	if fresh then
		tab = 1
	end
	openName = name
	shade.Visible = true
	holder.Visible = name ~= "prize"
	holder.Size = UDim2.fromOffset(WIDTH, HEIGHTS[name] or HEIGHT)
	stage.Visible = name == "prize"
	closeButton.root.Visible = name ~= "rescue"
	rebuild()
	if fresh then
		list.CanvasPosition = Vector2.zero
		Ui.pop(list, 0.94)
	end
end

function Windows.openShop(itemId: string?)
	shopFocus = itemId
	openName = nil
	Windows.open("shop")
end

function Windows.close()
	openName = nil
	shade.Visible = false
	-- Closing the shop while a run is over goes back to that choice.
	if Windows.isRescue then
		Windows.open("rescue")
	end
end

function Windows.setRescue(on: boolean)
	if on == Windows.isRescue then
		return
	end
	Windows.isRescue = on
	if on then
		Windows.open("rescue")
	elseif openName == "rescue" or openName == "shop" then
		Windows.close()
	end
end

-- A new biggest ball: show the dial (0 = nothing waiting).
function Windows.setPrize(level: number)
	if level > 0 and (openName ~= "prize" or level ~= prizeLevel) and not Windows.isRescue then
		prizeLevel = level
		Sounds.play("Clear")
		openName = nil
		Windows.open("prize")
	end
end

function Windows.isOpen(): boolean
	return openName ~= nil
end

function Windows.layout(scale: number, area: Vector2)
	scaler.Scale = math.min(scale, area.X / (WIDTH + 24), area.Y / (HEIGHT + 60))
	stageScale.Scale = scaler.Scale
end

function Windows.start(gui: ScreenGui)
	shade = Ui.frame({
		Size = UDim2.new(1, 0, 1, 200), Position = UDim2.fromOffset(0, -100),
		BackgroundColor3 = Color3.fromRGB(26, 10, 60), BackgroundTransparency = 0.35,
		Visible = false, ZIndex = 10, Active = true, Parent = gui,
	})
	stage = Ui.frame({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(500, 700),
		BackgroundTransparency = 1, Visible = false, Parent = shade,
	})
	stageScale = Ui.make("UIScale", { Parent = stage })
	holder = Ui.frame({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 14),
		Size = UDim2.fromOffset(WIDTH, HEIGHT), BackgroundColor3 = Ui.PANEL, Parent = shade,
	}, 26)
	Ui.shade(holder, Ui.WHITE, Color3.fromRGB(190, 176, 230))
	Ui.outline(holder, Ui.WHITE, 5)
	scaler = Ui.make("UIScale", { Parent = holder })
	banner = Ui.button({ Position = UDim2.fromOffset(70, -26), Size = UDim2.fromOffset(WIDTH - 140, 66), TextSize = 32, Parent = holder }, Ui.CORAL, 20, function() end)
	for i = 1, 2 do
		tabButtons[i] = Ui.button({ Position = UDim2.fromOffset(16 + (i - 1) * 188, -24), Size = UDim2.fromOffset(180, 60), TextSize = 25, Parent = holder }, Ui.GREY, 18, function()
			tab = i
			list.CanvasPosition = Vector2.zero
			rebuild()
		end)
	end
	closeButton = Ui.button({
		Size = UDim2.fromOffset(54, 56), Position = UDim2.new(1, -46, 0, -22), Text = "X", TextSize = 28, ZIndex = 4, Parent = holder,
	}, Color3.fromRGB(255, 62, 82), 16, Windows.close)
	list = Ui.make("ScrollingFrame", {
		Size = UDim2.new(1, -28, 1, -66), Position = UDim2.fromOffset(14, 52),
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 6,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, Parent = holder,
	})
	Ui.make("UIListLayout", { Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	Ui.make("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 8), Parent = list })

	-- Refresh what's open when something we bought or collected comes in.
	ClientState.Changed:Connect(function()
		if openName and openName ~= "prize" and openName ~= "result" and openName ~= "settings" then
			rebuild()
		end
	end)
end

return Windows
