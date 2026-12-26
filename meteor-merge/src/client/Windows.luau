--!strict
-- Windows: the pop-up windows (perks, skins, daily gift, shop, save your run).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Rules = require(Shared.Rules)
local Skins = require(Shared.Skins)
local Monetization = require(Shared.Monetization)
local ClientState = require(script.Parent.ClientState)
local Purchases = require(script.Parent.Purchases)
local Ui = require(script.Parent.Ui)

local ActionRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Action") :: RemoteEvent

local WIDTH, HEIGHT = 420, 520

local Windows = {}

local gui: ScreenGui
local shade: Frame
local holder: Frame
local scaler: UIScale
local titleLabel: TextLabel
local closeButton: TextButton
local list: ScrollingFrame
local openName: string? = nil
local builders: { [string]: () -> () } = {}
local shopFocus: string? = nil

Windows.onUse = nil :: ((string) -> ())? -- set by the Hud: use a power-up

local function clear()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local order = 0
local function row(height: number, color: Color3?): Frame
	order += 1
	return Ui.frame({
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = color or Ui.CARD,
		LayoutOrder = order,
		Parent = list,
	}, 14)
end

local function note(text: string, height: number?): TextLabel
	order += 1
	return Ui.label({
		Size = UDim2.new(1, 0, 0, height or 40),
		Text = text,
		TextColor3 = Ui.MUTED,
		LayoutOrder = order,
		Parent = list,
	}, 17)
end

-- Icon, title, small text and a button on the right.
local function entry(icon: string, title: string, blurb: string, buttonText: string, color: Color3, onClick: () -> ()): (Frame, TextButton)
	local card = row(70)
	Ui.label({ Size = UDim2.fromOffset(52, 70), Position = UDim2.fromOffset(6, 0), Text = icon, Parent = card }, 32)
	Ui.label({
		Size = UDim2.new(1, -176, 0, 24), Position = UDim2.fromOffset(62, 9), Text = title,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, TextWrapped = false, Parent = card,
	}, 19)
	Ui.label({
		Size = UDim2.new(1, -176, 0, 32), Position = UDim2.fromOffset(62, 33), Text = blurb, TextColor3 = Ui.MUTED,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Parent = card,
	}, 14)
	local button = Ui.button({
		Size = UDim2.fromOffset(100, 46), Position = UDim2.new(1, -110, 0.5, -23),
		BackgroundColor3 = color, Text = buttonText, Parent = card,
	}, 12, onClick)
	return card, button
end

-- Contents ---------------------------------------------------------------------------

function builders.perks()
	local state = ClientState.state :: any
	titleLabel.Text = `Star Perks   ⭐ {state.stars}`
	note("Kept for ever. Earn stars when a run ends: the further you got, the more you get.")
	for _, perk in Rules.Perks do
		local level = state.perks[perk.id]
		local price = Rules.perkPrice(perk, level)
		local full = level >= perk.max
		local blurb = if full then perk.describe(level) else `Next: {perk.describe(level + 1)}`
		entry(
			perk.icon, `{perk.name}  Lv {level}`, blurb,
			if full then "MAX" else `⭐ {price}`,
			if full or state.stars < price then Ui.GREY else Ui.TEAL,
			function()
				ActionRemote:FireServer("perk", perk.id)
			end
		)
	end
	note(`End this run now for ⭐ {state.starsNow}? You start again from wave {Rules.startWave(state.perks.head)} with no coins or upgrades.`, 58)
	order += 1
	local sure = false
	local button: TextButton
	button = Ui.button({
		Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = Ui.CORAL, Text = "End run", LayoutOrder = order, Parent = list,
	}, 12, function()
		if sure then
			ActionRemote:FireServer("endRun")
			Windows.close()
		else
			sure = true
			button.Text = "Tap again to end your run"
		end
	end)
end

