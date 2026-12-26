--!strict
-- Ui: small helpers so every button, card and window looks the same.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Sounds = require(ReplicatedStorage.Shared.Sounds)

local Ui = {}

Ui.FONT = Enum.Font.FredokaOne
Ui.WHITE = Color3.new(1, 1, 1)
Ui.INK = Color3.fromRGB(38, 26, 84)
Ui.PANEL = Color3.fromRGB(66, 50, 146)
Ui.CARD = Color3.fromRGB(92, 72, 186)
Ui.MUTED = Color3.fromRGB(196, 186, 236)
Ui.CORAL = Color3.fromRGB(255, 112, 104)
Ui.TEAL = Color3.fromRGB(48, 200, 184)
Ui.GOLD = Color3.fromRGB(255, 200, 80)
Ui.GREY = Color3.fromRGB(120, 108, 170)

type Props = { [string]: any }

function Ui.make(class: string, props: Props): any
	local object = Instance.new(class) :: any
	local parent = props.Parent
	for key, value in props do
		if key ~= "Parent" then
			object[key] = value
		end
	end
	object.Parent = parent
	return object
end

function Ui.corner(parent: Instance, radius: number)
	Ui.make("UICorner", { CornerRadius = UDim.new(0, radius), Parent = parent })
end

function Ui.frame(props: Props, radius: number?): Frame
	props.BorderSizePixel = 0
	local frame = Ui.make("Frame", props)
	if radius then
		Ui.corner(frame, radius)
	end
	return frame
end

function Ui.label(props: Props, size: number?): TextLabel
	local label = Ui.make("TextLabel", {
		BackgroundTransparency = 1,
		Font = Ui.FONT,
		TextColor3 = Ui.WHITE,
		TextSize = size or 18,
		TextWrapped = true,
	})
	for key, value in props do
		if key ~= "Parent" then
			label[key] = value
		end
	end
	label.Parent = props.Parent
	return label
end

-- A button that dips when pressed.
function Ui.button(props: Props, radius: number, onClick: () -> ()): TextButton
	local button = Ui.make("TextButton", {
		AutoButtonColor = true,
		BorderSizePixel = 0,
		Font = Ui.FONT,
		TextColor3 = Ui.WHITE,
		TextSize = 18,
		Text = "",
	})
	for key, value in props do
		if key ~= "Parent" then
			button[key] = value
		end
	end
	Ui.corner(button, radius)
	local scale = Ui.make("UIScale", { Parent = button })
	button.Activated:Connect(function()
		Sounds.play("Click")
		scale.Scale = 0.92
		TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		onClick()
	end)
	button.Parent = props.Parent
	return button
end

function Ui.pop(object: GuiObject, from: number)
	local scale = object:FindFirstChildOfClass("UIScale") or Ui.make("UIScale", { Parent = object })
	scale.Scale = from
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

return Ui
