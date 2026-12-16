--!strict
--------------------------------------------------------------------------------
-- Night/Director.luau
-- Runs one night, 9:00 PM to 6:00 AM (docs/revamp-spec.md sections 1, 3, 4).
-- GameStateManager owns the phase; this owns everything inside NIGHT2:
--
--   clock      Night.Clock / Night.Hour, from seconds since the phase began
--   evening    9 PM to 11:58 PM before midnight (DirectorEvening)
--   hours      NightHour bus at 0, 1, 2 ... and at 5.5 (last call)
--   midnight   workspace NightReleased, FirstTurn bus beside a random human
--   storm      TripBreaker schedule from 1 AM (DirectorStorm)
--   crunch     5 AM: Night.Crunch, Night.DemoOpen, every type active
--   demo room  player attribute InDemoRoom (DirectorOutcome)
--   outcome    won / true / lost, Night.Outcome, MatchEnded bus, then the
--              onEnded callback (GameStateManager moves to DAY3)
--
-- Order at the start: prepare() before the phase is published, so every
-- system that wakes on NIGHT2 already sees a fresh Night folder; start()
-- right after.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))
local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))
local State = require(script.Parent:WaitForChild("DirectorState"))
local Storm = require(script.Parent:WaitForChild("DirectorStorm"))
local Outcome = require(script.Parent:WaitForChild("DirectorOutcome"))
local Evening = require(script.Parent:WaitForChild("DirectorEvening"))

local Director = {}

export type Results = Outcome.Results

local CLOCK = NightConfig.Clock
local TICK = 0.25
local WIPE_CONFIRM = 1 -- seconds every human must stay down before the night is lost
local FIRST_TURN_RETRY = 5 -- seconds to keep looking for a human to stage it beside

local NightHour = ServerComm.bus("NightHour")
local FirstTurn = ServerComm.bus("FirstTurn")
local MatchEnded = ServerComm.bus("MatchEnded")
local CommitShipped = ServerComm.bus("CommitShipped")

local token = 0 -- bumped to retire the running loop
local running = false
local ended = false
local players: { Player } = {}
local onEnded: ((Results) -> ())? = nil
local startedAt = 0
local skipped = 0 -- seconds added by admin hour skips
local nextHour = 0
local lastCallFired = false
local wipeSince: number? = nil
local lastResults: Results? = nil

--------------------------------------------------------------------------------
-- Clock
--------------------------------------------------------------------------------

local function nightTime(): number
	return os.clock() - startedAt + skipped
end

--- Hours since midnight; negative during the cold open.
local function hourAt(t: number): number
	return (t - CLOCK.coldOpen) / CLOCK.secondsPerHour
end

--- 21.0 (9 PM) through the evening, 23.97 at the cold open, then 0 and up.
local function clockAt(t: number): number
	if t < CLOCK.eveningSeconds then
		return CLOCK.eveningStartHour
			+ (CLOCK.startHour - CLOCK.eveningStartHour) * math.clamp(t / CLOCK.eveningSeconds, 0, 1)
	end
	if t < CLOCK.coldOpen then
		local span = CLOCK.coldOpen - CLOCK.eveningSeconds
		return CLOCK.startHour + (24 - CLOCK.startHour) * math.clamp((t - CLOCK.eveningSeconds) / span, 0, 1)
	end
	return hourAt(t)
end

--- Night time at an evening clock hour (inverse of clockAt before 11:58).
local function eveningTimeAt(clock: number): number
	return (clock - CLOCK.eveningStartHour) / (CLOCK.startHour - CLOCK.eveningStartHour) * CLOCK.eveningSeconds
end

local function isOvertime(): boolean
	return State.get("Modifier") == "overtime"
end

local function endHour(): number
	return if isOvertime() then CLOCK.overtimeHourCap else CLOCK.endHour
end

local function commitsDone(): boolean
	local commits = State.get("Commits")
	local needed = State.get("CommitsNeeded")
	return typeof(commits) == "number" and typeof(needed) == "number" and commits >= needed
end

