--[[
	Prints a sample of the level and upgrade tables plus a rough time estimate
	per level. Run from the repo root with the Luau CLI
	(https://github.com/luau-lang/luau/releases):

	    luau tools/BalanceReport.luau          (sample of levels)
	    luau tools/BalanceReport.luau all      (every level)

	The estimate assumes you buy each upgrade as soon as its level opens it (see
	src/shared/Balance.luau) and walk at 16 studs/second.
]]

local Balance = require("../src/shared/Balance")
local Layout = require("../src/shared/Layout")

local WALK_SPEED = 16
local TRIP_OVERHEAD = 3 -- seconds per trip lost to turning, climbing in and out

local showAll = (...) == "all"
local SAMPLE = { [1] = true, [2] = true, [3] = true, [5] = true, [10] = true, [20] = true, [30] = true, [40] = true, [50] = true, [60] = true, [70] = true, [80] = true, [90] = true, [100] = true }

local function pad(text: any, width: number): string
	local s = tostring(text)
	return string.rep(" ", width - #s) .. s
end

local function row(...: string)
	print(table.concat({ ... }, " "))
end

local f = Balance.formatNumber
row(pad("level", 5), pad("balls", 6), pad("mult", 7), pad("payout", 8), pad("pit", 6), pad("vacuum (price)", 36), pad("bag cap", 8), pad("trips", 6), pad("time", 6), pad("spend", 7))
local total = 0
for _, level in Balance.Levels do
	local i = level.index
	-- Arriving at level i you own what level i - 1 unlocked.
	local owned = math.max(1, i - 1 + Balance.UPGRADE_LEAD)
	local vacuum = Balance.getVacuum(owned)
	local bag = Balance.getBag(owned)
	local segment = Layout.Segments[i]
	local trips = math.ceil(level.pitSize / bag.capacity)
	local suckTime = level.pitSize / vacuum.suckRate
	local oneWay = (segment.pitCenterX - segment.depositX) + 4
	local levelTime = suckTime + trips * (2 * oneWay / WALK_SPEED + TRIP_OVERHEAD)
	total += levelTime
	-- What level i unlocks (level 1 opens tiers 2 and 3).
	local spend = Balance.getVacuum(owned + 1).price + Balance.getBag(owned + 1).price
	if i == 1 then
		spend += Balance.getVacuum(2).price + Balance.getBag(2).price
	end
	if showAll or SAMPLE[i] then
		row(
			pad(i, 5),
			pad(level.pitSize, 6),
			pad(Balance.formatMultiplier(level.multiplier), 7),
			pad(f(level.clearPayout), 8),
			pad(segment.pitLength .. "x" .. segment.pitHalfWidth * 2, 6),
			pad(`{vacuum.name} {vacuum.suckRate}/s ({f(vacuum.price)})`, 36),
			pad(bag.capacity, 8),
			pad(trips, 6),
			pad(string.format("%.1fm", levelTime / 60), 6),
			pad(string.format("%.0f%%", spend / level.clearPayout * 100), 7)
		)
	end
end
print(string.format("\nTotal: about %.0f minutes (%.1f hours) to clear every pit once.", total / 60, total / 3600))
print(`World length: {Layout.WORLD_END_X} studs.`)
