--!strict
--------------------------------------------------------------------------------
-- Survival/Turned.luau
-- Server side of a turned player: the mutated look and the swipe attack.
--
-- The client sends TurnedSwipe with no arguments. Who gets hit is decided here
-- from server positions: the nearest standing human within reach and in front
-- of the attacker, with nothing solid between them, at most once per cooldown.
-- A hit goes through SurvivalManager's damage path, so it can down a human but
-- never kill. The character attribute "SwipeSeq" ticks on every accepted swing
-- so every client's CharacterAnimator can play it.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local NGMIMutation = require(Shared:WaitForChild("NGMIMutation"))
local Net = require(Shared:WaitForChild("Net"))

local CFG = NightConfig.Survival
local SWIPE_RANGE = 6
local RANGE_SLACK = 1.5 -- studs of latency allowance
local MAX_HEIGHT_GAP = 5 -- no hits through a floor
local FACING_DOT = 0.1 -- the target has to be in the front half
local PALLOR = Color3.fromRGB(96, 110, 92)

export type Hooks = {
	isActive: () -> boolean,
	isTurned: (Player) -> boolean,
	canBeHit: (Player) -> boolean,
	damage: (Player, number, string?) -> (),
}

local Turned = {}

local lastSwipe: { [Player]: number } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

--- Give a character the NGMI look. Safe to call twice on the same body.
function Turned.mutate(character: Model, seed: number)
	if character:GetAttribute("TurnedLook") == true then
		return
	end
	character:SetAttribute("TurnedLook", true)
	local ok, err = pcall(NGMIMutation.apply, character, seed, { fx = true, progress = 1 })
	if not ok then
		warn("[Survival] mutation failed, tinting instead:", err)
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
				d.Color = PALLOR
				d.Material = Enum.Material.Slate
			end
		end
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
end

--- Back in the lobby a turned player gets their own avatar again.
function Turned.restoreAvatars()
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Turned") == true then
			player:SetAttribute("Turned", false)
			task.delay(0.5, function()
				local character = player.Character
				-- GameStateManager reloads the roster on some paths; only reload
				-- a body that still wears the mutation.
				if player.Parent and character and character:GetAttribute("TurnedLook") == true then
					pcall(function()
						player:LoadCharacter()
					end)
				end
			end)
		end
	end
end

local function clearPath(from: BasePart, to: BasePart): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	if from.Parent then
		table.insert(ignore, from.Parent)
	end
	if to.Parent then
		table.insert(ignore, to.Parent)
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return workspace:Raycast(from.Position, to.Position - from.Position, params) == nil
end

local function findTarget(attacker: Player, root: BasePart, hooks: Hooks): Player?
	local best: Player? = nil
	local bestDist = SWIPE_RANGE + RANGE_SLACK
	local look = root.CFrame.LookVector
	for _, other in Players:GetPlayers() do
		if other == attacker or not hooks.canBeHit(other) then
			continue
		end
		local otherRoot = rootOf(other)
		if not otherRoot then
			continue
		end
		local offset = otherRoot.Position - root.Position
		local dist = offset.Magnitude
		if dist > bestDist or math.abs(offset.Y) > MAX_HEIGHT_GAP then
			continue
		end
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local facing = flat.Magnitude < 1.5 or flat.Unit:Dot(look) >= FACING_DOT
		if facing and clearPath(root, otherRoot) then
			best = other
			bestDist = dist
		end
	end
	return best
end

function Turned.start(hooks: Hooks)
	local swipe = Net.remote("TurnedSwipe")
	swipe.OnServerEvent:Connect(function(player: Player)
		if not (hooks.isActive() and hooks.isTurned(player)) then
			return
		end
		local now = os.clock()
		if now - (lastSwipe[player] or 0) < CFG.turnedSwipeCooldown - 0.1 then
			return
		end
		local root = rootOf(player)
		local character = player.Character
		if not (root and character) then
			return
		end
		lastSwipe[player] = now
		local seq = character:GetAttribute("SwipeSeq")
		character:SetAttribute("SwipeSeq", (if type(seq) == "number" then seq else 0) + 1)

		local target = findTarget(player, root, hooks)
		if target then
			hooks.damage(target, CFG.turnedSwipeDamage, "Turned")
		end
		swipe:FireClient(player, target ~= nil)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		lastSwipe[player] = nil
	end)
end

return Turned
