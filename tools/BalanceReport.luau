--[[
	Prints the level and upgrade tables plus a rough time estimate per level.
	Run from the repo root with the Luau CLI (https://github.com/luau-lang/luau/releases):

	    luau tools/BalanceReport.luau

	The estimate assumes you buy the upgrades meant for each level (see
	src/shared/Balance.luau) and walk at 16 studs/second.
]]

local Balance = require("../src/shared/Balance")
local Layout = require("../src/shared/Layout")

local WALK_SPEED = 16
local TRIP_OVERHEAD = 3 -- seconds per trip lost to turning, jumping in/out

local function pad(text: any, width: number): string
	local s = tostring(text)
	return string.rep(" ", width - #s) .. s
end

local function row(...: string)
	print(table.concat({ ... }, " "))
end

print("LEVELS")
print("level  pit  multiplier  clear payout  pit size")
for _, level in Balance.Levels do
	local segment = Layout.Segments[level.index]
	row(pad(level.index, 5), pad(level.pitSize, 5), pad("x" .. level.multiplier, 10), pad(level.clearPayout, 12), pad(segment.pitLength .. "x" .. segment.pitHalfWidth * 2, 9))
end

print("\nVACUUMS")
print("tier  name             price  meant for level  balls/s  range")
for _, v in Balance.Vacuums do
	row(pad(v.tier, 4), pad(v.name, 16), pad(v.price, 6), pad(v.boughtInLevel or "-", 15), pad(v.suckRate, 8), pad(v.range, 6))
end

print("\nBAGS")
print("tier  name               price  meant for level  capacity")
for _, b in Balance.Bags do
	row(pad(b.tier, 4), pad(b.name, 18), pad(b.price, 6), pad(b.boughtInLevel or "-", 15), pad(b.capacity, 9))
end

print("\nESTIMATED FIRST CLEAR OF EACH LEVEL (playing with the gear you have when you arrive)")
print("level  vacuum  bag cap  trips  suck time  walk time  total   upgrades cost / payout")
local total = 0
for _, level in Balance.Levels do
	local i = level.index
	local vacuum = Balance.getVacuum(i) -- tier i when arriving at level i
	local bag = Balance.getBag(2 * i - 1) -- tiers 2i-2 and 2i-1 bought before level i
	local segment = Layout.Segments[i]
	local trips = math.ceil(level.pitSize / bag.capacity)
	local suckTime = level.pitSize / vacuum.suckRate
	-- Average walk: from the middle of the pit to the deposit pad and back.
	local oneWay = (segment.pitCenterX - segment.depositX) + 4
	local walkTime = trips * (2 * oneWay / WALK_SPEED + TRIP_OVERHEAD)
	local levelTime = suckTime + walkTime
	total += levelTime
	local spend = 0
	for _, v in Balance.Vacuums do
		if v.boughtInLevel == i then
			spend += v.price
		end
	end
	for _, b in Balance.Bags do
		if b.boughtInLevel == i then
			spend += b.price
		end
	end
	row(
		pad(i, 5),
		pad(vacuum.tier, 6),
		pad(bag.capacity, 8),
		pad(trips, 6),
		pad(string.format("%.0fs", suckTime), 10),
		pad(string.format("%.0fs", walkTime), 10),
		pad(string.format("%.1fm", levelTime / 60), 6),
		pad(string.format("%d / %d (%.0f%%)", spend, level.clearPayout, spend / level.clearPayout * 100), 24)
	)
end
print(string.format("\nTotal: about %.0f minutes to clear every pit once.", total / 60))