local function refreshActiveTypes()
	local hour = State.get("Hour")
	local types = State.activeTypes(
		if typeof(hour) == "number" then hour else -1,
		State.get("Modifier") or "",
		State.get("Crunch") == true
	)
	if State.get("ActiveTypes") ~= types then
		State.set("ActiveTypes", types)
	end
end

--------------------------------------------------------------------------------
-- Ending
--------------------------------------------------------------------------------

local function finish(outcome: string)
	if ended then
		return
	end
	ended = true
	running = false
	token += 1
	-- The true ending: won, and every server rack was shut down this run.
	if outcome == "won" and workspace:GetAttribute("AllServersRestored") == true then
		outcome = "true"
	end
	local hours = math.clamp(math.floor(hourAt(nightTime())), 0, endHour())
	local commits = State.get("Commits")
	local needed = State.get("CommitsNeeded")
	local results = Outcome.results(
		outcome,
		State.get("Level") or 1,
		hours,
		if typeof(commits) == "number" then commits else 0,
		if typeof(needed) == "number" then needed else NightConfig.Project.commits,
		players
	)
	lastResults = results
	State.set("Outcome", outcome)
	print(
		string.format(
			"[Director] Night over: %s at hour %d, commits %d/%d",
			outcome,
			hours,
			results.commits,
			results.commitsNeeded
		)
	)
	-- A listener or the payload must never be able to strand the match here.
	local ok, err = pcall(function()
		MatchEnded:Fire(results)
	end)
	if not ok then
		warn("[Director] MatchEnded could not be fired: " .. tostring(err))
	end
	local callback = onEnded
	if callback then
		callback(results)
	end
end

--- The 6:00 verdict: shipped, and a standing human in the demo room.
local function timeUpOutcome(): string
	Outcome.updateDemoRoom(players)
	local census = Outcome.census(players)
	return if commitsDone() and census.standingInDemo > 0 then "won" else "lost"
end

local function checkOutcome()
	local census = Outcome.census(players)
	if census.total == 0 then
		return
	end
	-- Every human downed or turned at the same moment. A downed player who
	-- can still pick themselves up (solo undo) keeps the night alive.
	if census.standing == 0 and census.canRecover == 0 then
		local now = os.clock()
		wipeSince = wipeSince or now
		if now - (wipeSince :: number) >= WIPE_CONFIRM then
			finish("lost")
			return
		end
	else
		wipeSince = nil
	end
	-- Shipped after 5 AM with every standing human in the demo room: the
	-- demo starts at once.
	if
		State.get("DemoOpen") == true
		and commitsDone()
		and census.standing > 0
		and census.standingInDemo == census.standing
	then
		finish("won")
	end
end

--------------------------------------------------------------------------------
-- Hours
--------------------------------------------------------------------------------

local function fireFirstTurn(my: number)
	task.spawn(function()
		local deadline = os.clock() + FIRST_TURN_RETRY
		while token == my do
			local root = Outcome.randomHumanRoot(players)
			if root then
				FirstTurn:Fire(root)
				return
			end
			if os.clock() >= deadline then
				return
			end
			task.wait(0.5)
		end
	end)
end

local function onHour(hour: number)
	State.set("Hour", hour)
	if hour == 0 then
		workspace:SetAttribute("NightReleased", true)
	end
	if hour >= CLOCK.crunchHour and State.get("Crunch") ~= true then
		State.set("Crunch", true)
		State.set("DemoOpen", true)
	end
	refreshActiveTypes()
	print("[Director] Hour", hour, "types:", State.get("ActiveTypes"))
	NightHour:Fire(hour)
	if hour == 0 then
		fireFirstTurn(token)
	end
	local hourStart = CLOCK.coldOpen + hour * CLOCK.secondsPerHour
	Storm.onHour(hour, hourStart, State.get("Modifier") == "double_storm")
end

