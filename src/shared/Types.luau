--!strict
-- Shapes of the data that travels between server and client.

export type SaveData = {
	version: number,
	coins: number,
	vacuumTier: number,
	bagTier: number,
	unlockedLevel: number, -- highest level you can walk into
	frontierCollected: number, -- balls vacuumed so far toward the unlocked level's goal
	bag: number, -- balls currently in the bag
	completed: boolean, -- true once the last level's pit is cleared
}

-- Sent server -> client on the PlayerState remote.
export type PlayerState = {
	coins: number,
	bag: number,
	bagCapacity: number,
	vacuumTier: number,
	bagTier: number,
	unlockedLevel: number,
	frontierCollected: number,
	completed: boolean,
	ackSeq: number, -- last Collect batch the server has processed
	heavenlyVacuum: boolean, -- owns the Heavenly Vacuum creator item
	infiniteBag: boolean, -- owns the Infinite Bag creator item
}

-- Sent server -> client on the LevelState remote. The client spawns
-- spawnCount balls with ids 1..spawnCount for this generation of the pit.
export type LevelState = {
	level: number,
	generation: number,
	spawnCount: number,
	refill: boolean, -- true: pour the balls in from the pipes
}

return {}
