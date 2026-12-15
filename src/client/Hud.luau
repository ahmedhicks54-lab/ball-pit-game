--!strict
--[[
	Hud: coins, bag meter, pop-up messages and the shop window.
	All UI is built in code so it lives in Git with everything else.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Balance = require(ReplicatedStorage.Shared.Balance)
local Types = require(ReplicatedStorage.Shared.Types)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local ClientState = require(script.Parent.ClientState)
local VacuumController = require(script.Parent.VacuumController)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent
local Buy = Remotes:WaitForChild("Buy") :: RemoteFunction

local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local PANEL = Color3.fromRGB(35, 40, 55)
local GREEN = Color3.fromRGB(80, 200, 120)
local GREY = Color3.fromRGB(90, 95, 110)
local GOLD = Color3.fromRGB(255, 210, 70)
local ORANGE = Color3.fromRGB(255, 150, 60)

local Hud = {}

local player = Players.LocalPlayer

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return formatted
end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = FONT
	l.TextColor3 = WHITE
	l.TextScaled = true
	for key, value in props do
		(l :: any)[key] = value
	end
	return l
end

-- Root GUI ---------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "BallPitHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

-- Coins (top left, under the Roblox menu buttons, so the wall counters
-- in the middle of the screen stay readable)
local coinsFrame = Instance.new("Frame")
coinsFrame.AnchorPoint = Vector2.new(0, 0)
coinsFrame.Position = UDim2.new(0, 12, 0, 12)
coinsFrame.Size = UDim2.fromOffset(220, 46)
coinsFrame.BackgroundColor3 = PANEL
coinsFrame.BackgroundTransparency = 0.15
corner(coinsFrame, 12)
coinsFrame.Parent = gui
local coinsLabel = label({
	Size = UDim2.new(1, -20, 1, -10),
	Position = UDim2.fromOffset(10, 5),
	TextColor3 = GOLD,
	Text = "0 coins",
	Parent = coinsFrame,
})

-- Bag meter (bottom centre)
local bagFrame = Instance.new("Frame")
bagFrame.AnchorPoint = Vector2.new(0.5, 1)
bagFrame.Position = UDim2.new(0.5, 0, 1, -90)
bagFrame.Size = UDim2.fromOffset(320, 44)
bagFrame.BackgroundColor3 = PANEL
bagFrame.BackgroundTransparency = 0.15
corner(bagFrame, 12)
bagFrame.Parent = gui
local bagFill = Instance.new("Frame")
bagFill.Position = UDim2.fromOffset(4, 4)
bagFill.Size = UDim2.new(0, 0, 1, -8)
bagFill.BackgroundColor3 = GREEN
corner(bagFill, 9)
bagFill.Parent = bagFrame
local bagLabel = label({
	Size = UDim2.new(1, -20, 1, -12),
	Position = UDim2.fromOffset(10, 6),
	Text = "Bag 0/5",
	ZIndex = 2,
	Parent = bagFrame,
})

-- Equipment line (under the bag meter)
local gearLabel = label({
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -66),
	Size = UDim2.fromOffset(420, 20),
	TextStrokeTransparency = 0.5,
	Text = "",
	Parent = gui,
})

-- Toasts (upper middle)
local toastLabel = label({
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -150),
	Size = UDim2.fromOffset(560, 46),
	TextStrokeTransparency = 0.3,
	TextTransparency = 1,
	TextStrokeColor3 = Color3.new(0, 0, 0),
	Text = "",
	Parent = gui,
})
local toastToken = 0

