--!strict
--------------------------------------------------------------------------------
-- NightCinematics.client.luau
-- Everything the All-Nighter stages over gameplay, driven by the replicated
-- ReplicatedStorage.Night folder (docs/revamp-spec.md section 3):
--
--   NIGHT2 starts, Hour -1   cold open: wake at the desk, Sarah on the PA
--   Hour 0                   the first turn (Cutscene/FirstTurn), then Sarah
--                            about the power once the blackout has landed
--   Hour 1 to 5              hour chime and Sarah's line; 4 AM adds Jordan's
--                            voicemail, 5 AM is the crunch line
--   Clock 0.5, 3.5           Ron on the radio
--   Clock 5.5                "Thirty minutes to demos"
--   Commits == CommitsNeeded "Project shipped", once
--
-- Lines go through Cutscene/Captions: a queue of short captions at the bottom
-- of the screen that never takes input. Every read tolerates a missing
-- folder, attribute or clip.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AudioPlayer = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Audio"):WaitForChild("Player"))
local CutsceneFolder = script.Parent:WaitForChild("Cutscene")
local Captions = require(CutsceneFolder:WaitForChild("Captions"))
local ColdOpen = require(CutsceneFolder:WaitForChild("ColdOpen"))
local FirstTurn = require(CutsceneFolder:WaitForChild("FirstTurn"))

local NIGHT2 = 3 -- GameConfig.Phase.NIGHT2
local POWER_LINE_DELAY = 10 -- seconds after midnight, once the turn has played
local RON_FIRST, RON_SECOND, LAST_CALL = 0.5, 3.5, 5.5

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
local said = { ronFirst = false, ronSecond = false, lastCall = false, shipped = false }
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
	lastHour = -1
	said.ronFirst, said.ronSecond, said.lastCall, said.shipped = false, false, false, false
end

local function coldOpen()
	if coldOpened or not inNight() or (num("Hour") or -1) >= 0 then
		return
	end
	coldOpened = true
	task.spawn(function()
		local ok, err = pcall(ColdOpen.play)
		if not ok then
			warn("[NightCinematics] cold open failed: " .. tostring(err))
		end
	end)
	local mine = session
	task.delay(1.2, function()
		if mine == session and inNight() then
			sarah("Attention hackers. It is eleven fifty-eight. Demos are at six A.M. sharp.", "sfx_pa_chime")
			sarah("Commit early, commit often. And stay at your desks.")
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
				sarah(
					"We seem to have lost power. Breaker panels are in the supply rooms on every floor.",
					"sfx_pa_chime"
				)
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

local function onClock()
	local clock = num("Clock")
	-- 23.97 before midnight, then 0 upward
	if not clock or clock >= 12 or lastHour < 0 or not inNight() then
		return
	end
	if clock >= RON_FIRST and not said.ronFirst then
		said.ronFirst = true
		ron("Ron, night security. Somebody's typing on the ground floor. Loud. Keep it down.")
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
	sarah("Project shipped. Get to the auditorium before six.", "sfx_pa_chime")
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

	local hour = num("Hour")
	if hour and hour >= 0 then
		lastHour = hour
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
			task.delay(0.3, coldOpen)
		else
			coldOpened = false
			Captions.clear()
			reset()
		end
	end
	value.Changed:Connect(onPhase)
	onPhase()
end)
