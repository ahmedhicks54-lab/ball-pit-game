--!strict
-- Boards: keeps a BoardView for every board in use and feeds them messages.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local BoardView = require(script.Parent.BoardView)
local ClientState = require(script.Parent.ClientState)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local BoardRemote = Remotes:WaitForChild("Board") :: RemoteEvent
local StateRemote = Remotes:WaitForChild("State") :: RemoteEvent

local WATCH_DISTANCE = 170 -- other boards only move when you're this close

local Boards = {}

Boards.own = nil :: BoardView.BoardView?
Boards.watching = false -- true while walking around; other boards rest while you play

-- Roblox copies every table that goes through a BindableEvent, so listeners
-- must read Boards.own instead of getting the view handed over.
local ownReady = Instance.new("BindableEvent")
Boards.OwnReady = ownReady.Event

local views: { [number]: BoardView.BoardView } = {}
local othersShown = false

-- Other players' boards are taken out of the picture while you play.
function Boards.showOthers(on: boolean)
	othersShown = on
	for _, view in views do
		if view ~= Boards.own then
			view:setShown(on)
		end
	end
end

local function canSee(view: BoardView.BoardView): boolean
	local camera = Workspace.CurrentCamera
	return Boards.watching and camera ~= nil and (camera.CFrame.Position - view.home.Position).Magnitude < WATCH_DISTANCE
end

local function onMessage(message: Types.BoardMessage)
	local slot = message.slot
	local view = views[slot]
	if message.kind == "leave" then
		if view and view ~= Boards.own then
			view:destroy()
			views[slot] = nil
		end
		return
	end
	local mine = message.userId == Players.LocalPlayer.UserId
	if not view then
		view = BoardView.new(slot, mine)
		views[slot] = view
		view:setShown(mine or othersShown)
	end
	if not mine then
		if message.kind == "shot" then
			view:spectate(message, canSee(view))
		else
			if view.volley then
				view:finish()
			end
			view:receive(message)
		end
		return
	end
	if message.state then
		ClientState.apply(message.state)
	end
	view:receive(message)
	if not Boards.own then
		Boards.own = view
		ownReady:Fire()
	end
end

function Boards.start()
	BoardRemote.OnClientEvent:Connect(onMessage)
	StateRemote.OnClientEvent:Connect(ClientState.apply)
	RunService.RenderStepped:Connect(function(dt)
		for _, view in views do
			if view == Boards.own or view.volley or canSee(view) then
				view:update(dt)
			end
		end
	end)
end

return Boards
