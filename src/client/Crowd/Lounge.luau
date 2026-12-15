--!strict
--------------------------------------------------------------------------------
-- Crowd/Lounge.luau
-- Everyone who isn't typing, after docs/reference-art-animation.md section 5:
--   * every awake sitter breathes (about 0.25 Hz), shifts their weight now and
--     then and looks around a little
--   * phone users flick a thumb every 1 to 3 s, head down on the screen
--   * neighbouring lounge sitters (couches, armchairs, the conference table)
--     form small groups: one speaks at a time, turned to the others and
--     talking with a hand, while the rest face the speaker and nod in bursts
--   * sleepers at desks, on couches and in sleeping bags breathe slowly
--     (0.2 Hz) and twitch once in a while
--   * wall leaners shift their weight every 4 to 10 s; phone leaners scroll
-- Groups are formed on this client only, so two players may see different
-- speakers; nothing here needs to agree across clients.
--------------------------------------------------------------------------------

local Body = require(script.Parent:WaitForChild("Body"))
local Tired = require(script.Parent:WaitForChild("Tired"))

type Entry = Body.Entry
type Group = { members: { Entry }, speaker: Entry?, nextSwitch: number }

local V = Vector3.new
local ZERO = Vector3.zero
local TAU = math.pi * 2
local impulse = Body.impulse
local noise = Body.noise

