--!strict
--[[
	Layout: where the boards stand and where their pieces are. The boards form a
	circle around the plaza and face the middle; after the first 12, more
	circles form further out.

	A board's CFrame is its bottom-left corner turned so that, looking at the
	board from the front, X goes right, Y goes up and Z comes towards you.
	Positions called "units" are the Sim's board units; the rest are studs.
]]

local Sim = require("./Sim")

local Layout = {}

Layout.SCALE = 2 -- studs per board unit
Layout.RING_SIZE = 12
Layout.RING_RADIUS = 115
Layout.RING_GAP = 110
Layout.BASE_HEIGHT = 6 -- the bottom of the board above the floor
Layout.FLOOR_Y = 0
Layout.FIELD_Z = -5.4 -- how deep the tray is, in studs
Layout.DEEP_Z = -11.4 -- and while there are deep blocks on it

-- The ball tube: up the left side, round the corner, along the top to the
-- launcher (units).
Layout.TUBE_X = -1.6
Layout.TUBE_Y = Sim.LAUNCH_Y
Layout.TUBE_TURN = 1.5
Layout.BALL_GAP = 1.06 -- between balls waiting in the tube

-- Everything that must fit on screen (units).
Layout.LEFT, Layout.RIGHT = -2.5, 11.9
Layout.BOTTOM, Layout.TOP = -1.2, Sim.HEIGHT + 4.2

local S = Layout.SCALE
Layout.BOARD_WIDTH = Sim.WIDTH * S
Layout.BOARD_HEIGHT = Sim.HEIGHT * S

local FLAT = Sim.LAUNCH_X - (Layout.TUBE_X + Layout.TUBE_TURN)
local BEND = Layout.TUBE_TURN * math.pi / 2
Layout.TUBE_LENGTH = FLAT + BEND + (Layout.TUBE_Y - Layout.TUBE_TURN) - Sim.RADIUS

-- A place in the tube, this far back from the launcher (units).
function Layout.tubePoint(along: number): (number, number)
	if along <= FLAT then
		return Sim.LAUNCH_X - along, Layout.TUBE_Y
	elseif along <= FLAT + BEND then
		local angle = (along - FLAT) / Layout.TUBE_TURN
		return Layout.TUBE_X + Layout.TUBE_TURN * (1 - math.sin(angle)),
			Layout.TUBE_Y - Layout.TUBE_TURN * (1 - math.cos(angle))
	end
	return Layout.TUBE_X, Layout.TUBE_Y - Layout.TUBE_TURN - (along - FLAT - BEND)
end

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

-- Where the player stands, facing their board.
function Layout.standCFrame(slot: number): CFrame
	local board = Layout.slotCFrame(slot)
	return board * CFrame.new(Layout.BOARD_WIDTH / 2, -Layout.BASE_HEIGHT + 4, 14)
end

return Layout
