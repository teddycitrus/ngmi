--!strict
--------------------------------------------------------------------------------
-- Meta/Credits.luau
-- Pays every player at the end of a night.
--
-- Counts what happened during the night from the server buses (CommitShipped,
-- Stat, PlayerRevived), and on MatchEnded works out each player's credits from
-- NightConfig.Credits, adds the night ladder bonus, updates their profile
-- (credits, stats, highest night won, best Overtime), submits the leaderboard
-- scores and sends the breakdown on the MatchResults remote:
--
-- MatchEnded carries { outcome, level, hours, list = { { player, userId,
-- human, inDemo, madeIt } } }. The breakdown sent to each client:
--
--   { outcome, level, nightName, hours, madeIt,
--     lines = { { label, count?, amount } }, total, balance, unlocked? }
--
-- A commit's typers arrive both on CommitShipped and as Stat "commitTyped";
-- whichever count is higher is used, so either source alone is enough and
-- both together never pay twice. Revives work the same way, capped at
-- MetaConfig.MAX_PAID_REVIVES a night; a revive Survival marks unpaid (the
-- target was downed by a turned player) is not counted.
--
-- Tallies are keyed by UserId and kept until the next night or the lobby, so
-- leaving and rejoining mid-night does not wipe what a player earned.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local MetaConfig = require(Shared:WaitForChild("MetaConfig"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local LoreConfig = require(Shared:WaitForChild("LoreConfig"))
local Net = require(Shared:WaitForChild("Net"))

local ServerComm = require(script.Parent.Parent:WaitForChild("ServerComm"))
local BadgeManager = require(script.Parent.Parent:WaitForChild("BadgeManager"))
local Profile = require(script.Parent:WaitForChild("Profile"))
local Leaderboard = require(script.Parent:WaitForChild("Leaderboard"))

local RATES = NightConfig.Credits

type Tally = {
	typedBus: number, -- commits typed, from CommitShipped
	typedStat: number, -- commits typed, from Stat
	revivesBus: number,
	revivesStat: number,
	lore: number,
	bossKills: number,
}

export type Line = { label: string, count: number?, amount: number }

local Credits = {}

local tallies: { [number]: Tally } = {} -- by UserId
local teamCommits = 0
local paid = false

local function tallyOf(player: Player): Tally
	local tally = tallies[player.UserId]
	if not tally then
		tally = { typedBus = 0, typedStat = 0, revivesBus = 0, revivesStat = 0, lore = 0, bossKills = 0 }
		tallies[player.UserId] = tally
	end
	return tally
end

local function reset()
	table.clear(tallies)
	teamCommits = 0
	paid = false
end

local function isPlayer(value: any): boolean
	return typeof(value) == "Instance" and value:IsA("Player")
end

--- Commits the team shipped: the replicated count if Terminals publishes it,
--- otherwise what was heard on the bus.
local function commitsShipped(): number
	local night = ReplicatedStorage:FindFirstChild("Night")
	local published = if night then night:GetAttribute("Commits") else nil
	return math.max(teamCommits, if typeof(published) == "number" then math.floor(published) else 0)
end

local function nightLevel(results: any): number
	local level = results.level
	if typeof(level) ~= "number" then
		level = ServerComm.folder():GetAttribute("NightLevel")
	end
	return math.clamp(math.floor(if typeof(level) == "number" then level else 1), 1, MetaConfig.MAX_NIGHT)
end

--- Work out one player's payout. Pure: no profile or remote access.
function Credits.compute(
	tally: Tally,
	commits: number,
	outcome: string,
	level: number,
	human: boolean,
	madeIt: boolean
): ({ Line }, number)
	local lines: { Line } = {}
	local subtotal = 0
	local function add(label: string, count: number?, amount: number)
		if amount > 0 then
			table.insert(lines, { label = label, count = count, amount = amount })
			subtotal += amount
		end
	end

	local typed = math.max(tally.typedBus, tally.typedStat)
	local revives = math.min(math.max(tally.revivesBus, tally.revivesStat), MetaConfig.MAX_PAID_REVIVES)

	add("App parts finished", commits, commits * RATES.perCommitTeam)
	add("Parts you typed", typed, typed * RATES.perCommitTyped)
	add("Revives", revives, revives * RATES.perRevive)
	add("Lore found", tally.lore, tally.lore * RATES.perLore)
	add("Bathroom boss defeated", nil, math.min(tally.bossKills, 1) * RATES.bossKill)
	add("Still human at the end", nil, if human then RATES.survived else 0)
	add("Made the demo", nil, if madeIt then RATES.won else 0)
	add("Nimbus shut down", nil, if madeIt and outcome == "true" then RATES.trueEnding else 0)

	local bonus = math.floor(subtotal * RATES.nightBonus * (level - 1))
	if bonus > 0 then
		table.insert(lines, { label = string.format("Night %d bonus", level), amount = bonus })
	end
	return lines, subtotal + bonus
end

local function pay(player: Player, info: any, results: any, level: number, commits: number)
	local outcome = if typeof(results.outcome) == "string" then results.outcome else "lost"
	local hours = if typeof(results.hours) == "number" then math.max(0, results.hours) else 0
	local human = typeof(info) == "table" and info.human == true
	local inDemo = typeof(info) == "table" and info.inDemo == true
	local won = outcome == "won" or outcome == "true"
	-- the Director's own verdict when it sends one
	local madeIt = won
		and (if typeof(info) == "table" and typeof(info.madeIt) == "boolean" then info.madeIt else human and inDemo)
	local tally = tallyOf(player)
	local lines, total = Credits.compute(tally, commits, outcome, level, human, madeIt)
	local typed = math.max(tally.typedBus, tally.typedStat)
	local revives = math.max(tally.revivesBus, tally.revivesStat)
	local overtime = level == MetaConfig.OVERTIME_LEVEL

	local before = Profile.get(player)
	local unlocked: number? = nil
	if madeIt and not overtime and before and level > before.highestNightWon and level < MetaConfig.MAX_NIGHT then
		unlocked = level + 1
	end

	Profile.update(player, function(data)
		data.credits += total
		data.stats.runs += 1
		data.stats.commits += typed
		data.stats.revives += revives
		if madeIt then
			data.stats.wins += 1
			if not overtime then
				data.highestNightWon = math.max(data.highestNightWon, level)
			end
		end
		if overtime then
			data.overtimeBest = math.max(data.overtimeBest, hours)
		end
	end)

	local after = Profile.get(player)
	Net.remote("MatchResults"):FireClient(player, {
		outcome = outcome,
		level = level,
		nightName = MetaConfig.night(level).name,
		hours = hours,
		madeIt = madeIt,
		lines = lines,
		total = total,
		balance = if after then after.credits else total,
		unlocked = unlocked,
	})

	if madeIt or overtime then
		BadgeManager.awardNight(player, level)
	end
	if madeIt and outcome == "true" then
		BadgeManager.award(player, BadgeManager.META.nimbusShutDown)
	end
	if after then
		local found = 0
		for _ in after.loreFound do
			found += 1
		end
		if found >= LoreConfig.COUNT then
			BadgeManager.award(player, BadgeManager.META.allLore)
		end
		task.spawn(function()
			-- the team heads home soon: save before the teleport
			Profile.flush(player)
			Leaderboard.submit(player.UserId, after.stats.wins, after.overtimeBest)
		end)
	end
end

local function onMatchEnded(results: any)
	if paid or typeof(results) ~= "table" then
		return
	end
	paid = true
	local level = nightLevel(results)
	local commits =
		math.max(commitsShipped(), if typeof(results.commits) == "number" then math.floor(results.commits) else 0)
	local seen: { [Player]: boolean } = {}
	-- results.list is an array of { player, userId, human, inDemo, madeIt }
	-- (a table keyed by Player does not survive a BindableEvent).
	local list = if typeof(results.list) == "table" then results.list else {}
	for _, info in list do
		local player = if typeof(info) == "table" then info.player else nil
		if isPlayer(player) and (player :: Player).Parent and not seen[player] then
			seen[player] = true
			task.spawn(pay, player, info, results, level, commits)
		end
	end
	-- anyone the Director left out of the table still played the night
	for _, player in Players:GetPlayers() do
		if not seen[player] and tallies[player.UserId] then
			task.spawn(pay, player, { human = false, inDemo = false }, results, level, commits)
		end
	end
end

--- Create the remote and start listening to the buses.
function Credits.start()
	Net.remote("MatchResults")

	ServerComm.bus("CommitShipped").Event:Connect(function(typers: any)
		teamCommits += 1
		if typeof(typers) == "table" then
			for _, typer in typers do
				if isPlayer(typer) then
					tallyOf(typer).typedBus += 1
				end
			end
		end
	end)

	ServerComm.bus("Stat").Event:Connect(function(player: any, key: any, amount: any)
		if not isPlayer(player) or typeof(key) ~= "string" then
			return
		end
		local n = if typeof(amount) == "number" then math.max(0, math.floor(amount)) else 1
		local tally = tallyOf(player)
		if key == "commitTyped" then
			tally.typedStat += n
		elseif key == "revive" then
			tally.revivesStat += n
		elseif key == "lore" then
			tally.lore += n
		elseif key == "bossKill" then
			tally.bossKills += n
		end
	end)

	ServerComm.bus("PlayerRevived").Event:Connect(function(_player: any, reviver: any, isPaid: any)
		if isPlayer(reviver) and isPaid ~= false then
			tallyOf(reviver).revivesBus += 1
		end
	end)

	ServerComm.bus("MatchEnded").Event:Connect(onMatchEnded)

	-- A new night starts clean; the results phase (DAY3) keeps its counts.
	ServerComm.bus("PhaseChanged").Event:Connect(function(phase: any)
		if phase == GameConfig.Phase.LOBBY or phase == GameConfig.Phase.NIGHT2 then
			reset()
		end
	end)
end

return Credits
