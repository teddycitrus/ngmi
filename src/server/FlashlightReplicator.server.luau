--!strict
--------------------------------------------------------------------------------
-- FlashlightReplicator.server.luau
-- Mirrors each player's flashlight switch onto their character as the
-- "FlashlightOn" attribute, so teammates can draw a dim beam on that body
-- (client/TeammateFlashlights). The flashlight itself is client side
-- (FlashlightController); the owning client reports it on FlashlightToggle.
--
-- Input is validated as a boolean and rate-limited; a toggle inside the rate
-- window is deferred, never dropped, so the attribute can't drift from what
-- the client is doing. The light only shows during NIGHT2, for a player who
-- has not turned, on a night that has flashlights.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))

local FlashlightToggle = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("FlashlightToggle") :: RemoteEvent

local ATTR = "FlashlightOn"
local MIN_INTERVAL = 0.1 -- seconds between applied toggles per player

local phaseValue = ReplicatedStorage:FindFirstChild("CurrentPhase")
local isNight = phaseValue ~= nil and phaseValue:IsA("IntValue") and phaseValue.Value == GameConfig.Phase.NIGHT2
local wanted: { [Player]: boolean } = {} -- what the client last asked for
local lastApply: { [Player]: number } = {}
local queued: { [Player]: boolean } = {}

local function canShine(player: Player): boolean
	if not isNight or player:GetAttribute("Turned") == true or player:GetAttribute("HasFlashlight") == false then
		return false
	end
	local night = ReplicatedStorage:FindFirstChild("Night")
	return not (night and night:GetAttribute("Modifier") == "lights_out")
end

local function apply(player: Player)
	queued[player] = nil
	lastApply[player] = os.clock()
	local character = player.Character
	if not character then
		return
	end
	local on = wanted[player] == true and canShine(player)
	local value = if on then true else nil
	if character:GetAttribute(ATTR) ~= value then
		character:SetAttribute(ATTR, value)
	end
end

FlashlightToggle.OnServerEvent:Connect(function(player: Player, on: unknown)
	if type(on) ~= "boolean" then
		return
	end
	wanted[player] = on
	if queued[player] then
		return
	end
	local wait = MIN_INTERVAL - (os.clock() - (lastApply[player] or 0))
	if wait <= 0 then
		apply(player)
	else
		queued[player] = true
		task.delay(wait, function()
			if player.Parent then
				apply(player)
			end
		end)
	end
end)

-- Leaving the night switches every mirrored light off.
ServerComm.bus("PhaseChanged").Event:Connect(function(phase: number)
	isNight = phase == GameConfig.Phase.NIGHT2
	if not isNight then
		table.clear(wanted)
	end
	for _, player in Players:GetPlayers() do
		apply(player)
	end
end)

local function watchPlayer(player: Player)
	-- The client's light survives a respawn; the new body carries it on.
	player.CharacterAdded:Connect(function()
		apply(player)
	end)
	player:GetAttributeChangedSignal("Turned"):Connect(function()
		apply(player)
	end)
end

for _, player in Players:GetPlayers() do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)

Players.PlayerRemoving:Connect(function(player: Player)
	wanted[player] = nil
	lastApply[player] = nil
	queued[player] = nil
end)
