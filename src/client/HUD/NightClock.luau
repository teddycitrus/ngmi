--!strict
--------------------------------------------------------------------------------
-- HUD/NightClock.luau
-- The night's clock readout for HUDController, read from the replicated
-- Night folder: "3:12 AM   Commits 2/5", and a callback on every hour change
-- for the banner.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))

local NightClock = {}

local function nightFolder(): Instance?
	return ReplicatedStorage:FindFirstChild("Night")
end

local function numberAttr(inst: Instance?, name: string, default: number): number
	local value = inst and inst:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

--- "11:58 PM" from a clock hour (23.97, then 0 and up; Overtime runs past 6).
function NightClock.format(clock: number): string
	local total = math.floor(clock * 60 + 0.01) -- minutes, forgiving float error
	local h24 = math.floor(total / 60) % 24
	local minutes = total % 60
	local h12 = h24 % 12
	if h12 == 0 then
		h12 = 12
	end
	return string.format("%d:%02d %s", h12, minutes, if h24 >= 12 then "PM" else "AM")
end

--- The readout as it stands, e.g. "3:12 AM   Commits 2/5".
function NightClock.text(): string
	local night = nightFolder()
	local clock = numberAttr(night, "Clock", NightConfig.Clock.eveningStartHour)
	local commits = numberAttr(night, "Commits", 0)
	local needed = numberAttr(night, "CommitsNeeded", NightConfig.Project.commits)
	return string.format("%s   Commits %d/%d", NightClock.format(clock), math.min(commits, needed), needed)
end

function NightClock.isCrunch(): boolean
	local night = nightFolder()
	return night ~= nil and night:GetAttribute("Crunch") == true
end

--- `onText` whenever the readout changes; `onHour` when a new hour starts
--- (0 = midnight), with the banner text for it.
function NightClock.watch(onText: () -> (), onHour: (hour: number, banner: string) -> ())
	task.spawn(function()
		-- Created by the server Director at boot; may replicate after this runs.
		local night = ReplicatedStorage:WaitForChild("Night", 120)
		if not night then
			return
		end
		for _, name in { "Clock", "Commits", "CommitsNeeded", "Crunch" } do
			night:GetAttributeChangedSignal(name):Connect(onText)
		end
		local lastHour = numberAttr(night, "Hour", -1)
		night:GetAttributeChangedSignal("Hour"):Connect(function()
			local hour = numberAttr(night, "Hour", -1)
			if hour > lastHour and hour >= 0 then
				local banner = NightClock.format(hour)
				if hour == NightConfig.Clock.crunchHour then
					banner ..= "  DEMO ROOM OPEN"
				end
				onHour(hour, banner)
			end
			lastHour = hour
		end)
		onText()
	end)
end

return NightClock
