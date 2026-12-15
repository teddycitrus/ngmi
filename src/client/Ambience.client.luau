--!strict
--------------------------------------------------------------------------------
-- Ambience.client.luau
-- Room tone under everything, picked by where the camera is and the phase:
-- by day the labs and hack halls are full of typing and murmur, corridors buzz
-- with fluorescent tubes, supply rooms hum with servers, the lounge is quiet;
-- after corruption a glitch bed creeps in, and the night is a low drone over
-- the air handlers. Loops crossfade as you move between spaces.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local GameStateChanged = Remotes:WaitForChild("GameStateChanged") :: RemoteEvent
local CorruptionStarted = Remotes:WaitForChild("CorruptionStarted") :: RemoteEvent

local FADE = 1.6
local TICK = 0.5

-- loop key -> volume, per kind of space and time
local DAY: { [string]: { [string]: number } } = {
	lab = { sfx_amb_hackathon = 0.55, sfx_amb_fluorescent = 0.12 },
	hackhall = { sfx_amb_hackathon = 0.7 },
	meeting = { sfx_amb_hvac = 0.35, sfx_amb_fluorescent = 0.15 },
	lounge = { sfx_amb_lounge_night = 0.45 },
	library = { sfx_amb_hvac = 0.3 },
	supply = { sfx_amb_server = 0.55 },
	bath = { sfx_amb_fluorescent = 0.35, sfx_amb_hvac = 0.2 },
	corridor = { sfx_amb_fluorescent = 0.3, sfx_amb_hvac = 0.15 },
}
local NIGHT: { [string]: { [string]: number } } = {
	supply = { sfx_amb_server = 0.35, sfx_amb_dread = 0.4 },
	default = { sfx_amb_dread = 0.55, sfx_amb_hvac = 0.18 },
}

type Room = { kind: string, minX: number, maxX: number, minZ: number, maxZ: number, y: number }
local rooms: { Room } = {}
local loops: { [string]: Sound } = {}
local phase = 0
local corrupted = false

local function indexRooms()
	local map = workspace:WaitForChild("Map", 60)
	if not map then
		return
	end
	for _, folder in map:GetDescendants() do
		local kind = string.match(folder.Name, "^Room_L%d+_%d+_(%a+)$")
		local floor = if kind then folder:FindFirstChild("FloorFinish", true) else nil
		if kind and floor and floor:IsA("BasePart") then
			local p, s = floor.Position, floor.Size
			table.insert(rooms, {
				kind = kind :: string,
				minX = p.X - s.X / 2,
				maxX = p.X + s.X / 2,
				minZ = p.Z - s.Z / 2,
				maxZ = p.Z + s.Z / 2,
				y = p.Y,
			})
		end
	end
end

local function kindAt(pos: Vector3): string
	for _, r in rooms do
		if
			pos.X >= r.minX
			and pos.X <= r.maxX
			and pos.Z >= r.minZ
			and pos.Z <= r.maxZ
			and pos.Y >= r.y - 1
			and pos.Y <= r.y + 14
		then
			return r.kind
		end
	end
	return "corridor"
end

local function loop(key: string): Sound?
	local s = loops[key]
	if s then
		return s
	end
	local sound = Instance.new("Sound")
	if not AudioPlayer.apply(sound, key) then
		sound:Destroy()
		return nil
	end
	sound.Name = key
	sound.Looped = true
	sound.Volume = 0
	sound.Parent = SoundService
	sound:Play()
	loops[key] = sound
	return sound
end

local function mixFor(kind: string): { [string]: number }
	if phase == GameConfig.Phase.LOBBY or phase == GameConfig.Phase.DAY3 then
		return {}
	end
	local mix: { [string]: number }
	-- The All-Nighter's cold open (Night.Hour -1, 11:58 PM) still has the
	-- lights on and the crowd typing: the day mix until the midnight blackout.
	local night = ReplicatedStorage:FindFirstChild("Night")
	local hour = night and night:GetAttribute("Hour")
	local coldOpen = type(hour) == "number" and hour < 0
	if phase == GameConfig.Phase.NIGHT2 and not coldOpen then
		mix = table.clone(NIGHT[kind] or NIGHT.default)
	else
		mix = table.clone(DAY[kind] or DAY.corridor)
		if corrupted then
			mix.sfx_amb_corrupt = 0.35
			if mix.sfx_amb_hackathon then
				mix.sfx_amb_hackathon *= 0.6
			end
		end
	end
	return mix
end

local function update()
	local cam = workspace.CurrentCamera
	-- Cutscenes carry their own sound bed.
	local mix = if cam.CameraType == Enum.CameraType.Scriptable then {} else mixFor(kindAt(cam.CFrame.Position))
	for key, vol in mix do
		local s = loop(key)
		if s and math.abs(s.Volume - vol) > 0.01 then
			TweenService:Create(s, TweenInfo.new(FADE), { Volume = vol }):Play()
		end
	end
	for key, s in loops do
		if not mix[key] and s.Volume > 0 then
			TweenService:Create(s, TweenInfo.new(FADE), { Volume = 0 }):Play()
		end
	end
end

-- The phase arrives from the remote and from ReplicatedStorage.CurrentPhase,
-- which also covers a late joiner. Applying it twice is harmless.
local function onPhase(p: unknown)
	if type(p) == "number" then
		phase = p
		if p ~= GameConfig.Phase.DAY2 then
			corrupted = false
		end
	end
end
GameStateChanged.OnClientEvent:Connect(function(data: any)
	onPhase(if type(data) == "table" then data.phase else data)
end)
task.spawn(function()
	local phaseValue = ReplicatedStorage:WaitForChild("CurrentPhase", 30)
	if phaseValue and phaseValue:IsA("IntValue") then
		phaseValue.Changed:Connect(onPhase)
		onPhase(phaseValue.Value)
	end
end)
CorruptionStarted.OnClientEvent:Connect(function()
	corrupted = true
end)

task.spawn(indexRooms)
while true do
	task.wait(TICK)
	update()
end
