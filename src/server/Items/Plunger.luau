--!strict
--------------------------------------------------------------------------------
-- Items/Plunger.luau
-- The held plunger. While a player has a plunger selected (the client says so
-- on EquipItem) a plunger model is welded into their right hand so every
-- client sees it, and a use swings it; both are server-driven so they
-- replicate. Once the restroom monster dies, plungers are gone for the match.
--------------------------------------------------------------------------------

local TweenService = game:GetService("TweenService")

local Plunger = {}

local GRIP = CFrame.new(0, -0.1, -1.0) * CFrame.Angles(math.rad(-95), 0, 0)
local SLASH = CFrame.new(0, 0.25, -1.1) * CFrame.Angles(math.rad(-172), 0, 0)
-- Selection changes rebuild the model, so they apply at most this often; one
-- arriving sooner is deferred (never dropped).
local EQUIP_INTERVAL = 0.15

local held: { [Player]: Model } = {}
local welds: { [Player]: Weld } = {}
local swinging: { [Player]: boolean } = {}
local equipped: { [Player]: boolean } = {}
local lastApply: { [Player]: number } = {}
local pending: { [Player]: boolean } = {}
local banished = false

-- Set by InventoryManager: does this player carry a plunger?
Plunger.has = function(_player: Player): boolean
	return false
end

local function build(): Model
	local model = Instance.new("Model")
	model.Name = "HeldPlunger"

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.18, 2.1, 0.18)
	handle.Color = Color3.fromRGB(120, 80, 45)
	handle.Material = Enum.Material.Wood
	local cup = Instance.new("Part")
	cup.Name = "Cup"
	cup.Shape = Enum.PartType.Ball
	cup.Size = Vector3.new(0.9, 0.8, 0.9)
	cup.Color = Color3.fromRGB(150, 45, 45)
	cup.Material = Enum.Material.SmoothPlastic
	for _, p in { handle, cup } do
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.Parent = model
	end

	local cupWeld = Instance.new("Weld")
	cupWeld.Part0 = handle
	cupWeld.Part1 = cup
	cupWeld.C0 = CFrame.new(0, 1.0, 0)
	cupWeld.Parent = cup

	model.PrimaryPart = handle
	return model
end

local function detach(player: Player)
	local model = held[player]
	if model then
		model:Destroy()
	end
	held[player] = nil
	welds[player] = nil
	swinging[player] = nil
end

local function attach(player: Player)
	if banished or held[player] or not Plunger.has(player) then
		return
	end
	local char = player.Character
	local hand = char and (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm"))
	if not (char and hand and hand:IsA("BasePart")) then
		return
	end
	local model = build()
	local handle = model.PrimaryPart :: BasePart
	local weld = Instance.new("Weld")
	weld.Part0 = hand
	weld.Part1 = handle
	weld.C0 = GRIP
	weld.Parent = handle
	model.Parent = char
	held[player] = model
	welds[player] = weld
end

--- Show or stow the plunger for what the player has selected and carries.
function Plunger.refresh(player: Player)
	if equipped[player] and not banished and Plunger.has(player) then
		attach(player)
	else
		detach(player)
	end
end

--- Forward slash, visible to every client.
function Plunger.swing(player: Player)
	local weld = welds[player]
	if not weld or swinging[player] then
		return
	end
	swinging[player] = true
	local swing =
		TweenService:Create(weld, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { C0 = SLASH })
	swing:Play()
	swing.Completed:Once(function()
		local recover = TweenService:Create(
			weld,
			TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ C0 = GRIP }
		)
		recover:Play()
		recover.Completed:Once(function()
			swinging[player] = false
		end)
	end)
end

local function apply(player: Player)
	local wants = pending[player]
	pending[player] = nil
	if wants == nil or not player.Parent then
		return
	end
	lastApply[player] = os.clock()
	equipped[player] = wants
	Plunger.refresh(player)
end

--- The client's selected item changed.
function Plunger.select(player: Player, itemId: string?)
	local queued = pending[player] ~= nil
	pending[player] = itemId == "plunger"
	if queued then
		return
	end
	local wait = EQUIP_INTERVAL - (os.clock() - (lastApply[player] or 0))
	if wait <= 0 then
		apply(player)
	else
		task.delay(wait, apply, player)
	end
end

--- A fresh character: the old model died with the old one.
function Plunger.characterAdded(player: Player, char: Model)
	detach(player)
	task.spawn(function()
		char:WaitForChild("HumanoidRootPart", 10)
		task.wait(0.2)
		Plunger.refresh(player)
	end)
end

function Plunger.isBanished(): boolean
	return banished
end

--- True once the monster is dead; false again for a new match.
function Plunger.setBanished(on: boolean)
	banished = on
	if on then
		for player in held do
			detach(player)
		end
	end
end

function Plunger.forget(player: Player)
	detach(player)
	equipped[player] = nil
	lastApply[player] = nil
	pending[player] = nil
end

return Plunger
