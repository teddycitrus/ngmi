--!strict
--------------------------------------------------------------------------------
-- Survival/State.luau
-- The night's per-player survival state, shared by SurvivalManager and
-- Survival/Transitions, plus the questions asked of it. `active` is true only
-- during NIGHT2; outside it there are no entries.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")

export type Entry = {
	downed: boolean,
	turned: boolean,
	reviver: Player?,
	prompt: ProximityPrompt?,
	graceUntil: number, -- os.clock() until which a revived player cannot go down
	undoGranted: boolean,
	lastSpot: CFrame?, -- where they went down, for the respawn fallback
	turnedHitAt: number, -- os.clock() of the last swipe from a turned player
	downedByTurned: boolean, -- a turned player downed them; reviving pays nothing
	conns: { RBXScriptConnection },
}

local State = {}

State.active = false
State.entries = {} :: { [Player]: Entry }

function State.new(): Entry
	return {
		downed = false,
		turned = false,
		reviver = nil,
		prompt = nil,
		graceUntil = 0,
		undoGranted = false,
		lastSpot = nil,
		turnedHitAt = -math.huge,
		downedByTurned = false,
		conns = {},
	}
end

function State.humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

function State.rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

--- InteractionManager owns hiding and publishes it as this attribute.
function State.isHiding(player: Player): boolean
	return player:GetAttribute("Hiding") == true
end

function State.isTurned(player: Player): boolean
	local st = State.entries[player]
	return st ~= nil and st.turned
end

function State.isDowned(player: Player): boolean
	local st = State.entries[player]
	return st ~= nil and st.downed
end

--- A human who is on their feet: the only players who can revive or be hit.
function State.isStanding(player: Player): boolean
	local st = State.entries[player]
	return st ~= nil and not st.downed and not st.turned
end

--- Players who have not turned (downed ones included).
function State.humanCount(): number
	local n = 0
	for _, player in Players:GetPlayers() do
		if not State.isTurned(player) and player:GetAttribute("Turned") ~= true then
			n += 1
		end
	end
	return n
end

return State
