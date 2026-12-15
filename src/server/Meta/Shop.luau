--!strict
--------------------------------------------------------------------------------
-- Meta/Shop.luau
-- The ShopRequest RemoteFunction: buying and equipping stacks and swag.
--
--   request  { action = "buy" | "equip", kind = "stack" | "hoodie" | "lanyard"
--              | "keyboard", id = string }
--   reply    { ok = boolean, error = string?, profile = snapshot? }
--
-- The client only names an item. Everything else is decided here from the
-- player's own profile and MetaConfig: that the item exists, what it costs,
-- whether they own it and can pay. Only in the lobby phase, a few requests a
-- second at most. Buying an item also equips it.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local MetaConfig = require(Shared:WaitForChild("MetaConfig"))
local Net = require(Shared:WaitForChild("Net"))

local Profile = require(script.Parent:WaitForChild("Profile"))

local REQUEST_COOLDOWN = 0.25

local Shop = {}

local lastRequest: { [Player]: number } = {}

local function inLobby(): boolean
	local value = ReplicatedStorage:FindFirstChild("CurrentPhase")
	return not (value and value:IsA("IntValue")) or value.Value == GameConfig.Phase.LOBBY
end

local function fail(message: string): { [string]: any }
	return { ok = false, error = message }
end

local function handle(player: Player, request: any): { [string]: any }
	if typeof(request) ~= "table" then
		return fail("Bad request")
	end
	local action, kind, id = request.action, request.kind, request.id
	if typeof(action) ~= "string" or typeof(kind) ~= "string" or typeof(id) ~= "string" then
		return fail("Bad request")
	end
	local now = os.clock()
	if now - (lastRequest[player] or -math.huge) < REQUEST_COOLDOWN then
		return fail("Slow down")
	end
	lastRequest[player] = now

	local item = MetaConfig.find(kind, id)
	if not item then
		return fail("No such item")
	end
	if not inLobby() then
		return fail("Not during a night")
	end
	local data = Profile.get(player)
	if not data or not Profile.isLoaded(player) then
		return fail("Your profile is still loading")
	end
	local owned = Profile.owns(player, kind, id)

	if action == "buy" then
		if owned then
			return fail("Already yours")
		end
		if data.credits < item.price then
			return fail(string.format("%d more credits needed", item.price - data.credits))
		end
		Profile.update(player, function(d)
			d.credits -= item.price
			if kind == "stack" then
				d.ownedStacks[id] = true
			else
				d.ownedCosmetics[MetaConfig.cosmeticKey(kind, id)] = true
			end
			local equipped = d.equipped :: any
			equipped[kind] = id
		end)
	elseif action == "equip" then
		if not owned then
			return fail("You don't own that")
		end
		Profile.update(player, function(d)
			local equipped = d.equipped :: any
			equipped[kind] = id
		end)
	else
		return fail("Bad request")
	end
	return { ok = true, profile = Profile.snapshot(player) }
end

function Shop.start()
	Net.func("ShopRequest").OnServerInvoke = function(player: Player, request: any)
		local ok, reply = pcall(handle, player, request)
		if not ok then
			warn("[Meta] ShopRequest failed:", reply)
			return fail("Something went wrong")
		end
		return reply
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		lastRequest[player] = nil
	end)
end

return Shop
