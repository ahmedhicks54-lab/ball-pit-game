--!strict
--[[
	ShopGui: the shop window. A cartoony store frame (wooden border, yellow
	title bar, coloured tabs and a red close button) with two tabs, Vacuums
	and Vacuum Bags. Each tab has a "Yours" section with what you have, and
	a "Next Upgrades" section with the next few tiers as a two-column grid of
	cards. Every card shows a 3D picture of the model, its name, its stats
	and a price button.

	Cards are only rebuilt when the tab or your owned tier changes; coin
	updates just recolour the buttons, so the window stays cheap while you
	vacuum with it open.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local Types = require(ReplicatedStorage.Shared.Types)
local ClientState = require(script.Parent.ClientState)
local ModelPictures = require(script.Parent.ModelPictures)
local SideMenu = require(script.Parent.SideMenu)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Buy = Remotes:WaitForChild("Buy") :: RemoteFunction

local ShopGui = {}

local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- One palette: deep navy panels with gold and bright blue, like the
-- coin box and buttons on the side of the screen.
-- (The WOOD names are kept from the first version; they are navy now.)
local WOOD = rgb(34, 48, 104)
local WOOD_DARK = rgb(12, 18, 46)
local WOOD_INNER = rgb(22, 32, 76)
local TITLE_TOP = rgb(255, 222, 70)
local TITLE_BOTTOM = rgb(255, 168, 28)
local PURPLE = rgb(40, 120, 240) -- Vacuums tab
local BLUE = rgb(20, 180, 235) -- Vacuum Bags tab
local RED = rgb(230, 40, 40)
local GREEN_HEADER = rgb(255, 190, 30) -- "Your ..." header: gold
local PINK_HEADER = rgb(40, 150, 250) -- "Next Upgrades" header: blue
local BUY_GREEN = rgb(80, 210, 70)
local BUY_ORANGE = rgb(255, 172, 30)
local SLOT = rgb(12, 18, 44)
local OWNED_GREY = rgb(46, 58, 96)

-- Card backgrounds: shades of blue, with gold for the last one shown.
type CardStyle = { color: Color3, gradient: ColorSequence? }
local CARD_STYLES: { CardStyle } = {
	{ color = WHITE, gradient = ColorSequence.new(rgb(70, 140, 255), rgb(30, 90, 220)) },
	{ color = WHITE, gradient = ColorSequence.new(rgb(50, 175, 250), rgb(20, 120, 220)) },
	{ color = WHITE, gradient = ColorSequence.new(rgb(90, 110, 255), rgb(50, 60, 210)) },
	{ color = WHITE, gradient = ColorSequence.new(rgb(255, 215, 70), rgb(235, 150, 20)) },
}

local SHOP_LOOKAHEAD = 4 -- the next 3 you can open plus 1 locked one

---------------------------------------------------------------------------
-- Small helpers

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function gradient(parent: Instance, top: Color3, bottom: Color3)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(top, bottom)
	g.Rotation = 90
	g.Parent = parent
end

-- White cartoon text with a black outline.
local function text(props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = FONT
	l.TextColor3 = WHITE
	l.TextScaled = true
	l.TextStrokeColor3 = BLACK
	l.TextStrokeTransparency = 0
	l.TextXAlignment = Enum.TextXAlignment.Left
	for key, value in props do
		(l :: any)[key] = value
	end
	return l
end

local function button(props: { [string]: any }): TextButton
	local b = Instance.new("TextButton")
	b.Font = FONT
	b.TextColor3 = WHITE
	b.TextScaled = true
	b.TextStrokeColor3 = BLACK
	b.TextStrokeTransparency = 0
	b.AutoButtonColor = true
	for key, value in props do
		(b :: any)[key] = value
	end
	corner(b, 6)
	stroke(b, WOOD_DARK, 2)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.Parent = b
	return b
end

---------------------------------------------------------------------------
-- The window

export type Shop = {
	setOpen: (open: boolean) -> (),
	isOpen: () -> boolean,
	refresh: () -> (),
}

type Tab = "Vacuum" | "Bag"

type Card = { tier: number, price: number, buy: TextButton? }

function ShopGui.new(screen: ScreenGui, toast: (string, Color3?) -> ()): Shop
	local window = Instance.new("Frame")
	window.Name = "Shop"
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.fromScale(0.62, 0.72)
	window.BackgroundColor3 = WOOD
	window.Visible = false
	corner(window, 8)
	stroke(window, WOOD_DARK, 4)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(780, 540)
	limit.MinSize = Vector2.new(360, 300)
	limit.Parent = window
	window.Parent = screen

	-- Title bar -----------------------------------------------------------
	local TITLE_HEIGHT = 50
	local titleBar = Instance.new("Frame")
	titleBar.Name = "TitleBar"
	titleBar.Size = UDim2.new(1, 0, 0, TITLE_HEIGHT)
	titleBar.BackgroundColor3 = WHITE
	corner(titleBar, 8)
	stroke(titleBar, WOOD_DARK, 3)
	gradient(titleBar, TITLE_TOP, TITLE_BOTTOM)
	titleBar.Parent = window

	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.Position = UDim2.fromOffset(8, 5)
	icon.Size = UDim2.fromOffset(TITLE_HEIGHT - 10, TITLE_HEIGHT - 10)
	icon.BackgroundTransparency = 1
	icon.Parent = titleBar
	-- Same red basket as the Shop button.
	SideMenu.basket(icon)

	text({
		Position = UDim2.fromOffset(TITLE_HEIGHT + 2, 6),
		Size = UDim2.new(0.22, 0, 1, -12),
		Text = "Shop",
		Parent = titleBar,
	})
	local coinsLabel = text({
		Position = UDim2.fromOffset(TITLE_HEIGHT + 100, 13),
		Size = UDim2.new(0.5, -(TITLE_HEIGHT + 112), 1, -26),
		TextColor3 = rgb(255, 240, 120),
		Text = "",
		Parent = titleBar,
	})

	local tabs = Instance.new("Frame")
	tabs.AnchorPoint = Vector2.new(1, 0)
	tabs.Position = UDim2.new(1, -8, 0, 7)
	tabs.Size = UDim2.new(0.5, 0, 1, -14)
	tabs.BackgroundTransparency = 1
	tabs.Parent = titleBar
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	tabLayout.Padding = UDim.new(0, 6)
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Parent = tabs

	local vacuumTab = button({ Name = "VacuumsTab", LayoutOrder = 1, Size = UDim2.new(0.38, 0, 1, 0), BackgroundColor3 = PURPLE, Text = "Vacuums", Parent = tabs })
	local bagTab = button({ Name = "BagsTab", LayoutOrder = 2, Size = UDim2.new(0.45, 0, 1, 0), BackgroundColor3 = BLUE, Text = "Vacuum Bags", Parent = tabs })
	local close = button({ Name = "Close", LayoutOrder = 3, Size = UDim2.new(1, 0, 1, 0), SizeConstraint = Enum.SizeConstraint.RelativeYY, BackgroundColor3 = RED, Text = "X", Parent = tabs })

	-- Content ---------------------------------------------------------------
	local inner = Instance.new("Frame")
	inner.Position = UDim2.fromOffset(10, TITLE_HEIGHT + 8)
	inner.Size = UDim2.new(1, -20, 1, -TITLE_HEIGHT - 18)
	inner.BackgroundColor3 = WOOD_INNER
	corner(inner, 6)
	stroke(inner, WOOD_DARK, 3)
	inner.Parent = window

	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.fromOffset(6, 6)
	list.Size = UDim2.new(1, -12, 1, -12)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 8
	list.ScrollBarImageColor3 = WOOD_DARK
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = inner
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 8)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = list
	local listPad = Instance.new("UIPadding")
	listPad.PaddingRight = UDim.new(0, 10)
	listPad.Parent = list

	local tab: Tab = "Vacuum"
	local builtKey = ""
	local cards: { Card } = {}
	local buying = false

	local function section(order: number, title: string, color: Color3): Frame
		local holder = Instance.new("Frame")
		holder.LayoutOrder = order
		holder.Size = UDim2.new(1, 0, 0, 0)
		holder.AutomaticSize = Enum.AutomaticSize.Y
		holder.BackgroundColor3 = WOOD
		corner(holder, 6)
		stroke(holder, WOOD_DARK, 3)
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = holder
		local pad = Instance.new("UIPadding")
		pad.PaddingBottom = UDim.new(0, 6)
		pad.PaddingLeft = UDim.new(0, 4)
		pad.PaddingRight = UDim.new(0, 4)
		pad.PaddingTop = UDim.new(0, 4)
		pad.Parent = holder

		local header = Instance.new("Frame")
		header.LayoutOrder = 1
		header.Size = UDim2.new(1, 0, 0, 34)
		header.BackgroundColor3 = WHITE
		corner(header, 4)
		stroke(header, WOOD_DARK, 2)
		gradient(header, color:Lerp(WHITE, 0.25), color)
		header.Parent = holder
		text({ Position = UDim2.fromOffset(8, 3), Size = UDim2.new(1, -16, 1, -6), Text = title, Parent = header })

		local grid = Instance.new("Frame")
		grid.Name = "Grid"
		grid.LayoutOrder = 2
		grid.Size = UDim2.new(1, 0, 0, 0)
		grid.AutomaticSize = Enum.AutomaticSize.Y
		grid.BackgroundTransparency = 1
		grid.Parent = holder
		local gridLayout = Instance.new("UIGridLayout")
		gridLayout.CellPadding = UDim2.fromOffset(6, 6)
		gridLayout.CellSize = UDim2.new(0.5, -3, 0, 96)
		gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
		gridLayout.Parent = grid

		holder.Parent = list
		return grid
	end

	local function makeCard(grid: Frame, order: number, style: CardStyle, owned: boolean): Frame
		local card = Instance.new("Frame")
		card.LayoutOrder = order
		card.BackgroundColor3 = if owned then OWNED_GREY else style.color
		corner(card, 6)
		stroke(card, WOOD_DARK, 3)
		if not owned and style.gradient then
			local g = Instance.new("UIGradient")
			g.Color = style.gradient
			g.Rotation = 20
			g.Parent = card
		end
		card.Parent = grid
		return card
	end

	local function cardContents(card: Frame, name: string, tag: string, line1: string, line2: string): Frame
		local slot = Instance.new("Frame")
		slot.Name = "Picture"
		slot.Position = UDim2.fromOffset(8, 8)
		slot.SizeConstraint = Enum.SizeConstraint.RelativeYY
		slot.Size = UDim2.new(1, -16, 1, -16)
		slot.BackgroundColor3 = SLOT
		corner(slot, 4)
		stroke(slot, WOOD_DARK, 2)
		slot.Parent = card

		local left = UDim.new(0, 96)
		text({ Position = UDim2.new(left, UDim.new(0, 6)), Size = UDim2.new(0.62, -96, 0, 24), Text = name, Parent = card })
		text({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -8, 0, 8),
			Size = UDim2.new(0.3, -8, 0, 16),
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = tag,
			Parent = card,
		})
		text({ Position = UDim2.new(left, UDim.new(0, 32)), Size = UDim2.new(1, -104, 0, 15), Text = line1, Parent = card })
		text({ Position = UDim2.new(left, UDim.new(0, 49)), Size = UDim2.new(1, -104, 0, 15), Text = line2, Parent = card })
		return slot
	end

	local function priceButton(card: Frame, label: string, withCoin: boolean): TextButton
		local b = button({
			Name = "Price",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -8, 1, -8),
			Size = UDim2.new(0.46, -40, 0, 28),
			BackgroundColor3 = BUY_ORANGE,
			Text = label,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = card,
		})
		if withCoin then
			-- Keep the number clear of the coin (it used to hide the first
			-- digits, so 1,400 looked like 400).
			local pad = b:FindFirstChildOfClass("UIPadding")
			if pad then
				pad.PaddingLeft = UDim.new(0, 28)
			end
			-- A little gold coin in front of the price, like the reference.
			local coin = Instance.new("Frame")
			coin.Name = "Coin"
			coin.AnchorPoint = Vector2.new(0, 0.5)
			coin.Position = UDim2.new(0, -24, 0.5, 0)
			coin.Size = UDim2.fromScale(1, 1)
			coin.SizeConstraint = Enum.SizeConstraint.RelativeYY
			coin.BackgroundColor3 = rgb(255, 214, 60)
			local round = Instance.new("UICorner")
			round.CornerRadius = UDim.new(1, 0)
			round.Parent = coin
			stroke(coin, rgb(160, 100, 10), 2)
			coin.Parent = b
		end
		return b
	end

	local function levelColor(): Color3
		local state = ClientState.state
		local level = Balance.getLevel(if state then state.unlockedLevel else 1)
		return Color3.fromHSV(if level then level.hue else 0, Balance.COLOR_SATURATION, Balance.COLOR_VALUE)
	end

	local function attachBuy(buyButton: TextButton, track: Tab, tier: number)
		buyButton.Activated:Connect(function()
			if buying then
				return
			end
			Sounds.play("UIClick")
			buying = true
			local ok, message = Buy:InvokeServer(track, tier)
			buying = false
			if ok then
				Sounds.play("Purchase")
				toast(message, BUY_GREEN)
			else
				toast(message, BUY_ORANGE)
			end
		end)
	end

	local function rebuild(state: Types.PlayerState)
		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		table.clear(cards)

		local owned = if tab == "Vacuum" then state.vacuumTier else state.bagTier
		local count = if tab == "Vacuum" then #Balance.Vacuums else #Balance.Bags
		local yours = section(1, if tab == "Vacuum" then "Your Vacuum" else "Your Vacuum Bag", GREEN_HEADER)
		local nextGrid: Frame? = nil
		if owned < count then
			nextGrid = section(2, "Next Upgrades", PINK_HEADER)
		end

		for tier = owned, math.min(count, owned + SHOP_LOOKAHEAD) do
			local isOwned = tier == owned
			local grid = if isOwned then yours else nextGrid :: Frame
			local style = CARD_STYLES[(tier - owned - 1) % #CARD_STYLES + 1]
			local card = makeCard(grid, tier, style, isOwned)
			local slot: Frame
			local price: number
			if tab == "Vacuum" then
				local v = Balance.getVacuum(tier)
				price = v.price
				slot = cardContents(
					card,
					v.name,
					`Tier {tier}`,
					`{Balance.formatMultiplier(v.coinBoost)} coins per ball`,
					`{Balance.formatNumber(v.suckRate)} balls/s · {v.range} reach`
				)
				ModelPictures.vacuum(slot, tier, false)
			else
				local b = Balance.getBag(tier)
				price = b.price
				local now = Balance.getBag(owned).capacity
				local more = math.floor((b.capacity / now - 1) * 100 + 0.5)
				slot = cardContents(
					card,
					b.name,
					`Tier {tier}`,
					`Holds {Balance.formatNumber(b.capacity)} balls`,
					if isOwned then "Equipped" else `+{more}% bigger`
				)
				ModelPictures.bag(slot, tier, levelColor(), false)
			end
			local required = Balance.requiredLevelOf(tier)
			local entry: Card = { tier = tier, price = price }
			if not isOwned and state.unlockedLevel < required then
				-- Locked until you get further: the next parts are worth it.
				card.BackgroundColor3 = OWNED_GREY
				local gradientOnCard = card:FindFirstChildOfClass("UIGradient")
				if gradientOnCard then
					gradientOnCard:Destroy()
				end
				local locked = priceButton(card, `Must reach level {required}`, false)
				locked.BackgroundColor3 = rgb(90, 90, 98)
				locked.AutoButtonColor = false
				locked.Size = UDim2.new(1, -104, 0, 24)
			elseif isOwned then
				local equipped = priceButton(card, "Equipped", false)
				equipped.BackgroundColor3 = rgb(120, 120, 128)
				equipped.AutoButtonColor = false
			else
				local buy = priceButton(card, Balance.formatNumber(price), true)
				if tier == owned + 1 then
					attachBuy(buy, tab, tier)
				else
					buy.AutoButtonColor = false
				end
				entry.buy = buy
			end
			table.insert(cards, entry)
		end
	end

	local function colourButtons(state: Types.PlayerState)
		local owned = if tab == "Vacuum" then state.vacuumTier else state.bagTier
		for _, card in cards do
			local buy = card.buy
			if buy then
				local isNext = card.tier == owned + 1
				local affordable = state.coins >= card.price
				buy.BackgroundColor3 = if isNext and affordable then BUY_GREEN else BUY_ORANGE
				buy.TextTransparency = if isNext then 0 else 0.35
			end
		end
	end

	local function setTabLook()
		vacuumTab.BackgroundColor3 = if tab == "Vacuum" then PURPLE else PURPLE:Lerp(BLACK, 0.35)
		bagTab.BackgroundColor3 = if tab == "Bag" then BLUE else BLUE:Lerp(BLACK, 0.35)
	end

	local function refresh()
		local state = ClientState.state
		if not state or not window.Visible then
			return
		end
		coinsLabel.Text = `{Balance.formatNumber(state.coins)} coins`
		local key = `{tab}:{state.vacuumTier}:{state.bagTier}:{state.unlockedLevel}`
		if key ~= builtKey then
			builtKey = key
			rebuild(state)
		end
		colourButtons(state)
	end

	local function setOpen(open: boolean)
		window.Visible = open
		refresh()
	end

	local function switchTab(newTab: Tab)
		if tab ~= newTab then
			Sounds.play("UIClick")
			tab = newTab
			setTabLook()
			list.CanvasPosition = Vector2.zero
			refresh()
		end
	end
	vacuumTab.Activated:Connect(function()
		switchTab("Vacuum")
	end)
	bagTab.Activated:Connect(function()
		switchTab("Bag")
	end)
	close.Activated:Connect(function()
		Sounds.play("UIClick")
		setOpen(false)
	end)
	setTabLook()

	return {
		setOpen = setOpen,
		isOpen = function(): boolean
			return window.Visible
		end,
		refresh = refresh,
	}
end

return ShopGui
