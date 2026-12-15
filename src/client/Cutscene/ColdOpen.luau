--!strict
--------------------------------------------------------------------------------
-- Cutscene/ColdOpen.luau
-- 11:58 PM. The player wakes at their desk: about four seconds through their
-- own eyes, head down on the desk, lids opening, the head lifting level, and
-- then normal control. Nothing else on screen is touched, so the HUD and the
-- first objective come up underneath it.
--
-- The camera is Scriptable for the shot and follows the character's head
-- every frame, so a late teleport to the desk is harmless. CameraController
-- defers its phase setup until the camera leaves Scriptable (HANDOFF 3.9).
--------------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Common = require(script.Parent:WaitForChild("Common"))
local Lids = require(script.Parent:WaitForChild("Lids"))

local RENDER_NAME = "ColdOpenCamera"
local BLACK = 0.5 -- seconds with the eyes shut before they open
local LIFT_START = 0.9
local LIFT_SECONDS = 2.9
local TOTAL = 4.0

local ColdOpen = {}

local playing = false

function ColdOpen.isPlaying(): boolean
	return playing
end

--- Play the wake-up shot. Yields until control is back (about 4 s), or
--- returns at once when there is no character or another scene has the camera.
function ColdOpen.play()
	local player = Players.LocalPlayer
	local camera = workspace.CurrentCamera
	if playing or camera.CameraType == Enum.CameraType.Scriptable then
		return
	end
	local char = player.Character
	if not char then
		return
	end
	local root = char:WaitForChild("HumanoidRootPart", 3)
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not (root and root:IsA("BasePart") and humanoid) then
		return
	end
	playing = true

	local gui = Common.overlay("ColdOpen", 600)
	local lids = Lids.new(gui)
	lids.set(1, 0)
	local blur = Instance.new("BlurEffect")
	blur.Name = "ColdOpenBlur"
	blur.Size = 20
	blur.Parent = Lighting

	Common.disableControls()
	-- The character is in front of its own eyes once the camera is scripted;
	-- keep it out of the lens, then put back what each part had.
	local before: { [Instance]: number } = {}
	local function hideBody()
		for _, d in char:GetDescendants() do
			if d:IsA("BasePart") or d:IsA("Decal") then
				if before[d] == nil then
					before[d] = d.LocalTransparencyModifier
				end
				d.LocalTransparencyModifier = 1
			end
		end
	end

	local t0 = os.clock()
	local prevFov = camera.FieldOfView
	camera.CameraType = Enum.CameraType.Scriptable
	local function shot()
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		hideBody()
		local head = char:FindFirstChild("Head")
		local eye = if head and head:IsA("BasePart")
			then head.Position + Vector3.new(0, 0.15, 0)
			else root.Position + Vector3.new(0, 1.6, 0)
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		look = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
		local u = math.clamp((os.clock() - t0 - LIFT_START) / LIFT_SECONDS, 0, 1)
		local down = 1 - u * u * (3 - 2 * u) -- 1 slumped on the desk, 0 upright
		local slump = eye + look * (0.8 * down) - Vector3.new(0, 0.9 * down, 0)
		camera.CFrame = CFrame.lookAt(slump, slump + look)
			* CFrame.Angles(math.rad(-58 * down), math.rad(9 * down), math.rad(14 * down))
		camera.FieldOfView = prevFov - 8 * down
	end
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 5, shot)

	local ok, err = pcall(function()
		task.wait(BLACK)
		TweenService:Create(blur, TweenInfo.new(TOTAL - BLACK, Enum.EasingStyle.Quad), { Size = 0 }):Play()
		lids.blinkOpen()
		task.wait(math.max(0, TOTAL - (os.clock() - t0)))
	end)
	if not ok then
		warn("[ColdOpen] " .. tostring(err))
	end

	RunService:UnbindFromRenderStep(RENDER_NAME)
	camera.FieldOfView = prevFov
	-- Hand the default camera the upright view of the desk, or it resumes the
	-- direction it had in the lobby and the player wakes facing a wall.
	do
		local head = char:FindFirstChild("Head")
		local eye = if head and head:IsA("BasePart")
			then head.Position + Vector3.new(0, 0.15, 0)
			else root.Position + Vector3.new(0, 1.6, 0)
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		look = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
		camera.CFrame = CFrame.lookAt(eye, eye + look)
	end
	for inst, value in before do
		if inst.Parent then
			(inst :: any).LocalTransparencyModifier = value
		end
	end
	Common.restoreCamera()
	Common.enableControls()
	blur:Destroy()
	gui:Destroy()
	playing = false
end

return ColdOpen
