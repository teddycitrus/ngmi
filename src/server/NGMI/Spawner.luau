--!strict
--------------------------------------------------------------------------------
-- NGMI/Spawner.luau
-- Who is out tonight. Reads the Director's ReplicatedStorage.Night folder:
--   ActiveTypes  only these types spawn ("crunch,merge,...")
--   Crunch       +crunchBonus to the alive cap from 5 AM
--   Modifier     "overtime": +1 to the cap per hour
--   Hour         for the overtime bonus
-- The alive cap is NightConfig.Monsters.maxAlive by human count. Until the
-- Director has published anything, types unlock by NightConfig's hours
-- counted from the release.
--
-- Crunch and Loop spawn singly (one Loop at a time, two at crunch time),
-- Merge Conflict only as a pair. Bloom never spawns here: it wakes from
-- husks (NGMI/Bloom) and may push the count past the cap. New NGMIs come out
-- of rooms on a floor with a human on it, never within SPAWN_CLEARANCE of
-- anyone, and after one is driven off its place stays empty for a while.
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local Core = require(script.Parent:WaitForChild("Core"))
local Body = require(script.Parent:WaitForChild("Body"))
local Director = require(script.Parent:WaitForChild("Director"))
local Merge = require(script.Parent:WaitForChild("Merge"))
local Loop = require(script.Parent:WaitForChild("Loop"))

local Spawner = {}

local CFG = NightConfig.Monsters
local SPAWN_CLEARANCE = 40 -- never spawn this close to a player
local SPAWN_GAP = 6 -- seconds between spawns while filling up
local RESPAWN_DELAY = 25 -- seconds a driven-off NGMI's place stays empty
local FIRST_DELAY = 12 -- after the release: the first turn comes first

local releasedAt = 0
local nextSpawnAt = 0

local function nightAttr(name: string): any
	local night = ReplicatedStorage:FindFirstChild("Night")
	return if night then night:GetAttribute(name) else nil
end

--- The types allowed out right now, as a set.
function Spawner.activeTypes(): { [string]: boolean }
	local out: { [string]: boolean } = {}
	local listed = nightAttr("ActiveTypes")
	if typeof(listed) == "string" and listed ~= "" then
		for _, name in string.split(listed, ",") do
			out[string.lower((string.gsub(name, "%s", "")))] = true
		end
		return out
	end
	local hour = math.floor((os.clock() - releasedAt) / NightConfig.Clock.secondsPerHour)
	for kind, unlock in CFG.unlockHour :: { [string]: number } do
		if hour >= unlock then
			out[kind] = true
		end
	end
	return out
end

function Spawner.cap(): number
	local humans = math.clamp(Core.humanCount(), 1, 4)
	local cap = (CFG.maxAlive :: { [number]: number })[humans] or 3
	if nightAttr("Crunch") == true then
		cap += CFG.crunchBonus
	end
	if nightAttr("Modifier") == "overtime" then
		local hour = nightAttr("Hour")
		if typeof(hour) == "number" then
			cap += math.max(0, math.floor(hour))
		end
	end
	return cap
end

--- Spawn markers no player is near, best floors first: a floor with a human
--- on it and its servers not secured, then any floor with a human, then
--- anywhere. Room markers come before corridor ones, so an NGMI walks out of
--- a doorway rather than appearing in the hall. The boss room's marker is
--- left to the bathroom fight.
local function spawnPoints(): { BasePart }
	local occupied: { [number]: boolean } = {}
	for _, h in Core.humans do
		occupied[h.level] = true
	end
	local tiers: { { BasePart } } = { {}, {}, {}, {}, {}, {} }
	for _, inst in CollectionService:GetTagged(GameConfig.TAGS.NGMI_SPAWN) do
		if not inst:IsA("BasePart") or string.find(inst.Name, "Boss") then
			continue
		end
		local clear = true
		for _, player in Players:GetPlayers() do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") and (root.Position - inst.Position).Magnitude < SPAWN_CLEARANCE then
				clear = false
				break
			end
		end
		if clear then
			local level = Director.levelOf(inst.Position.Y)
			local tier = 5
			if occupied[level] then
				tier = if workspace:GetAttribute("FloorSecured" .. level) == true then 3 else 1
			end
			if not string.find(inst.Name, "^NGMISpawn_L") then
				tier += 1
			end
			table.insert(tiers[tier], inst)
		end
	end
	for _, list in tiers do
		if #list > 0 then
			return list
		end
	end
	return {}
