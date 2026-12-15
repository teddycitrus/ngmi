--!strict
--------------------------------------------------------------------------------
-- NGMI/Merge.luau
-- Merge Conflict (splitter style). Always a pair. While a human is looking at
-- one of them and not at the other, the one in view stops and stares (the
-- decoy) and the other runs to a point behind that human (the flank), then
-- hunts from there. With neither or both in view they hunt by sight like any
-- NGMI. Spraying one sends its partner running too.
--
-- "Looking at" is judged on the server from the character's facing: in first
-- person the body turns with the camera, so the HumanoidRootPart's look
-- vector is the view to within the pitch.
--
-- Counter: when one stands and stares, turn around; keep both in view or a
-- wall at your back; one spray clears both.
--------------------------------------------------------------------------------

local Core = require(script.Parent:WaitForChild("Core"))

type Entity = Core.Entity

local Merge = {}

local VIEW_RANGE = 70
local VIEW_DOT = math.cos(math.rad(50)) -- half of a wide first-person view
local FLANK_BEHIND = 7 -- studs behind the human it comes round to
local FLANK_HANDOFF = 10 -- this close, the flank hunts for itself
local DECOY_BREAK = 11 -- walk up to the decoy and it stops posing
local REPATH = 0.8

--- Pair two fresh Merge Conflicts.
function Merge.pair(a: Entity, b: Entity)
	a.partner = b
	b.partner = a
end

local function viewer(e: Entity): Player?
	local at = e.headPart.Position
	for _, h in Core.humans do
		if h.hiding then
			continue
		end
		local delta = at - h.head.Position
		local dist = delta.Magnitude
		if dist > VIEW_RANGE or dist < 0.1 then
			continue
		end
		local look = h.root.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		local flat = Vector3.new(delta.X, 0, delta.Z)
		if flat.Magnitude < 0.1 or flatLook.Magnitude < 0.1 then
			continue
		end
		if flatLook.Unit:Dot(flat.Unit) >= VIEW_DOT and Core.sees(h.head.Position, at) then
			return h.player
		end
	end
	return nil
end

local function busy(e: Entity): boolean
	return e.state == "ATTACK" or e.state == "STUNNED" or e.state == "RETREAT"
end

--- Work out who is being looked at and deal the decoy and flank roles.
--- A few times a second.
function Merge.tick()
	for _, e in Core.entities do
		if e.kind == "merge" then
			e.seenBy = viewer(e)
		end
	end
	for _, e in Core.entities do
		if e.kind ~= "merge" then
			continue
		end
		local p = e.partner
		local was = e.role
		local role: string? = nil
		if p and Core.alive(p) and not busy(p) and not busy(e) then
			if e.seenBy and not p.seenBy then
				role = "decoy"
			elseif p.seenBy and not e.seenBy then
				role = "flank"
			end
		end
		if role == was then
			continue
		end
		e.role = role
		if role == "decoy" then
			Core.transition(e, "ALERT", e.seenBy)
			Core.halt(e)
			Core.say(e, "Accept theirs.", 2)
		elseif role == "flank" and p then
			if not (e.state == "CHASE" and e.targetPlayer == p.seenBy) then
				Core.transition(e, "CHASE", p.seenBy)
			end
		elseif was == "decoy" and e.state == "ALERT" then
			-- no longer posing: back to hunting whoever it was staring at
			e.stateTimer = 0
		end
	end
end

function Merge.update(e: Entity, dt: number): boolean
	local role = e.role
	if not role or busy(e) then
		return false
	end
	local h = Core.humanOf(e.targetPlayer)
	if not h or h.hiding then
		e.role = nil
		return false
	end
	local pos = e.rootPart.Position
	local dist = (h.root.Position - pos).Magnitude

	if role == "decoy" then
		-- The role is kept while it hunts, so the pose is not struck again
		-- (and the screech not repeated) until the roles next change.
		if e.state ~= "ALERT" then
			return false
		end
		if dist <= DECOY_BREAK then
			Core.transition(e, "CHASE", h.player)
			return false
		end
		e.humanoid.WalkSpeed = 0
		Core.face(e, h.root.Position)
		return true
	end

	-- flank
	if e.state ~= "CHASE" then
		e.role = nil -- lost them; the next tick sends it round again
		return false
	end
	if dist <= FLANK_HANDOFF then
		return false
	end
	local look = h.root.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local behind = h.root.Position
	if flatLook.Magnitude > 0.1 then
		behind -= flatLook.Unit * FLANK_BEHIND
	end
	e.goalPos = behind
	e.pathTimer += dt
	if e.pathTimer >= REPATH then
		e.pathTimer = 0
		Core.navigateTo(e, behind)
		return true
	end
	Core.followPath(e, 2.5)
	return true
end

--- One of a pair was sprayed: the other breaks off and runs.
function Merge.onSprayed(e: Entity)
	local p = e.partner
	if p and Core.alive(p) then
		p.role = nil
		if p.state == "RETREAT" then
			p.stateTimer = 0
		else
			Core.transition(p, "RETREAT", nil)
		end
		Core.say(p, "Abort merge. Abort merge.", 1.5)
	end
end

return Merge
