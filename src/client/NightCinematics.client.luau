--!strict
--------------------------------------------------------------------------------
-- NightCinematics.client.luau
-- Everything the All-Nighter stages over gameplay, driven by the replicated
-- ReplicatedStorage.Night folder (docs/revamp-spec.md section 3):
--
--   NIGHT2 starts, 9 PM      the keynote (server OpeningSequence) on night 1,
--                            or Sarah's "welcome back" on later nights
--   9:45 PM to 11:45 PM      the evening beats (EVENING_BEATS): pizza, the
--                            weather, the sponsor, the doors locking, the
--                            lights, the building going quiet
--   11:54 PM                 the player dozes off (Cutscene/Doze)
--   11:58 PM, Hour -1        cold open: wake at the desk, Sarah on the PA
--   Hour 0                   the first turn (Cutscene/FirstTurn), then Sarah
--                            about the power once the blackout has landed
--   Hour 1 to 5              hour chime and Sarah's line; 4 AM adds Jordan's
--                            voicemail, 5 AM is the crunch line
--   Clock 0.5, 3.5           Ron on the radio
--   Clock 1.75               a monitor says hi to the player by name, once
--   Clock 5.5                "Thirty minutes to demos"
--   Commits == CommitsNeeded "Project shipped", once
--
-- Lines go through Cutscene/Captions: a queue of short captions at the bottom
-- of the screen that never takes input. Every read tolerates a missing
-- folder, attribute or clip.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AudioPlayer = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Audio"):WaitForChild("Player"))
local CutsceneFolder = script.Parent:WaitForChild("Cutscene")
local Captions = require(CutsceneFolder:WaitForChild("Captions"))
local ColdOpen = require(CutsceneFolder:WaitForChild("ColdOpen"))
local FirstTurn = require(CutsceneFolder:WaitForChild("FirstTurn"))
local Doze = require(CutsceneFolder:WaitForChild("Doze"))
local Glimpse = require(CutsceneFolder:WaitForChild("Glimpse"))
local NimbusHello = require(CutsceneFolder:WaitForChild("NimbusHello"))
local Common = require(CutsceneFolder:WaitForChild("Common"))
local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))
local Lighting = game:GetService("Lighting")

local NIGHT2 = 3 -- GameConfig.Phase.NIGHT2
local POWER_LINE_DELAY = 10 -- seconds after midnight, once the turn has played
local RON_FIRST, RON_SECOND, LAST_CALL = 0.5, 3.5, 5.5
-- 1:45 AM: a nearby monitor types to the player by name (Cutscene/NimbusHello),
-- tried for up to the given seconds
local NIMBUS_HELLO, NIMBUS_HELLO_WINDOW = 1.75, 300

local SARAH_HOUR: { [number]: string } = {
	[1] = "It's one A.M. The storm may trip a breaker or two. Please don't panic.",
	[2] = "Two A.M. Please don't wake the sleeping hackers. They need their rest.",
	[3] = "Three A.M. If the lights flicker, step into a room. Don't ask why.",
	[4] = "Four A.M. Jordan from NimbusCloud left a message for all of you.",
	[5] = "Crunch time. The demo room is open in the auditorium. Ship it.",
}
local JORDAN =
	"Hey, it's Jordan. Listen. Don't take the credits. Whatever Nimbus offers you tonight, don't say the words. The racks. Shut the racks down."

local function sarah(text: string, chime: string?)
	Captions.say({ speaker = "sarah", label = "PA", text = text, chime = chime })
end

local function ron(text: string)
	Captions.say({ speaker = "ron", label = "Ron", text = text })
end

--------------------------------------------------------------------------------
-- The evening, 9 PM to midnight
--------------------------------------------------------------------------------

local EVENING = NightConfig.Evening
local COLD_OPEN_HOUR = NightConfig.Clock.startHour
local WELCOME_BACK = "Welcome back, hackers. Same rules as always. Demos at six. Find your desk."

