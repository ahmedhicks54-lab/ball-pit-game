--!strict
--[[
	SideMenu: the column on the left side of the screen.
	  * Coins: white rounded box, thick black outline, gold coin, big yellow
	    outlined number.
	  * Shop button: teleports you to the nearest shop and opens it.
	  * Deposit button: teleports you onto the nearest deposit pad (the
	    server empties your bag as soon as you're on it).
	  * HEAVENLY VACUUM and INFINITE BAG: your creator items for Robux, each
	    with a picture of its gold model. IDs live in Shared/Monetization.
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
local ModelPictures = require(script.Parent.ModelPictures)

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

-- Where to stand for a level's shop and deposit pad.
local function nearestLevel(root: BasePart): number
	local state = ClientState.state
	local unlocked = if state then state.unlockedLevel else 1
	return math.clamp(Layout.levelAtX(root.Position.X), 1, unlocked)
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
	coin(money, UDim2.new(0, 0, 0.72, 0), UDim2.new(0, 10, 0.5, 0))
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
	type Item = { button: TextButton, tag: TextLabel, passId: number, attribute: string }
	local items: { Item } = {}

	local function creatorItem(order: number, title: string, passId: number, attribute: string, draw: (Frame) -> ())
		local button = Instance.new("TextButton")
		button.Name = title
		button.LayoutOrder = order
		button.Size = UDim2.fromOffset(250, 84)
		button.BackgroundColor3 = WHITE
		button.Text = ""
		corner(button, 10)
		outline(button, 3.5)
		gradient(button, rgb(255, 238, 120), rgb(255, 170, 20))
		button.Parent = column

		local picture = Instance.new("Frame")
		picture.Name = "Picture"
		picture.Position = UDim2.fromOffset(6, 6)
		picture.Size = UDim2.new(1, -12, 1, -12)
		picture.SizeConstraint = Enum.SizeConstraint.RelativeYY
		picture.BackgroundColor3 = rgb(255, 250, 225)
		picture.BackgroundTransparency = 0.35
		corner(picture, 8)
		outline(picture, 2.5)
		picture.Parent = button
		draw(picture)

		bigText({
			Position = UDim2.fromOffset(84, 8),
			Size = UDim2.new(1, -92, 0, 40),
			Text = title,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = button,
		})
		local tag = bigText({
			Position = UDim2.fromOffset(84, 52),
			Size = UDim2.new(1, -92, 0, 22),
			TextColor3 = rgb(120, 255, 120),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "",
			Parent = button,
		})
		local item: Item = { button = button, tag = tag, passId = passId, attribute = attribute }
		table.insert(items, item)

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

	creatorItem(3, "HEAVENLY VACUUM", Monetization.HEAVENLY_VACUUM_PASS_ID, Monetization.HEAVENLY_ATTRIBUTE, function(frame)
		ModelPictures.vacuum(frame, #Balance.Vacuums, true)
	end)
	creatorItem(4, "INFINITE BAG", Monetization.INFINITE_BAG_PASS_ID, Monetization.INFINITE_ATTRIBUTE, function(frame)
		ModelPictures.bag(frame, #Balance.Bags, rgb(255, 210, 60), true)
	end)

	local function refreshItems()
		for _, item in items do
			if player:GetAttribute(item.attribute) == true then
				item.tag.Text = "OWNED"
			elseif item.passId == 0 then
				item.tag.Text = "Coming soon"
			else
				item.tag.Text = "Buy with Robux"
			end
		end
	end
	refreshItems()
	for _, attribute in { Monetization.HEAVENLY_ATTRIBUTE, Monetization.INFINITE_ATTRIBUTE } do
		player:GetAttributeChangedSignal(attribute):Connect(refreshItems)
	end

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
