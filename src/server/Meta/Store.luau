--!strict
--------------------------------------------------------------------------------
-- Meta/Store.luau
-- Data store calls for the Meta system, each with a budget check, retries and
-- a pcall, so a web hiccup never reaches the caller as an error.
--
-- Studio without API access (or an unpublished place) has no data stores:
-- `Store.available()` is false there and callers keep everything in memory.
--------------------------------------------------------------------------------

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Store = {}

local BUDGET_WAIT = 8 -- seconds to wait for request budget before trying anyway
local RETRY_DELAYS = { 1, 2, 4 }

local checked = false
local checking = false
local usable = false

--- Whether data stores can be used on this server. Yields on the first call.
function Store.available(): boolean
	while checking do
		task.wait(0.1)
	end
	if checked then
		return usable
	end
	checking = true
	if not RunService:IsStudio() then
		usable = true
	elseif game.GameId == 0 then
		usable = false
	else
		usable = pcall(function()
			DataStoreService:GetDataStore("MetaProbe"):GetAsync("probe")
		end)
	end
	if not usable then
		warn("[Meta] Data stores are not available here. Profiles are kept in memory and lost when the session ends.")
	end
	checked = true
	checking = false
	return usable
end

local function waitForBudget(kind: Enum.DataStoreRequestType)
	local deadline = os.clock() + BUDGET_WAIT
	while os.clock() < deadline do
		local ok, budget = pcall(function()
			return DataStoreService:GetRequestBudgetForRequestType(kind)
		end)
		if not ok or budget > 0 then
			return
		end
		task.wait(0.5)
	end
end

--- Run `call` with retries. Returns success and the call's result (or the
--- last error message).
local function attempt(kind: Enum.DataStoreRequestType, tries: number, call: () -> any): (boolean, any)
	local lastError: any = nil
	for try = 1, tries do
		waitForBudget(kind)
		local ok, result = pcall(call)
		if ok then
			return true, result
		end
		lastError = result
		if try < tries then
			task.wait(RETRY_DELAYS[math.min(try, #RETRY_DELAYS)])
		end
	end
	return false, lastError
end

--- UpdateAsync on a standard store. `transform` gets the stored value and
--- returns the new one, or nil to leave it untouched. It can run more than
--- once, so it must not yield or have side effects beyond its return value.
function Store.update(storeName: string, key: string, transform: (any) -> any, tries: number?): (boolean, any)
	return attempt(Enum.DataStoreRequestType.UpdateAsync, tries or 3, function()
		return DataStoreService:GetDataStore(storeName):UpdateAsync(key, transform)
	end)
end

--- Write one integer score to an ordered store.
function Store.setOrdered(storeName: string, key: string, value: number): boolean
	local ok, err = attempt(Enum.DataStoreRequestType.SetIncrementSortedAsync, 2, function()
		DataStoreService:GetOrderedDataStore(storeName):SetAsync(key, math.floor(value))
		return nil
	end)
	if not ok then
		warn("[Meta] Leaderboard write failed:", err)
	end
	return ok
end

export type Score = { key: string, value: number }

--- The top `count` entries of an ordered store, highest first. Nil on failure.
function Store.top(storeName: string, count: number): { Score }?
	local ok, result = attempt(Enum.DataStoreRequestType.GetSortedAsync, 2, function()
		local pages = DataStoreService:GetOrderedDataStore(storeName):GetSortedAsync(false, count)
		return pages:GetCurrentPage()
	end)
	if not ok or typeof(result) ~= "table" then
		return nil
	end
	local list: { Score } = {}
	for _, entry in result do
		if typeof(entry.key) == "string" and typeof(entry.value) == "number" then
			table.insert(list, { key = entry.key, value = entry.value })
		end
	end
	return list
end

return Store
