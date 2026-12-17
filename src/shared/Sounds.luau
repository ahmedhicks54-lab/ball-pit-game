--!strict
--[[
	Sounds: the one place to plug in sound effects.

	Every sound the game can play is listed in Sounds.Ids below with an empty
	id. While an id is empty, that sound is simply skipped, so the game works
	without any sounds.

	To add a sound:
	  1. Upload the audio file to Roblox (Studio: View > Asset Manager >
	     Bulk Import, or the Creator Hub). Or pick a free sound from the
	     Creator Store.
	  2. Copy its asset id (the number).
	  3. Paste it below, e.g.  Deposit = "rbxassetid://1234567890",
	     A plain number string like "1234567890" also works.

	See sounds/README.md for what each sound should sound like.
]]

local SoundService = game:GetService("SoundService")

local Sounds = {}

Sounds.Ids = {
	VacuumLoop = "9120361051", -- looping vacuum motor hum, plays while you hold the vacuum
	BallPop = "9119669074", -- short soft "pop"/"thwip" when a ball is sucked in
	BagFull = "9113537815", -- gentle "nope"/thud when the bag is full
	Deposit = "9113728625", -- coins/cash register when you empty the bag on a deposit pad
	Purchase = "9117886786", -- happy "ka-ching"/upgrade chime when you buy something
	UIClick = "9119717523", -- soft click for shop buttons
	WallOpen = "9120769331", -- glass sliding/whoosh when a red wall opens
	LevelComplete = "9120974378", -- short celebration jingle when a pit is cleared
	Refill = "9114185827", -- rumbling pipe/pouring balls when a pit refills
	Music = "9046863253", -- calm background music loop (optional)
}

Sounds.Volumes = {
	VacuumLoop = 0.35,
	BallPop = 0.4,
	BagFull = 0.5,
	Deposit = 0.6,
	Purchase = 0.6,
	UIClick = 0.4,
	WallOpen = 0.7,
	LevelComplete = 0.7,
	Refill = 0.6,
	Music = 0.25,
}

export type SoundName =
	"VacuumLoop"
	| "BallPop"
	| "BagFull"
	| "Deposit"
	| "Purchase"
	| "UIClick"
	| "WallOpen"
	| "LevelComplete"
	| "Refill"
	| "Music"

local templates: { [string]: Sound } = {}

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
	local template = getTemplate(name)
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
	return sound
end

return Sounds
