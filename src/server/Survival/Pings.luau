--!strict
--------------------------------------------------------------------------------
-- Survival/Pings.luau
-- Server side of pings. A human asks for a marker at a world position (their
-- camera ray hit); the server checks the sender, the position and a cooldown,
-- then shows it to every human with PingShown. Turned players neither send
-- nor receive. A ping from a player whose Stack is "pm" shows through walls.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local Net = require(Shared:WaitForChild("Net"))

local CFG = NightConfig.Survival
local MAX_PING_DISTANCE = 320 -- studs from the sender; the client ray is 300

export type Hooks = {
	isActive: () -> boolean,
	isTurned: (Player) -> boolean,
}

local Pings = {}

local lastPing: { [Player]: number } = {}

function Pings.start(hooks: Hooks)
	local ping = Net.remote("Ping")
	local shown = Net.remote("PingShown")

	ping.OnServerEvent:Connect(function(player: Player, pos: unknown)
		if not hooks.isActive() or hooks.isTurned(player) then
			return
		end
		if typeof(pos) ~= "Vector3" then
			return
		end
		local at = pos :: Vector3
		-- NaN fails every comparison, so this also rejects it.
		if not (at.Magnitude < 1e5) then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (root and root:IsA("BasePart")) then
			return
		end
		if (at - root.Position).Magnitude > MAX_PING_DISTANCE then
			return
		end
		local now = os.clock()
		if now - (lastPing[player] or 0) < CFG.pingCooldown - 0.1 then
			return
		end
		lastPing[player] = now

		local through = player:GetAttribute("Stack") == "pm"
		for _, other in Players:GetPlayers() do
			if not hooks.isTurned(other) then
				shown:FireClient(other, player.UserId, at, through, CFG.pingSeconds)
			end
		end
	end)

	-- Server to client only; drain anything a client sends.
	shown.OnServerEvent:Connect(function() end)

	Players.PlayerRemoving:Connect(function(player: Player)
		lastPing[player] = nil
	end)
end

return Pings
