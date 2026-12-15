--!strict
--------------------------------------------------------------------------------
-- Items/Duck.luau
-- The thrown rubber duck. The server spawns the duck as a physics pickup with
-- a velocity along the direction the client asked for, so the arc is the
-- server's. The first thing it touches is the landing: the callback gets the
-- spot (InventoryManager squeaks there and fires the Noise bus), and after a
-- moment the duck freezes in place and can be picked up again.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ItemConfig"))
local WorldItems = require(script.Parent:WaitForChild("WorldItems"))

local Duck = {}

local CFG = ItemConfig.duck

--- A unit direction from whatever the client sent, or nil if it is unusable.
function Duck.direction(raw: any): Vector3?
	if typeof(raw) ~= "Vector3" then
		return nil
	end
	local v = raw :: Vector3
	-- NaN fails every comparison, so this also rejects NaN and inf.
	if not (v.Magnitude > 0.1 and v.Magnitude < 1e4) then
		return nil
	end
	return v.Unit
end

--- Throw a duck from the player's head. Returns false if they have no body.
function Duck.throw(player: Player, dir: Vector3, onLanded: (pos: Vector3, part: BasePart) -> ()): boolean
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not (char and head and head:IsA("BasePart")) then
		return false
	end

	-- Start a little ahead of the face, unless a wall is that close.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char :: Instance, WorldItems.folder() }
	local reach = dir * 2.4
	local origin = head.Position + Vector3.new(0, 0.3, 0)
	if workspace:Raycast(origin, reach, params) == nil then
		origin += reach
	end

	local model, instanceId = WorldItems.spawn("rubber_duck", origin, nil, { physics = true, pickable = false })
	local part = model and model.PrimaryPart
	if not (model and instanceId and part) then
		return false
	end
	pcall(function()
		part:SetNetworkOwner(nil)
	end)
	part.AssemblyLinearVelocity = dir * CFG.speed + Vector3.new(0, CFG.lift, 0)
	part.AssemblyAngularVelocity = Vector3.new(math.random(-8, 8), math.random(-8, 8), math.random(-8, 8))

	local landed = false
	local touchConn: RBXScriptConnection? = nil
	local function land()
		if landed then
			return
		end
		landed = true
		if touchConn then
			touchConn:Disconnect()
		end
		if not part.Parent then
			return
		end
		onLanded(part.Position, part)
		task.delay(CFG.settle, function()
			if not part.Parent then
				return
			end
			if part.Position.Y < -40 then
				WorldItems.remove(instanceId)
				return
			end
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
			part.Anchored = true
			WorldItems.setPickable(instanceId, true)
		end)
	end

	touchConn = part.Touched:Connect(function(hit: BasePart)
		if hit.CanCollide and not hit:IsDescendantOf(char) and not hit:IsDescendantOf(model) then
			land()
		end
	end)
	task.delay(CFG.maxFlight, land)
	return true
end

return Duck
