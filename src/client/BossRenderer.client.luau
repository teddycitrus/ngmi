--!strict
--------------------------------------------------------------------------------
-- BossRenderer.client.luau
-- Draws the restroom monster. The server model (tag BathroomMonster) is an
-- invisible hitbox named Torso plus attributes; this script builds the body
-- (Boss/Body), poses it every frame from State / StateT / Dur / Arm
-- (Boss/Animate), tints it from Phase / Core / HurtT, and plays the BossFX
-- one-shots (Boss/FX). A thin health and stagger bar floats over its head
-- while it is awake.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local BossFolder = script.Parent:WaitForChild("Boss")
local Body = require(BossFolder:WaitForChild("Body"))
local Animate = require(BossFolder:WaitForChild("Animate"))
local FX = require(BossFolder:WaitForChild("FX"))

local TAG = "BathroomMonster"
local HITBOX_HALF = 5 -- the server hitbox is 10 tall, centred 5 above the floor
local HURT_FLASH = 0.28

type Bars = { gui: BillboardGui, health: Frame, poise: Frame }
type Entry = {
	model: Model,
	body: Body.Body,
	shown: Body.Pose,
	base: CFrame?,
	bars: Bars,
}

local entries: { [Instance]: Entry } = {}

local function bar(parent: Instance, y: number, color: Color3): Frame
	local track = Instance.new("Frame")
	track.Size = UDim2.new(1, 0, 0, 3)
	track.Position = UDim2.fromOffset(0, y)
	track.BackgroundColor3 = UITheme.Color.Line
	track.BackgroundTransparency = UITheme.Alpha.Track
	track.BorderSizePixel = 0
	track.Parent = parent
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = track
	return fill
end

local function buildBars(adornee: BasePart): Bars
	local gui = Instance.new("BillboardGui")
	gui.Name = "BossBars"
	gui.Adornee = adornee
	gui.Size = UDim2.fromOffset(150, 12)
	gui.StudsOffset = Vector3.new(0, 3.4, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 70
	gui.Enabled = false
	gui.Parent = adornee
	return { gui = gui, health = bar(gui, 0, UITheme.Color.Danger), poise = bar(gui, 7, UITheme.Color.Warn) }
end

local function add(inst: Instance)
	if entries[inst] or not inst:IsA("Model") then
		return
	end
	local body = Body.build()
	entries[inst] = {
		model = inst,
		body = body,
		shown = Animate.hidden(),
		base = nil,
		bars = buildBars(body.head.part),
	}
end

local function remove(inst: Instance)
	local entry = entries[inst]
	if entry then
		entries[inst] = nil
		entry.body.model:Destroy()
	end
end

local function str(model: Model, name: string): string
	local v = model:GetAttribute(name)
	return if typeof(v) == "string" then v else ""
end

local function num(model: Model, name: string, fallback: number): number
	local v = model:GetAttribute(name)
	return if typeof(v) == "number" then v else fallback
end

local function update(entry: Entry, dt: number, clock: number, serverNow: number)
	local model, body = entry.model, entry.body
	local root = model:FindFirstChild("Torso")
	local state = str(model, "State")
	if not (root and root:IsA("BasePart")) or not Animate.visible(state) then
		if body.model.Parent then
			body.model.Parent = nil
			entry.base = nil
			entry.shown = Animate.hidden()
			entry.bars.gui.Enabled = false
		end
		return
	end

	-- the hitbox replicates in steps; ease the drawn body after it
	local goalBase = root.CFrame * CFrame.new(0, -HITBOX_HALF, 0)
	local base = entry.base
	if not base or (base.Position - goalBase.Position).Magnitude > 25 then
		base = goalBase
	else
		base = base:Lerp(goalBase, 1 - math.exp(-14 * dt))
	end
	entry.base = base

	local t = math.max(0, serverNow - num(model, "StateT", serverNow))
	local goal = Animate.target(state, t, num(model, "Dur", 0), str(model, "Arm"), clock)
	local hurt = math.clamp(1 - (serverNow - num(model, "HurtT", -10)) / HURT_FLASH, 0, 1)
	goal.lean -= 0.2 * hurt
	goal.shake = math.max(goal.shake, 0.3 * hurt)
	Animate.blend(entry.shown, goal, dt, Animate.rate(state))

	Body.apply(body, base, entry.shown, clock)
	Body.tint(body, num(model, "Phase", 1), model:GetAttribute("Core") == true, hurt, clock)
	if not body.model.Parent then
		body.model.Parent = workspace
	end
	FX.bossPosition = base.Position + Vector3.new(0, 4, 0)

	local bars = entry.bars
	local awake = model:GetAttribute("Awake") == true and state ~= "dying"
	bars.gui.Enabled = awake
	if awake then
		local maxHealth = math.max(1, num(model, "MaxHealth", 1))
		bars.health.Size = UDim2.fromScale(math.clamp(num(model, "Health", maxHealth) / maxHealth, 0, 1), 1)
		bars.poise.Size = UDim2.fromScale(math.clamp(num(model, "Poise", 0) / 100, 0, 1), 1)
		bars.poise.BackgroundColor3 = if model:GetAttribute("PoiseLocked") == true
			then UITheme.Color.Faint
			else UITheme.Color.Warn
	end
end

for _, inst in CollectionService:GetTagged(TAG) do
	add(inst)
end
CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)

CollectionService:GetInstanceAddedSignal("BossMinion"):Connect(function(inst: Instance)
	if inst:IsA("BasePart") then
		FX.minion(inst)
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	local clock = os.clock()
	local serverNow = workspace:GetServerTimeNow()
	for _, entry in entries do
		update(entry, dt, clock, serverNow)
	end
	FX.step(dt)
end)

-- The remote is in the Rojo tree, but the server also creates it if missing.
task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BossFX", 30)
	if remote and remote:IsA("RemoteEvent") then
		remote.OnClientEvent:Connect(FX.handle)
	end
end)
