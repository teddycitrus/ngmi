--!strict
--------------------------------------------------------------------------------
-- Cutscene/FirstTurn.luau
-- Midnight: the hacker at the next desk says "I'm not gonna make it" and
-- turns. The Monsters system stages it and publishes the hacker in the
-- ObjectValue ReplicatedStorage.Night.FirstTurn (a Model or a BasePart).
--
-- This presents it without a cutscene: a sting, the line as a caption, a soft
-- turn of the player's view toward the hacker (at most 1.2 s, and only when
-- they are within 40 studs and not busy), and a scream as the turn finishes.
-- The player keeps control throughout; mouse input still steers during the
-- nudge.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local CursorManager = require(Shared:WaitForChild("CursorManager"))
local Captions = require(script.Parent:WaitForChild("Captions"))

local RENDER_NAME = "FirstTurnNudge"
local NUDGE_RANGE = 40
local NUDGE_SECONDS = 1.2
local HEAR_RANGE = 140
local FIND_SECONDS = 4 -- how long to wait for Monsters to publish the hacker
local TURN_SECONDS = 6.5 -- the line to the scream (the turn takes about 8 s)

local FirstTurn = {}

--- The part to look at, once Monsters has published it.
local function target(night: Instance): BasePart?
	local value = night:FindFirstChild("FirstTurn")
	local inst = if value and value:IsA("ObjectValue") then value.Value else nil
	if not inst or not inst:IsDescendantOf(workspace) then
		return nil
	end
	if inst:IsA("BasePart") then
		return inst
	elseif inst:IsA("Model") then
		local head = inst:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			return head
		end
		return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

--- Whether the view may be nudged: the player is in normal first-person play.
local function free(): boolean
	local player = Players.LocalPlayer
	local camera = workspace.CurrentCamera
	return camera.CameraType == Enum.CameraType.Custom
		and not CursorManager.isOpen()
		and player:GetAttribute("Downed") ~= true
		and player:GetAttribute("Hiding") ~= true
end

--- Turn the view toward `part` for up to NUDGE_SECONDS. The default camera
--- takes its look direction from the camera's CFrame each frame, so writing
--- the CFrame after it steers the view without leaving Custom.
local function nudge(part: BasePart)
	local camera = workspace.CurrentCamera
	local t0 = os.clock()
	local done = false
	local function stop()
		if not done then
			done = true
			RunService:UnbindFromRenderStep(RENDER_NAME)
		end
	end
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 2, function(dt: number)
		if os.clock() - t0 > NUDGE_SECONDS or not part.Parent or not free() then
			stop()
			return
		end
		local from = camera.CFrame
		local to = part.Position - from.Position
		if to.Magnitude < 1 then
			stop()
			return
		end
		local goal = CFrame.lookAt(from.Position, from.Position + to.Unit)
		if from.LookVector:Dot(to.Unit) > 0.995 then
			stop() -- within about 6 degrees: close enough, hand it back
			return
		end
		camera.CFrame = from:Lerp(goal, 1 - math.exp(-5 * dt))
	end)
	task.delay(NUDGE_SECONDS + 0.1, stop)
end

--- Present the first turn. Yields for a few seconds; call it in its own
--- thread. Safe when nothing was staged: it then does nothing.
function FirstTurn.present(night: Instance)
	local part = target(night)
	local t0 = os.clock()
	while not part and os.clock() - t0 < FIND_SECONDS do
		task.wait(0.1)
		part = target(night)
	end
	if not part then
		return
	end
	local distance = (part.Position - workspace.CurrentCamera.CFrame.Position).Magnitude
	if distance > HEAR_RANGE then
		return
	end
	if distance <= NUDGE_RANGE then
		AudioPlayer.play("sfx_sting_reveal", { volume = 0.6 })
		Captions.say({ label = "Hacker", text = "I'm not gonna make it." })
		if free() then
			nudge(part)
		end
	end
	task.wait(TURN_SECONDS)
	if part.Parent then
		AudioPlayer.playAny("sfx_scream_far_", { parent = part, volume = 1, maxDistance = HEAR_RANGE })
	end
end

return FirstTurn
