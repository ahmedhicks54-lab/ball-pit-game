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
local VacuumModel = require(ReplicatedStorage.Shared.VacuumModel)
local ClientState = require(script.Parent.ClientState)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Buy = Remotes:WaitForChild("Buy") :: RemoteFunction

local ShopGui = {}

local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Palette taken from the reference store window.
local WOOD = rgb(132, 78, 40)
local WOOD_DARK = rgb(74, 40, 18)
local WOOD_INNER = rgb(104, 60, 30)
local TITLE_TOP = rgb(255, 222, 70)
local TITLE_BOTTOM = rgb(255, 168, 28)
local PURPLE = rgb(186, 60, 235)
local BLUE = rgb(40, 160, 245)
local RED = rgb(230, 40, 40)
local GREEN_HEADER = rgb(140, 225, 40)
local PINK_HEADER = rgb(215, 45, 225)
local BUY_GREEN = rgb(120, 225, 40)
local BUY_ORANGE = rgb(255, 172, 30)
local SLOT = rgb(42, 30, 24)
local OWNED_GREY = rgb(52, 52, 56)

-- Card backgrounds, cycled like the reference: green, orange, purple,
-- rainbow.
type CardStyle = { color: Color3, gradient: ColorSequence? }
local CARD_STYLES: { CardStyle } = {
	{ color = rgb(110, 200, 40) },
	{ color = rgb(255, 160, 24) },
	{ color = rgb(180, 40, 215) },
	{
		color = WHITE,
		gradient = ColorSequence.new({
			ColorSequenceKeypoint.new(0, rgb(60, 90, 255)),
			ColorSequenceKeypoint.new(0.35, rgb(40, 210, 230)),
			ColorSequenceKeypoint.new(0.7, rgb(120, 230, 60)),
			ColorSequenceKeypoint.new(1, rgb(255, 200, 40)),
		}),
	},
}

local SHOP_LOOKAHEAD = 4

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
-- 3D pictures

