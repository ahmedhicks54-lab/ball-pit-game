--!strict
-- Server entry point. Builds the world, then starts saving and game rules.

local WorldBuilder = require(script.WorldBuilder)
local PlayerData = require(script.PlayerData)
local GameService = require(script.GameService)
local VacuumTool = require(script.VacuumTool)
local Passes = require(script.Passes)
local GoldenPit = require(script.GoldenPit)

WorldBuilder.build()
GameService.start() -- listens for loaded profiles, so start it before PlayerData
VacuumTool.start()
Passes.start() -- creator items (game passes)
GoldenPit.start() -- golden doors and the golden room
PlayerData.start()