function builders.skins()
	local state = ClientState.state :: any
	titleLabel.Text = "Ball Skins"
	note(`Skins drop from chests. Each one you own gives +{math.round(Rules.SKIN_COINS * 100)}% coins.`)
	local total = 0
	for _, skin in Skins.List do
		total += skin.weight
	end
	for _, skin in Skins.List do
		local owned = state.skins[skin.id] == true
		local wearing = state.skin == skin.id
		local odds = if skin.weight > 0 then `{skin.rarity}, {string.format("%.1f", skin.weight / total * 100)}% of skin drops` else "You start with this one"
		local card = entry(
			"", skin.name, odds,
			if wearing then "On" elseif owned then "Wear" else "Locked",
			if wearing then Ui.TEAL elseif owned then Ui.CORAL else Ui.GREY,
			function()
				if owned then
					ActionRemote:FireServer("skin", skin.id)
				end
			end
		)
		for i = 1, 3 do
			Ui.frame({
				Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(6 + (i - 1) * 14, 12 + (i % 2) * 20),
				BackgroundColor3 = Skins.color(skin, i * 2 + 1), Parent = card,
			}, 11)
		end
	end
end

local function giftText(gift: { [string]: number }): string
	local parts = {}
	for _, item in Rules.Items do
		if gift[item.id] then
			table.insert(parts, `{gift[item.id]} {item.name}`)
		end
	end
	return table.concat(parts, ", ")
end

function builders.daily()
	local state = ClientState.state :: any
	titleLabel.Text = "Daily Gift"
	note("Come back every day. Miss a day and it starts over.", 26)
	local days = #Rules.Daily
	local claimed = state.dailyDay % days
	if state.dailyDay > 0 and claimed == 0 and not state.dailyReady then
		claimed = days
	end
	for day, gift in Rules.Daily do
		local isNext = day == claimed + 1 and state.dailyReady
		entry(
			if day <= claimed then "✅" else "🎁", `Day {day}`, giftText(gift),
			if isNext then "Claim" elseif day <= claimed then "Done" else "Later",
			if isNext then Ui.CORAL else Ui.GREY,
			function()
				if isNext then
					ActionRemote:FireServer("daily")
				end
			end
		)
	end
end

local function productEntry(product: Monetization.Product, icon: string, blurb: string)
	local _, button = entry(icon, product.name, blurb, "", Ui.TEAL, function()
		Purchases.buyProduct(product)
	end)
	Purchases.productPrice(product, function(text)
		button.Text = text
		if text == "Soon" then
			button.BackgroundColor3 = Ui.GREY
		end
	end)
end

local function passEntry(icon: string, title: string, blurb: string, id: number, owned: boolean)
	local _, button = entry(icon, title, blurb, "Owned", if owned then Ui.GREY else Ui.TEAL, function()
		if not owned then
			Purchases.buyPass(id)
		end
	end)
	if not owned then
		Purchases.passPrice(id, function(text)
			button.Text = text
			if text == "Soon" then
				button.BackgroundColor3 = Ui.GREY
			end
		end)
	end
end

function builders.shop()
	local state = ClientState.state :: any
	titleLabel.Text = "Shop"
	local focus = if shopFocus then Rules.ItemById[shopFocus] else nil
	if focus then
		titleLabel.Text = `Get {focus.name}s`
	end
	note("Power-ups also drop from chests while you play.", 26)
	for _, product in Monetization.Products do
		local onlyId, kinds = "", 0
		for id in product.gives do
			onlyId = id
			kinds += 1
		end
		if kinds > 1 then
			productEntry(product, "🎒", "The best deal")
		elseif not focus or focus.id == onlyId then
			productEntry(product, Rules.ItemById[onlyId].icon, Rules.ItemById[onlyId].blurb)
		end
	end
	if not focus then
		passEntry("💰", "Double Coins", "2x coins, for ever", Monetization.DOUBLE_COINS_PASS_ID, state.doubleCoins)
		passEntry("⏩", "Hyper Speed", "Unlocks 3x speed", Monetization.HYPER_SPEED_PASS_ID, state.hyperSpeed)
	end
end