-- Puts a model in a ViewportFrame and points a camera at it from `from`
-- (a direction relative to the model's centre).
local function showModel(viewport: ViewportFrame, model: Model, from: Vector3, zoom: number)
	model.Parent = viewport
	local cf, size = model:GetBoundingBox()
	local radius = size.Magnitude / 2
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	local distance = radius / math.tan(math.rad(camera.FieldOfView / 2)) * zoom
	camera.CFrame = CFrame.lookAt(cf.Position + from.Unit * distance, cf.Position)
	camera.Parent = viewport
	viewport.CurrentCamera = camera
end

local function newViewport(parent: Instance): ViewportFrame
	local viewport = Instance.new("ViewportFrame")
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.BackgroundTransparency = 1
	viewport.Ambient = rgb(170, 170, 175)
	viewport.LightColor = rgb(255, 250, 240)
	viewport.LightDirection = Vector3.new(-1, -1.5, -0.6)
	viewport.Parent = parent
	return viewport
end

local function vacuumPicture(parent: Instance, tier: number)
	local ok, tool = pcall(VacuumModel.build, tier)
	if not ok then
		return
	end
	local model = Instance.new("Model")
	for _, child in (tool :: Tool):GetChildren() do
		if child:IsA("BasePart") then
			child.Parent = model
		end
	end
	;(tool :: Tool):Destroy()
	-- From the side and a little above, nozzle pointing left.
	showModel(newViewport(parent), model, Vector3.new(1, 0.45, 0.25), 0.62)
end

-- A clear bag like the one on your back, about two thirds full of balls
-- in the colour of the level you're on.
local function bagPicture(parent: Instance, tier: number, color: Color3)
	local progress = (tier - 1) / math.max(1, #Balance.Bags - 1)
	local scale = 1 + 0.55 * progress
	local size = Vector3.new(1.5, 1.9, 0.85) * scale
	local model = Instance.new("Model")
	local function part(name: string, partSize: Vector3, position: Vector3, color3: Color3, material: Enum.Material): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = partSize
		p.Position = position
		p.Color = color3
		p.Material = material
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end
	local black = rgb(22, 22, 26)
	local fillHeight = size.Y * 0.62
	part("Fill", Vector3.new(size.X - 0.16, fillHeight, size.Z - 0.16), Vector3.new(0, -size.Y / 2 + fillHeight / 2, 0), color, Enum.Material.SmoothPlastic)
	for i = 1, 6 do
		local ball = part(
			"Ball",
			Vector3.one * 0.32 * scale,
			Vector3.new(((i - 1) % 3 - 1) * size.X * 0.28, -size.Y / 2 + fillHeight, (if i <= 3 then -1 else 1) * size.Z * 0.18),
			color:Lerp(WHITE, 0.12),
			Enum.Material.SmoothPlastic
		)
		ball.Shape = Enum.PartType.Ball
		ball.Reflectance = 0.28
	end
	local glass = part("Glass", size, Vector3.zero, rgb(215, 228, 240), Enum.Material.Glass)
	glass.Transparency = 0.6
	local cap = Vector3.new(size.X + 0.1, 0.18, size.Z + 0.1)
	part("TopCap", cap, Vector3.new(0, size.Y / 2 + 0.06, 0), black, Enum.Material.SmoothPlastic)
	part("Stripe", Vector3.new(cap.X + 0.02, 0.06, cap.Z + 0.02), Vector3.new(0, size.Y / 2 + 0.02, 0), rgb(215, 28, 40), Enum.Material.SmoothPlastic)
	part("BottomCap", cap, Vector3.new(0, -size.Y / 2 - 0.06, 0), black, Enum.Material.SmoothPlastic)
	for _, c in { Vector2.new(-1, -1), Vector2.new(-1, 1), Vector2.new(1, -1), Vector2.new(1, 1) } do
		part("Post", Vector3.new(0.09, size.Y, 0.09), Vector3.new(c.X * size.X / 2, 0, c.Y * size.Z / 2), black, Enum.Material.SmoothPlastic)
	end
	local intake = part("Intake", Vector3.new(0.4, 0.3 * scale, 0.3 * scale), Vector3.new(size.X * 0.22, size.Y / 2 + 0.3, 0), rgb(215, 28, 40), Enum.Material.SmoothPlastic)
	intake.Shape = Enum.PartType.Cylinder
	intake.CFrame = CFrame.new(intake.Position) * CFrame.Angles(0, 0, math.rad(90))
	-- Bigger bags sit a bit closer so the size difference shows but they fit.
	showModel(newViewport(parent), model, Vector3.new(0.55, 0.35, -1), 0.7 + 0.1 * (1 - progress))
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
	icon.Position = UDim2.fromOffset(6, 3)
	icon.Size = UDim2.fromOffset(TITLE_HEIGHT - 6, TITLE_HEIGHT - 6)
	icon.BackgroundTransparency = 1
	icon.Parent = titleBar

	text({
		Position = UDim2.fromOffset(TITLE_HEIGHT + 2, 6),
		Size = UDim2.new(0.22, 0, 1, -12),
		Text = "Shop",
		Parent = titleBar,
	})
	local coinsLabel = text({
		Position = UDim2.new(0.2, TITLE_HEIGHT, 0, 12),
		Size = UDim2.new(0.2, 0, 1, -24),
		TextColor3 = rgb(255, 240, 120),
		Text = "",
		Parent = titleBar,
	})

	local tabs = Instance.new("Frame")
	tabs.AnchorPoint = Vector2.new(1, 0)
	tabs.Position = UDim2.new(1, -8, 0, 7)
	tabs.Size = UDim2.new(0.55, 0, 1, -14)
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
			Size = UDim2.new(0.42, -40, 0, 28),
			BackgroundColor3 = BUY_ORANGE,
			Text = label,
			TextXAlignment = if withCoin then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center,
			Parent = card,
		})
		if withCoin then
			-- A little gold coin in front of the price, like the reference.
			local coin = Instance.new("Frame")
			coin.Name = "Coin"
			coin.AnchorPoint = Vector2.new(0, 0.5)
			coin.Position = UDim2.new(0, 0, 0.5, 0)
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
		for _, child in icon:GetChildren() do
			child:Destroy()
		end
		vacuumPicture(icon, state.vacuumTier)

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
					`{Balance.formatNumber(v.suckRate)} balls/s`,
					`{v.range} stud reach`
				)
				vacuumPicture(slot, tier)
			else
				local b = Balance.getBag(tier)
				price = b.price
				slot = cardContents(card, b.name, `Tier {tier}`, `Holds {Balance.formatNumber(b.capacity)}`, "balls")
				bagPicture(slot, tier, levelColor())
			end
			local entry: Card = { tier = tier, price = price }
			if isOwned then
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
		local key = `{tab}:{state.vacuumTier}:{state.bagTier}`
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
