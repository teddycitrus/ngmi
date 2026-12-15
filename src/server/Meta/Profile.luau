--!strict
--------------------------------------------------------------------------------
-- Meta/Profile.luau
-- What a player keeps between nights, loaded from one data store key per
-- player ("u_<UserId>", so a right-to-be-forgotten request is one key).
--
--   data = { credits, ownedStacks, ownedCosmetics,
--            equipped = { stack, hoodie, lanyard, keyboard },
--            highestNightWon, overtimeBest, loreFound = { [id] = true },
--            stats = { runs, wins, commits, revives } }
--
-- Rules:
--   * A session lock ({ job, t } stored with the data) keeps two servers from
--     writing one profile. A joining server waits a few seconds for the
--     previous server to release it (the lobby to match teleport), then takes
--     it over; a server that lost its lock stops saving that profile.
--   * Saved on leave (lock released), on BindToClose, on an autosave timer and
--     a few seconds after any change.
--   * If the load fails the player gets default data that is never saved, the
--     load is retried in the background and changes made meanwhile (credits
--     from a night) are applied again on top of the real data.
--   * Without data stores (Studio, no API access) everything stays in memory.
--
-- Publishes the player attributes Stack, KeyboardPack and Credits.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MetaConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MetaConfig"))
local Store = require(script.Parent:WaitForChild("Store"))

export type Equipped = { stack: string, hoodie: string, lanyard: string, keyboard: string }
export type Stats = { runs: number, wins: number, commits: number, revives: number }
export type Data = {
	credits: number,
	ownedStacks: { [string]: boolean },
	ownedCosmetics: { [string]: boolean },
	equipped: Equipped,
	highestNightWon: number,
	overtimeBest: number,
	loreFound: { [string]: boolean },
	stats: Stats,
}

type Session = {
	userId: number,
	data: Data,
	loaded: boolean, -- real data (or memory mode) is in place
	persistent: boolean, -- this server holds the lock and may save
	version: number, -- bumped on every change
	savedVersion: number,
	pending: { (Data) -> () }, -- changes made before the load finished
	saving: boolean,
	saveQueued: boolean,
	gone: boolean,
}

local STORE_NAME = "MetaProfiles_v1"
local LOCK_TTL = 300 -- seconds after which another server's lock counts as dead
local LOCK_TRIES = 6 -- load attempts while another live server holds the lock
local LOCK_RETRY_DELAY = 1.5
local AUTOSAVE_SECONDS = 120
local CHANGE_SAVE_DELAY = 4
local RELOAD_DELAY = 30
local RELOAD_TRIES = 5
local CLOSE_TIMEOUT = 25

local Profile = {}

local sessions: { [Player]: Session } = {}
local listeners: { (Player, Data) -> () } = {}
local started = false

local function keyOf(userId: number): string
	return "u_" .. userId
end

local function num(value: any, default: number): number
	return if typeof(value) == "number" and value == value then value else default
end