function builders.rescue()
	local state = ClientState.state :: any
	titleLabel.Text = "Rocks crossed the line!"
	note("Use a power-up to keep your run going. Take your time, nothing moves until you choose.", 44)
	for _, item in Rules.Items do
		if item.rescue then
			local count = state.items[item.id]
			entry(
				item.icon, `{item.name}  x{count}`, item.blurb,
				if count > 0 then "Use" else "Get more",
				if count > 0 then Ui.CORAL else Ui.TEAL,
				function()
					if count > 0 then
						if Windows.onUse then
							Windows.onUse(item.id)
						end
					else
						Windows.openShop(item.id)
					end
				end
			)
		end
	end
	note(`Or end the run and take ⭐ {state.starsNow} stars for permanent perks.`, 44)
	order += 1
	local sure = false
	local button: TextButton
	button = Ui.button({
		Size = UDim2.new(1, 0, 0, 48), BackgroundColor3 = Ui.GREY, Text = `End run  +⭐ {state.starsNow}`, LayoutOrder = order, Parent = list,
	}, 12, function()
		if sure then
			ActionRemote:FireServer("endRun")
			Windows.close()
		else
			sure = true
			button.Text = "Tap again to end your run"
		end
	end)
end

-- Opening and closing ---------------------------------------------------------------------

local function rebuild()
	if openName and ClientState.state then
		order = 0
		clear()
		builders[openName]()
	end
end

Windows.isRescue = false -- the run is over until it is saved or ended

function Windows.open(name: string)
	if not ClientState.state then
		return
	end
	local fresh = openName ~= name
	openName = name
	shade.Visible = true
	closeButton.Visible = name ~= "rescue"
	rebuild()
	if fresh then
		list.CanvasPosition = Vector2.zero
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
	-- Closing the shop during a rescue goes back to the rescue choice.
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
	else
		Windows.close()
	end
end

function Windows.isOpen(): boolean
	return openName ~= nil
end

function Windows.layout(scale: number, area: Vector2)
	scaler.Scale = math.min(scale, area.X / (WIDTH + 24), area.Y / (HEIGHT + 24))
end

function Windows.start(parent: ScreenGui)
	gui = parent
	shade = Ui.frame({
		Size = UDim2.new(1, 0, 1, 200), Position = UDim2.fromOffset(0, -100),
		BackgroundColor3 = Color3.fromRGB(18, 10, 50), BackgroundTransparency = 0.45,
		Visible = false, ZIndex = 10, Active = true, Parent = gui,
	})
	holder = Ui.frame({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WIDTH, HEIGHT), BackgroundColor3 = Ui.PANEL, Parent = shade,
	}, 22)
	Ui.make("UIStroke", { Color = Ui.GOLD, Thickness = 3, Parent = holder })
	scaler = Ui.make("UIScale", { Parent = holder })
	titleLabel = Ui.label({
		Size = UDim2.new(1, -80, 0, 50), Position = UDim2.fromOffset(20, 6), Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, Parent = holder,
	}, 26)
	closeButton = Ui.button({
		Size = UDim2.fromOffset(42, 42), Position = UDim2.new(1, -52, 0, 10), BackgroundColor3 = Ui.CORAL, Text = "X", Parent = holder,
	}, 12, Windows.close)
	list = Ui.make("ScrollingFrame", {
		Size = UDim2.new(1, -28, 1, -72), Position = UDim2.fromOffset(14, 60),
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, Parent = holder,
	})
	Ui.make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	Ui.make("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 6), Parent = list })

	-- Refresh what's open when something we bought or earned comes in. Coins
	-- tick all the time and aren't shown here, so only react to real changes.
	local last = ""
	ClientState.Changed:Connect(function()
		local state = ClientState.state :: any
		if not openName or not state then
			return
		end
		local owned = 0
		for _ in state.skins do
			owned += 1
		end
		local parts = { openName, state.stars, state.starsNow, state.dailyDay, owned, state.skin, tostring(state.doubleCoins), tostring(state.hyperSpeed) }
		for _, perk in Rules.Perks do
			table.insert(parts, state.perks[perk.id])
		end
		for _, item in Rules.Items do
			table.insert(parts, state.items[item.id])
		end
		local now = table.concat(parts :: { any }, "|")
		if now ~= last then
			last = now
			rebuild()
		end
	end)
end

return Windows
