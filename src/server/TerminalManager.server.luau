--!strict
--------------------------------------------------------------------------------
-- TerminalManager.server.luau
-- The night's objective: ship commits at terminals.
--
-- At NIGHT2 start a few real workstations per floor become terminals (tag
-- "Terminal", attributes Floor, TerminalId, InUse). A terminal's "Commit"
-- prompt opens a typing session while its floor has power (FloorPower<n>) and
-- the player is human (not Downed, not Turned).
--
-- The server owns the session: the lines, the cursor, the progress. The typist
-- sends the characters they typed (TerminalInput "keys"); each one is checked
-- against the line and bounded by a typing-rate budget, so a client can claim
-- nothing it did not type in time (HANDOFF 3.7). A wrong character is a typo:
-- input locks, and the Noise bus tells the monsters where it came from.
--
-- A second player at the same terminal pair-programs: they watch while the
-- first one types, and every character counts pairMultiplier. Leaving, being
-- downed or the floor losing power ends the session; the terminal keeps its
-- progress for whoever sits down next.
--
-- Remotes (Shared.Net): TerminalSession (server to client: open, sync, typo,
-- close, fx), TerminalInput (client to server: keys, leave, touch).
-- Buses fired: Noise, CommitShipped, Stat. Writes ReplicatedStorage.Night
-- Commits and workspace TerminalsTotal<n> / TerminalsBusy<n>.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local NightConfig = require(ReplicatedStorage.Shared.NightConfig)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))
local Lines = require(script.Parent:WaitForChild("Terminals"):WaitForChild("Lines"))
local Picker = require(script.Parent:WaitForChild("Terminals"):WaitForChild("Picker"))

local Project = NightConfig.Project
local NIGHT2 = GameConfig.Phase.NIGHT2

local SessionRemote = Net.remote("TerminalSession")
local InputRemote = Net.remote("TerminalInput")

local NoiseBus = ServerComm.bus("Noise")
local CommitShippedBus = ServerComm.bus("CommitShipped")
local StatBus = ServerComm.bus("Stat")

-- A commit is this many correct characters at 1x: commitSeconds of steady
-- typing at about 3 characters a second (lines are code, symbols are slower).
local TYPING_RATE = 3
local NEED = math.max(10, math.floor(Project.commitSeconds * TYPING_RATE))
-- Nobody types faster than this for long; anything beyond the budget is dropped.
local RATE_PER_SECOND = 15
local RATE_BURST = 10
local MAX_BATCH = 24
local REACH = 12 -- studs from the terminal before the session drops
local MAX_MEMBERS = 2
-- The typist's own lock started when they made the typo, a round trip before
-- the server heard of it.
local LOCK_SLACK = 0.35

type Terminal = {
	station: Picker.Station,
	lines: { string },
	line: number,
	pos: number,
	work: number,
	members: { Player }, -- [1] types, [2] watches
	lockUntil: number,
	ack: number,
}

local terminals: { Terminal } = {}
local sessions: { [Player]: Terminal } = {}
local buckets: { [Player]: { tokens: number, at: number } } = {}
local touchPlayers: { [Player]: boolean } = {}
local powerConns: { RBXScriptConnection } = {}
local rng = Random.new()
local active = false
local commits = 0

--------------------------------------------------------------------------------
-- Shared state
--------------------------------------------------------------------------------
local function nightFolder(): Instance?
	return ReplicatedStorage:FindFirstChild("Night")
end

local function commitsNeeded(): number
	local folder = nightFolder()
	local n = folder and folder:GetAttribute("CommitsNeeded")
	return if typeof(n) == "number" and n > 0 then n else Project.commits
end

local function writeCommits()
	local folder = nightFolder()
	if folder then
		folder:SetAttribute("Commits", commits)
	end
end

local function projectDone(): boolean
	return commits >= commitsNeeded()
end

--- Before midnight only the first commit(s) can ship; then main is frozen
--- until the night proper (NightConfig.Evening.commitCap).
local function frozen(): boolean
	local folder = nightFolder()
	local hour = folder and folder:GetAttribute("Hour")
	return typeof(hour) == "number" and hour < 0 and commits >= NightConfig.Evening.commitCap
end

local function floorPowered(floor: number): boolean
	return workspace:GetAttribute("FloorPower" .. floor) ~= false
end

local function rootOf(player: Player): BasePart?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

--- Humans type. Downed, turned, hiding or dead players do not.
local function canType(player: Player): boolean
	if player:GetAttribute("Downed") == true or player:GetAttribute("Turned") == true then
		return false
	end
	if player:GetAttribute("Hiding") == true then
		return false
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0
end

local function inReach(player: Player, t: Terminal): boolean
	local root = rootOf(player)
	return root ~= nil and (root.Position - t.station.anchor.Position).Magnitude <= REACH
end

