--!strict
--------------------------------------------------------------------------------
-- Meta/ProfileClient.luau
-- The client's copy of the player's saved profile and of the leaderboards,
-- kept current from the ProfileSync remote (server MetaService), and the one
-- place that calls the ShopRequest RemoteFunction. The lobby panels and the
-- results screen read from here. The server stays the authority: this copy is
-- only for display.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MetaConfig = require(Shared:WaitForChild("MetaConfig"))
local Net = require(Shared:WaitForChild("Net"))

export type Row = { userId: number, name: string, value: number }
export type Boards = { wins: { Row }, overtime: { Row } }
export type Profile = {
	credits: number,
	ownedStacks: { [string]: boolean },
	ownedCosmetics: { [string]: boolean },
	equipped: { [string]: string },
	highestNightWon: number,
	overtimeBest: number,
	loreFound: { [string]: boolean },
	stats: { runs: number, wins: number, commits: number, revives: number },
	loaded: boolean,
	saved: boolean,
}

local ProfileClient = {}

local profile: Profile = {
	credits = 0,
	ownedStacks = {},
	ownedCosmetics = {},
	equipped = table.clone(MetaConfig.Defaults) :: any,
	highestNightWon = 0,
	overtimeBest = 0,
	loreFound = {},
	stats = { runs = 0, wins = 0, commits = 0, revives = 0 },
	loaded = false,
	saved = false,
}
local boards: Boards = { wins = {}, overtime = {} }
local listeners: { [number]: () -> () } = {}
local nextListener = 0
local started = false
local syncRemote: RemoteEvent? = nil

local function notify()
	for _, listener in listeners do
		task.spawn(listener)
	end
end

local function adopt(raw: any)
	if typeof(raw) ~= "table" or typeof(raw.equipped) ~= "table" or typeof(raw.stats) ~= "table" then
		return
	end
	raw.ownedStacks = if typeof(raw.ownedStacks) == "table" then raw.ownedStacks else {}
	raw.ownedCosmetics = if typeof(raw.ownedCosmetics) == "table" then raw.ownedCosmetics else {}
	raw.loreFound = if typeof(raw.loreFound) == "table" then raw.loreFound else {}
	profile = raw :: Profile
	notify()
end

--- Start listening for the server's copies. Safe to call more than once.
function ProfileClient.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		local remote = Net.remote("ProfileSync")
		syncRemote = remote
		remote.OnClientEvent:Connect(function(payload: any)
			if typeof(payload) ~= "table" then
				return
			end
			if payload.type == "profile" then
				adopt(payload.profile)
			elseif payload.type == "leaderboard" then
				boards = {
					wins = if typeof(payload.wins) == "table" then payload.wins else {},
					overtime = if typeof(payload.overtime) == "table" then payload.overtime else {},
				}
				notify()
			end
		end)
	end)
end

function ProfileClient.get(): Profile
	return profile
end

function ProfileClient.boards(): Boards
	return boards
end

--- Ask the server to send the profile and leaderboards again.
function ProfileClient.resync()
	if syncRemote then
		syncRemote:FireServer()
	end
end

--- Call `listener` whenever the profile or the leaderboards change. Returns a
--- function that stops it.
function ProfileClient.onChanged(listener: () -> ()): () -> ()
	nextListener += 1
	local id = nextListener
	listeners[id] = listener
	return function()
		listeners[id] = nil
	end
end

function ProfileClient.owns(kind: string, id: string): boolean
	local item = MetaConfig.find(kind, id)
	if not item then
		return false
	end
	if item.price <= 0 then
		return true
	end
	if kind == "stack" then
		return profile.ownedStacks[id] == true
	end
	return profile.ownedCosmetics[MetaConfig.cosmeticKey(kind, id)] == true
end

function ProfileClient.loreCount(): number
	local count = 0
	for _ in profile.loreFound do
		count += 1
	end
	return count
end

--- Buy or equip an item. Yields. Returns success and the server's reason on
--- failure.
function ProfileClient.request(action: "buy" | "equip", kind: string, id: string): (boolean, string?)
	local ok, reply = pcall(function()
		return Net.func("ShopRequest"):InvokeServer({ action = action, kind = kind, id = id })
	end)
	if not ok or typeof(reply) ~= "table" then
		return false, "The swag table didn't answer"
	end
	if reply.ok ~= true then
		return false, if typeof(reply.error) == "string" then reply.error else "That didn't work"
	end
	adopt(reply.profile)
	return true, nil
end

--- 1250 -> "1,250"
function ProfileClient.formatNumber(n: number): string
	local text = tostring(math.floor(n))
	local out = text
	while true do
		local replaced, count = string.gsub(out, "^(-?%d+)(%d%d%d)", "%1,%2")
		out = replaced
		if count == 0 then
			break
		end
	end
	return out
end

--- 7.5 -> "7.5 h", 7 -> "7 h"
function ProfileClient.formatHours(hours: number): string
	local tenths = math.floor(hours * 10 + 0.5) / 10
	return if tenths == math.floor(tenths) then string.format("%d h", tenths) else string.format("%.1f h", tenths)
end

return ProfileClient
