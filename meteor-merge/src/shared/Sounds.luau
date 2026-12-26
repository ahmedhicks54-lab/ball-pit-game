--!strict
--[[
	Sounds: every sound in the game, all free Roblox Creator Store sounds.
	To change one, paste another sound's asset id here. An empty id is skipped.
]]

local SoundService = game:GetService("SoundService")

local Sounds = {}

Sounds.Ids = {
	Hit = "9119669074", -- ball against rock; the pitch climbs with your combo
	Fuse = "9119669074",
	Break = "9119717523",
	Chest = "9113728625",
	Item = "9120769331",
	Buy = "9117886786",
	Click = "9119717523",
	Clear = "9120974378",
	Over = "9113537815",
	Boss = "9114185827",
	Music = "9046863253",
}

Sounds.Volumes = {
	Hit = 0.22,
	Fuse = 0.55,
	Break = 0.35,
	Chest = 0.6,
	Item = 0.7,
	Buy = 0.6,
	Click = 0.4,
	Clear = 0.7,
	Over = 0.7,
	Boss = 0.6,
	Music = 0.2,
}

export type SoundName =
	"Hit" | "Fuse" | "Break" | "Chest" | "Item" | "Buy" | "Click" | "Clear" | "Over" | "Boss" | "Music"


Sounds.effects = true -- switched off in the settings window

local templates: { [string]: Sound } = {}
local loops: { Sound } = {}

local function toAssetId(raw: string): string?
	if raw == "" then
		return nil
	end
	if string.match(raw, "^%d+$") then
		return "rbxassetid://" .. raw
	end
	return raw
end

local function getTemplate(name: SoundName): Sound?
	local existing = templates[name]
	if existing then
		return existing
	end
	local id = toAssetId((Sounds.Ids :: any)[name])
	if not id then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.Volume = (Sounds.Volumes :: any)[name] or 0.5
	sound.Parent = SoundService
	templates[name] = sound
	return sound
end

-- Plays a one-shot sound for the local player (client only). Overlapping
-- plays are fine. Does nothing if the sound has no id yet.
function Sounds.play(name: SoundName, pitch: number?)
	local template = if Sounds.effects then getTemplate(name) else nil
	if not template then
		return
	end
	template.PlaybackSpeed = pitch or 1
	SoundService:PlayLocalSound(template)
end

-- Starts a looping sound and returns it, so you can :Stop() it later.
-- Returns nil if the sound has no id yet.
function Sounds.loop(name: SoundName): Sound?
	local template = getTemplate(name)
	if not template then
		return nil
	end
	local sound = template:Clone()
	sound.Looped = true
	sound.Parent = SoundService
	sound:Play()
	table.insert(loops, sound)
	return sound
end

function Sounds.setMusic(on: boolean)
	for _, sound in loops do
		sound.Playing = on
	end
end

return Sounds
