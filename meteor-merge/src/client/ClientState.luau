--!strict
-- ClientState: what the server last told us about our own player.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local Rules = require(Shared.Rules)
local Types = require(Shared.Types)

local ClientState = {}

ClientState.state = nil :: Types.PlayerState?

local changed = Instance.new("BindableEvent")
ClientState.Changed = changed.Event

function ClientState.apply(state: Types.PlayerState)
	ClientState.state = state
	changed:Fire()
end

-- How far an achievement is.
function ClientState.reached(goal: Rules.Goal): number
	local state = ClientState.state :: Types.PlayerState
	return if goal.id == "score" then state.best
		elseif goal.id == "top" then 2 ^ state.top
		elseif goal.id == "row" then state.bestRow
		else state.counts[goal.id]
end

-- How many daily tasks and achievements are waiting to be collected.
function ClientState.waiting(): number
	local state = ClientState.state
	if not state then
		return 0
	end
	local count = 0
	for _, entry in Rules.Tasks do
		if not state.dayDone[entry.id] and state.dayCounts[entry.count] >= entry.goal then
			count += 1
		end
	end
	for _, goal in Rules.Goals do
		if ClientState.reached(goal) >= Rules.goalAt(goal, state.goals[goal.id]) then
			count += 1
		end
	end
	return count
end

return ClientState
