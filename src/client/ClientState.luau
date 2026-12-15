--!strict
-- ClientState: the latest PlayerState from the server, plus the Collect
-- batches we've sent that the server hasn't answered yet (so the bag display
-- and "bag full" check react instantly).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local PlayerStateRemote = Remotes:WaitForChild("PlayerState") :: RemoteEvent

local ClientState = {}

ClientState.state = nil :: Types.PlayerState?

local changedEvent = Instance.new("BindableEvent")
-- Fires (newState, oldState?) whenever the server sends a new state.
ClientState.Changed = changedEvent.Event

local pending: { [number]: number } = {} -- seq -> ball count
local nextSeq = 1

function ClientState.pendingCount(): number
	local total = 0
	for _, count in pending do
		total += count
	end
	return total
end

-- Bag fill including balls we've vacuumed but the server hasn't confirmed.
function ClientState.predictedBag(): number
	local state = ClientState.state
	if not state then
		return 0
	end
	return state.bag + ClientState.pendingCount()
end

function ClientState.addPending(count: number): number
	local seq = nextSeq
	nextSeq += 1
	pending[seq] = count
	return seq
end

function ClientState.start()
	PlayerStateRemote.OnClientEvent:Connect(function(newState: Types.PlayerState)
		for seq in pending do
			if seq <= newState.ackSeq then
				pending[seq] = nil
			end
		end
		local old = ClientState.state
		ClientState.state = newState
		changedEvent:Fire(newState, old)
	end)
end

return ClientState
