--!strict
-- Types: the shapes of data that get saved and sent between server and client.

local Sim = require("./Sim")
local Board = require("./Board")

export type Counts = { [string]: number }

export type SaveData = {
	version: number,
	items: Counts,
	board: Board.Board?,
	best: number, -- best score in one run
	bestRow: number,
	top: number, -- highest ball level ever
	runs: number,
	shards: number, -- towards the next vault
	counts: Counts, -- everything ever done: shots, merges, chests, used, broken
	day: number, -- which day the daily tasks below belong to
	dayCounts: Counts,
	dayDone: { [string]: boolean }, -- tasks already collected
	dayGifts: number, -- gifts opened on the track
	goals: Counts, -- achievement steps already collected
	strongBalls: number, -- bought balls that still have to be handed over
	revives: number, -- bought revives that were not used yet
	skins: { [string]: boolean },
	skin: string,
	lastSeen: number,
	gifted: boolean, -- got the starting power-ups
	receipts: { string }, -- Robux purchases already handed over
}

-- What your own client gets about you.
export type PlayerState = {
	items: Counts,
	best: number,
	bestRow: number,
	top: number,
	shards: number,
	revives: number,
	counts: Counts,
	dayCounts: Counts,
	dayDone: { [string]: boolean },
	dayGifts: number,
	dayEnds: number, -- os.time when new tasks come
	goals: Counts,
	skins: { [string]: boolean },
	skin: string,
	vip: boolean,
}

-- Everything needed to draw a board and to work out its next shot.
export type Snapshot = {
	row: number,
	turn: number,
	balls: { number },
	rocks: { Sim.Rock },
	marks: { Board.Mark },
	seed: number,
	score: number,
	over: boolean,
	ring: number,
	bomb: number,
	event: number, -- shots left in the 3D event
	drop: number,
	prize: number,
	skin: string,
	gold: boolean, -- VIP: golden launcher
}

-- What a shot, power-up or purchase gave you.
export type Loot = {
	items: Counts,
	shards: number,
	vault: boolean, -- five shards came together
	skin: string?,
}

export type BoardMessage = {
	kind: string, -- "set", "shot" or "leave"
	slot: number,
	userId: number,
	board: Snapshot?, -- the board after this message
	aim: number?, -- shot
	phase: number?, -- shot: where the giant stars were in their swing
	line: { number }?, -- shot: the tube before its balls merged
	steps: { number }?, -- shot: each merge in the tube, see Sim.mergeLine
	fx: string?, -- set: which power-up was used, or "run" for a new run
	-- only sent to the board's owner:
	state: PlayerState?,
	loot: Loot?,
	cleared: boolean?,
	deep: boolean?,
}

return {}
