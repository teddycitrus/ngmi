--!strict
--------------------------------------------------------------------------------
-- Night/DirectorOutcome.luau
-- Who is where and who is still human: the demo room test (the auditorium
-- rectangle from Venue/Layout, ground floor), the head count the Director
-- decides the outcome from, and the results table sent on MatchEnded.
--
-- A human is a player who has not Turned. A standing human is one who is not
-- Downed either. Both attributes belong to Survival; a player without them
-- counts as a standing human.
--------------------------------------------------------------------------------

local Layout = require(script.Parent.Parent:WaitForChild("Venue"):WaitForChild("Layout"))

local DirectorOutcome = {}

export type Census = {
	total: number, -- players still in the match
	humans: number,
	standing: number,
	standingInDemo: number,
	canRecover: number, -- downed humans with a self-revive left
}

export type PlayerResult = { player: Player, userId: number, human: boolean, inDemo: boolean, madeIt: boolean }

export type Results = {
	outcome: string,
	level: number,
	hours: number,
	commits: number,
	commitsNeeded: number,
	-- Keyed by Player, as the spec has it. Instance keys do not survive a
	-- BindableEvent (they arrive as strings), so listeners on the MatchEnded
	-- bus should read `list`.
	players: { [Player]: { human: boolean, inDemo: boolean } },
	list: { PlayerResult },
}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

--- Standing on the auditorium floor (level 0, under the first slab).
local function inAuditorium(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local p = root.Position
	local aud = Layout.AUD
	return p.Y < Layout.INNER_H and p.X >= aud.minX and p.X <= aud.maxX and p.Z >= aud.minZ and p.Z <= aud.maxZ
end

--- Refresh every player's InDemoRoom attribute.
function DirectorOutcome.updateDemoRoom(players: { Player })
	for _, player in players do
		if player.Parent then
			local inside = inAuditorium(player)
			if player:GetAttribute("InDemoRoom") ~= inside then
				player:SetAttribute("InDemoRoom", inside)
			end
		end
	end
end

function DirectorOutcome.clearDemoRoom(players: { Player })
	for _, player in players do
		if player.Parent then
			player:SetAttribute("InDemoRoom", nil)
		end
	end
end

local function isHuman(player: Player): boolean
	return player:GetAttribute("Turned") ~= true
end

local function isStanding(player: Player): boolean
	return isHuman(player) and player:GetAttribute("Downed") ~= true
end

function DirectorOutcome.census(players: { Player }): Census
	local census: Census = { total = 0, humans = 0, standing = 0, standingInDemo = 0, canRecover = 0 }
	for _, player in players do
		if not player.Parent then
			continue
		end
		census.total += 1
		if not isHuman(player) then
			continue
		end
		census.humans += 1
		if isStanding(player) then
			census.standing += 1
			if player:GetAttribute("InDemoRoom") == true then
				census.standingInDemo += 1
			end
		else
			local undo = player:GetAttribute("UndoLeft")
			if typeof(undo) == "number" and undo > 0 then
				census.canRecover += 1
			end
		end
	end
	return census
end

--- A random standing human's root part, for the midnight first turn.
function DirectorOutcome.randomHumanRoot(players: { Player }): BasePart?
	local roots: { BasePart } = {}
	for _, player in players do
		if player.Parent and isStanding(player) then
			local root = rootOf(player)
			if root then
				table.insert(roots, root)
			end
		end
	end
	if #roots == 0 then
		return nil
	end
	return roots[math.random(#roots)]
end

function DirectorOutcome.results(
	outcome: string,
	level: number,
	hours: number,
	commits: number,
	commitsNeeded: number,
	players: { Player }
): Results
	local won = outcome == "won" or outcome == "true"
	local results: Results = {
		outcome = outcome,
		level = level,
		hours = hours,
		commits = commits,
		commitsNeeded = commitsNeeded,
		players = {},
		list = {},
	}
	for _, player in players do
		if not player.Parent then
			continue
		end
		local human = isHuman(player)
		local inDemo = player:GetAttribute("InDemoRoom") == true
		results.players[player] = { human = human, inDemo = inDemo }
		table.insert(results.list, {
			player = player,
			userId = player.UserId,
			human = human,
			inDemo = inDemo,
			-- humans in the demo room made it; everyone else did not
			madeIt = won and human and inDemo,
		})
	end
	return results
end

return DirectorOutcome