local function set(value: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	if typeof(value) == "table" then
		for k, v in value do
			if typeof(k) == "string" and v == true then
				out[k] = true
			end
		end
	end
	return out
end

local function owns(data: Data, kind: string, id: string): boolean
	local item = MetaConfig.find(kind, id)
	if not item then
		return false
	end
	if item.price <= 0 then
		return true
	end
	if kind == "stack" then
		return data.ownedStacks[id] == true
	end
	return data.ownedCosmetics[MetaConfig.cosmeticKey(kind, id)] == true
end

--- Build valid profile data from whatever was stored (nil for a new player).
local function sanitize(raw: any): Data
	local src = if typeof(raw) == "table" then raw else {}
	local stats = if typeof(src.stats) == "table" then src.stats else {}
	local eq = if typeof(src.equipped) == "table" then src.equipped else {}
	local data: Data = {
		credits = math.max(0, math.floor(num(src.credits, 0))),
		ownedStacks = set(src.ownedStacks),
		ownedCosmetics = set(src.ownedCosmetics),
		equipped = {
			stack = MetaConfig.Defaults.stack,
			hoodie = MetaConfig.Defaults.hoodie,
			lanyard = MetaConfig.Defaults.lanyard,
			keyboard = MetaConfig.Defaults.keyboard,
		},
		highestNightWon = math.clamp(math.floor(num(src.highestNightWon, 0)), 0, MetaConfig.MAX_NIGHT),
		overtimeBest = math.max(0, num(src.overtimeBest, 0)),
		loreFound = set(src.loreFound),
		stats = {
			runs = math.max(0, math.floor(num(stats.runs, 0))),
			wins = math.max(0, math.floor(num(stats.wins, 0))),
			commits = math.max(0, math.floor(num(stats.commits, 0))),
			revives = math.max(0, math.floor(num(stats.revives, 0))),
		},
	}
	local equipped = data.equipped :: any
	for _, kind in MetaConfig.Kinds do
		local id = eq[kind]
		if typeof(id) == "string" and owns(data, kind, id) then
			equipped[kind] = id
		end
	end
	return data
end

local function publish(player: Player, session: Session)
	if not player.Parent then
		return
	end
	local data = session.data
	player:SetAttribute("Stack", data.equipped.stack)
	player:SetAttribute("KeyboardPack", data.equipped.keyboard)
	player:SetAttribute("Credits", data.credits)
	for _, listener in listeners do
		task.spawn(listener, player, data)
	end
end

--------------------------------------------------------------------------------
-- Saving
--------------------------------------------------------------------------------

--- Write the session to its key. `release` drops the lock (the player left).
--- Yields. Returns false when nothing was written.
local function save(session: Session, release: boolean): boolean
	if not session.persistent then
		return false
	end
	while session.saving do
		task.wait(0.2)
	end
	if not session.persistent then
		return false
	end
	session.saving = true
	local version = session.version
	local lost = false
	local ok, err = Store.update(STORE_NAME, keyOf(session.userId), function(old: any): any
		lost = false
		if typeof(old) == "table" and typeof(old.lock) == "table" and old.lock.job ~= game.JobId then
			lost = true
			return nil
		end
		local payload: any = table.clone(session.data)
		payload.v = 1
		payload.lock = if release then nil else { job = game.JobId, t = os.time() }
		return payload
	end)
	session.saving = false
	if lost then
		session.persistent = false
		warn(
			string.format(
				"[Meta] Profile %d is now held by another server; this server stops saving it.",
				session.userId
			)
		)
		return false
	end
	if not ok then
		warn(string.format("[Meta] Saving profile %d failed: %s", session.userId, tostring(err)))
		return false
	end
	session.savedVersion = math.max(session.savedVersion, version)
	if release then
		session.persistent = false
	end
	return true
end

local function queueSave(session: Session)
	if session.saveQueued or not session.persistent then
		return
	end
	session.saveQueued = true
	task.delay(CHANGE_SAVE_DELAY, function()
		session.saveQueued = false
		if not session.gone and session.version ~= session.savedVersion then
			save(session, false)
		end
	end)
end

--------------------------------------------------------------------------------
-- Loading
--------------------------------------------------------------------------------

local function adopt(player: Player, session: Session, data: Data, persistent: boolean)
	for _, change in session.pending do
		change(data)
	end
	local changed = #session.pending > 0
	table.clear(session.pending)
	session.data = data
	session.loaded = true
	session.persistent = persistent
	session.version += 1
	if not changed then
		session.savedVersion = session.version
	end
	publish(player, session)
	if changed then
		queueSave(session)
	end
end

--- One pass at loading and locking the profile. Returns true when it is in.
local function tryLoad(player: Player, session: Session): boolean
	for try = 1, LOCK_TRIES do
		local blocked = false
		local ok, result = Store.update(STORE_NAME, keyOf(session.userId), function(old: any): any
			blocked = false
			local stored: any = if typeof(old) == "table" then old else {}
			local lock = stored.lock
			local heldElsewhere = typeof(lock) == "table"
				and lock.job ~= game.JobId
				and typeof(lock.t) == "number"
				and os.time() - lock.t < LOCK_TTL
			if heldElsewhere and try < LOCK_TRIES then
				blocked = true
				return nil
			end
			stored.lock = { job = game.JobId, t = os.time() }
			return stored
		end)
		if session.gone then
			if ok and not blocked then
				-- left while loading: hand the lock back, data untouched
				session.persistent = true
				session.data = sanitize(result)
				save(session, true)
			end
			return true
		end
		if not ok then
			warn(string.format("[Meta] Loading profile %d failed: %s", session.userId, tostring(result)))
			return false
		end
		if not blocked then
			adopt(player, session, sanitize(result), true)
			return true
		end
		task.wait(LOCK_RETRY_DELAY)
	end
	return false
end

local function load(player: Player, session: Session)
	if not Store.available() then
		if not session.gone then
			-- changes made so far are already in this data
			table.clear(session.pending)
			adopt(player, session, session.data, false)
		end
		return
	end
	for round = 1, RELOAD_TRIES do
		if session.gone or tryLoad(player, session) then
			return
		end
		if round < RELOAD_TRIES then
			task.wait(RELOAD_DELAY)
		end
	end
	warn(string.format("[Meta] Profile %d never loaded; this session is not saved.", session.userId))
end

local function onPlayerAdded(player: Player)
	if sessions[player] then
		return
	end
	local session: Session = {
		userId = player.UserId,
		data = sanitize(nil),
		loaded = false,
		persistent = false,
		version = 0,
		savedVersion = 0,
		pending = {},
		saving = false,
		saveQueued = false,
		gone = false,
	}
	sessions[player] = session
	-- defaults at once, so readers of the attributes never see nil
	player:SetAttribute("Stack", session.data.equipped.stack)
	player:SetAttribute("KeyboardPack", session.data.equipped.keyboard)
	player:SetAttribute("Credits", 0)
	task.spawn(load, player, session)
end

local function onPlayerRemoving(player: Player)
	local session = sessions[player]
	if not session then
		return
	end
	session.gone = true
	sessions[player] = nil
	save(session, true)
end

--------------------------------------------------------------------------------
-- API
--------------------------------------------------------------------------------

--- Start loading profiles for everyone who joins. Safe to call more than once.
function Profile.start()
	if started then
		return
	end
	started = true
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for _, session in sessions do
				-- also refreshes the lock time so other servers see it as live
				task.spawn(save, session, false)
			end
		end
	end)

	game:BindToClose(function()
		local waiting = 0
		for player, session in sessions do
			sessions[player] = nil
			session.gone = true
			if session.persistent then
				waiting += 1
				task.spawn(function()
					save(session, true)
					waiting -= 1
				end)
			end
		end
		local deadline = os.clock() + CLOSE_TIMEOUT
		while waiting > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

--- The player's data (defaults until the load finishes). Read only: change it
--- through Profile.update.
function Profile.get(player: Player): Data?
	local session = sessions[player]
	return if session then session.data else nil
end

function Profile.isLoaded(player: Player): boolean
	local session = sessions[player]
	return session ~= nil and session.loaded
end

--- Wait until the player's profile is loaded. False on timeout or leave.
function Profile.waitLoaded(player: Player, timeout: number): boolean
	local deadline = os.clock() + timeout
	while os.clock() < deadline do
		local session = sessions[player]
		if not session then
			if not player.Parent then
				return false
			end
		elseif session.loaded then
			return true
		end
		task.wait(0.2)
	end
	return false
end

--- Change a profile. `change` edits the data in place; it must not yield, and
--- it may run a second time if the real data arrives later. Returns false if
--- the player has no session.
function Profile.update(player: Player, change: (Data) -> ()): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	change(session.data)
	session.version += 1
	if not session.loaded then
		table.insert(session.pending, change)
	end
	publish(player, session)
	queueSave(session)
	return true
end

--- Save now (after a night's payout, before the team teleports home). Yields.
function Profile.flush(player: Player)
	local session = sessions[player]
	if session and session.version ~= session.savedVersion then
		save(session, false)
	end
end

function Profile.owns(player: Player, kind: string, id: string): boolean
	local session = sessions[player]
	return session ~= nil and owns(session.data, kind, id)
end

--- Highest night ladder level this player may pick as party leader.
function Profile.maxNight(player: Player): number
	local session = sessions[player]
	return MetaConfig.maxNightFor(if session then session.data.highestNightWon else 0)
end

--- What the client is sent: the data plus whether it is the saved profile.
function Profile.snapshot(player: Player): { [string]: any }?
	local session = sessions[player]
	if not session then
		return nil
	end
	local out: { [string]: any } = table.clone(session.data) :: any
	out.loaded = session.loaded
	out.saved = session.persistent
	return out
end

--- Call `listener(player, data)` after every change and once on load.
function Profile.onChanged(listener: (Player, Data) -> ())
	table.insert(listeners, listener)
end

--- Show a loadout on the player's attributes before the profile has loaded
--- (the lobby passes it along with the teleport). Ignored once loaded.
function Profile.provisional(player: Player, loadout: any)
	local session = sessions[player]
	if not session or session.loaded or typeof(loadout) ~= "table" then
		return
	end
	local equipped = session.data.equipped :: any
	for _, kind in MetaConfig.Kinds do
		local id = loadout[kind]
		local item = if typeof(id) == "string" then MetaConfig.find(kind, id) else nil
		-- Teleport data comes from the client: a stack carries a gameplay perk,
		-- so until ownership is known only the free ones are taken on trust.
		if item and (kind ~= "stack" or item.price == 0) then
			equipped[kind] = id
		end
	end
	player:SetAttribute("Stack", session.data.equipped.stack)
	player:SetAttribute("KeyboardPack", session.data.equipped.keyboard)
end

return Profile
