--!strict
-- Skins: looks for your balls. They come out of the star vault (never sold for Robux).
-- hue/spread: which part of the rainbow the ball numbers run through.

export type Skin = {
	id: string,
	name: string,
	rarity: string,
	weight: number,
	material: Enum.Material,
	hue: number,
	spread: number,
	saturation: number,
	brightness: number,
	reflect: number,
}

local Skins = {}

Skins.DEFAULT = "gumball"

local function skin(
	id: string, name: string, rarity: string, weight: number, material: Enum.Material,
	hue: number, spread: number, saturation: number, brightness: number, reflect: number
): Skin
	return {
		id = id, name = name, rarity = rarity, weight = weight, material = material,
		hue = hue, spread = spread, saturation = saturation, brightness = brightness, reflect = reflect,
	}
end

Skins.List = {
	skin("gumball", "Gumball", "Starter", 0, Enum.Material.SmoothPlastic, 0, 1, 0.75, 1, 0.08),
	skin("pastel", "Pastel", "Common", 30, Enum.Material.SmoothPlastic, 0, 1, 0.38, 1, 0),
	skin("ocean", "Deep Sea", "Common", 30, Enum.Material.SmoothPlastic, 0.45, 0.2, 0.8, 0.95, 0.15),
	skin("ember", "Ember", "Common", 30, Enum.Material.SmoothPlastic, 0.95, 0.18, 0.85, 1, 0.05),
	skin("forest", "Forest", "Common", 30, Enum.Material.Grass, 0.2, 0.25, 0.7, 0.85, 0),
	skin("glass", "Marble", "Rare", 12, Enum.Material.Glass, 0, 1, 0.6, 1, 0.3),
	skin("ice", "Frost", "Rare", 12, Enum.Material.Ice, 0.5, 0.15, 0.45, 1, 0.1),
	skin("metal", "Chrome", "Rare", 12, Enum.Material.Metal, 0, 1, 0.5, 1, 0.45),
	skin("neon", "Neon", "Epic", 4, Enum.Material.Neon, 0, 1, 0.7, 0.95, 0),
	skin("candy", "Bubblegum", "Epic", 4, Enum.Material.Neon, 0.8, 0.2, 0.5, 1, 0),
	skin("magma", "Magma", "Legendary", 1.2, Enum.Material.CrackedLava, 0.98, 0.12, 0.95, 1, 0),
	skin("gold", "Solid Gold", "Legendary", 1.2, Enum.Material.Foil, 0.1, 0.06, 0.8, 1, 0.1),
} :: { Skin }

Skins.ById = {} :: { [string]: Skin }
for _, entry in Skins.List do
	Skins.ById[entry.id] = entry
end

Skins.RarityColors = {
	Starter = Color3.fromRGB(190, 190, 205),
	Common = Color3.fromRGB(120, 215, 140),
	Rare = Color3.fromRGB(90, 175, 255),
	Epic = Color3.fromRGB(200, 120, 255),
	Legendary = Color3.fromRGB(255, 190, 60),
} :: { [string]: Color3 }

-- The colour of a ball showing 2^level.
function Skins.color(entry: Skin, level: number): Color3
	local step = (level * 5 % 12) / 12 -- neighbours look clearly different
	return Color3.fromHSV((entry.hue + step * entry.spread) % 1, entry.saturation, entry.brightness)
end

function Skins.roll(random: number): Skin
	local total = 0
	for _, entry in Skins.List do
		total += entry.weight
	end
	local at = random * total
	for _, entry in Skins.List do
		at -= entry.weight
		if entry.weight > 0 and at <= 0 then
			return entry
		end
	end
	return Skins.List[2]
end

return Skins
