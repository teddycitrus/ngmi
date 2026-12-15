--!strict
--------------------------------------------------------------------------------
-- Meta/Leaderboard.luau
-- Two global boards kept in ordered data stores, keyed by user id like the
-- profile: nights won, and the best Overtime run (stored in tenths of an hour,
-- since ordered stores only hold integers).
--
-- The lobby reads the top of each board at most once a minute and sends the
-- cached copy to its clients. Without data stores the boards only hold what
-- this server submitted.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")

local Store = require(script.Parent:WaitForChild("Store"))

export type Row = { userId: number, name: string, value: number }
export type Boards = { wins: { Row }, overtime: { Row } }

local WINS_STORE = "MetaWins_v1"
local OVERTIME_STORE = "MetaOvertime_v1"
local TOP = 10
local REFRESH_SECONDS = 60
local OVERTIME_SCALE = 10

local Leaderboard = {}

local cache: Boards = { wins = {}, overtime = {} }
local names: { [number]: string } = {}
-- memory mode: user id -> stored integer
local local_wins: { [number]: number } = {}
local local_overtime: { [number]: number } = {}

local function nameOf(userId: number): string
	local known = names[userId]
	if known then
		return known
	end
	local player = Players:GetPlayerByUserId(userId)
	local name = if player then player.DisplayName else nil
	if not name then
		local ok, result = pcall(function()
			return Players:GetNameFromUserIdAsync(userId)
		end)
		name = if ok and typeof(result) == "string" then result else "Player"
	end
	names[userId] = name :: string
	return name :: string
end

local function rows(scores: { Store.Score }, scale: number): { Row }
	local list: { Row } = {}
	for _, score in scores do
		local userId = tonumber(string.match(score.key, "^u_(%d+)$"))
		if userId then
			table.insert(list, { userId = userId, name = nameOf(userId), value = score.value / scale })
		end
	end
	return list
end

local function localScores(source: { [number]: number }): { Store.Score }
	local list: { Store.Score } = {}
	for userId, value in source do
		table.insert(list, { key = "u_" .. userId, value = value })
	end
	table.sort(list, function(a, b)
		return a.value > b.value
	end)
	while #list > TOP do
		table.remove(list)
	end
	return list
end

--- Record a player's totals after a night. Yields.
function Leaderboard.submit(userId: number, wins: number, overtimeBest: number)
	local overtime = math.floor(overtimeBest * OVERTIME_SCALE + 0.5)
	if not Store.available() then
		if wins > 0 then
			local_wins[userId] = wins
		end
		if overtime > 0 then
			local_overtime[userId] = overtime
		end
		return
	end
	local key = "u_" .. userId
	if wins > 0 then
		Store.setOrdered(WINS_STORE, key, wins)
	end
	if overtime > 0 then
		Store.setOrdered(OVERTIME_STORE, key, overtime)
	end
end

--- Read both boards again. Yields. Keeps the old copy of a board that fails.
function Leaderboard.refresh()
	if not Store.available() then
		cache =
			{ wins = rows(localScores(local_wins), 1), overtime = rows(localScores(local_overtime), OVERTIME_SCALE) }
		return
	end
	local wins = Store.top(WINS_STORE, TOP)
	local overtime = Store.top(OVERTIME_STORE, TOP)
	cache = {
		wins = if wins then rows(wins, 1) else cache.wins,
		overtime = if overtime then rows(overtime, OVERTIME_SCALE) else cache.overtime,
	}
end

--- The cached boards.
function Leaderboard.boards(): Boards
	return cache
end

--- Refresh every minute while anyone is here, calling `onRefresh` after each.
function Leaderboard.start(onRefresh: (Boards) -> ())
	task.spawn(function()
		while true do
			if #Players:GetPlayers() > 0 then
				Leaderboard.refresh()
				onRefresh(cache)
			end
			task.wait(REFRESH_SECONDS)
		end
	end)
end

return Leaderboard
