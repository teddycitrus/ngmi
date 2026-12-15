--!strict
--------------------------------------------------------------------------------
-- Lighting/NightLook.luau
-- How the night looks hour by hour, for LightingController:
--
--   late    11:58 PM to midnight. Power on, ceiling lights lit, storm dark
--           outside: the LATE_NIGHT profile below.
--   dark    midnight on. The existing blackout (LightingProfiles NIGHT2).
--   crunch  5 AM on. The blackout plus the alarm: emergency lights strobe in
--           step (VenueLights.startAlarm) and the picture pulses faintly red.
--
-- The stage is read from the replicated Night folder (Hour, Crunch). Without
-- the folder the night counts as dark, which is the old behaviour.
--------------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LightingProfiles = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LightingProfiles"))

local NightLook = {}

export type Stage = "late" | "dark" | "crunch"

-- 11:58 PM with the power still on. Built on the DAY2 interior (the ceiling
-- fixtures do the lighting, Ambient stays low per the exposure budget in
-- LightingProfiles) with the sky taken away: no sun, a cold dim fill, and a
-- little more haze so the far end of a corridor already feels late.
local LATE_NIGHT: LightingProfiles.LightingProfile = {
	Ambient = Color3.fromRGB(16, 17, 22),
	Brightness = 0,
	ClockTime = 0,
	ColorShift_Bottom = Color3.fromRGB(0, 0, 0),
	ColorShift_Top = Color3.fromRGB(4, 6, 12),
	ExposureCompensation = -0.35,
	FogColor = Color3.fromRGB(18, 20, 28),
	FogEnd = 240,
	FogStart = 30,
	OutdoorAmbient = Color3.fromRGB(10, 11, 16),
	ShadowSoftness = 0.14,
	EnvironmentDiffuseScale = 0.08,
	EnvironmentSpecularScale = 1,
	Atmosphere = {
		Density = 0.26,
		Offset = 0.08,
		Color = Color3.fromRGB(40, 46, 60),
		Decay = Color3.fromRGB(14, 16, 24),
		Glare = 0,
		Haze = 0.7,
	},
	PostProcessing = {
		ColorCorrection = {
			Brightness = -0.04,
			Contrast = 0.16,
			Saturation = -0.22,
			TintColor = Color3.fromRGB(226, 234, 250),
		},
		Bloom = {
			Intensity = 0.14,
			Size = 22,
			Threshold = 1.3,
		},
		BlurSize = 0,
	},
}
NightLook.LATE_NIGHT = LATE_NIGHT

function NightLook.stage(): Stage
	local night = ReplicatedStorage:FindFirstChild("Night")
	if not night then
		return "dark"
	end
	if night:GetAttribute("Crunch") == true then
		return "crunch"
	end
	local hour = night:GetAttribute("Hour")
	if typeof(hour) == "number" and hour < 0 then
		return "late"
	end
	return "dark"
end

--- Call `onChange` whenever the stage may have changed.
function NightLook.watch(onChange: () -> ())
	task.spawn(function()
		-- Created by the server Director at boot; may replicate after this runs.
		local night = ReplicatedStorage:WaitForChild("Night", 120)
		if not night then
			return
		end
		night:GetAttributeChangedSignal("Hour"):Connect(onChange)
		night:GetAttributeChangedSignal("Crunch"):Connect(onChange)
		onChange()
	end)
end

--------------------------------------------------------------------------------
-- Crunch-time alarm pulse: its own effect, so it never fights the profile
-- tweens on GameColorCorrection.
--------------------------------------------------------------------------------

local ALARM_NAME = "GameAlarmPulse"
local ALARM_PERIOD = 1.6 -- seconds per pulse; slow on purpose
local ALARM_TINT = Color3.fromRGB(255, 196, 196)
local WHITE = Color3.new(1, 1, 1)

local alarmConn: RBXScriptConnection? = nil

function NightLook.setAlarm(on: boolean)
	if on == (alarmConn ~= nil) then
		return
	end
	if not on then
		if alarmConn then
			alarmConn:Disconnect()
			alarmConn = nil
		end
		local effect = Lighting:FindFirstChild(ALARM_NAME)
		if effect then
			effect:Destroy()
		end
		return
	end
	local effect = Instance.new("ColorCorrectionEffect")
	effect.Name = ALARM_NAME
	effect.Parent = Lighting
	local started = os.clock()
	alarmConn = RunService.Heartbeat:Connect(function()
		local phase = (os.clock() - started) / ALARM_PERIOD * math.pi * 2
		local k = (1 - math.cos(phase)) / 2 -- 0..1, starts at 0
		effect.TintColor = WHITE:Lerp(ALARM_TINT, k)
	end)
end

return NightLook