--- The lights stutter for a moment on this client: a few dips in exposure.
local function flickerLights()
	AudioPlayer.play("sfx_flicker_buzz", { volume = 0.8 })
	local base = Lighting.ExposureCompensation
	task.spawn(function()
		for _, dip in { -2.5, -0.4, -3, -1.2, -3.5, 0 } do
			Lighting.ExposureCompensation = base + dip
			task.wait(0.06 + math.random() * 0.12)
		end
		Lighting.ExposureCompensation = base
	end)
end

-- Clock hour, then what happens. Each plays once a night, in order.
local EVENING_BEATS: { { at: number, run: () -> () } } = {
	{
		at = 21 + 45 / 60,
		run = function()
			sarah("Pizza has arrived on the second floor. One slice each, please.", "sfx_pa_chime")
			-- the player's own nudge, so the PA line doesn't read as background
			if Players.LocalPlayer:GetAttribute("AtePizza") ~= true then
				Captions.say({ text = "Huh. Free pizza. I should go grab a slice.", thought = true })
			end
		end,
	},
	{
		at = 22 + 10 / 60,
		run = function()
			AudioPlayer.play("sfx_thunder_close_1", { volume = 0.9 })
			sarah("Bit of weather rolling in tonight. Nothing to worry about. Keep building.", "sfx_pa_chime")
		end,
	},
	{
		at = 22 + 35 / 60,
		run = function()
			Captions.say({
				speaker = "nimbus",
				label = "PA",
				text = "This hackathon is powered by NimbusCloud. Stuck? Just ask. Nimbus can finish it for you.",
				chime = "sfx_pa_chime",
			})
		end,
	},
	{
		at = 22 + 55 / 60,
		run = function()
			ron("Ron, security. Front doors lock at eleven. Nobody in or out till morning.")
		end,
	},
	{
		at = 23,
		run = function()
			AudioPlayer.play("sfx_demo_door", { volume = 0.6 })
		end,
	},
	{
		-- the first hint: a figure at the end of a corridor, then gone
		at = 23 + 3 / 60,
		run = function()
			Glimpse.attempt(30)
		end,
	},
	{
		at = EVENING.corruptionHour,
		run = flickerLights,
	},
	{
		at = 23 + 35 / 60,
		run = function()
			sarah("Hackers... please stay at your desks. It's getting late.", "sfx_pa_chime")
		end,
	},
	{
		at = 23 + 46 / 60,
		run = function()
			Captions.say({ speaker = "hacker", label = "Someone", text = '"No. No, no, no, no..."', volume = 0.55 })
		end,
	},
	{
		at = 23 + 50 / 60,
		run = flickerLights,
	},
}
-- The slice itself (Night/DirectorPizza sets AtePizza on the server). One
-- slice each: once eaten, the boxes stop offering this player another, the
-- prompt on screen right now included.
local ProximityPromptService = game:GetService("ProximityPromptService")
local pizzaShown: { [ProximityPrompt]: boolean } = {}
local function ate(): boolean
	return Players.LocalPlayer:GetAttribute("AtePizza") == true
end
ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
	if prompt.Name ~= "PizzaPrompt" then
		return
	end
	if ate() then
		prompt.Enabled = false
	else
		pizzaShown[prompt] = true
	end
end)
ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
	pizzaShown[prompt] = nil
end)
Players.LocalPlayer:GetAttributeChangedSignal("AtePizza"):Connect(function()
	if not ate() then
		return
	end
	for prompt in pizzaShown do
		prompt.Enabled = false
	end
	table.clear(pizzaShown)
	AudioPlayer.play("sfx_wrapper", { volume = 0.7 })
	Captions.say({ text = "Okay, that's better. I could run for days now.", thought = true })
end)

local beatsDone = 0 -- EVENING_BEATS[1 .. beatsDone] have played
local BEAT_STALE_HOURS = 0.15 -- nine clock minutes
local dozed = false

--------------------------------------------------------------------------------
-- Phase
--------------------------------------------------------------------------------

local phaseValue: IntValue? = nil
local phaseMissing = false -- the mirror never arrived: trust the Night folder