local function toast(text: string, color: Color3?)
	toastToken += 1
	local token = toastToken
	toastLabel.Text = text
	toastLabel.TextColor3 = color or WHITE
	toastLabel.TextTransparency = 0
	toastLabel.TextStrokeTransparency = 0.3
	task.delay(2.2, function()
		if toastToken == token then
			TweenService:Create(toastLabel, TweenInfo.new(0.5), {
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
		end
	end)
end
Hud.toast = toast

-- Shop ---------------------------------------------------------------------

local shop = Instance.new("Frame")
shop.Name = "Shop"
shop.AnchorPoint = Vector2.new(0.5, 0.5)
shop.Position = UDim2.fromScale(0.5, 0.5)
shop.Size = UDim2.fromScale(0.7, 0.72)
shop.BackgroundColor3 = PANEL
shop.Visible = false
corner(shop, 16)
local sizeLimit = Instance.new("UISizeConstraint")
sizeLimit.MaxSize = Vector2.new(820, 560)
sizeLimit.MinSize = Vector2.new(320, 300)
sizeLimit.Parent = shop
shop.Parent = gui

label({
	Position = UDim2.fromOffset(20, 10),
	Size = UDim2.new(0.5, 0, 0, 40),
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "Shop",
	Parent = shop,
})
local shopCoins = label({
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -70, 0, 16),
	Size = UDim2.new(0.4, 0, 0, 30),
	TextXAlignment = Enum.TextXAlignment.Right,
	TextColor3 = GOLD,
	Text = "",
	Parent = shop,
})
local closeButton = Instance.new("TextButton")
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -12, 0, 12)
closeButton.Size = UDim2.fromOffset(40, 40)
closeButton.BackgroundColor3 = Color3.fromRGB(230, 80, 80)
closeButton.Font = FONT
closeButton.Text = "X"
closeButton.TextScaled = true
closeButton.TextColor3 = WHITE
corner(closeButton, 10)
closeButton.Parent = shop

local function makeColumn(title: string, xScale: number): ScrollingFrame
	label({
		Position = UDim2.new(xScale, 20, 0, 60),
		Size = UDim2.new(0.5, -30, 0, 28),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
		Parent = shop,
	})
	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.new(xScale, 14, 0, 94)
	list.Size = UDim2.new(0.5, -24, 1, -108)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	list.Parent = shop
	return list
end

local vacuumList = makeColumn("Vacuums", 0)
local bagList = makeColumn("Bags", 0.5)

type ShopItem = { tier: number, name: string, price: number, detail: string }

local function vacuumItems(): { ShopItem }
	local items = {}
	for _, v in Balance.Vacuums do
		table.insert(items, {
			tier = v.tier,
			name = v.name,
			price = v.price,
			detail = `{v.suckRate} balls/s · {v.range} stud range`,
		})
	end
	return items
end

local function bagItems(): { ShopItem }
	local items = {}
	for _, b in Balance.Bags do
		table.insert(items, {
			tier = b.tier,
			name = b.name,
			price = b.price,
			detail = `Holds {b.capacity} balls`,
		})
	end
	return items
end

local buying = false

local function fillColumn(list: ScrollingFrame, track: string, items: { ShopItem }, ownedTier: number, coins: number)
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for _, item in items do
		local row = Instance.new("Frame")
		row.LayoutOrder = item.tier
		row.Size = UDim2.new(1, -10, 0, 58)
		row.BackgroundColor3 = Color3.fromRGB(50, 56, 75)
		corner(row, 10)
		label({
			Position = UDim2.fromOffset(10, 4),
			Size = UDim2.new(0.6, -10, 0, 26),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = item.name,
			Parent = row,
		})
		label({
			Position = UDim2.fromOffset(10, 32),
			Size = UDim2.new(0.6, -10, 0, 18),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Color3.fromRGB(190, 200, 220),
			Text = item.detail,
			Parent = row,
		})
		local button = Instance.new("TextButton")
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -8, 0.5, 0)
		button.Size = UDim2.new(0.38, 0, 0, 40)
		button.Font = FONT
		button.TextScaled = true
		button.TextColor3 = WHITE
		corner(button, 8)
		if item.tier <= ownedTier then
			button.Text = if item.tier == ownedTier then "Equipped" else "Owned"
			button.BackgroundColor3 = GREY
			button.AutoButtonColor = false
		elseif item.tier == ownedTier + 1 then
			local affordable = coins >= item.price
			button.Text = `Buy {formatNumber(item.price)}`
			button.BackgroundColor3 = if affordable then GREEN else ORANGE
			button.Activated:Connect(function()
				if buying then
					return
				end
				Sounds.play("UIClick")
				buying = true
				local ok, message = Buy:InvokeServer(track, item.tier)
				buying = false
				if ok then
					Sounds.play("Purchase")
					toast(message, GREEN)
				else
					toast(message, ORANGE)
				end
			end)
		else
			button.Text = formatNumber(item.price)
			button.BackgroundColor3 = GREY
			button.AutoButtonColor = false
			button.TextTransparency = 0.4
		end
		button.Parent = row
		row.Parent = list
	end
