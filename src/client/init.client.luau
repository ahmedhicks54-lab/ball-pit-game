--!strict
-- Client entry point. Starts every controller, then tells the server we're
-- listening so it can send our save and pits.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClientState = require(script.ClientState)
local BallManager = require(script.BallManager)
local WorldView = require(script.WorldView)
local VacuumController = require(script.VacuumController)
local Hud = require(script.Hud)
local VacuumVisuals = require(script.VacuumVisuals)

ClientState.start()
BallManager.start()
WorldView.start()
VacuumController.start()
VacuumVisuals.start()
Hud.start()

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ClientReady = Remotes:WaitForChild("ClientReady") :: RemoteEvent
ClientReady:FireServer()
