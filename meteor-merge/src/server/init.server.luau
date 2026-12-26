--!strict
-- Server entry point. Builds the world, then starts the game and saving.

local WorldBuilder = require(script.WorldBuilder)
local PlayerData = require(script.PlayerData)
local GameService = require(script.GameService)
local Shop = require(script.Shop)
local Leaderboards = require(script.Leaderboards)

WorldBuilder.build()
Shop.start() -- the pass and Robux purchases
GameService.start() -- listens for loaded saves, so start it before PlayerData
Leaderboards.start()
PlayerData.start()