local function step()
	local t = nightTime()
	State.set("Clock", math.floor(clockAt(t) * 1000 + 0.5) / 1000)

	local hour = hourAt(t)
	while running and hour >= nextHour do
		local reached = nextHour
		nextHour += 1
		if reached >= endHour() then
			finish(timeUpOutcome())
			return
		end
		onHour(reached)
	end
	if not running then
		return
	end
	if not lastCallFired and hour >= CLOCK.lastCallHour and not isOvertime() then
		lastCallFired = true
		NightHour:Fire(CLOCK.lastCallHour)
	end

	if hour < 0 then
		Evening.step(clockAt(t), players)
	end
	Storm.step(t)
	Outcome.updateDemoRoom(players)
	if hour >= 0 then
		checkOutcome()
	end
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

--- Fresh Night folder and world flags. Call before NIGHT2 is published.
function Director.prepare(roster: { Player })
	token += 1
	running = false
	ended = false
	players = roster
	lastResults = nil
	wipeSince = nil
	State.reset(State.requestedLevel())
	Storm.reset()
	Evening.reset()
	Outcome.clearDemoRoom(roster)
	workspace:SetAttribute("NightReleased", nil)
end

--- Start the clock. `callback` runs once, when the outcome is decided.
function Director.start(callback: (Results) -> ())
	token += 1
	local my = token
	running = true
	ended = false
	onEnded = callback
	startedAt = os.clock()
	skipped = 0
	nextHour = 0
	lastCallFired = false
	print(
		string.format(
			"[Director] Night %d (%s) begins",
			State.get("Level") or 1,
			State.level(State.get("Level") or 1).name
		)
	)
	task.spawn(function()
		while token == my and running do
			step()
			task.wait(TICK)
		end
	end)
end

--- Halt without an outcome (the phase moved on some other way).
function Director.stop()
	if running then
		token += 1
		running = false
	end
	onEnded = nil
end

--- Back to lobby values. NightReleased goes with the night.
function Director.reset()
	Director.stop()
	ended = false
	State.reset(State.requestedLevel())
	Storm.reset()
	Evening.reset()
	Outcome.clearDemoRoom(players)
	workspace:SetAttribute("NightReleased", nil)
end

function Director.isRunning(): boolean
	return running
end

--- Clock hour for PhaseTimerSync (21 to 23.97 before midnight, then 0 and up).
function Director.clock(): number
	return if running then clockAt(nightTime()) else (State.get("Clock") or CLOCK.eveningStartHour)
end

--- Seconds until 6:00 AM; 0 on Overtime, which has no end time.
function Director.timeRemaining(): number
	if not running or isOvertime() then
		return 0
	end
	return math.max(0, CLOCK.coldOpen + CLOCK.endHour * CLOCK.secondsPerHour - nightTime())
end

--- The last night's results with real Player keys (the bus copy has none).
function Director.lastResults(): Results?
	return lastResults
end

--------------------------------------------------------------------------------
-- Admin
--------------------------------------------------------------------------------

--- Jump the clock to the start of the next hour. From the evening it goes
--- to the doze first (11:54), then midnight.
function Director.skipHour()
	if not running then
		return
	end
	local t = nightTime()
	local doze = eveningTimeAt(NightConfig.Evening.dozeHour)
	local target = if t < doze - 0.5 then doze else CLOCK.coldOpen + math.max(nextHour, 0) * CLOCK.secondsPerHour
	if target > t then
		skipped += target - t
	end
end

--- Change the ladder level. Applies to the running night at once.
function Director.setLevel(level: number)
	local clamped = State.clampLevel(level)
	ServerComm.folder():SetAttribute("NightLevel", clamped)
	if ended then
		return
	end
	State.applyLevel(clamped)
	refreshActiveTypes()
end

--- Decide the outcome right now, as if the clock had run out.
function Director.finishNow()
	if running then
		finish(timeUpOutcome())
	end
end

-- Terminals count the commits. The last one can start the demo at once, so
-- look again as soon as it lands instead of on the next tick.
CommitShipped.Event:Connect(function()
	task.defer(function()
		if running and commitsDone() and hourAt(nightTime()) >= 0 then
			checkOutcome()
		end
	end)
end)

-- The folder exists from server start, with lobby values, so clients can
-- wait on it before any night has begun.
State.reset(State.requestedLevel())

return Director
