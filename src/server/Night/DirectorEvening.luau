--!strict
--------------------------------------------------------------------------------
-- Night/DirectorEvening.luau
-- The server half of the evening act, 9:00 PM to 11:58 PM (NightConfig.Evening).
-- The Director calls step() every tick while the clock is before midnight.
--
--   corruptionHour  CorruptionTriggered bus: NPCManager starts the mentors
--                   muttering to themselves
--   pizza           Night/DirectorPizza: slices out on floor 2 from 9:45
--   dozeHour        every player nods off (the client closes their eyes on
--                   the same clock hour); once the lids are shut the server
--                   stands each human at their desk, so the cold open at
--                   11:58 wakes them there
--
-- The keynote, PA lines and the music are client side (NightCinematics,
-- AudioManager) and read the same Night.Clock.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))
local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))
local Desks = require(script.Parent:WaitForChild("DirectorDesks"))
local Pizza = require(script.Parent:WaitForChild("DirectorPizza"))

local EVENING = NightConfig.Evening

local CorruptionBus = ServerComm.bus("CorruptionTriggered")
-- InteractionManager pulls every hiding player out of their spot.
local ForceUnhideBus = ServerComm.bus("ForceUnhide")

local DirectorEvening = {}

local generation = 0
local corrupted = false
local dozed = false

local function awake(player: Player): boolean
	return player.Parent ~= nil and player:GetAttribute("Downed") ~= true and player:GetAttribute("Turned") ~= true
end

function DirectorEvening.reset()
	generation += 1
	corrupted = false
	dozed = false
	Pizza.reset()
end

function DirectorEvening.step(clock: number, players: { Player })
	Pizza.step(clock)
	if not corrupted and clock >= EVENING.corruptionHour then
		corrupted = true
		CorruptionBus:Fire()
	end
	if not dozed and clock >= EVENING.dozeHour then
		dozed = true
		local mine = generation
		task.delay(EVENING.dozeBlackSeconds, function()
			if mine ~= generation then
				return
			end
			-- A player in a closet is anchored there with Hiding set: let them
			-- out first. Bus handlers can run deferred, so wait a frame before
			-- moving anyone.
			ForceUnhideBus:Fire()
			task.wait()
			if mine ~= generation then
				return
			end
			local sleepers: { Player } = {}
			for _, player in players do
				if awake(player) then
					table.insert(sleepers, player)
				end
			end
			Desks.place(sleepers)
		end)
	end
end

return DirectorEvening
