--!strict
-- Types: the shapes of data that get saved and sent between server and client.

local Sim = require("./Sim")
local Board = require("./Board")

export type SaveData = {
	version: number,
	coins: number,
	stars: number,
	up: { [string]: number },
	perks: { [string]: number },
	items: { [string]: number },
	board: Board.Board?,
	best: number, -- best wave ever
	top: number, -- highest ball level ever
	merges: number,
	runs: number,
	skins: { [string]: boolean },
	skin: string,
	dailyDay: number, -- how many rewards claimed in a row
	dailyLast: number, -- the day number of the last claim
	lastSeen: number,
	gifted: boolean, -- got the starting power-ups
	receipts: { string }, -- Robux purchases already handed over
}

-- What your own client gets about you.
export type PlayerState = {
	coins: number,
	stars: number,
	up: { [string]: number },
	perks: { [string]: number },
	items: { [string]: number },
	best: number,
	top: number,
	runs: number,
	skins: { [string]: boolean },
	skin: string,
	dailyDay: number,
	dailyReady: boolean,
	doubleCoins: boolean,
	hyperSpeed: boolean,
	friends: number,
	starsNow: number, -- what ending the run would pay
}

-- Everything needed to draw a board and to work out its next shot.
export type Snapshot = {
	wave: number,
	turn: number,
	balls: { number },
	rocks: { Sim.Rock },
	seed: number,
	charge: number,
	score: number,
	over: boolean,
	ring: number,
	meter: number,
	meterMax: number,
	bounces: number,
	blast: number,
	drop: number,
	nova: boolean,
	skin: string,
}

export type Loot = { coins: number, items: { [string]: number }, skin: string? }

export type BoardMessage = {
	kind: string, -- "set", "shot" or "leave"
	slot: number,
	userId: number,
	name: string,
	board: Snapshot?, -- the board after this message
	aim: number?, -- shot
	speed: number?, -- shot
	fx: string?, -- set: which power-up was used, or "run" for a new run
	-- only sent to the board's owner:
	state: PlayerState?,
	loot: Loot?,
	cleared: boolean?,
	line: { number }?, -- shot: the rack before its balls merged
	steps: { number }?, -- shot: each merge in the rack, see Sim.mergeLine
	bigBall: number?, -- made a bigger ball than ever this run
}

return {}
