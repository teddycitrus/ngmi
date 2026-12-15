--!strict
--------------------------------------------------------------------------------
-- Footsteps.client.luau
-- The local player's footsteps, by floor material: carpet in labs and the
-- auditorium, vinyl tile in the corridors, concrete in stairwells and supply
-- rooms, a harder slap when sprinting. One step per stride, timed by distance
-- walked rather than a clock, so slow, fast and stopped all sound right.
-- Replaces the default character's Running sound. The Designer stack steps
-- at half volume (their sprint noise is smaller on the server too).
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local AudioPlayer = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Audio"):WaitForChild("Player"))

local player = Players.LocalPlayer

local STRIDE = 4.6 -- studs per step at a walk
local SPRINT_SPEED = 18 -- studs/s above which a step is a running step
local VOLUME = 0.55
local DESIGNER_VOLUME = 0.5

local SURFACE: { [Enum.Material]: string } = {
	[Enum.Material.Carpet] = "carpet",
	[Enum.Material.Fabric] = "carpet",
	[Enum.Material.Concrete] = "concrete",
	[Enum.Material.Slate] = "concrete",
	[Enum.Material.Brick] = "concrete",
	[Enum.Material.Pavement] = "concrete",
	[Enum.Material.Asphalt] = "concrete",
}

local travelled = 0

local function prefixFor(material: Enum.Material, running: boolean): (string, number)
	local surface = SURFACE[material] or "tile"
	-- Wooden floors reuse the tile takes, pitched down into a knock.
	local pitch = if material == Enum.Material.Wood or material == Enum.Material.WoodPlanks then 0.82 else 1
	if running and surface == "tile" then
		return "sfx_run_tile_", pitch
	end
	return "sfx_step_" .. surface .. "_", pitch
end

local function silenceDefault(char: Model)
	-- The stock character sounds live under the root part; only Running clashes.
	local root = char:WaitForChild("HumanoidRootPart", 10)
	if not root then
		return
	end
	local function mute(s: Instance)
		if s:IsA("Sound") and s.Name == "Running" then
			s.Volume = 0
		end
	end
	for _, d in root:GetChildren() do
		mute(d)
	end
	root.ChildAdded:Connect(mute)
end

local group = Instance.new("SoundGroup")
group.Name = "Footsteps"
group.Volume = 1
group.Parent = SoundService

-- Keep the stock steps until the recorded ones are uploaded.
if AudioPlayer.has("sfx_step_tile_1") then
	if player.Character then
		task.spawn(silenceDefault, player.Character)
	end
	player.CharacterAdded:Connect(silenceDefault)
end

RunService.Heartbeat:Connect(function(dt: number)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (hum and root) or hum.FloorMaterial == Enum.Material.Air or hum.Health <= 0 then
		travelled = 0
		return
	end
	local v = root.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	if speed < 1.5 then
		travelled = math.min(travelled, STRIDE * 0.6) -- the next step comes soon after setting off
		return
	end
	local running = speed > SPRINT_SPEED
	travelled += speed * dt
	local stride = if running then STRIDE * 1.45 else STRIDE
	if travelled < stride then
		return
	end
	travelled -= stride
	local prefix, pitch = prefixFor(hum.FloorMaterial, running)
	local quiet = if player:GetAttribute("Stack") == "designer" then DESIGNER_VOLUME else 1
	AudioPlayer.playAny(prefix, {
		volume = VOLUME * quiet * (if running then 1.25 else 1) * (0.85 + math.random() * 0.3),
		speed = pitch * (0.93 + math.random() * 0.14),
		group = group,
	})
end)
