--!strict
-- Client entry point. Starts everything, then tells the server we're listening.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Boards = require(script.Boards)
local Hud = require(script.Hud)
local Play = require(script.Play)
local BossView = require(script.BossView)
local Sounds = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sounds"))

Hud.start()
Play.start()
Boards.start()
BossView.start()
Sounds.loop("Music")

local Remotes = ReplicatedStorage:WaitForChild("Remotes");
(Remotes:WaitForChild("Ready") :: RemoteEvent):FireServer()
