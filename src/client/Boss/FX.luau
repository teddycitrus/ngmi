--!strict
--------------------------------------------------------------------------------
-- Boss/FX.luau
-- One-shot visuals for the restroom monster, driven by the server's BossFX
-- remote (payload.k names the effect; see server/Boss/Attacks). The ones that
-- matter for play are the telegraphs: the red disc that fills before a slam
-- lands, the landing marks under spat globs, the sludge puddles and the
-- vortex bowl. Two effects move the local character, exactly as the server
-- expects of each client: "knock" throws it, "vortex" drags it inward.
--
-- Parts only, no lights. Sounds reuse recorded clips pitched down and stay
-- silent until those are uploaded.
--------------------------------------------------------------------------------

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AudioPlayer = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Audio"):WaitForChild("Player"))

local FX = {}

-- Set by BossRenderer each frame: where the body is, for effects the server
-- sends without a position.
FX.bossPosition = nil :: Vector3?

local player = Players.LocalPlayer

local SLUDGE = Color3.fromRGB(96, 70, 36)
local SLIME = Color3.fromRGB(128, 140, 52)
local WARN = Color3.fromRGB(226, 72, 72)
local FLAT = CFrame.Angles(0, 0, math.rad(90)) -- lays a Cylinder down as a disc

type Task = (dt: number, age: number) -> boolean
local tasks: { { fn: Task, age: number } } = {}
local folder: Folder? = nil

local function getFolder(): Folder
	local f = folder
	if f and f.Parent then
		return f
	end
	local made = Instance.new("Folder")
	made.Name = "BossFX"
	made.Parent = workspace
	folder = made
	return made
end

local function make(
	shape: Enum.PartType,
	color: Color3,
	material: Enum.Material,
	transparency: number,
	life: number
): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Color = color
	p.Material = material
	p.Transparency = transparency
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = getFolder()
	Debris:AddItem(p, life)
	return p
end

