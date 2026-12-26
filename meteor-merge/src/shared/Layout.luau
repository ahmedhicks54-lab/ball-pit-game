--!strict
--[[
	Layout: where the boards stand. They form a circle around the plaza and face
	the middle; after the first 12, more circles form further out.

	A board's CFrame is its bottom-left corner turned so that, looking at the
	board from the front, X goes right, Y goes up and Z comes towards you.
]]

local Sim = require("./Sim")

local Layout = {}

Layout.SCALE = 2 -- studs per board unit
Layout.RING_SIZE = 12
Layout.RING_RADIUS = 115
Layout.RING_GAP = 110
Layout.BASE_HEIGHT = 9 -- the board's drain above the floor
Layout.FLOOR_Y = 0

local S = Layout.SCALE
Layout.BOARD_WIDTH = Sim.WIDTH * S
Layout.BOARD_HEIGHT = Sim.HEIGHT * S
Layout.TUBE = 1.6 * S -- space for the tube on each side
Layout.RACK = 5.5 -- space for the ball rack on top
Layout.GUTTER = 3.5 -- space for the channel under the drain

function Layout.slotCFrame(slot: number): CFrame
	local index = slot - 1
	local ring = 0
	local size = Layout.RING_SIZE
	while index >= size do
		index -= size
		ring += 1
		size += Layout.RING_SIZE
	end
	local angle = index / size * math.pi * 2 + ring * 0.13
	local radius = Layout.RING_RADIUS + ring * Layout.RING_GAP
	local position = Vector3.new(math.sin(angle) * radius, Layout.FLOOR_Y + Layout.BASE_HEIGHT, math.cos(angle) * radius)
	local middle = CFrame.lookAt(position, position + Vector3.new(position.X, 0, position.Z))
	return middle * CFrame.new(-Layout.BOARD_WIDTH / 2, 0, 0)
end

-- Board coordinates to a place in the world. z is studs towards the viewer.
function Layout.toWorld(board: CFrame, x: number, y: number, z: number): Vector3
	return board * Vector3.new(x * S, y * S, z)
end

-- Where the player stands, facing their board.
function Layout.standCFrame(slot: number): CFrame
	local board = Layout.slotCFrame(slot)
	return board * CFrame.new(Layout.BOARD_WIDTH / 2, -Layout.BASE_HEIGHT + 4, 14)
end

return Layout