end

local function place(kind: string, points: { BasePart }): Core.Entity
	local point = points[math.random(#points)]
	local at = point.CFrame + Vector3.new(math.random(-3, 3), 0, math.random(-3, 3))
	local e = Body.spawn(kind, at)
	if kind == "loop" then
		Loop.onSpawn(e)
	end
	return e
end

--- Unlocked types with nobody out. Crunch is never "missing": it is the
--- default hunter and comes back as soon as the cap has room.
local function missingTypes(active: { [string]: boolean }): { [string]: boolean }?
	local out: { [string]: boolean } = {}
	local any = false
	for _, kind in { "merge", "loop" } do
		if active[kind] and Core.count(kind) == 0 then
			out[kind] = true
			any = true
		end
	end
	return if any then out else nil
end

--- The type most under its share that there is room for, or nil. While a
--- newly unlocked type is missing, only it may take a free slot, so a slot
--- freed for it is not handed straight back to a Crunch.
local function pick(room: number): string?
	local active = Spawner.activeTypes()
	local only = missingTypes(active)
	local crunchTime = nightAttr("Crunch") == true
	local best: string?, bestScore = nil, math.huge
	local function offer(kind: string, need: number, share: number, limit: number)
		local n = Core.count(kind)
		if only and not only[kind] then
			return
		end
		if active[kind] and room >= need and n + need <= limit then
			local score = n / share + math.random() * 0.2
			if score < bestScore then
				best, bestScore = kind, score
			end
		end
	end
	offer("crunch", 1, 2, 4)
	offer("merge", 2, 2, 4)
	offer("loop", 1, 1, if crunchTime then 2 else 1)
	return best
end

--- A newly unlocked type with nobody out would never get a slot once the cap
--- is full (Crunches never leave on their own). Retire the Crunch farthest
--- from every human, out of sight and not hunting, one per tick, until the
--- new type fits. With one player this can retire the last Crunch for a
--- while; it returns when the cap grows at crunch time. Returns true when it
--- made room.
local ROTATE_MIN_DISTANCE = 70
local function rotateForMissing(): boolean
	if not missingTypes(Spawner.activeTypes()) or Core.count("crunch") == 0 then
		return false
	end
	local best: Core.Entity?, bestD = nil, ROTATE_MIN_DISTANCE
	for _, e in Core.entities do
		if e.kind ~= "crunch" or (e.state ~= "PATROL" and e.state ~= "LOST") then
			continue
		end
		local nearest = math.huge
		for _, h in Core.humans do
			nearest = math.min(nearest, (h.root.Position - e.rootPart.Position).Magnitude)
		end
		if nearest > bestD then
			best, bestD = e, nearest
		end
	end
	if best then
		Core.remove(best, false)
		return true
	end
	return false
end

--- The night's NGMIs were released.
function Spawner.begin()
	releasedAt = os.clock()
	nextSpawnAt = releasedAt + FIRST_DELAY
end

--- One was driven off: hold its place empty for a while.
function Spawner.onDrivenOff()
	nextSpawnAt = math.max(nextSpawnAt, os.clock() + RESPAWN_DELAY)
end

--- About once a second.
function Spawner.tick()
	local now = os.clock()
	if now < nextSpawnAt or #Core.humans == 0 then
		return
	end
	local room = Spawner.cap() - Core.count() - Core.pending
	if room <= 0 then
		if rotateForMissing() then
			nextSpawnAt = now + 1
		end
		return
	end
	local kind = pick(room)
	if not kind then
		-- e.g. one slot free but Merge needs two
		if rotateForMissing() then
			nextSpawnAt = now + 1
		end
		return
	end
	local points = spawnPoints()
	if #points == 0 then
		return
	end
	nextSpawnAt = now + SPAWN_GAP
	local e = place(kind, points)
	if kind == "merge" then
		Merge.pair(e, place(kind, points))
	end
end

return Spawner
