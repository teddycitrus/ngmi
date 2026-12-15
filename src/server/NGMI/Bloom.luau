--!strict
--------------------------------------------------------------------------------
-- NGMI/Bloom.luau
-- Bloom (bloom style). From its unlock hour the hackers still asleep in the
-- building (Ambient/Night sleepers: couches, sleeping bags, desks) start to
-- turn where they lie: husks, grey and overgrown but not moving. A husk
-- wakes into a Bloom NGMI when a human sprints within bloomWakeRadius of it
-- or holds a flashlight beam on it. Once awake it hunts by sight.
--
-- The flashlight is client side; all the server knows is the FlashlightToggle
-- remote (on or off, the sender's own light) and which way the character
-- faces, which is enough for "held on it for most of a second, with a clear
-- line, inside the beam's reach".
--
-- Husk models carry the attribute Husk = true.
--
-- Counter: walk past sleepers, and keep the light off them.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local NGMIMutation = require(Shared:WaitForChild("NGMIMutation"))
local Server = script.Parent.Parent
local AmbientNight = require(Server:WaitForChild("Ambient"):WaitForChild("Night"))
local Noise = require(Server:WaitForChild("Night"):WaitForChild("Noise"))
local Core = require(script.Parent:WaitForChild("Core"))
local Body = require(script.Parent:WaitForChild("Body"))

type Entity = Core.Entity
type Human = Core.Human

local Bloom = {}

local HUSK_MAX = 8
local HUSK_PROGRESS = 0.3 -- how far gone a husk looks
local BEAM_RANGE = 32
local BEAM_DOT = math.cos(math.rad(13))
local BEAM_HOLD = 0.7 -- seconds of light before it wakes
local WAKE_RADIUS = NightConfig.Monsters.bloomWakeRadius

type Husk = { model: Model, at: Vector3, lit: number }
local husks: { [Model]: Husk } = {}
local huskCount = 0
local lightOn: { [Player]: boolean } = {}

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
	local toggle = remotes and remotes:WaitForChild("FlashlightToggle", 30)
	if toggle and toggle:IsA("RemoteEvent") then
		-- only ever the sender's own light
		toggle.OnServerEvent:Connect(function(player: Player, on: any)
			lightOn[player] = on == true
		end)
	end
end)
Players.PlayerRemoving:Connect(function(player: Player)
	lightOn[player] = nil
end)

local function makeHusk(model: Model)
	AmbientNight.claim(model)
	model:SetAttribute("Husk", true)
	local ok, err =
		pcall(NGMIMutation.apply, model, 1, { style = NightConfig.Monsters.style.bloom, progress = HUSK_PROGRESS })
	if not ok then
		warn("[NGMI/Bloom] husk mutation failed: " .. tostring(err))
	end
	local at = model:GetPivot().Position
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		at = root.Position
	end
	husks[model] = { model = model, at = at, lit = 0 }
	huskCount += 1
end

local function wake(husk: Husk, by: Human)
	local model = husk.model
	husks[model] = nil
	local spot = AmbientNight.standSpot(model)
	model:Destroy()
	local e = Body.spawn("bloom", spot)
	Core.transition(e, "ALERT", by.player)
	Core.say(e, "Don't wake me up.", 2)
end

local function clearLine(from: Vector3, husk: Husk, ignore: Instance): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { ignore }
	local hit = workspace:Raycast(from, husk.at - from, params)
	return hit == nil or hit.Instance:IsDescendantOf(husk.model)
end

--- A few times a second. `active`: Bloom is among the night's active types.
function Bloom.tick(dt: number, active: boolean)
	if not active then
		return
	end
	-- One sleeper turns per tick until the building has its husks, so the
	-- mutation cost is spread out.
	if huskCount < HUSK_MAX and AmbientNight.fallen then
		for model in AmbientNight.sleepers do
			if model.Parent then
				makeHusk(model)
				break
			end
		end
	end

	for model, husk in husks do
		if not model.Parent then
			husks[model] = nil
			huskCount -= 1
			continue
		end
		local lit = false
		for _, h in Core.humans do
			if h.hiding then
				continue
			end
			local delta = husk.at - h.root.Position
			local dist = delta.Magnitude
			if dist <= WAKE_RADIUS and Noise.isSprinting(h.player) then
				wake(husk, h)
				lit = true
				break
			end
			if lightOn[h.player] and dist <= BEAM_RANGE and dist > 0.5 then
				local look = h.root.CFrame.LookVector
				local flatLook = Vector3.new(look.X, 0, look.Z)
				local flat = Vector3.new(delta.X, 0, delta.Z)
				local aimed = flat.Magnitude < 2
					or (flatLook.Magnitude > 0.1 and flatLook.Unit:Dot(flat.Unit) >= BEAM_DOT)
				if aimed then
					lit = true
					husk.lit += dt
					if husk.lit >= BEAM_HOLD then
						if clearLine(h.head.Position, husk, h.character) then
							wake(husk, h)
						else
							husk.lit = 0
						end
					end
					break
				end
			end
		end
		if not lit then
			husk.lit = math.max(0, husk.lit - dt)
		end
	end
end

--- The night ended. Husk models belong to the ambient crowd and go with it.
function Bloom.reset()
	table.clear(husks)
	huskCount = 0
end

return Bloom
