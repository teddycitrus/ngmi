--!strict
--------------------------------------------------------------------------------
-- Crowd/Typing.luau
-- Desk typists, after docs/reference-art-animation.md section 4. The base
-- pose is the server's (RigFactory.seatPosed solved the arms to this desk's
-- keys; laptop users sit with the spine and neck bent further). On top of it:
--   * keystrokes: one impulse per key on alternating hands, wrist pitch 2.6
--     and elbow 0.8 degrees with a 60 ms fall, 3 to 6 keys a second (each
--     typist's own tempo), and a spacebar dip on the right every 4 to 7 keys
--   * forearms sliding over the keys (shoulder yaw noise) and a head bob
--   * bursts of 2 to 8 s and pauses of 1 to 4 s, wrists lifting while paused
--   * keyboard glances every 5 to 20 s
--   * the right hand on the trackpad or mouse about a fifth of the time
-- Every timer is random per typist, so a room never moves in step.
--
-- Wrist motion is turned about axes fixed in the room (across the desk for
-- pitch, vertical for yaw), carried into each wrist joint's frame once at
-- build, so a press always tips the fingers down whatever the solve did to
-- the hand.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RigPose = require(Shared:WaitForChild("RigPose"))
local SeatPosture = require(Shared:WaitForChild("SeatPosture"))
local Body = require(script.Parent:WaitForChild("Body"))
local Solver = require(script.Parent:WaitForChild("Solver"))

type Entry = Body.Entry

local V = Vector3.new
local ZERO = Vector3.zero
local TAU = math.pi * 2
local rad = math.rad
local jointAngles = RigPose.jointAngles
local impulse = Body.impulse
local noise = Body.noise
local smooth = Body.smooth
local fromAxisAngle = CFrame.fromAxisAngle

local KEY_DECAY = 0.06
local SPACE_DECAY = 0.09
local PAD_SHARE = 0.35 -- chance a burst ends on the trackpad instead of a pause

local Typing = {}

--- A typist's state, if this rig types: the typing style at a desk with keys.
function Typing.init(e: Entry, now: number)
	local ctx = e.ctx
	if e.style ~= "typing" or not (ctx and ctx.desk and ctx.deskAt) or not e.rig then
		return
	end
	-- each wrist joint's frame in root space, for its pitch and yaw axes
	local f = SeatPosture.frames(e.rig :: RigPose.Rig, e.base)
	local rig = e.rig :: RigPose.Rig
	local function axes(arm: string, key: string): (Vector3, Vector3)
		local lower = f[arm]
		if not (lower and rig.base[key]) then
			return Vector3.xAxis, Vector3.yAxis
		end
		local frame = lower * rig.base[key] * jointAngles(key, e.base[key] or ZERO)
		return frame:VectorToObjectSpace(Vector3.xAxis), frame:VectorToObjectSpace(Vector3.yAxis)
	end
	local axR, ayR = axes("RightLowerArm", "rW")
	local axL, ayL = axes("LeftLowerArm", "lW")
	e.typing = {
		tempo = 3 + math.random() * 3,
		burst = math.random() < 0.7,
		phaseEnd = now + math.random() * 5,
		tw = 0,
		nextKey = now,
		hand = math.random(1, 2),
		kR = -10,
		kL = -10,
		space = -10,
		toSpace = math.random(4, 7),
		glance0 = -10,
		glance1 = -10,
		nextGlance = now + 2 + math.random() * 15,
		pad = false,
		padW = 0,
		padPose = nil,
		padAsked = false,
		click = -10,
		nextClick = now,
		laptop = e.model:GetAttribute("SeatLaptop") == true,
		axR = axR,
		ayR = ayR,
		axL = axL,
		ayL = ayL,
	}
end

--- Queue the right arm's solve onto the trackpad (or mouse).
local function askPad(e: Entry)
	local s = e.typing :: Body.Typing
	s.padAsked = true
	Solver.enqueue(function()
		local rig = e.rig :: RigPose.Rig
		local f = SeatPosture.frames(rig, e.base)
		local st = SeatPosture.STYLES.mouse
		local goal = st.goals(f, e.dims :: Body.Dims, e.ctx :: SeatPosture.Context, rig)
		local sh, el, wr = Solver.reach(rig, "r", f.UpperTorso, goal, st.seedS, st.seedE)
		s.padPose = { rS = sh, rE = el, rW = wr }
	end)
end

local function add(out: Body.Pose, key: string, v: Vector3)
	out[key] = (out[key] or ZERO) + v
end

function Typing.update(e: Entry, now: number, dt: number)
	local s = e.typing :: Body.Typing
	local out = e.out
	local seed = e.seed
	local free = 1 - e.gw -- a tired gesture takes the body over

	-- bursts, pauses and trackpad spells
	if now >= s.phaseEnd then
		if s.burst then
			s.burst = false
			s.pad = math.random() < PAD_SHARE
			if s.pad then
				s.phaseEnd = now + 2 + math.random() * 4
				if not s.padAsked then
					askPad(e)
				end
			else
				s.phaseEnd = now + 1 + math.random() * 3
			end
		else
			s.burst = true
			s.pad = false
			s.phaseEnd = now + 2 + math.random() * 6
			s.nextKey = now + 0.1
		end
	end
	local typing = s.burst and e.gw < 0.05
	s.tw += ((if typing then 1 else 0) - s.tw) * (1 - math.exp(-dt * 6))
	local padOn = s.pad and s.padPose ~= nil and e.gw < 0.05
	s.padW += ((if padOn then 1 else 0) - s.padW) * (1 - math.exp(-dt * 4))

	-- keys due since the last update (a slow tier sees several at once)
	if typing then
		local n = 0
		while s.nextKey <= now and n < 8 do
			n += 1
			local at = s.nextKey
			s.toSpace -= 1
			if s.toSpace <= 0 then
				s.space = at
				s.toSpace = math.random(4, 7)
			else
				if math.random() < 0.75 then
					s.hand = 3 - s.hand
				end
				if s.hand == 1 then
					s.kR = at
				else
					s.kL = at
				end
			end
			s.nextKey = at + (0.6 + 0.8 * math.random()) / s.tempo
		end
		if s.nextKey < now then
			s.nextKey = now
		end
	elseif s.nextKey < now then
		s.nextKey = now
	end
	local tw = s.tw * free
	local iR = impulse(now - s.kR, 0.02, KEY_DECAY) * tw
	local iL = impulse(now - s.kL, 0.02, KEY_DECAY) * tw
	local iS = impulse(now - s.space, 0.03, SPACE_DECAY) * tw

	-- forearms sliding over the keys, elbows dipping with each key
	add(out, "rS", V(0, 2 * noise(seed, 1, now * 0.6) * tw, 0))
	add(out, "lS", V(0, -2 * noise(seed, 2, now * 0.5) * tw, 0))
	add(out, "rE", V(-0.8 * iR, 0, 0))
	add(out, "lE", V(-0.8 * iL, 0, 0))

	-- head: a slow bob, glances down at the keys, up at the screen when paused
	if now >= s.nextGlance then
		s.glance0 = now
		s.glance1 = now + 0.45 + math.random() * 0.7
		s.nextGlance = now + 5 + math.random() * 15
	end
	local glance = 0
	if now < s.glance0 + 0.15 then
		glance = smooth((now - s.glance0) / 0.15)
	elseif now < s.glance1 then
		glance = 1
	elseif now < s.glance1 + 0.25 then
		glance = 1 - smooth((now - s.glance1) / 0.25)
	end
	local depth = if s.laptop then 7 else 12
	local reading = (1 - s.tw) * (1 - s.padW)
	add(out, "neck", V((1.5 * noise(seed, 3, now * 0.3) + depth * glance - 3 * reading) * free, 0, 0))

	-- the right hand on the trackpad: small circles and the odd click
	local pw = s.padW * free
	local pad = s.padPose
	if pad and pw > 0.001 then
		for key, v in pad do
			out[key] = (out[key] or ZERO):Lerp(v, pw)
		end
		add(out, "rS", V(0, math.sin(now * TAU * 0.7 + seed), math.cos(now * TAU * 0.7 + seed)) * pw)
		if now >= s.nextClick then
			s.click = now
			s.nextClick = now + 0.8 + math.random() * 2
		end
	end

	-- wrists: extended a little over the keys, more when resting, pressed
	-- down by each key; turned out at the little finger (ulnar deviation)
	local lift = 4 + 6 * (1 - s.tw)
	local rFree = free * (1 - s.padW)
	local pitchR = (lift - 2.6 * iR - 3 * iS) * rFree - 2 * impulse(now - s.click, 0.02, 0.08) * pw
	local pitchL = (lift - 2.6 * iL) * free
	e.wristR = fromAxisAngle(s.axR, rad(pitchR)) * fromAxisAngle(s.ayR, rad(-10 * rFree))
	e.wristL = fromAxisAngle(s.axL, rad(pitchL)) * fromAxisAngle(s.ayL, rad(10 * free))
end

return Typing
