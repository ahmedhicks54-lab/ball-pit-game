--!strict
--[[
	SideMenu: the column on the left side of the screen.
	  * Coins: white rounded box, thick black outline, gold coin, big yellow
	    outlined number.
	  * Shop button: teleports you to the nearest shop and opens it.
	  * Deposit button: teleports you onto the nearest deposit pad (the
	    server empties your bag as soon as you're on it).
	  * HEAVENLY VACUUM and INFINITE BAG: your creator items for Robux, with
	    golden vacuum and backpack icons. IDs live in Shared/Monetization.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Layout = require(ReplicatedStorage.Shared.Layout)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local Types = require(ReplicatedStorage.Shared.Types)
local ClientState = require(script.Parent.ClientState)

local SideMenu = {}

local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local player = Players.LocalPlayer

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function outline(parent: Instance, thickness: number, color: Color3?)
	local s = Instance.new("UIStroke")
	s.Color = color or BLACK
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

-- Chunky cartoon text: coloured fill with a thick black outline.
local function bigText(props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = FONT
	l.TextScaled = true
	l.TextColor3 = WHITE
	for key, value in props do
		(l :: any)[key] = value
	end
	local s = Instance.new("UIStroke")
	s.Color = BLACK
	s.Thickness = 2.5
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = l
	return l
end

-- A gold coin: orange disc with a darker rim and a lighter centre.
local function coin(parent: Instance, size: UDim2, position: UDim2)
	local rim = Instance.new("Frame")
	rim.Name = "Coin"
	rim.AnchorPoint = Vector2.new(0, 0.5)
	rim.Position = position
	rim.Size = size
	rim.SizeConstraint = Enum.SizeConstraint.RelativeYY
	rim.BackgroundColor3 = rgb(244, 160, 20)
	corner(rim, 999)
	outline(rim, 3)
	rim.Parent = parent
	local face = Instance.new("Frame")
	face.AnchorPoint = Vector2.new(0.5, 0.5)
	face.Position = UDim2.fromScale(0.5, 0.44)
	face.Size = UDim2.fromScale(0.62, 0.62)
	face.BackgroundColor3 = rgb(255, 196, 40)
	corner(face, 999)
	local inner = Instance.new("UIStroke")
	inner.Color = rgb(214, 120, 10)
	inner.Thickness = 2
	inner.Parent = face
	face.Parent = rim
end

-- A square icon tile with a label along the bottom, like the reference.
local function tile(parent: Instance, order: number, color: Color3, labelText: string): (TextButton, Frame)
	local button = Instance.new("TextButton")
	button.Name = labelText .. "Button"
	button.LayoutOrder = order
	button.Size = UDim2.fromOffset(78, 78)
	button.BackgroundColor3 = WHITE
	button.Text = ""
	button.AutoButtonColor = true
	corner(button, 8)
	outline(button, 3)
	gradient(button, color:Lerp(WHITE, 0.25), color)
	button.Parent = parent

	local art = Instance.new("Frame")
	art.Name = "Art"
	art.BackgroundTransparency = 1
	art.Position = UDim2.fromScale(0.12, 0.06)
	art.Size = UDim2.fromScale(0.76, 0.62)
	art.Parent = button

	bigText({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -4),
		Size = UDim2.new(1, -6, 0.32, 0),
		Text = labelText,
		ZIndex = 3,
		Parent = button,
	})
	return button, art
end

-- A little red basket like the reference's shop icon.
local function basket(art: Frame)
	local body = Instance.new("Frame")
	body.AnchorPoint = Vector2.new(0.5, 1)
	body.Position = UDim2.fromScale(0.5, 1)
	body.Size = UDim2.fromScale(0.86, 0.62)
	body.BackgroundColor3 = rgb(225, 30, 45)
	corner(body, 6)
	outline(body, 2.5)
	gradient(body, rgb(255, 80, 90), rgb(190, 20, 35))
	body.Parent = art
	for i = 1, 2 do
		local slat = Instance.new("Frame")
		slat.AnchorPoint = Vector2.new(0.5, 0)
		slat.Position = UDim2.fromScale(i / 3, 0.2)
		slat.Size = UDim2.new(0, 3, 0.62, 0)
		slat.BackgroundColor3 = rgb(150, 10, 25)
		slat.BorderSizePixel = 0
		slat.Parent = body
	end
	local handle = Instance.new("Frame")
	handle.AnchorPoint = Vector2.new(0.5, 0)
	handle.Position = UDim2.fromScale(0.5, 0)
	handle.Size = UDim2.fromScale(0.56, 0.55)
	handle.BackgroundTransparency = 1
	corner(handle, 10)
	outline(handle, 4, rgb(200, 200, 210))
	handle.ZIndex = 0
	handle.Parent = art
end

SideMenu.basket = basket

-- A coin dropping onto a green pad, for the deposit button.
local function depositArt(art: Frame)
	local pad = Instance.new("Frame")
	pad.AnchorPoint = Vector2.new(0.5, 1)
	pad.Position = UDim2.fromScale(0.5, 1)
	pad.Size = UDim2.fromScale(0.92, 0.26)
	pad.BackgroundColor3 = rgb(60, 220, 90)
	corner(pad, 6)
	outline(pad, 2.5)
	pad.Parent = art
	coin(art, UDim2.fromScale(0.62, 0.62), UDim2.fromScale(0.2, 0.4))
	local arrow = bigText({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1.05, -0.05),
		Size = UDim2.fromScale(0.4, 0.5),
		Text = "↓",
		Parent = art,
	})
	arrow.TextColor3 = rgb(255, 240, 120)
end

-- Flat cartoon shape with a thick black outline, like the other icons.
local function shape(parent: Instance, x0: number, y0: number, x1: number, y1: number, color: Color3, radius: number, thickness: number?): Frame
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(x0, y0)
	f.Size = UDim2.fromScale(x1 - x0, y1 - y0)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	corner(f, radius)
	outline(f, thickness or 2.5)
	f.Parent = parent
	return f
end

local GOLD_LIGHT = rgb(255, 236, 120)
local GOLD = rgb(255, 196, 30)
local GOLD_DARK = rgb(214, 140, 10)

-- A golden handheld vacuum, tilted, with balls in its glass chamber.
local function goldenVacuumIcon(art: Frame)
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.52)
	holder.Size = UDim2.fromScale(1, 1)
	holder.Rotation = -28
	holder.Parent = art
	-- Carry handle (an outlined loop) on top of the body.
	local loop = shape(holder, 0.56, 0.16, 0.9, 0.46, GOLD, 8, 3.5)
	loop.BackgroundTransparency = 1
	;(loop:FindFirstChildOfClass("UIStroke") :: UIStroke).Color = GOLD_DARK
	local loopOutline = shape(holder, 0.53, 0.13, 0.93, 0.49, GOLD, 10, 2.5)
	loopOutline.BackgroundTransparency = 1
	-- Body
	local body = shape(holder, 0.52, 0.36, 0.96, 0.72, GOLD, 8)
	gradient(body, GOLD_LIGHT, GOLD_DARK)
	-- Glass chamber with balls inside
	local glass = shape(holder, 0.24, 0.38, 0.56, 0.7, rgb(255, 248, 200), 6)
	glass.BackgroundTransparency = 0.15
	for i, ball in { { 0.22, 0.5, rgb(255, 90, 90) }, { 0.52, 0.28, rgb(90, 200, 255) }, { 0.6, 0.6, rgb(120, 230, 90) } } do
		local b = shape(glass, ball[1] :: number, ball[2] :: number, (ball[1] :: number) + 0.3, (ball[2] :: number) + 0.3, ball[3] :: Color3, 99, 1.5)
		b.SizeConstraint = Enum.SizeConstraint.RelativeYY
		b.Name = "Ball" .. i
	end
	-- Nozzle and its ring
	local nozzle = shape(holder, 0.03, 0.47, 0.26, 0.61, GOLD, 4)
	gradient(nozzle, GOLD_LIGHT, GOLD_DARK)
	shape(holder, 0.0, 0.43, 0.06, 0.65, GOLD_LIGHT, 3)
	-- A shine on the body
	local shine = shape(holder, 0.6, 0.41, 0.84, 0.46, rgb(255, 255, 240), 3, 0)
	shine.BackgroundTransparency = 0.2
end

-- A golden backpack: rounded body, top loop, flap with a buckle and a pocket.
local function goldenBackpackIcon(art: Frame)
	local loop = shape(art, 0.36, 0.02, 0.64, 0.26, GOLD, 8, 3.5)
	loop.BackgroundTransparency = 1
	local body = shape(art, 0.16, 0.18, 0.84, 0.98, GOLD, 12)
	gradient(body, GOLD_LIGHT, GOLD_DARK)
	local flap = shape(body, 0, 0, 1, 0.42, GOLD_DARK, 12)
	gradient(flap, GOLD, GOLD_DARK)
	shape(body, 0.42, 0.32, 0.58, 0.48, rgb(120, 70, 10), 3, 2)
	local pocket = shape(body, 0.2, 0.58, 0.8, 0.9, GOLD_LIGHT, 8)
	gradient(pocket, rgb(255, 245, 170), GOLD)
	local shine = shape(body, 0.1, 0.48, 0.18, 0.85, rgb(255, 255, 240), 3, 0)
	shine.BackgroundTransparency = 0.25
end

-- Where to stand for a level's shop and deposit pad.
local function nearestLevel(root: BasePart): number
	local state = ClientState.state
	local unlocked = if state then state.unlockedLevel else 1
	local here = Layout.levelAtX(root.Position.X)
	if here == Balance.GOLDEN_LEVEL then
		return here -- the golden room has its own shop and deposit pad
	end
	return math.clamp(here, 1, unlocked)
end

local function teleport(target: CFrame)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not root then
		return
	end
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(target)
end

export type Menu = { refresh: (state: Types.PlayerState) -> () }

type Handlers = {
	openShop: () -> (),
	toast: (string, Color3?) -> (),
}

function SideMenu.new(screen: ScreenGui, handlers: Handlers): Menu
	local column = Instance.new("Frame")
	column.Name = "SideMenu"
	column.AnchorPoint = Vector2.new(0, 0.5)
	column.Position = UDim2.new(0, 14, 0.5, 0)
	column.Size = UDim2.fromOffset(250, 380)
	column.BackgroundTransparency = 1
	column.Parent = screen
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = column
	local scale = Instance.new("UIScale")
	scale.Parent = column

	-- Coins -----------------------------------------------------------------
	local money = Instance.new("Frame")
	money.Name = "Coins"
	money.LayoutOrder = 1
	money.Size = UDim2.fromOffset(250, 66)
	money.BackgroundColor3 = WHITE
	corner(money, 14)
	outline(money, 4)
	money.Parent = column
	coin(money, UDim2.fromScale(0.72, 0.72), UDim2.new(0, 10, 0.5, 0))
	local coinsLabel = bigText({
		Position = UDim2.fromOffset(70, 6),
		Size = UDim2.new(1, -80, 1, -12),
		TextColor3 = rgb(255, 222, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "0",
		Parent = money,
	})
	;(coinsLabel:FindFirstChildOfClass("UIStroke") :: UIStroke).Thickness = 3.5

	-- Shop and Deposit --------------------------------------------------------
	local row = Instance.new("Frame")
	row.LayoutOrder = 2
	row.Size = UDim2.fromOffset(250, 78)
	row.BackgroundTransparency = 1
	row.Parent = column
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.Padding = UDim.new(0, 10)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = row

	local shopButton, shopArt = tile(row, 1, rgb(60, 170, 255), "Shop")
	basket(shopArt)
	local depositButton, depositArtFrame = tile(row, 2, rgb(70, 210, 110), "Deposit")
	depositArt(depositArtFrame)

	shopButton.Activated:Connect(function()
		Sounds.play("UIClick")
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			return
		end
		local segment = Layout.Segments[nearestLevel(root)]
		-- Stand in front of the counter, facing it.
		local stand = Vector3.new(segment.shopX, 3.5, Layout.SHOP_Z - 4.5)
		teleport(CFrame.lookAt(stand, Vector3.new(segment.shopX, 3.5, Layout.SHOP_Z)))
		task.defer(handlers.openShop)
	end)

	depositButton.Activated:Connect(function()
		Sounds.play("UIClick")
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			return
		end
		local segment = Layout.Segments[nearestLevel(root)]
		local stand = Vector3.new(segment.depositX, 3.5, Layout.DEPOSIT_Z)
		teleport(CFrame.lookAt(stand, stand + Vector3.new(1, 0, 0)))
	end)

	-- Creator items -------------------------------------------------------------
	-- As wide as the Shop and Deposit buttons together.
	local ITEM_WIDTH = 78 * 2 + 10
	local function creatorItem(order: number, title: string, passId: number, attribute: string, draw: (Frame) -> ())
		local button = Instance.new("TextButton")
		button.Name = title
		button.LayoutOrder = order
		button.Size = UDim2.fromOffset(ITEM_WIDTH, 78)
		button.BackgroundColor3 = WHITE
		button.Text = ""
		corner(button, 8)
		outline(button, 3)
		gradient(button, rgb(255, 238, 120), rgb(255, 170, 20))
		button.Parent = column

		local art = Instance.new("Frame")
		art.Name = "Icon"
		art.BackgroundTransparency = 1
		art.Position = UDim2.fromOffset(6, 6)
		art.Size = UDim2.new(1, -12, 1, -12)
		art.SizeConstraint = Enum.SizeConstraint.RelativeYY
		art.Parent = button
		draw(art)

		bigText({
			Position = UDim2.fromOffset(76, 6),
			Size = UDim2.new(1, -82, 1, -12),
			Text = title,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = button,
		})

		-- A slow shine sweeping across so it catches the eye.
		local shine = button:FindFirstChildOfClass("UIGradient") :: UIGradient
		task.spawn(function()
			while button.Parent do
				shine.Offset = Vector2.new(0, -0.25)
				TweenService:Create(shine, TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0, true), {
					Offset = Vector2.new(0, 0.25),
				}):Play()
				task.wait(3.2)
			end
		end)

		button.Activated:Connect(function()
			Sounds.play("UIClick")
			if player:GetAttribute(attribute) == true then
				handlers.toast(`You own the {title:lower()}!`, rgb(255, 220, 60))
			elseif passId == 0 then
				handlers.toast("Coming soon!", rgb(255, 220, 60))
			else
				MarketplaceService:PromptGamePassPurchase(player, passId)
			end
		end)
	end

	creatorItem(3, "HEAVENLY VACUUM", Monetization.HEAVENLY_VACUUM_PASS_ID, Monetization.HEAVENLY_ATTRIBUTE, goldenVacuumIcon)
	creatorItem(4, "INFINITE BAG", Monetization.INFINITE_BAG_PASS_ID, Monetization.INFINITE_ATTRIBUTE, goldenBackpackIcon)

	-- Shrink a little on small screens (phones).
	local function fit()
		local camera = workspace.CurrentCamera
		local height = if camera then camera.ViewportSize.Y else 720
		scale.Scale = math.clamp(height / 820, 0.55, 1)
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

	return {
		refresh = function(state: Types.PlayerState)
			coinsLabel.Text = Balance.formatNumber(state.coins)
		end,
	}
end

return SideMenu
