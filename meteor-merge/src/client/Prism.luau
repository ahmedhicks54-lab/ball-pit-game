--!strict
--[[
	Prism: builds solid shapes from an outline, using Roblox's own parts. Any
	flat shape can be cut into triangles, and any triangle is two wedges, so
	stars and pentagons need no uploaded meshes.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shapes = require(ReplicatedStorage.Shared.Shapes)

local Prism = {}

-- A part, and where it sits compared to the middle of the shape.
export type Piece = { part: BasePart, offset: CFrame, color: Color3 }

function Prism.part(class: string, size: Vector3, color: Color3, material: Enum.Material?): BasePart
	local p = Instance.new(class) :: BasePart
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	return p
end

function Prism.cylinder(diameter: number, depth: number, color: Color3, material: Enum.Material?): BasePart
	local p = Prism.part("Part", Vector3.new(depth, diameter, diameter), color, material) :: Part
	p.Shape = Enum.PartType.Cylinder
	return p
end

function Prism.ball(diameter: number, color: Color3, material: Enum.Material?): BasePart
	local p = Prism.part("Part", Vector3.one * diameter, color, material) :: Part
	p.Shape = Enum.PartType.Ball
	return p
end

-- Turns a cylinder so its flat side faces the viewer.
Prism.FACING = CFrame.Angles(0, math.pi / 2, 0)

local function triangle(a: Vector3, b: Vector3, c: Vector3, depth: number, color: Color3, material: Enum.Material?, add: (Piece) -> ())
	-- Make bc the longest side; the line from a then splits it in two right angles.
	local ab, bc, ca = (b - a).Magnitude, (c - b).Magnitude, (a - c).Magnitude
	if ab >= bc and ab >= ca then
		a, b, c = c, a, b
	elseif ca >= bc and ca >= ab then
		a, b, c = b, c, a
	end
	local along = (c - b).Unit
	local foot = (a - b):Dot(along)
	local up = (a - b) - along * foot
	local height = up.Magnitude
	if height < 0.02 then
		return
	end
	up = up.Unit
	local widths = { foot, (c - b).Magnitude - foot }
	for i, corner in { b, c } do
		if widths[i] > 0.02 then
			-- A wedge is tall at its back (+Z) and falls away to the front.
			local back = if i == 1 then along else -along
			local part = Prism.part("WedgePart", Vector3.new(depth, height, widths[i]), color, material)
			add({ part = part, offset = CFrame.fromMatrix((a + corner) / 2, up:Cross(back), up, back), color = color })
		end
	end
end

-- A flat shape of this depth (studs). z moves its middle towards the viewer.
function Prism.build(
	points: Shapes.Outline, scale: number, depth: number, z: number, color: Color3, material: Enum.Material?, add: (Piece) -> ()
)
	local count = #points
	local function at(i: number): Vector3
		local p = points[(i - 1) % count + 1]
		return Vector3.new(p.x * scale, p.y * scale, z)
	end
	if count == 4 then
		-- Upright or turned rectangles are a single part.
		local a, b, d = at(1), at(2), at(4)
		local right, up = b - a, d - a
		if math.abs(right:Dot(up)) < 0.01 and (at(3) - (b + up)).Magnitude < 0.01 then
			local part = Prism.part("Part", Vector3.new(right.Magnitude, up.Magnitude, depth), color, material)
			add({ part = part, offset = CFrame.fromMatrix((b + d) / 2, right.Unit, up.Unit, Vector3.new(0, 0, 1)), color = color })
			return
		end
	end
	if count >= 7 and count ~= 12 then
		-- Stars and boulders fan out from the middle
		for i = 1, count do
			triangle(Vector3.new(0, 0, z), at(i), at(i + 1), depth, color, material, add)
		end
		return
	end
	for i = 2, count - 1 do
		triangle(at(1), at(i), at(i + 1), depth, color, material, add)
	end
end

return Prism
