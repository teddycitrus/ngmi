--!strict
--------------------------------------------------------------------------------
-- Night/DirectorStorm.luau
-- The storm's breaker schedule. From 1 AM the storm trips one powered floor
-- every hour (every half hour on double_storm), a random few seconds into
-- the slot. The lights on that floor stutter first (the existing
-- SabotageTriggered bus), then TripBreaker goes out and PowerManager turns
-- the floor off again.
--
-- Times are seconds since the night phase began, as the Director counts them.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))
local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))

local DirectorStorm = {}

local FLOORS = 3
local WARN_LEAD = 4 -- seconds of flicker warning before the trip
local WARN_SECONDS = 2
local MIN_OFFSET = WARN_LEAD + 1

type Trip = { at: number, floor: number?, warned: boolean }

local pending: { Trip } = {}
local rng = Random.new()

function DirectorStorm.reset()
	table.clear(pending)
end

local function poweredFloors(): { number }
	local out: { number } = {}
	for floor = 0, FLOORS - 1 do
		if workspace:GetAttribute("FloorPower" .. floor) == true then
			table.insert(out, floor)
		end
	end
	return out
end

--- Queue this hour's trips. `hourStart` is when the hour began.
function DirectorStorm.onHour(hour: number, hourStart: number, double: boolean)
	local every = NightConfig.Power.tripEveryHours
	if hour < 1 or every <= 0 or hour % every ~= 0 then
		return
	end
	local jitter = math.max(NightConfig.Power.tripJitter, 0)
	table.insert(pending, { at = hourStart + MIN_OFFSET + rng:NextNumber(0, jitter), warned = false })
	if double then
		local half = NightConfig.Clock.secondsPerHour / 2
		table.insert(pending, { at = hourStart + half + rng:NextNumber(0, jitter), warned = false })
	end
end

--- Fire whatever is due at night time `t`.
function DirectorStorm.step(t: number)
	for i = #pending, 1, -1 do
		local trip = pending[i]
		if not trip.warned and t >= trip.at - WARN_LEAD then
			trip.warned = true
			local powered = poweredFloors()
			if #powered > 0 then
				trip.floor = powered[rng:NextInteger(1, #powered)]
				ServerComm.bus("SabotageTriggered"):Fire(trip.floor, WARN_SECONDS)
			end
		end
		if t >= trip.at then
			table.remove(pending, i)
			local floor = trip.floor
			-- Still powered? A floor that went dark on its own is left alone.
			if floor and workspace:GetAttribute("FloorPower" .. floor) == true then
				print("[Director] Storm trips the breaker on floor", floor)
				ServerComm.bus("TripBreaker"):Fire(floor)
			end
		end
	end
end

return DirectorStorm