local function inNight(): boolean
	local value = phaseValue
	if value then
		return value.Value == NIGHT2
	end
	return phaseMissing
end

--------------------------------------------------------------------------------
-- The night
--------------------------------------------------------------------------------

local night: Instance? = nil
local nightConns: { RBXScriptConnection } = {}
local session = 0 -- bumped whenever the night restarts, to drop delayed lines
local lastHour = -1
local said = { ronFirst = false, ronSecond = false, lastCall = false, shipped = false, hello = false }
local coldOpened = false

local function num(name: string): number?
	local n = night
	local value = if n then n:GetAttribute(name) else nil
	return if typeof(value) == "number" then value else nil
end

local function overtime(): boolean
	local n = night
	return n ~= nil and n:GetAttribute("Modifier") == "overtime"
end

local function reset()
	session += 1
	Glimpse.reset()
	NimbusHello.reset()
	lastHour = -1
	said.ronFirst, said.ronSecond, said.lastCall, said.shipped, said.hello = false, false, false, false, false
	beatsDone = 0
	dozed = false
end

local function coldOpen()
	local clock = num("Clock")
	if coldOpened or not inNight() or (num("Hour") or -1) >= 0 or not clock or clock < COLD_OPEN_HOUR - 0.001 then
		return
	end
	coldOpened = true
	task.spawn(function()
		local ok, err = pcall(ColdOpen.play)
		if not ok then
			warn("[NightCinematics] cold open failed: " .. tostring(err))
		end
	end)
	if Doze.isDozing() then
		Doze.release()
	end
	local mine = session
	task.delay(1.2, function()
		if mine == session and inNight() then
			sarah("Attention hackers. It is eleven fifty-eight. Demos are at six A.M. sharp.", "sfx_pa_chime")
			sarah("Keep coding, and stay at your desks.")
		end
	end)
end

local function onHour()
	local hour = num("Hour")
	if not hour or hour < 0 then
		if lastHour >= 0 then
			reset() -- the Director reset the folder for the next night
		end
		return
	end
	if hour <= lastHour then
		return
	end
	lastHour = hour
	if not inNight() then
		return
	end
	local mine = session
	if hour == 0 then
		local n = night
		if n then
			task.spawn(function()
				local ok, err = pcall(FirstTurn.present, n)
				if not ok then
					warn("[NightCinematics] first turn failed: " .. tostring(err))
				end
			end)
		end
		task.delay(POWER_LINE_DELAY, function()
			if mine == session and inNight() then
				sarah("We've lost power. Fix the power panels in the supply rooms on every floor.", "sfx_pa_chime")
			end
		end)
		return
	end
	local line = SARAH_HOUR[hour]
	if line and not (overtime() and hour >= 5) then
		sarah(line, "sfx_hour_chime")
		if hour == 4 then
			Captions.say({ speaker = "jordan", label = "Jordan, voicemail", text = JORDAN })
		end
	else
		-- Overtime, or an hour with no announcement: the chime alone
		AudioPlayer.play("sfx_hour_chime", { volume = 0.7 })
	end
end

--- 9 PM to 11:58 PM: the evening beats in order, then the doze.
local function onEvening(clock: number)
	while beatsDone < #EVENING_BEATS and clock >= EVENING_BEATS[beatsDone + 1].at do
		beatsDone += 1
		-- a beat long past (an admin skip, a slow join) is dropped, not replayed
		if clock - EVENING_BEATS[beatsDone].at <= BEAT_STALE_HOURS then
			task.spawn(EVENING_BEATS[beatsDone].run)
		end
	end
	if not dozed and clock >= EVENING.dozeHour then
		dozed = true
		Captions.say({ text = "You can barely keep your eyes open." })
		task.spawn(Doze.play)
	end
	coldOpen()
end

