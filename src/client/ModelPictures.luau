--!strict
-- ModelPictures: 3D pictures of the vacuum and bag models for the GUI
-- (shop cards, the side menu's creator item buttons).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Balance = require(ReplicatedStorage.Shared.Balance)
local VacuumModel = require(ReplicatedStorage.Shared.VacuumModel)

local ModelPictures = {}

local WHITE = Color3.new(1, 1, 1)

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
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

function ModelPictures.vacuum(parent: Instance, tier: number, gold: boolean?)
	local ok, tool = pcall(VacuumModel.build, tier, gold)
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
function ModelPictures.bag(parent: Instance, tier: number, color: Color3, gold: boolean?)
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
	local black = if gold then rgb(255, 196, 40) else rgb(22, 22, 26)
	local red = if gold then rgb(255, 236, 140) else rgb(215, 28, 40)
	local frame = if gold then Enum.Material.Foil else Enum.Material.SmoothPlastic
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
	local glass = part("Glass", size, Vector3.zero, if gold then rgb(255, 230, 160) else rgb(215, 228, 240), Enum.Material.Glass)
	glass.Transparency = 0.6
	local cap = Vector3.new(size.X + 0.1, 0.18, size.Z + 0.1)
	part("TopCap", cap, Vector3.new(0, size.Y / 2 + 0.06, 0), black, frame)
	part("Stripe", Vector3.new(cap.X + 0.02, 0.06, cap.Z + 0.02), Vector3.new(0, size.Y / 2 + 0.02, 0), red, frame)
	part("BottomCap", cap, Vector3.new(0, -size.Y / 2 - 0.06, 0), black, frame)
	for _, c in { Vector2.new(-1, -1), Vector2.new(-1, 1), Vector2.new(1, -1), Vector2.new(1, 1) } do
		part("Post", Vector3.new(0.09, size.Y, 0.09), Vector3.new(c.X * size.X / 2, 0, c.Y * size.Z / 2), black, frame)
	end
	local intake = part("Intake", Vector3.new(0.4, 0.3 * scale, 0.3 * scale), Vector3.new(size.X * 0.22, size.Y / 2 + 0.3, 0), red, frame)
	intake.Shape = Enum.PartType.Cylinder
	intake.CFrame = CFrame.new(intake.Position) * CFrame.Angles(0, 0, math.rad(90))
	-- Bigger bags sit a bit closer so the size difference shows but they fit.
	showModel(newViewport(parent), model, Vector3.new(0.55, 0.35, -1), 0.7 + 0.1 * (1 - progress))
end

return ModelPictures
