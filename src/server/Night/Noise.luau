--!strict
--------------------------------------------------------------------------------
-- Night/Noise.luau  (ModuleScript, started by NGMIController)
-- The sprint noise. Every half second each human who is sprinting fires the
-- Noise bus: Noise(pos, radius, player, "sprint"), radius
-- NightConfig.Monsters.sprintNoiseRadius, scaled by designerNoiseScale for the
-- Designer stack. Walking is silent. Other systems fire the same bus for
-- typos, the rubber duck, alarms and screams; the Crunch hunts all of it.
--
-- "Sprinting" is the player's Sprinting attribute when the server can see
-- one. StaminaController sets it on the client, which does not replicate, so
-- the fallback is the character's measured ground speed: above the midpoint
-- of walk and sprint speed is a sprint.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))

local Noise = {}

local INTERVAL = 0.5
local SPRINT_SPEED = (GameConfig.Player.walkSpeed + GameConfig.Player.sprintSpeed) / 2

local bus = ServerComm.bus("Noise")
local running = false

--- The bus, for anyone who wants to fire or hear it.
function Noise.bus(): BindableEvent
	return bus
end

function Noise.fire(pos: Vector3, radius: number, source: Player?, kind: string)
	if radius > 0 then
		bus:Fire(pos, radius, source, kind)
	end
end

--- Is this player running flat out right now? Downed, turned and hiding
--- players never count.
function Noise.isSprinting(player: Player): boolean
	if
		player:GetAttribute("Downed") == true
		or player:GetAttribute("Turned") == true
		or player:GetAttribute("Hiding") == true
	then
		return false
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and hum.Health > 0 and root and root:IsA("BasePart")) then
		return false
	end
	local v = root.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	if player:GetAttribute("Sprinting") == true then
		return speed > 2
	end
	return speed > SPRINT_SPEED
end

local function radiusFor(player: Player): number
	local radius = NightConfig.Monsters.sprintNoiseRadius
	if player:GetAttribute("Stack") == "designer" then
		radius *= NightConfig.Monsters.designerNoiseScale
	end
	return radius
end

--- Start the sprint loop. `active` says whether the night is on; nothing
--- fires while it returns false.
function Noise.start(active: () -> boolean)
	if running then
		return
	end
	running = true
	task.spawn(function()
		while true do
			task.wait(INTERVAL)
			if not active() then
				continue
			end
			for _, player in Players:GetPlayers() do
				if Noise.isSprinting(player) then
					local char = player.Character
					local root = char and char:FindFirstChild("HumanoidRootPart")
					if root and root:IsA("BasePart") then
						Noise.fire(root.Position, radiusFor(player), player, "sprint")
					end
				end
			end
		end
	end)
end

return Noise
