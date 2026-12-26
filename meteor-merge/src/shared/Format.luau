--!strict
-- Format: short names for huge numbers, like 65K or 1.2Qa.

local Format = {}

local NAMES = {
	"K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc",
	"UDc", "DDc", "TDc", "QaDc", "QiDc", "SxDc", "SpDc", "OcDc", "NoDc", "Vg",
}

-- whole = true leaves out the decimals (used on balls and rocks).
function Format.short(n: number, whole: boolean?): string
	if n < 1000 then
		return tostring(math.floor(n))
	end
	local group = math.floor(math.log10(n) / 3 + 1e-9)
	local lead = n / 1000 ^ group
	if lead >= 1000 then
		group += 1
		lead /= 1000
	elseif lead < 1 then
		group -= 1
		lead *= 1000
	end
	local name = NAMES[group]
	if not name then
		-- After the named ones: aa, ab, ac, ...
		local index = group - #NAMES - 1
		name = string.char(97 + index // 26 % 26) .. string.char(97 + index % 26)
	end
	if whole or lead >= 100 then
		return string.format("%d%s", math.floor(lead), name)
	end
	return string.format("%.1f%s", math.floor(lead * 10) / 10, name)
end

-- Scores: every digit with commas while they fit, then the short name.
function Format.long(n: number): string
	if n >= 1e7 then
		return Format.short(n)
	end
	local text = string.format("%d", math.floor(n))
	repeat
		local changed
		text, changed = string.gsub(text, "^(%d+)(%d%d%d)", "%1,%2")
	until changed == 0
	return text
end

-- Block health: exact up to 9999.
function Format.health(n: number): string
	return if n < 10000 then tostring(math.floor(n)) else Format.short(n, true)
end

function Format.ball(level: number): string
	return Format.short(2 ^ level, true)
end

function Format.time(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

return Format
