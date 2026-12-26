--!strict
-- Leaderboards: the all-time top 10, on the boards in the plaza and in the
-- League window.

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

-- Both numbers get far too big to sort as they are, so the lists store how many
-- digits they have (very finely) and turn that back into a number to show it.
local FINE = 1e13

local CHARTS: { Chart } = {
	{
		title = "BEST SCORE",
		store = "MeteorMergeBestScore",
		read = function(profile)
			return math.floor(math.log10(profile.data.best + 1) * FINE)
		end,
		show = function(value)
			return Format.short(math.round(10 ^ (value / FINE) - 1))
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

type Row = { name: string, score: string }
local league: { Row } = {} -- the first chart, for the League window
local lastAsked: { [Player]: number } = {}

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
	local rows: { Row } = {}
	for rank, entry in page do
		table.insert(rows, { name = nameOf(tonumber(entry.key) or 0), score = chart.show(entry.value) })
		table.insert(lines, `{rank}. {nameOf(tonumber(entry.key) or 0)}  -  {chart.show(entry.value)}`)
	end
	if index == 1 then
		league = rows
	end
	WorldBuilder.setLeaderboard(index, chart.title, if #lines > 0 then table.concat(lines, "\n") else "Be the first!")
end

function Leaderboards.start()
	for index, chart in CHARTS do
		WorldBuilder.setLeaderboard(index, chart.title, "Be the first!")
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local notify = remotes:WaitForChild("Notify") :: RemoteEvent;
	(remotes:WaitForChild("Action") :: RemoteEvent).OnServerEvent:Connect(function(player: Player, name: any)
		if name == "league" and os.clock() - (lastAsked[player] or -10) > 1 then
			lastAsked[player] = os.clock()
			notify:FireClient(player, "league", league)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastAsked[player] = nil
	end)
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
