--!strict
-- Leaderboards: the two all-time top 10 boards in the plaza.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Format = require(ReplicatedStorage.Shared.Format)
local PlayerData = require(script.Parent.PlayerData)
local WorldBuilder = require(script.Parent.WorldBuilder)

local REFRESH = 120
local TOP = 10

local Leaderboards = {}

type Chart = {
	title: string,
	store: string,
	read: (PlayerData.Profile) -> number,
	show: (number) -> string,
}

-- Ball numbers get far too big to sort, so that board stores how many times
-- the ball has doubled and turns it back into a number to show it.
local CHARTS: { Chart } = {
	{
		title = "HIGHEST WAVE",
		store = "MeteorMergeBestWave",
		read = function(profile)
			return profile.data.best
		end,
		show = function(value)
			return `Wave {value}`
		end,
	},
	{
		title = "BIGGEST BALL",
		store = "MeteorMergeTopBall",
		read = function(profile)
			return profile.data.top
		end,
		show = function(value)
			return Format.ball(value)
		end,
	},
}

local names: { [number]: string } = {}

local function nameOf(userId: number): string
	local known = names[userId]
	if known then
		return known
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	if ok then
		names[userId] = name
		return name
	end
	return "Player"
end

local function submit(profile: PlayerData.Profile)
	for _, chart in CHARTS do
		pcall(function()
			DataStoreService:GetOrderedDataStore(chart.store):SetAsync(tostring(profile.player.UserId), chart.read(profile))
		end)
	end
end

local function refresh(index: number, chart: Chart)
	local ok, page = pcall(function()
		return DataStoreService:GetOrderedDataStore(chart.store):GetSortedAsync(false, TOP):GetCurrentPage()
	end)
	if not ok then
		return
	end
	local lines = {}
	for rank, entry in page do
		table.insert(lines, `{rank}. {nameOf(tonumber(entry.key) or 0)}  -  {chart.show(entry.value)}`)
	end
	WorldBuilder.setLeaderboard(index, chart.title, if #lines > 0 then table.concat(lines, "\n") else "Be the first!")
end

function Leaderboards.start()
	for index, chart in CHARTS do
		WorldBuilder.setLeaderboard(index, chart.title, "Be the first!")
	end
	task.spawn(function()
		task.wait(5)
		while PlayerData.isSaving() do
			for _, player in Players:GetPlayers() do
				local profile = PlayerData.get(player)
				if profile then
					submit(profile)
				end
			end
			for index, chart in CHARTS do
				refresh(index, chart)
			end
			task.wait(REFRESH)
		end
	end)
end

return Leaderboards
