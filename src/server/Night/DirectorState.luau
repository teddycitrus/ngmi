--!strict
--------------------------------------------------------------------------------
-- Night/DirectorState.luau
-- The replicated state of one night: the ReplicatedStorage.Night folder and
-- its attributes (docs/revamp-spec.md section 3), the night ladder, and the
-- list of NGMI types that are loose at a given hour.
--
-- The Director is the only writer of everything here except Commits, which
-- Terminals owns; it is only zeroed here when a night starts or ends.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NightConfig"))
local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))

local DirectorState = {}

export type Level = { name: string, modifier: string, extraCommits: number }

-- Night ladder. Other systems read only the Modifier attribute.
local LEVELS: { Level } = {
	{ name = "Crunch", modifier = "", extraCommits = 0 },
	{ name = "Server Crash", modifier = "prod_down", extraCommits = 2 },
	{ name = "Lights Out", modifier = "lights_out", extraCommits = 0 },
	{ name = "Double Storm", modifier = "double_storm", extraCommits = 0 },
	{ name = "Everyone's NGMI", modifier = "everyone", extraCommits = 2 },
	{ name = "Overtime", modifier = "overtime", extraCommits = 0 },
}
DirectorState.LEVEL_COUNT = #LEVELS

function DirectorState.folder(): Folder
	local found = ReplicatedStorage:FindFirstChild("Night")
	if found and found:IsA("Folder") then
		return found
	end
	local folder = Instance.new("Folder")
	folder.Name = "Night"
	folder.Parent = ReplicatedStorage
	return folder
end

function DirectorState.set(name: string, value: any)
	DirectorState.folder():SetAttribute(name, value)
end

function DirectorState.get(name: string): any
	return DirectorState.folder():GetAttribute(name)
end

function DirectorState.clampLevel(level: any): number
	if typeof(level) ~= "number" or level ~= level then
		return 1
	end
	return math.clamp(math.floor(level), 1, #LEVELS)
end

--- The level the lobby asked for (ServerComm attribute NightLevel, default 1).
function DirectorState.requestedLevel(): number
	return DirectorState.clampLevel(ServerComm.folder():GetAttribute("NightLevel"))
end

function DirectorState.level(level: number): Level
	return LEVELS[DirectorState.clampLevel(level)]
end

--- Comma list of the NGMI types loose at `hour` (-1 before midnight).
function DirectorState.activeTypes(hour: number, modifier: string, crunch: boolean): string
	if hour < 0 then
		return ""
	end
	local all = crunch or modifier == "everyone"
	local unlocked: { string } = {}
	for kind, unlockHour in NightConfig.Monsters.unlockHour :: { [string]: number } do
		if all or unlockHour <= hour then
			table.insert(unlocked, kind)
		end
	end
	local order = NightConfig.Monsters.unlockHour :: { [string]: number }
	table.sort(unlocked, function(a: string, b: string): boolean
		if order[a] ~= order[b] then
			return order[a] < order[b]
		end
		return a < b
	end)
	return table.concat(unlocked, ",")
end

--- Write Level, Modifier and CommitsNeeded for a ladder level.
function DirectorState.applyLevel(level: number)
	local clamped = DirectorState.clampLevel(level)
	local def = LEVELS[clamped]
	DirectorState.set("Level", clamped)
	DirectorState.set("Modifier", def.modifier)
	DirectorState.set("CommitsNeeded", NightConfig.Project.commits + def.extraCommits)
end

--- Everything back to its 11:58 PM value. Run before a night is published
--- and again on LOBBY.
function DirectorState.reset(level: number)
	DirectorState.applyLevel(level)
	DirectorState.set("Clock", NightConfig.Clock.eveningStartHour)
	DirectorState.set("Hour", -1)
	DirectorState.set("Crunch", false)
	DirectorState.set("DemoOpen", false)
	DirectorState.set("ActiveTypes", "")
	DirectorState.set("Outcome", "")
	DirectorState.set("Commits", 0)
end

return DirectorState