end

local function refreshShop()
	local state = ClientState.state
	if not state or not shop.Visible then
		return
	end
	shopCoins.Text = `{formatNumber(state.coins)} coins`
	fillColumn(vacuumList, "Vacuum", vacuumItems(), state.vacuumTier, state.coins)
	fillColumn(bagList, "Bag", bagItems(), state.bagTier, state.coins)
end

local function setShopOpen(open: boolean)
	shop.Visible = open
	refreshShop()
end
Hud.setShopOpen = setShopOpen

closeButton.Activated:Connect(function()
	Sounds.play("UIClick")
	setShopOpen(false)
end)

-- State --------------------------------------------------------------------

local function refresh(state: Types.PlayerState)
	coinsLabel.Text = `{formatNumber(state.coins)} coins`
	local fill = math.clamp(state.bag / math.max(1, state.bagCapacity), 0, 1)
	bagFill.Size = UDim2.new(fill, -8 * fill, 1, -8)
	bagFill.BackgroundColor3 = if fill >= 1 then ORANGE else GREEN
	bagLabel.Text = if fill >= 1
		then `Bag FULL {state.bag}/{state.bagCapacity}`
		else `Bag {state.bag}/{state.bagCapacity}`
	local vacuum = Balance.getVacuum(state.vacuumTier)
	local bag = Balance.getBag(state.bagTier)
	gearLabel.Text = `{vacuum.name}  ·  {bag.name}`
	refreshShop()
end

local function onNotify(kind: string, a: any, b: any)
	if kind == "Deposit" then
		Sounds.play("Deposit")
		toast(`+{formatNumber(a)} coins  ({b} balls)`, GOLD)
	elseif kind == "BagFull" then
		toast("Bag full! Empty it on a green deposit pad.", ORANGE)
	elseif kind == "LevelCleared" then
		Sounds.play("LevelComplete")
		toast(`Level {a} cleared! The wall is opening...`, GREEN)
	elseif kind == "GameComplete" then
		Sounds.play("LevelComplete")
		toast("You cleared every pit! Thanks for playing!", GOLD)
	elseif kind == "Refill" then
		-- BallManager plays the refill sound near the pit.
	end
end

function Hud.start()
	gui.Parent = player:WaitForChild("PlayerGui")

	ClientState.Changed:Connect(refresh)
	if ClientState.state then
		refresh(ClientState.state)
	end
	Notify.OnClientEvent:Connect(onNotify)
	VacuumController.BagFull:Connect(function()
		toast("Bag full! Empty it on a green deposit pad.", ORANGE)
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		if prompt.Name == "ShopPrompt" then
			Sounds.play("UIClick")
			setShopOpen(true)
		end
	end)

	-- Close the shop if you walk away from it.
	task.spawn(function()
		while true do
			task.wait(0.5)
			if shop.Visible then
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					local nearShop = false
					for _, prompt in workspace:WaitForChild("World"):GetDescendants() do
						if prompt:IsA("ProximityPrompt") and prompt.Name == "ShopPrompt" then
							local parent = prompt.Parent :: BasePart
							if (parent.Position - root.Position).Magnitude < 20 then
								nearShop = true
								break
							end
						end
					end
					if not nearShop then
						setShopOpen(false)
					end
				end
			end
		end
	end)

	-- Optional background music.
	Sounds.loop("Music")
end

return Hud
