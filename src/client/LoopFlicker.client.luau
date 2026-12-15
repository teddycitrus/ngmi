--!strict
--------------------------------------------------------------------------------
-- LoopFlicker.client.luau
-- The Infinite Loop's warning. The server (NGMI/Loop) fires LoopFlicker with
-- a storey, an X range of its central corridor and a duration just before the
-- Loop rushes that stretch; the ceiling lights along it flicker and a buzz
-- plays from the middle of it.
--
-- Only fixtures that are lit when the flicker starts are touched, and only
-- through their Brightness and the lens's Neon material, never Enabled, so
-- the blackout, the breaker trips and LightingController keep full say over
-- which lights are on. When it ends each light gets its exact brightness
-- back; a lens goes back to Neon only if its light is still on. On a dark
-- floor nothing flickers and the buzz is the warning.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))

local LEVEL_H = 18
local CORR_HALF = 11 -- the corridor's fixtures sit inside this |Z|
local DIM = 0.08 -- share of its brightness a light drops to

type Fixture = { inst: Instance, part: BasePart?, neon: boolean, lights: { [Light]: number } }

-- fixtures a flicker is holding, so two overlapping flickers never save each
-- other's dimmed values as the original
local held: { [Instance]: boolean } = {}

local function gather(level: number, x0: number, x1: number): { Fixture }
	local out: { Fixture } = {}
	local yMin = level * LEVEL_H - 1
	for _, inst in CollectionService:GetTagged("CeilingLight") do
		if held[inst] then
			continue
		end
		local pos: Vector3
		if inst:IsA("BasePart") then
			pos = inst.Position
		elseif inst:IsA("Model") then
			pos = inst:GetPivot().Position
		else
			continue
		end
		if pos.Y < yMin or pos.Y >= yMin + LEVEL_H or math.abs(pos.Z) > CORR_HALF or pos.X < x0 or pos.X > x1 then
			continue
		end
		local lights: { [Light]: number } = {}
		local any = false
		for _, d in inst:GetDescendants() do
			if d:IsA("Light") and d.Enabled then
				lights[d] = d.Brightness
				any = true
			end
		end
		if any then
			local part = if inst:IsA("BasePart") then inst else nil
			held[inst] = true
			table.insert(out, {
				inst = inst,
				part = part,
				neon = part ~= nil and part.Material == Enum.Material.Neon,
				lights = lights,
			})
		end
	end
	return out
end

local function set(f: Fixture, lit: boolean)
	for light, brightness in f.lights do
		if light.Parent then
			light.Brightness = if lit then brightness else brightness * DIM
		end
	end
	local part = f.part
	if part and f.neon then
		local stillOn = true
		for light in f.lights do
			if not (light.Parent and light.Enabled) then
				stillOn = false
				break
			end
		end
		-- a fixture switched off under us stays as its owner left it
		if stillOn then
			part.Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
end

local function buzz(at: Vector3, seconds: number)
	local att = Instance.new("Attachment")
	att.Name = "LoopFlickerBuzz"
	att.WorldPosition = at
	att.Parent = workspace.Terrain
	local opts = { parent = att, maxDistance = 150, volume = 1.2 }
	if not AudioPlayer.play("sfx_flicker_buzz", opts) then
		AudioPlayer.playAny("sfx_ngmi_glitch_", opts)
	end
	task.delay(seconds + 3, function()
		att:Destroy()
	end)
end

local function flicker(level: number, x0: number, x1: number, seconds: number)
	buzz(Vector3.new((x0 + x1) / 2, level * LEVEL_H + 8, 0), seconds)
	local fixtures = gather(level, x0, x1)
	if #fixtures == 0 then
		return
	end
	local rng = Random.new()
	local finish = os.clock() + seconds
	while os.clock() < finish do
		for _, f in fixtures do
			set(f, rng:NextNumber() < 0.45)
		end
		task.wait(rng:NextNumber(0.04, 0.13))
	end
	for _, f in fixtures do
		set(f, true)
		held[f.inst] = nil
	end
end

task.spawn(function()
	local remote = Net.remote("LoopFlicker")
	remote.OnClientEvent:Connect(function(level: any, x0: any, x1: any, seconds: any)
		if
			typeof(level) == "number"
			and typeof(x0) == "number"
			and typeof(x1) == "number"
			and typeof(seconds) == "number"
		then
			flicker(level, math.min(x0, x1), math.max(x0, x1), math.clamp(seconds, 0.2, 6))
		end
	end)
end)
