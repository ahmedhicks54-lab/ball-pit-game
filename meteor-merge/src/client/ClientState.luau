--!strict
-- ClientState: what the server last told us about our own player.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)

local ClientState = {}

ClientState.state = nil :: Types.PlayerState?
-- Coins we already earned but whose rocks haven't broken on screen yet.
ClientState.held = 0

local changed = Instance.new("BindableEvent")
ClientState.Changed = changed.Event

function ClientState.apply(state: Types.PlayerState, held: number?)
	ClientState.state = state
	if held then
		ClientState.held = held
	end
	changed:Fire()
end

function ClientState.release(share: number)
	if ClientState.held > 0 then
		ClientState.held = if share >= 1 then 0 else ClientState.held * (1 - share)
		changed:Fire()
	end
end

-- The coins to show and to compare prices with.
function ClientState.coins(): number
	local state = ClientState.state
	return if state then math.max(0, state.coins - ClientState.held) else 0
end

return ClientState
