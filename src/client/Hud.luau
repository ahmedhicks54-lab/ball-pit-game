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
local ShopGui = require(script.Parent.ShopGui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent

local FONT = Enum.Font.FredokaOne
local WHITE = Color3.new(1, 1, 1)
local PANEL = Color3.fromRGB(35, 40, 55)
local GREEN = Color3.fromRGB(80, 200, 120)
local GOLD = Color3.fromRGB(255, 210, 70)
local ORANGE = Color3.fromRGB(255, 150, 60)

local Hud = {}

local player = Players.LocalPlayer

local formatNumber = Balance.formatNumber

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

local shop = ShopGui.new(gui, toast)
local function setShopOpen(open: boolean)
	shop.setOpen(open)
end
Hud.setShopOpen = setShopOpen
local refreshShop = shop.refresh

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
			if shop.isOpen() then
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