local function onClock()
	local clock = num("Clock")
	if clock and clock >= 12 and (num("Hour") or -1) < 0 then
		if inNight() then
			onEvening(clock)
		end
		return
	end
	-- 0 upward after midnight
	if not clock or clock >= 12 or lastHour < 0 or not inNight() then
		return
	end
	if clock >= RON_FIRST and not said.ronFirst then
		said.ronFirst = true
		ron("Ron, night security. Somebody's typing on the ground floor. Loud. Keep it down.")
	end
	if clock >= NIMBUS_HELLO and not said.hello then
		said.hello = true
		NimbusHello.attempt(NIMBUS_HELLO_WINDOW)
	end
	if clock >= RON_SECOND and not said.ronSecond then
		said.ronSecond = true
		ron("Server room's humming again. On a floor that isn't on the plans.")
	end
	if clock >= LAST_CALL and not said.lastCall then
		said.lastCall = true
		if not overtime() then
			sarah("Thirty minutes to demos. Get to the auditorium.", "sfx_pa_chime")
		end
	end
end

local function onCommits()
	local commits, needed = num("Commits"), num("CommitsNeeded")
	if said.shipped or not (commits and needed) or needed <= 0 or commits < needed or not inNight() then
		return
	end
	said.shipped = true
	sarah("Your app is done! Get to the auditorium before six.", "sfx_pa_chime")
end

--- Follow a Night folder. A folder joined mid-night starts from where the
--- night is, without replaying the lines already past.
local function attach(folder: Instance)
	for _, c in nightConns do
		c:Disconnect()
	end
	table.clear(nightConns)
	night = folder
	lastHour = -1
	said.ronFirst, said.ronSecond, said.lastCall, said.shipped = false, false, false, false

	beatsDone = 0
	dozed = false
	local startClock = num("Clock") or 0
	if startClock >= 12 then
		-- joined during the evening: what already happened stays in the past
		while beatsDone < #EVENING_BEATS and startClock >= EVENING_BEATS[beatsDone + 1].at do
			beatsDone += 1
		end
		dozed = startClock >= EVENING.dozeHour
	end

	local hour = num("Hour")
	if hour and hour >= 0 then
		lastHour = hour
		beatsDone = #EVENING_BEATS
		dozed = true
		local clock = num("Clock") or 0
		if clock < 12 then
			said.ronFirst = clock >= RON_FIRST
			said.ronSecond = clock >= RON_SECOND
			said.lastCall = clock >= LAST_CALL
		end
		local commits, needed = num("Commits"), num("CommitsNeeded")
		said.shipped = commits ~= nil and needed ~= nil and needed > 0 and commits >= needed
	end

	table.insert(nightConns, folder:GetAttributeChangedSignal("Hour"):Connect(onHour))
	table.insert(nightConns, folder:GetAttributeChangedSignal("Clock"):Connect(onClock))
	table.insert(nightConns, folder:GetAttributeChangedSignal("Commits"):Connect(onCommits))
	table.insert(nightConns, folder:GetAttributeChangedSignal("CommitsNeeded"):Connect(onCommits))
	coldOpen()
end

ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
	if child.Name == "Night" then
		attach(child)
	end
end)
do
	local existing = ReplicatedStorage:FindFirstChild("Night")
	if existing then
		attach(existing)
	end
end

-- The phase mirror (GameStateManager). The cold open plays when NIGHT2
-- begins; leaving the night silences the PA.
task.spawn(function()
	local value = ReplicatedStorage:WaitForChild("CurrentPhase", 30)
	if not (value and value:IsA("IntValue")) then
		phaseMissing = true
		coldOpen()
		return
	end
	phaseValue = value
	local function onPhase()
		if value.Value == NIGHT2 then
			-- the Director may publish the folder a moment after the phase
			task.delay(0.3, function()
				local level = num("Level") or 1
				local clock = num("Clock") or 0
				if inNight() and clock >= 12 and clock < 21.25 and not EVENING.keynoteLevels[level] then
					sarah(WELCOME_BACK, "sfx_pa_chime")
				end
				coldOpen()
			end)
		else
			coldOpened = false
			Captions.clear()
			reset()
			if Doze.isDozing() then
				Doze.release()
				Common.enableControls()
			end
		end
	end
	value.Changed:Connect(onPhase)
	onPhase()
end)
