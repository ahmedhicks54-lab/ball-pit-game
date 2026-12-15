--!strict
-- Server entry point. Builds the world, then starts saving and game rules.

local WorldBuilder = require(script.WorldBuilder)
local PlayerData = require(script.PlayerData)
local GameService = require(script.GameService)
local VacuumTool = require(script.VacuumTool)

WorldBuilder.build()
GameService.start() -- listens for loaded profiles, so start it before PlayerData
VacuumTool.start()
PlayerData.start()