local function publishCounts()
	for floor = 0, 2 do
		local total, busy = 0, 0
		for _, t in terminals do
			if t.station.floor == floor then
				total += 1
				if #t.members > 0 then
					busy += 1
				end
			end
		end
		workspace:SetAttribute("TerminalsTotal" .. floor, if active then total else nil)
		workspace:SetAttribute("TerminalsBusy" .. floor, if active then busy else nil)
	end
end

--- Prompt, cue and replicated state for one terminal.
local function refresh(t: Terminal)
	local station = t.station
	local usable = active and floorPowered(station.floor) and not projectDone()
	-- a frozen terminal keeps its prompt, so pressing it can say why
	station.prompt.Enabled = usable and #t.members < MAX_MEMBERS
	station.prompt.ActionText = if #t.members > 0 then "Help code" else "Code"
	Picker.setCue(station, if not usable then "off" elseif #t.members > 0 then "busy" else "free")
	station.model:SetAttribute("InUse", #t.members > 0)
end

--------------------------------------------------------------------------------
-- Sessions
--------------------------------------------------------------------------------
local function stateFor(t: Terminal, index: number, op: string): { [string]: any }
	local other = t.members[if index == 1 then 2 else 1]
	return {
		op = op,
		id = t.station.id,
		line = t.line,
		pos = t.pos,
		work = t.work,
		need = NEED,
		role = if index == 1 then "type" else "watch",
		partner = if other then other.DisplayName else nil,
		lock = math.max(0, t.lockUntil - os.clock()),
		ack = t.ack,
	}
end

local function sync(t: Terminal)
	for i, member in t.members do
		SessionRemote:FireClient(member, stateFor(t, i, "sync"))
	end
end

local function leave(player: Player, reason: string)
	local t = sessions[player]
	if not t then
		return
	end
	sessions[player] = nil
	local i = table.find(t.members, player)
	if i then
		table.remove(t.members, i)
	end
	if player.Parent then
		SessionRemote:FireClient(player, { op = "close", id = t.station.id, reason = reason })
	end
	if i == 1 then
		-- Whoever is left becomes the typist; their batches start counting anew.
		t.ack = 0
	end
	sync(t)
	refresh(t)
	publishCounts()
end

local function closeAll(t: Terminal, reason: string)
	for _, member in table.clone(t.members) do
		leave(member, reason)
	end
end

local function join(player: Player, t: Terminal)
	local current = sessions[player]
	if current == t then
		return
	end
	if current then
		leave(player, "left")
	end
	if #t.members >= MAX_MEMBERS then
		return
	end
	if #t.lines == 0 then
		local folder = nightFolder()
		local hour = folder and folder:GetAttribute("Hour")
		local late = typeof(hour) == "number" and hour >= 1
		t.lines = Lines.pick(NEED, touchPlayers[player] == true, rng, late)
		t.line, t.pos, t.work = 1, 0, 0
	end
	table.insert(t.members, player)
	sessions[player] = t
	if #t.members == 1 then
		t.ack = 0
	end
	local state = stateFor(t, #t.members, "open")
	state.lines = t.lines
	state.part = t.station.anchor
	SessionRemote:FireClient(player, state)
	sync(t)
	refresh(t)
	publishCounts()
end

local function ship(t: Terminal)
	local typers = table.clone(t.members)
	commits = math.min(commits + 1, commitsNeeded())
	writeCommits()

	t.lines = {}
	t.line, t.pos, t.work = 1, 0, 0
	closeAll(t, "shipped")

	local by: { number } = {}
	for _, typer in typers do
		table.insert(by, typer.UserId)
	end
	SessionRemote:FireAllClients({ op = "fx", kind = "ship", part = t.station.anchor, by = by })
	CommitShippedBus:Fire(typers)
	for _, typer in typers do
		StatBus:Fire(typer, "commitTyped", 1)
	end
	print(string.format("[TerminalManager] Commit %d/%d shipped at %s.", commits, commitsNeeded(), t.station.id))

	if projectDone() then
		for _, other in terminals do
			closeAll(other, "done")
			refresh(other)
		end
	elseif frozen() then
		for _, other in terminals do
			closeAll(other, "frozen")
		end
	end
end

local function typo(t: Terminal, player: Player)
	t.lockUntil = os.clock() + math.max(0, Project.typoLockSeconds - LOCK_SLACK)
	local anchor = t.station.anchor
	NoiseBus:Fire(anchor.Position, Project.typoNoiseRadius, player, "typo")
	for _, member in t.members do
		SessionRemote:FireClient(member, { op = "typo", id = t.station.id, lock = Project.typoLockSeconds })
	end
	SessionRemote:FireAllClients({ op = "fx", kind = "typo", part = anchor, by = { player.UserId } })
end

local function multiplier(t: Terminal, typist: Player): number
	local m = 1
	if typist:GetAttribute("Stack") == "frontend" then
		m *= Project.frontendMultiplier
	end
	if #t.members >= 2 then
		m *= Project.pairMultiplier
	end
	return m
end

--- How many characters this player may still have typed by now.
local function budget(player: Player): { tokens: number, at: number }
	local now = os.clock()
	local b = buckets[player]
	if not b then
		b = { tokens = RATE_BURST, at = now }
		buckets[player] = b
	end
	b.tokens = math.min(RATE_BURST, b.tokens + (now - b.at) * RATE_PER_SECOND)
	b.at = now
	return b
end

local function onKeys(player: Player, chars: unknown, seq: unknown)
	local t = sessions[player]
	if not t or t.members[1] ~= player then
		return
	end
	if typeof(chars) ~= "string" or #chars == 0 or #chars > MAX_BATCH then
		return
	end
	if typeof(seq) == "number" and seq == seq then
		t.ack = seq
	end
	if os.clock() < t.lockUntil then
		sync(t)
		return
	end
	local b = budget(player)
	local gain = multiplier(t, player)
	for i = 1, #chars do
		if b.tokens < 1 then
			break
		end
		b.tokens -= 1
		local line = t.lines[t.line]
		if not line then
			break
		end
		local want = string.sub(line, t.pos + 1, t.pos + 1)
		if string.lower(string.sub(chars, i, i)) ~= string.lower(want) then
			typo(t, player)
			break
		end
		t.pos += 1
		t.work += gain
		if t.work >= NEED then
			ship(t)
			return
		end
		if t.pos >= #line then
			t.line += 1
			t.pos = 0
		end
	end
	sync(t)
end

InputRemote.OnServerEvent:Connect(function(player: Player, op: unknown, a: unknown, b: unknown)
	if op == "keys" then
		onKeys(player, a, b)
	elseif op == "leave" then
		leave(player, "left")
	elseif op == "touch" then
		-- Only picks which line set this player's next commit is drawn from.
		touchPlayers[player] = a == true
	end
end)

local function onTriggered(t: Terminal, player: Player)
	if not active or projectDone() or not floorPowered(t.station.floor) then
		return
	end
	if not canType(player) or not inReach(player, t) then
		return
	end
	if frozen() then
		SessionRemote:FireClient(player, { op = "frozen" })
		return
	end
	join(player, t)
end

-- Walking away, going down, hiding or dying ends a session. Power loss is
-- handled the moment the attribute changes; this also covers it.
do
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < 0.25 then
			return
		end
		elapsed = 0
		for player, t in sessions do
			if not canType(player) then
				leave(player, "downed")
			elseif not inReach(player, t) then
				leave(player, "away")
			elseif not floorPowered(t.station.floor) then
				leave(player, "power")
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- Night start and end
--------------------------------------------------------------------------------
local function stop()
	if not active and #terminals == 0 then
		return
	end
	for _, t in terminals do
		closeAll(t, "ended")
	end
	active = false
	for _, conn in powerConns do
		conn:Disconnect()
	end
	table.clear(powerConns)
	for _, t in terminals do
		Picker.strip(t.station)
	end
	table.clear(terminals)
	publishCounts()
end

local function start()
	stop()
	active = true
	commits = 0
	writeCommits()

	for i, pick in Picker.choose(Project.terminalsPerFloor, rng) do
		local id = string.format("terminal_%d_%d", pick.floor, i)
		local station = Picker.dress(pick.model, pick.desk, pick.floor, id)
		local t: Terminal = {
			station = station,
			lines = {},
			line = 1,
			pos = 0,
			work = 0,
			members = {},
			lockUntil = 0,
			ack = 0,
		}
		station.prompt.Triggered:Connect(function(player: Player)
			onTriggered(t, player)
		end)
		table.insert(terminals, t)
	end

	for floor = 0, 2 do
		table.insert(
			powerConns,
			workspace:GetAttributeChangedSignal("FloorPower" .. floor):Connect(function()
				local on = floorPowered(floor)
				for _, t in terminals do
					if t.station.floor == floor then
						if not on then
							closeAll(t, "power")
						end
						refresh(t)
					end
				end
			end)
		)
	end

	for _, t in terminals do
		refresh(t)
	end
	publishCounts()
	if #terminals == 0 then
		warn("[TerminalManager] No Workstation models found; the night has no terminals.")
	else
		print(string.format("[TerminalManager] %d terminals live.", #terminals))
	end
end

ServerComm.bus("PhaseChanged").Event:Connect(function(phase: unknown)
	if phase == NIGHT2 then
		start()
	else
		stop()
	end
end)

-- The Director creates ReplicatedStorage.Night, possibly after the phase bus
-- fires: publish the count when the folder appears.
ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
	if child.Name == "Night" and active then
		writeCommits()
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	leave(player, "left")
	buckets[player] = nil
	touchPlayers[player] = nil
end)

print("[TerminalManager] Ready, waiting for NIGHT2.")
