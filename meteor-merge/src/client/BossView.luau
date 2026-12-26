--!strict
-- BossView: the Mega Meteor hanging over the plaza.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Sounds = require(ReplicatedStorage.Shared.Sounds)
local Hud = require(script.Parent.Hud)

local HOME = Vector3.new(0, 62, 0)
local SKY = Vector3.new(0, 420, 0)

local BossView = {}

function BossView.start()
	local boss = Workspace:WaitForChild("Boss")
	local pieces: { { part: Part, offset: CFrame } } = {}
	local rng = Random.new(3)
	local model = Instance.new("Folder")
	model.Name = "MegaMeteor"
	for i = 1, 14 do
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Shape = if i <= 2 then Enum.PartType.Ball else Enum.PartType.Block
		p.Size = Vector3.one * (if i == 1 then 30 elseif i == 2 then 24 else rng:NextNumber(8, 15))
		p.Material = if i % 3 == 0 then Enum.Material.CrackedLava else Enum.Material.Slate
		p.Color = if i % 3 == 0 then Color3.fromRGB(255, 120, 60) else Color3.fromRGB(110, 70, 120)
		local offset = CFrame.new()
		if i > 2 then
			offset = CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0) * CFrame.new(0, 0, 11)
		end
		p.Parent = model
		table.insert(pieces, { part = p, offset = offset })
	end

	local position = SKY
	local spin = 0
	local hp = 0
	local shake = 0
	local function onHp()
		local now = (boss:GetAttribute("Hp") or 0) :: number
		if now > 0 and hp <= 0 then
			Sounds.play("Boss")
			Hud.toast("A MEGA METEOR is coming! Everyone smash rocks!", Color3.fromRGB(255, 205, 70))
		elseif now > 0 and now < hp then
			shake = 1
		end
		hp = now
	end
	boss:GetAttributeChangedSignal("Hp"):Connect(onHp)
	onHp()

	RunService.Heartbeat:Connect(function(dt)
		local goal = if hp > 0 then HOME else SKY
		if hp <= 0 and (position - SKY).Magnitude < 1 then
			if model.Parent then
				model.Parent = nil
			end
			return
		end
		if not model.Parent then
			model.Parent = Workspace
		end
		position = position:Lerp(goal, 1 - math.exp(-dt * 2))
		spin += dt * 0.4
		shake = math.max(0, shake - dt * 3)
		local at = CFrame.new(position + Vector3.new(math.sin(os.clock() * 60) * shake, 0, 0)) * CFrame.Angles(0, spin, 0.2)
		for _, piece in pieces do
			piece.part.CFrame = at * piece.offset
		end
	end)
end

return BossView
