--!strict
--[[
	Boss: every few minutes a Mega Meteor drops in over the plaza. Every fuse and
	broken rock on anyone's board hits it once, so new players help as much as
	old ones. Beat it before the timer runs out and everyone who joined in wins.

	Clients read the attributes on workspace.Boss: Hp, MaxHp, EndsAt, NextAt
	(times are workspace:GetServerTimeNow()).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Rules = require(ReplicatedStorage.Shared.Rules)

local Boss = {}

local wonEvent = Instance.new("BindableEvent")
Boss.Won = wonEvent.Event -- fires (player) for everyone who helped

local folder = Instance.new("Folder")
folder.Name = "Boss"

local hp = 0
local hits: { [Player]: number } = {}

function Boss.hit(player: Player, amount: number)
	if hp <= 0 or amount <= 0 then
		return
	end
	hits[player] = (hits[player] or 0) + amount
	hp = math.max(0, hp - amount)
	folder:SetAttribute("Hp", hp)
	if hp == 0 then
		for helper, count in hits do
			if helper.Parent and count >= Rules.BOSS_MIN_HITS then
				wonEvent:Fire(helper)
			end
		end
		folder:SetAttribute("Beaten", (folder:GetAttribute("Beaten") or 0) :: number + 1)
	end
end

local function fight()
	hits = {}
	hp = Rules.BOSS_HP_PER_PLAYER * math.max(1, #Players:GetPlayers())
	folder:SetAttribute("MaxHp", hp)
	folder:SetAttribute("EndsAt", Workspace:GetServerTimeNow() + Rules.BOSS_SECONDS)
	folder:SetAttribute("Hp", hp)
	local deadline = os.clock() + Rules.BOSS_SECONDS
	while hp > 0 and os.clock() < deadline do
		task.wait(0.25)
	end
	hp = 0
	folder:SetAttribute("Hp", 0)
end

function Boss.start()
	folder:SetAttribute("Hp", 0)
	folder:SetAttribute("Beaten", 0)
	folder.Parent = Workspace
	Players.PlayerRemoving:Connect(function(player)
		hits[player] = nil
	end)
	task.spawn(function()
		local pause = Rules.BOSS_FIRST
		while true do
			folder:SetAttribute("NextAt", Workspace:GetServerTimeNow() + pause)
			task.wait(pause)
			if #Players:GetPlayers() > 0 then
				fight()
			end
			pause = Rules.BOSS_EVERY
		end
	end)
end

return Boss
