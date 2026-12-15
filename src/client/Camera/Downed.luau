--!strict
--------------------------------------------------------------------------------
-- Camera/Downed.luau
-- The view of a downed player (player attribute "Downed", SurvivalManager):
-- the first-person camera sinks to crawl height just ahead of the body, tilts
-- a little and sways with slow, laboured breathing. Eases back up on a revive
-- or a turn. Turned players keep the normal first-person view.
--
-- The drop is Humanoid.CameraOffset, so the default camera module does the
-- work and nothing fights a cutscene. CharacterAnimator lowers HipHeight for
-- the crawl at the same time; the offset here covers the rest of the way down.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local camera = workspace.CurrentCamera

local OFFSET = Vector3.new(0, -1.7, -0.8) -- from the usual head position
local SMOOTH = 5
local TILT = math.rad(7) -- head rolled to one side on the floor
local BREATH_RATE = 0.45 -- cycles per second
local BREATH_BOB = 0.05 -- studs
local BREATH_ROLL = math.rad(1.2)

local Downed = {}

local started = false
local amount = 0 -- 0 standing .. 1 fully down, smoothed
local written = false -- CameraOffset currently holds our value
local clock = 0

--- Start the loop. `isActive` says whether gameplay owns the camera right now.
function Downed.start(isActive: () -> boolean)
	if started then
		return
	end
	started = true

	RunService.RenderStepped:Connect(function(dt: number)
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			amount = 0
			written = false
			return
		end

		local target = if localPlayer:GetAttribute("Downed") == true then 1 else 0
		amount += (target - amount) * (1 - math.exp(-SMOOTH * dt))
		if target == 0 and amount < 0.002 then
			amount = 0
		end

		if amount > 0 then
			humanoid.CameraOffset = OFFSET * amount
			written = true
		elseif written then
			humanoid.CameraOffset = Vector3.zero
			written = false
		end

		if amount <= 0 or not isActive() or camera.CameraType ~= Enum.CameraType.Custom then
			return
		end
		clock += dt
		local breath = math.sin(clock * BREATH_RATE * math.pi * 2)
		camera.CFrame = camera.CFrame
			* CFrame.new(0, breath * BREATH_BOB * amount, 0)
			* CFrame.Angles(0, 0, (TILT + breath * BREATH_ROLL) * amount)
	end)
end

return Downed