local function tween(inst: Instance, time: number, goal: { [string]: any }, style: Enum.EasingStyle?)
	TweenService:Create(inst, TweenInfo.new(time, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
		:Play()
end

local function run(fn: Task)
	table.insert(tasks, { fn = fn, age = 0 })
end

--- A flat disc on the floor.
local function disc(
	pos: Vector3,
	r: number,
	color: Color3,
	transparency: number,
	life: number,
	material: Enum.Material?
): Part
	local p = make(Enum.PartType.Cylinder, color, material or Enum.Material.Neon, transparency, life)
	p.Size = Vector3.new(0.12, r * 2, r * 2)
	p.CFrame = CFrame.new(pos + Vector3.new(0, 0.12, 0)) * FLAT
	return p
end

--- A ring that races outward to radius `r` and fades.
local function ring(pos: Vector3, r: number, color: Color3, time: number)
	local p = disc(pos, 1, color, 0.35, time + 0.2)
	tween(p, time, { Size = Vector3.new(0.12, r * 2, r * 2), Transparency = 1 })
end

--- Lumps thrown out from a point.
local function burst(pos: Vector3, count: number, color: Color3, speed: number, size: number, material: Enum.Material?)
	for _ = 1, count do
		local p = make(Enum.PartType.Ball, color, material or Enum.Material.Mud, 0, 0.8)
		local s = size * (0.6 + math.random() * 0.8)
		p.Size = Vector3.new(s, s, s)
		p.Position = pos
		local dir = Vector3.new(math.random() - 0.5, math.random() * 0.8, math.random() - 0.5).Unit
		tween(p, 0.55, {
			Position = pos + dir * speed * 0.5 - Vector3.new(0, 1.5, 0),
			Transparency = 1,
			Size = Vector3.new(s, s, s) * 0.4,
		})
	end
end

--- A jet straight up from the floor.
local function column(pos: Vector3, height: number, width: number, color: Color3)
	local p = make(Enum.PartType.Cylinder, color, Enum.Material.Mud, 0.1, 1.1)
	p.Size = Vector3.new(0.5, width, width)
	p.CFrame = CFrame.new(pos) * FLAT
	tween(
		p,
		0.3,
		{ Size = Vector3.new(height, width, width), CFrame = CFrame.new(pos + Vector3.new(0, height / 2, 0)) * FLAT }
	)
	task.delay(0.45, function()
		if p.Parent then
			tween(p, 0.5, { Transparency = 1, Size = Vector3.new(height, width * 0.3, width * 0.3) })
		end
	end)
end

local function sound(prefix: string, at: Vector3?, speed: number, volume: number)
	local parent: Instance? = nil
	if at then
		local anchor = make(Enum.PartType.Block, SLUDGE, Enum.Material.SmoothPlastic, 1, 6)
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.Position = at
		parent = anchor
	end
	AudioPlayer.playAny(prefix, { parent = parent, speed = speed, volume = volume, maxDistance = 110 })
end

local function myRoot(): BasePart?
	if player:GetAttribute("Downed") == true or player:GetAttribute("Turned") == true then
		return nil
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function vec(v: any): Vector3?
	return if typeof(v) == "Vector3" then v else nil
end

local function num(v: any, fallback: number): number
	return if typeof(v) == "number" then v else fallback
end

--------------------------------------------------------------------------------
-- Effects
--------------------------------------------------------------------------------

local function glob(from: Vector3, to: Vector3, time: number, minion: boolean)
	local size = if minion then 2 else 1.7
	local p = make(Enum.PartType.Ball, if minion then SLUDGE else SLIME, Enum.Material.Mud, 0, time + 0.2)
	p.Size = Vector3.new(size, size, size)
	p.Position = from
	if not minion then
		local mark = disc(to, 4.5, WARN, 0.8, time + 0.1)
		tween(mark, time, { Transparency = 0.45 }, Enum.EasingStyle.Linear)
	end
	local apex = 6 + (to - from).Magnitude * 0.18
	run(function(_dt: number, age: number): boolean
		local a = math.clamp(age / time, 0, 1)
		if not p.Parent or a >= 1 then
			p:Destroy()
			return false
		end
		p.Position = from:Lerp(to, a) + Vector3.new(0, 4 * apex * a * (1 - a), 0)
		return true
	end)
end

local function vortex(pos: Vector3, r: number, time: number, strength: number)
	local bowl = disc(pos, r, Color3.fromRGB(40, 52, 44), 0.55, time + 0.6, Enum.Material.Glass)
	local arms: { Part } = {}
	for _ = 1, 6 do
		local arm = make(Enum.PartType.Block, SLIME, Enum.Material.Neon, 0.35, time + 0.6)
		arm.Size = Vector3.new(r * 0.5, 0.1, 0.6)
		table.insert(arms, arm)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	run(function(dt: number, age: number): boolean
		if age >= time or not bowl.Parent then
			tween(bowl, 0.4, { Transparency = 1 })
			for _, arm in arms do
				tween(arm, 0.4, { Transparency = 1 })
			end
			return false
		end
		for i, arm in arms do
			local a = age * 4 + i / #arms * math.pi * 2
			local out = r * (0.3 + 0.55 * ((i * 0.37 - age * 0.25) % 1))
			arm.CFrame = CFrame.new(pos + Vector3.new(0, 0.2, 0))
				* CFrame.Angles(0, a, 0)
				* CFrame.new(out, 0, 0)
				* CFrame.Angles(0, 0.9, 0)
		end
		-- drag the local character toward the middle, never through a wall
		local root = myRoot()
		if root then
			local to = Vector3.new(pos.X - root.Position.X, 0, pos.Z - root.Position.Z)
			if to.Magnitude < r and to.Magnitude > 2.5 and math.abs(root.Position.Y - pos.Y) < 9 then
				local step = to.Unit * strength * dt
				params.FilterDescendantsInstances = { root.Parent :: Instance, getFolder() }
				if workspace:Raycast(root.Position, to.Unit * 2.5, params) == nil then
					root.CFrame += step
				end
			end
		end
		return true
	end)
end

local handlers: { [string]: (d: { [string]: any }) -> () } = {}

function handlers.geyser(d)
	local pos = vec(d.pos)
	if pos then
		column(pos, 13, 3.4, SLUDGE)
		burst(pos + Vector3.new(0, 2, 0), 10, SLUDGE, 14, 1.1)
		sound("sfx_body_fall", pos, 0.6, 1.4)
	end
end

function handlers.roar(d)
	sound("sfx_ngmi_growl_", FX.bossPosition, if d.big then 0.45 else 0.6, if d.big then 1.6 else 1.1)
end

function handlers.hit(d)
	local pos = vec(d.pos)
	if pos then
		if d.core then
			burst(pos, 7, Color3.fromRGB(255, 214, 90), 11, 0.6, Enum.Material.Neon)
		else
			burst(pos, 4, SLUDGE, 8, 0.55)
		end
		sound("sfx_ngmi_hit_", pos, 0.75, 0.9)
	end
end

function handlers.stagger(_d)
	local pos = FX.bossPosition
	if pos then
		ring(pos, 9, Color3.fromRGB(255, 214, 90), 0.5)
		sound("sfx_ngmi_stunned_", pos, 0.6, 1.3)
	end
end

function handlers.dying(d)
	local pos = vec(d.pos)
	if pos then
		sound("sfx_ngmi_lunge_screech_", pos, 0.5, 1.5)
		for i = 0, 5 do
			task.delay(i * 0.45, burst, pos + Vector3.new(0, math.random(-2, 3), 0), 6, SLUDGE, 12, 1)
		end
	end
end

function handlers.death(d)
	local pos = vec(d.pos)
	if pos then
		burst(pos, 22, SLUDGE, 22, 1.4)
		ring(pos - Vector3.new(0, 3.8, 0), 16, SLIME, 0.7)
		sound("sfx_body_fall", pos, 0.5, 1.6)
	end
end

function handlers.knock(d)
	local v = vec(d.v)
	local root = myRoot()
	if v and root then
		root.AssemblyLinearVelocity = v
	end
end

function handlers.phase(_d)
	local pos = FX.bossPosition
	if pos then
		ring(pos, 12, WARN, 0.6)
	end
end

function handlers.wave(d)
	local pos = vec(d.pos)
	if pos then
		ring(pos, num(d.r, 15), if d.harmless then SLIME else WARN, 0.45)
	end
end

function handlers.whoosh(d)
	sound("sfx_ngmi_swipe_", vec(d.pos), 0.65, 1.2)
end

function handlers.slamWarn(d)
	local pos = vec(d.pos)
	if pos then
		local r, t = num(d.r, 12), num(d.t, 1)
		disc(pos, r, WARN, 0.82, t)
		local fill = disc(pos + Vector3.new(0, 0.03, 0), 0.5, WARN, 0.5, t)
		tween(fill, t, { Size = Vector3.new(0.12, r * 2, r * 2) }, Enum.EasingStyle.Linear)
	end
end

function handlers.slam(d)
	local pos = vec(d.pos)
	if pos then
		ring(pos, num(d.r, 12), WARN, 0.35)
		burst(pos + Vector3.new(0, 0.5, 0), 12, SLUDGE, 16, 1)
		sound("sfx_body_fall", pos, 0.55, 1.8)
	end
end

function handlers.glob(d)
	local from, to = vec(d.from), vec(d.to)
	if from and to then
		glob(from, to, num(d.t, 0.85), d.minion == true)
	end
end

function handlers.splat(d)
	local pos = vec(d.pos)
	if pos then
		local p = disc(pos, num(d.r, 4.5), SLIME, 0.3, 0.7)
		tween(p, 0.6, { Transparency = 1 })
		burst(pos + Vector3.new(0, 0.4, 0), 5, SLIME, 7, 0.6)
	end
end

function handlers.puddle(d)
	local pos = vec(d.pos)
	if pos then
		local life = num(d.life, 7)
		local p = disc(pos, num(d.r, 3.6), SLIME, 0.25, life + 0.2, Enum.Material.Mud)
		task.delay(life - 1, function()
			if p.Parent then
				tween(p, 1, { Transparency = 1 })
			end
		end)
	end
end

function handlers.vortex(d)
	local pos = vec(d.pos)
	if pos then
		vortex(pos, num(d.r, 19), num(d.t, 3.6), num(d.strength, 9))
	end
end

function handlers.flush(d)
	local pos = vec(d.pos)
	if pos then
		local r = num(d.r, 7.5)
		column(pos, 16, r * 1.2, SLIME)
		ring(pos, r * 1.6, WARN, 0.4)
		sound("sfx_body_fall", pos, 0.7, 1.6)
	end
end

function handlers.pop(d)
	local pos = vec(d.pos)
	if pos then
		burst(pos, 8, SLUDGE, 10, 0.7)
	end
end

--------------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------------

function FX.handle(payload: any)
	if typeof(payload) ~= "table" or typeof(payload.k) ~= "string" then
		return
	end
	local handler = handlers[payload.k]
	if handler then
		handler(payload)
	end
end

--- The visible lump for a phase 3 minion (the server part is invisible).
function FX.minion(part: BasePart)
	local body = make(Enum.PartType.Ball, SLUDGE, Enum.Material.Mud, 0, 30)
	body.Size = Vector3.new(2.2, 2.2, 2.2)
	local eye = make(Enum.PartType.Ball, Color3.fromRGB(246, 84, 56), Enum.Material.Neon, 0, 30)
	eye.Size = Vector3.new(0.5, 0.5, 0.5)
	run(function(_dt: number, age: number): boolean
		if not part.Parent then
			body:Destroy()
			eye:Destroy()
			return false
		end
		local hop = math.abs(math.sin(age * 9)) * 0.5
		body.CFrame = part.CFrame * CFrame.new(0, hop, 0)
		eye.CFrame = body.CFrame * CFrame.new(0, 0.3, -1)
		return true
	end)
end

--- Advance the per-frame effects (globs in flight, the vortex, minions).
function FX.step(dt: number)
	for i = #tasks, 1, -1 do
		local t = tasks[i]
		t.age += dt
		local ok, alive = pcall(t.fn, dt, t.age)
		if not ok or not alive then
			table.remove(tasks, i)
		end
	end
end

return FX
