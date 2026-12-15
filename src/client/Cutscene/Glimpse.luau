--!strict
-- Glimpse.luau
-- The evening's first hint of what is coming. Once, between the doors locking
-- and the mentors turning, a dark hunched figure stands at the far end of the
-- corridor the player is looking down. When the player has looked at it for a
-- moment (or it has waited long enough) the lights stutter and it is gone.
--
-- Client only and harmless: no collision, no damage, nothing on the server.
-- Each player gets their own, at their own moment.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local RigPose = require(Shared:WaitForChild("RigPose"))
local CutsceneActors = require(Shared:WaitForChild("CutsceneActors"))

local Glimpse = {}

local MIN_DIST, MAX_DIST = 34, 56 -- studs down the corridor
local LOOK_DOT = 0.985 -- about 10 degrees off the crosshair counts as looking
local LOOK_SECONDS = 0.7 -- looked at this long, it goes
local MAX_SECONDS = 7 -- or it goes anyway

local HUNCH: RigPose.Pose = {
	waist = Vector3.new(26, 0, 4),
	neck = Vector3.new(-12, 0, 16),
	rS = Vector3.new(8, 0, 6),
	lS = Vector3.new(8, 0, -6),
	rE = Vector3.new(10, 0, 0),
	lE = Vector3.new(10, 0, 0),
	rK = Vector3.new(8, 0, 0),
	lK = Vector3.new(8, 0, 0),
}

local shown = false

local function rayParams(): RaycastParams
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	local char = Players.LocalPlayer.Character
	if char then
		table.insert(ignore, char)
	end
	for _, name in { "AmbientPeople", "NPCs", "NGMI", "AtmosphereDust", "AtmosphereGroundFog" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(ignore, f)
		end
	end
	p.FilterDescendantsInstances = ignore
	return p
end

--- A floor spot far down the line of sight, or nil when the view is short.
local function findSpot(): (Vector3?, Vector3?)
	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Custom then
		return nil
	end
	local look = cam.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.9 then
		return nil -- looking at the floor or ceiling
	end
	flat = flat.Unit
	local origin = cam.CFrame.Position
	local params = rayParams()
	local hit = workspace:Raycast(origin, flat * (MAX_DIST + 6), params)
	local reach = if hit then (hit.Position - origin).Magnitude - 4 else MAX_DIST
	if reach < MIN_DIST then
		return nil
	end
	local at = origin + flat * math.min(reach, MAX_DIST)
	local floor = workspace:Raycast(at + Vector3.new(0, 2, 0), Vector3.new(0, -14, 0), params)
	if not floor or math.abs(floor.Position.Y - (origin.Y - 4.5)) > 3 then
		return nil -- not the same floor level (a stairwell, a drop)
	end
	return floor.Position, -flat
end

--- A dark copy of one of the crowd, hunched, facing the player.
local function buildFigure(pos: Vector3, facing: Vector3): Model?
	local sources = CutsceneActors.gatherSources({ "AmbientPeople" })
	if #sources == 0 then
		return nil
	end
	local holder = Instance.new("Model")
	holder.Name = "Glimpse"
	local actor = CutsceneActors.spawn({
		source = sources[math.random(1, #sources)],
		parent = holder,
		cframe = CFrame.lookAt(pos + Vector3.new(0, 3, 0), pos + Vector3.new(0, 3, 0) + facing),
		stripClothes = true,
	})
	if not actor then
		holder:Destroy()
		return nil
	end
	-- a silhouette: every surface near black, no textures, no glow
	for _, d in actor.model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Color = Color3.fromRGB(10, 9, 11)
			d.Material = Enum.Material.SmoothPlastic
			d.Reflectance = 0
			if d:IsA("MeshPart") then
				d.TextureID = ""
			end
		elseif d:IsA("SpecialMesh") then
			d.TextureId = ""
		elseif d:IsA("Decal") or d:IsA("Texture") or d:IsA("SurfaceAppearance") or d:IsA("Light") then
			d:Destroy()
		end
	end
	-- stand the feet on the floor
	actor.rig:write(HUNCH)
	local _, size = actor.model:GetBoundingBox()
	local root = actor.root
	if root then
		local footY = actor.model:GetBoundingBox().Position.Y - size.Y / 2
		actor.setPivot(actor.model:GetPivot() + Vector3.new(0, pos.Y - footY, 0))
	end
	holder.Parent = workspace
	return holder
end

local function stutterAndRemove(fig: Model)
	AudioPlayer.play("sfx_flicker_buzz", { volume = 0.7 })
	local base = Lighting.ExposureCompensation
	for i, dip in { -2.6, -0.3, -3.4, -0.8, -4 } do
		Lighting.ExposureCompensation = base + dip
		if i == 3 then
			fig:Destroy() -- gone in the dark frame
		end
		task.wait(0.05 + math.random() * 0.1)
	end
	Lighting.ExposureCompensation = base
	task.delay(0.4, function()
		AudioPlayer.play("sfx_sting_reveal", { volume = 0.25 })
	end)
end

--- Try for up to `window` seconds to find a corridor view; show the figure
--- once. Does nothing after it has played this night.
function Glimpse.attempt(window: number)
	if shown then
		return
	end
	local deadline = os.clock() + window
	task.spawn(function()
		while not shown and os.clock() < deadline do
			local pos, facing = findSpot()
			if pos and facing then
				local fig = buildFigure(pos, facing)
				if fig then
					shown = true
					local looked, started = 0, os.clock()
					local conn: RBXScriptConnection
					conn = RunService.RenderStepped:Connect(function(dt)
						local cam = workspace.CurrentCamera
						local head = fig:FindFirstChild("Head", true) :: BasePart?
						if not fig.Parent or not cam or not head then
							conn:Disconnect()
							return
						end
						local to = head.Position - cam.CFrame.Position
						if to.Unit:Dot(cam.CFrame.LookVector) > LOOK_DOT then
							looked += dt
						end
						if looked >= LOOK_SECONDS or os.clock() - started > MAX_SECONDS then
							conn:Disconnect()
							task.spawn(stutterAndRemove, fig)
						end
					end)
					return
				end
			end
			task.wait(0.4)
		end
	end)
end

function Glimpse.reset()
	shown = false
	local fig = workspace:FindFirstChild("Glimpse")
	if fig then
		fig:Destroy()
	end
end

return Glimpse
