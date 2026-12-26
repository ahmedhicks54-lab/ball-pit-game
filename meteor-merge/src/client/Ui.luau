--!strict
--[[
	Ui: the look of every button, card and window: chunky, with a thick outline,
	a darker lower edge and a shine on top.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Sounds = require(ReplicatedStorage.Shared.Sounds)
local Icons = require(script.Parent.Icons)

local Ui = {}

Ui.FONT = Enum.Font.FredokaOne
Ui.WHITE = Color3.new(1, 1, 1)
Ui.INK = Color3.fromRGB(48, 24, 88)
Ui.CREAM = Color3.fromRGB(255, 244, 224)
Ui.SAND = Color3.fromRGB(240, 214, 190)
Ui.PANEL = Color3.fromRGB(122, 78, 214)
Ui.CARD = Color3.fromRGB(255, 236, 214)
Ui.BROWN = Color3.fromRGB(92, 52, 110) -- text on light cards
Ui.CORAL = Color3.fromRGB(255, 104, 92)
Ui.MINT = Color3.fromRGB(46, 204, 160)
Ui.GREEN = Color3.fromRGB(92, 208, 74)
Ui.GOLD = Color3.fromRGB(255, 196, 52)
Ui.VIOLET = Color3.fromRGB(168, 84, 246)
Ui.GREY = Color3.fromRGB(158, 148, 180)

type Props = { [string]: any }

function Ui.make(class: string, props: Props): any
	local object = Instance.new(class) :: any
	for key, value in props do
		if key ~= "Parent" then
			object[key] = value
		end
	end
	object.Parent = props.Parent
	return object
end

function Ui.corner(parent: Instance, radius: number)
	Ui.make("UICorner", { CornerRadius = UDim.new(0, radius), Parent = parent })
end

function Ui.outline(parent: Instance, color: Color3, thickness: number): UIStroke
	return Ui.make("UIStroke", {
		Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = parent,
	})
end

function Ui.shade(parent: Instance, top: Color3, bottom: Color3)
	Ui.make("UIGradient", { Color = ColorSequence.new(top, bottom), Rotation = 90, Parent = parent })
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

-- Text with a thick dark edge, readable on anything.
function Ui.bold(props: Props, size: number, edge: number?): TextLabel
	local label = Ui.label(props, size)
	Ui.make("UIStroke", { Color = Ui.INK, Thickness = edge or 2.5, Parent = label })
	return label
end

export type Button = {
	root: TextButton,
	face: Frame,
	label: TextLabel,
	paint: (Color3) -> (),
}

local EDGE = 6 -- how far the darker lower edge sticks out

-- A thick button: outline, darker lower edge, shaded face, shine, and it goes
-- down when pressed. Put more things on it with button.face as the parent.
function Ui.button(props: Props, color: Color3, radius: number, onClick: () -> ()): Button
	local text, textSize = props.Text, props.TextSize
	props.Text, props.TextSize = nil, nil
	local root = Ui.make("TextButton", { AutoButtonColor = false, BorderSizePixel = 0, Text = "" })
	for key, value in props do
		if key ~= "Parent" then
			root[key] = value
		end
	end
	Ui.corner(root, radius)
	Ui.outline(root, Ui.WHITE, 3)
	local face = Ui.frame({ Size = UDim2.new(1, 0, 1, -EDGE), Parent = root }, radius)
	Ui.shade(face, Ui.WHITE, Color3.fromRGB(222, 214, 236))
	Ui.frame({
		Size = UDim2.new(1, -14, 0.34, 0), Position = UDim2.fromOffset(7, 4),
		BackgroundColor3 = Ui.WHITE, BackgroundTransparency = 0.72, Parent = face,
	}, math.max(4, radius - 5))
	local label = Ui.bold({ Size = UDim2.fromScale(1, 1), Text = text or "", ZIndex = 3, TextWrapped = false, Parent = face }, textSize or 20, 2)

	local function paint(newColor: Color3)
		face.BackgroundColor3 = newColor
		root.BackgroundColor3 = newColor:Lerp(Ui.INK, 0.45)
	end
	paint(color)

	local function press(down: boolean)
		TweenService:Create(face, TweenInfo.new(0.08), {
			Position = UDim2.fromOffset(0, if down then EDGE - 1 else 0),
		}):Play()
	end
	root.MouseButton1Down:Connect(function()
		press(true)
	end)
	root.MouseButton1Up:Connect(function()
		press(false)
	end)
	root.MouseLeave:Connect(function()
		press(false)
	end)
	root.Activated:Connect(function()
		press(false)
		Sounds.play("Click")
		Ui.pop(root, 0.92)
		onClick()
	end)
	root.Parent = props.Parent
	return { root = root, face = face, label = label, paint = paint }
end

-- A progress bar with an outline and a shine.
export type Bar = { root: Frame, fill: Frame, label: TextLabel, set: (share: number, text: string) -> () }

function Ui.bar(props: Props, color: Color3): Bar
	props.BackgroundColor3 = Ui.BROWN
	local root = Ui.frame(props, 9)
	Ui.outline(root, Ui.INK, 2)
	local fill = Ui.frame({ Size = UDim2.fromScale(0, 1), BackgroundColor3 = color, Parent = root }, 9)
	Ui.shade(fill, Ui.WHITE, Color3.fromRGB(205, 205, 205))
	local label = Ui.bold({ Size = UDim2.fromScale(1, 1), ZIndex = 2, TextWrapped = false, Text = "", Parent = root }, 14, 1.5)
	return {
		root = root,
		fill = fill,
		label = label,
		set = function(share: number, text: string)
			share = math.clamp(share, 0, 1)
			fill.Visible = share > 0
			fill.Size = UDim2.fromScale(math.max(share, 0.08), 1)
			label.Text = text
		end,
	}
end

function Ui.icon(name: string, position: UDim2, size: UDim2, parent: Instance): ViewportFrame
	local view = Icons.make(name, position, size, parent)
	view.ZIndex = 2
	return view
end

-- Grows an object back to full size from this scale.
function Ui.pop(object: GuiObject, from: number)
	local scale = object:FindFirstChildOfClass("UIScale") or Ui.make("UIScale", { Parent = object })
	scale.Scale = from
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

function Ui.clear(parent: Instance)
	for _, child in parent:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

return Ui