local GROUP_RADIUS = 7 -- studs between neighbours who talk
local GROUP_MAX = 4
local LOOK_MAX = 40 -- degrees of neck yaw toward a group member
-- seated styles that take part in a conversation (phones and sleepers don't)
local TALKERS = {
	lap = true,
	clasped = true,
	crossed = true,
	knees = true,
	talking = true,
	can = true,
	deskRest = true,
	chin = true,
}

local Lounge = {}

local function add(out: Body.Pose, key: string, v: Vector3)
	if out[key] then
		out[key] = (out[key] :: Vector3) + v
	end
end

local function talker(model: Model): boolean
	local style = model:GetAttribute("SeatStyle")
	return typeof(style) == "string" and TALKERS[style] == true and model:GetAttribute("SeatKeys") == nil
end

--- Group this sitter with its free neighbours (once; `all` is every
--- registered rig, built or not).
local function formGroup(e: Entry, all: { Entry }, now: number)
	e.grouped = true
	if not talker(e.model) then
		return
	end
	local near: { Entry } = {}
	local dist: { [Entry]: number } = {}
	for _, o in all do
		if o ~= e and not o.dead and not o.grouped and o.kind == "seat" then
			local d = (o.pos - e.pos).Magnitude
			if d < GROUP_RADIUS and talker(o.model) then
				table.insert(near, o)
				dist[o] = d
			end
		end
	end
	if #near == 0 then
		return
	end
	table.sort(near, function(a: Entry, b: Entry): boolean
		return dist[a] < dist[b]
	end)
	local g: Group = { members = { e }, speaker = nil, nextSwitch = now + math.random() * 3 }
	for i = 1, math.min(#near, GROUP_MAX - 1) do
		table.insert(g.members, near[i])
	end
	for _, m in g.members do
		m.grouped = true
		m.group = g
	end
end

function Lounge.init(e: Entry, all: { Entry }, now: number)
	if e.kind == "lean" then
		local p = e.model:GetAttribute("LeanPose")
		e.leanPose = if typeof(p) == "number" then p else 0
	elseif e.kind == "seat" and not e.grouped and not e.typing then
		formGroup(e, all, now)
	end
end

--- Pick who talks next (or a lull), when the current turn is up.
local function stepGroup(g: Group, now: number)
	if now < g.nextSwitch then
		return
	end
	local members = g.members
	if math.random() < 0.2 then
		g.speaker = nil
		g.nextSwitch = now + 1.5 + math.random() * 2.5
		return
	end
	local n = #members
	local i = math.random(n)
	if members[i] == g.speaker then
		i = i % n + 1
	end
	g.speaker = members[i]
	g.nextSwitch = now + 4 + math.random() * 6
end

--- Neck yaw (degrees, + to the left) that faces `p` from this seat.
local function yawTo(e: Entry, p: Vector3): number
	local d = e.cf:VectorToObjectSpace(p - e.pos)
	return math.clamp(math.deg(math.atan2(-d.X, -d.Z)), -LOOK_MAX, LOOK_MAX)
end

local function ease(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

--- Breathing, weight shifts and looking around: every awake sitter.
local function idle(e: Entry, now: number, dt: number, lookAround: boolean)
	local out, seed = e.out, e.seed
	local free = 1 - e.gw
	local b = math.sin(now * 1.6 + seed)
	if now >= e.nextShift then
		e.shiftGoal = (math.random() * 2 - 1) * 2.5
		e.nextShift = now + 4 + math.random() * 6
	end
	e.shift += (e.shiftGoal - e.shift) * ease(1.5, dt)
	local arms = if e.typing then 0.3 else 0.6
	add(out, "waist", V(0.8 * b, 0, (1.2 * noise(seed, 13, now * 0.08) + e.shift) * free))
	add(out, "rS", V(arms * b, 0, 0))
	add(out, "lS", V(arms * b, 0, 0))
	local neck = V(-0.5 * b, 0, 0)
	if lookAround then
		local glance = math.max(0, noise(seed, 12, now * 0.12) - 0.4) * 1.6
		local side = if noise(seed, 14, now * 0.05) > 0 then 1 else -1
		neck += V(0, 22 * glance * side * free, 0)
	end
	out.neck = (out.neck :: Vector3) + neck
end

--- One step of a conversation for a group member.
local function converse(e: Entry, g: Group, now: number, dt: number)
	stepGroup(g, now)
	local out, seed = e.out, e.seed
	local sp = g.speaker
	local look = 0
	local talk = 0
	if sp == e then
		-- turned to the others, sweeping across them, talking with a hand
		local c, n = ZERO, 0
		for _, m in g.members do
			if m ~= e then
				c += m.pos
				n += 1
			end
		end
		if n > 0 then
			look = yawTo(e, c / n) + 12 * math.sin(now * 0.5 + seed)
		end
		talk = 1
		local burst = math.clamp(noise(seed, 20, now * 0.5) * 1.5 + 0.6, 0, 1) * (1 - e.gw)
		local w = now * TAU * e.talkHz
		add(out, "rS", V(6 * math.sin(w), 0, 3 * math.sin(w * 0.7 + 1)) * burst)
		add(out, "rE", V(-8 * math.sin(w + 0.6) * burst, 0, 0))
		add(out, "rW", V(0, 0, 6 * math.sin(w * 1.3)) * burst)
		out.neck = (out.neck :: Vector3) + V(2 * math.sin(w * 1.3) * burst, 0, 0)
	elseif sp then
		-- listening: face the speaker, nod in bursts
		look = yawTo(e, sp.pos)
		local gate = math.clamp(noise(seed, 21, now * 0.4) * 2 - 0.3, 0, 1)
		out.neck = (out.neck :: Vector3) + V(6 * gate * (0.5 + 0.5 * math.sin(now * TAU * 1.5 + seed)), 0, 0)
	end
	e.look += (look - e.look) * ease(2.5, dt)
	out.neck = (out.neck :: Vector3) + V(0, e.look * (1 - e.gw), 0)
	if e.style ~= "talking" then
		-- the talking arm eases in once its solve has landed, never pops
		if talk > 0 and not Tired.pose(e, "talk") then
			talk = 0
		end
		e.talkW += (talk - e.talkW) * ease(2, dt)
		Tired.applyTalk(e, e.talkW * (1 - e.gw))
	end
end

--- Slow breathing and the odd twitch, for any sleeper.
local function sleep(e: Entry, now: number)
	local out, seed = e.out, e.seed
	local hz = 0.18 + (seed % 1) * 0.04
	local b = math.sin(now * TAU * hz + seed)
	add(out, "waist", V(1.5 * b, 0, 0))
	if now >= e.nextTwitch then
		e.twitch = now
		e.twitchKind = math.random(1, 3)
		e.nextTwitch = now + 15 + math.random() * 35
	end
	local tv = impulse(now - e.twitch, 0.05, 0.3)
	local neck = V(1 * b, 0, 0)
	if tv > 0.001 then
		if e.twitchKind == 1 then
			neck += V(-6 * tv, 0, 0) -- a head jerk
		elseif e.twitchKind == 2 then
			add(out, "rW", V(0, 0, 10 * tv)) -- a hand
		else
			add(out, "lS", V(4 * tv, 0, 0)) -- a shrug
			add(out, "waist", V(-1.5 * tv, 0, 0))
		end
	end
	out.neck = (out.neck or ZERO) + neck
end

--- A seated rig that isn't a typist (typists get idle() from CrowdAnimator).
function Lounge.seated(e: Entry, now: number, dt: number)
	local style = e.style
	if style == "asleep" or style == "dozing" then
		sleep(e, now)
		return
	end
	local out, seed = e.out, e.seed
	local g = e.group :: Group?
	idle(e, now, dt, g == nil)
	if style == "phone" then
		if now >= e.nextFlick then
			e.flick = now
			e.nextFlick = now + 1 + math.random() * 2
		end
		add(out, "rW", V(0, 0, 3.5 * impulse(now - e.flick, 0.06, 0.25)))
		out.neck = (out.neck :: Vector3) + V(2 * noise(seed, 7, now * 0.3), 0, 0)
	elseif style == "chin" or style == "headHands" then
		out.neck = (out.neck :: Vector3) + V(0, 3 * noise(seed, 11, now * 0.15), 0)
	end
	if g then
		converse(e, g, now, dt)
	elseif style == "talking" then
		-- on their own: mid-call, gesturing in bursts
		local burst = math.clamp(noise(seed, 8, now * 0.3) + 0.4, 0, 1) * (1 - e.gw)
		add(out, "rS", V(7 * math.sin(now * 2.3 + seed), 0, 4 * math.sin(now * 1.7 + seed)) * burst)
		add(out, "rE", V(-6 * math.sin(now * 2.9 + seed) * burst, 0, 0))
	end
end

--- Breathing and weight shifts shared by typists.
function Lounge.idle(e: Entry, now: number, dt: number)
	idle(e, now, dt, true)
end

--- A floor sleeper in a sleeping bag (offsets on the server's pose).
function Lounge.bag(e: Entry, now: number)
	sleep(e, now)
end

--- A wall leaner (offsets on the server's lean pose; NPCPosture already
--- breathes for them and sways the legs).
function Lounge.lean(e: Entry, now: number, dt: number)
	local out = e.out
	if now >= e.nextShift then
		-- settle onto the other hip now and then
		e.shiftGoal = (if e.shiftGoal > 0 then -1 else 1) * (2 + math.random() * 2)
		e.nextShift = now + 4 + math.random() * 6
	end
	e.shift += (e.shiftGoal - e.shift) * ease(1.2, dt)
	add(out, "waist", V(0, 0, e.shift))
	if e.leanPose == 1 then
		-- scrolling the phone held at the chest
		if now >= e.nextFlick then
			e.flick = now
			e.nextFlick = now + 1 + math.random() * 2
		end
		add(out, "rW", V(0, 0, 3 * impulse(now - e.flick, 0.06, 0.25)))
		add(out, "rS", V(1.2 * noise(e.seed, 30, now * 0.2), 0, 0))
	end
end

return Lounge
