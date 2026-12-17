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
row(pad("level", 5), pad("goal", 8), pad("mult", 7), pad("vacuum (price)", 40), pad("boost", 7), pad("bag cap", 8), pad("bag price", 10), pad("time", 6))
local total = 0
for i = 1, Balance.LEVEL_COUNT do
	local level = Balance.Levels[i]
	-- While at level i you own about tier i + 1 of each.
	local owned = math.min(Balance.UPGRADE_COUNT, i + 1)
	local vacuum = Balance.getVacuum(owned)
	local bag = Balance.getBag(owned)
	local thr = bag.capacity / (bag.capacity / vacuum.suckRate + Balance.TRIP_SECONDS)
	local levelTime = level.goal / thr
	total += levelTime
	if showAll or SAMPLE[i] then
		row(
			pad(i, 5),
			pad(f(level.goal), 8),
			pad(Balance.formatMultiplier(level.multiplier), 7),
			pad(`{vacuum.name} {vacuum.suckRate}/s ({f(vacuum.price)})`, 40),
			pad(Balance.formatMultiplier(vacuum.coinBoost), 7),
			pad(f(bag.capacity), 8),
			pad(f(bag.price), 10),
			pad(string.format("%.1fm", levelTime / 60), 6)
		)
	end
end
print(string.format("\nTotal: about %.1f hours to open every level.", total / 3600))
