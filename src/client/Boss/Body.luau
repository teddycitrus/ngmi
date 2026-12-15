--!strict
--------------------------------------------------------------------------------
-- Boss/Body.luau
-- The restroom monster's body, built on each client from plain parts: a heap
-- of sludge with a head, two glowing eyes, a mouth, two long arms and a core
-- in its chest that lights up when the server opens the weak point. The
-- server only owns an invisible hitbox; BossRenderer places this body on it
-- every frame from a Pose (Boss/Animate).
--
-- Nothing here collides or answers raycasts. One PointLight (the core glow)
-- is the only light, so the monster reads in a blacked-out restroom.
--------------------------------------------------------------------------------

local Body = {}

export type Pose = {
	rise: number, -- 0 a puddle on the floor, 1 standing
	lean: number, -- radians, positive bows forward
	twist: number, -- radians of yaw of the upper body
	mouth: number, -- 0 shut, 1 gaping
	shake: number, -- studs of jitter
	handL: Vector3, -- in the body's floor frame (X right, Y up, -Z forward)
	handR: Vector3,
}

type Lump = { part: Part, at: Vector3, size: number, upper: boolean }
type Arm = { upper: Part, fore: Part, fist: Part, shoulder: Vector3 }

export type Body = {
	model: Model,
	lumps: { Lump },
	arms: { L: Arm, R: Arm },
	head: Lump,
	eyes: { Part },
	mouth: Part,
	core: Part,
	light: PointLight,
	puddle: Part,
	skin: { Part },
	scale: number,
}

local MUD = Color3.fromRGB(88, 60, 34)
local MUD_DARK = Color3.fromRGB(58, 40, 24)
local MUD_WET = Color3.fromRGB(104, 88, 40)
local HURT = Color3.fromRGB(214, 190, 150)
local EYE = { Color3.fromRGB(216, 232, 96), Color3.fromRGB(240, 176, 60), Color3.fromRGB(246, 84, 56) }
local CORE_OPEN = Color3.fromRGB(255, 214, 90)
local CORE_SHUT = Color3.fromRGB(96, 110, 40)
local PIVOT = Vector3.new(0, 3, 0) -- the upper body leans and twists about this
local SIDEWAYS = CFrame.Angles(0, math.rad(90), 0) -- a Cylinder's axis onto lookAt's Z

local function make(model: Model, name: string, shape: Enum.PartType, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

function Body.build(): Body
	local model = Instance.new("Model")
	model.Name = "PoopMonsterBody"
	local skin: { Part } = {}
	local lumps: { Lump } = {}

	local function lump(name: string, at: Vector3, size: number, color: Color3, upper: boolean): Lump
		local part = make(model, name, Enum.PartType.Ball, color, Enum.Material.Mud)
		part.Size = Vector3.new(size, size, size)
		local entry: Lump = { part = part, at = at, size = size, upper = upper }
		table.insert(lumps, entry)
		table.insert(skin, part)
		return entry
	end

	lump("Belly", Vector3.new(0, 3.4, 0), 7.6, MUD, false)
	lump("Hip", Vector3.new(-2.4, 1.6, 0.6), 4.6, MUD_DARK, false)
	lump("Hip", Vector3.new(2.5, 1.5, 0.3), 4.8, MUD_DARK, false)
	lump("Slump", Vector3.new(0.4, 1.4, -2.4), 4.2, MUD_WET, false)
	lump("Chest", Vector3.new(0, 6.5, -0.3), 6.2, MUD, true)
	lump("Hump", Vector3.new(0.6, 7.6, 1.6), 4.4, MUD_DARK, true)
	lump("Shoulder", Vector3.new(-3.3, 7.5, 0), 3.2, MUD_WET, true)
	lump("Shoulder", Vector3.new(3.3, 7.5, 0), 3.2, MUD_WET, true)
	local head = lump("Head", Vector3.new(0, 9.7, -0.9), 3.8, MUD, true)

	local eyes: { Part } = {}
	for _ = 1, 2 do
		local eye = make(model, "Eye", Enum.PartType.Ball, EYE[1], Enum.Material.Neon)
		table.insert(eyes, eye)
	end
	local mouth = make(model, "Mouth", Enum.PartType.Cylinder, Color3.fromRGB(14, 8, 6), Enum.Material.SmoothPlastic)
	local core = make(model, "Core", Enum.PartType.Ball, CORE_SHUT, Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(190, 210, 110)
	light.Range = 18
	light.Brightness = 1.1
	light.Shadows = false
	light.Parent = core

	local puddle = make(model, "Puddle", Enum.PartType.Cylinder, MUD_DARK, Enum.Material.Mud)

	local function arm(side: number): Arm
		local upper = make(model, "UpperArm", Enum.PartType.Cylinder, MUD_DARK, Enum.Material.Mud)
		local fore = make(model, "Forearm", Enum.PartType.Cylinder, MUD, Enum.Material.Mud)
		local fist = make(model, "Fist", Enum.PartType.Ball, MUD_WET, Enum.Material.Mud)
		table.insert(skin, upper)
		table.insert(skin, fore)
		table.insert(skin, fist)
		return { upper = upper, fore = fore, fist = fist, shoulder = Vector3.new(side * 3.6, 7.5, 0) }
	end

	return {
		model = model,
		lumps = lumps,
		arms = { L = arm(-1), R = arm(1) },
		head = head,
		eyes = eyes,
		mouth = mouth,
		core = core,
		light = light,
		puddle = puddle,
		skin = skin,
		scale = -1,
	}
end

local function limb(part: Part, a: Vector3, b: Vector3, dia: number)
	local len = (b - a).Magnitude
	if len < 0.05 then
		return
	end
	part.Size = Vector3.new(len + dia * 0.3, dia, dia)
	part.CFrame = CFrame.lookAt((a + b) / 2, b) * SIDEWAYS
end

--- Place every part for a pose. `base` is the floor point under the hitbox,
--- facing where the server faces it.
function Body.apply(body: Body, base: CFrame, pose: Pose, clock: number)
	local rise = math.clamp(pose.rise, 0, 1)
	local k = 0.12 + 0.88 * rise -- overall size
	local spread = math.sqrt(k)
	if pose.shake > 0 then
		local s = pose.shake
		base *= CFrame.new(math.noise(clock * 31, 1.7) * s, 0, math.noise(clock * 29, 5.1) * s)
	end
	local upper = base
		* CFrame.new(PIVOT * rise)
		* CFrame.Angles(0, pose.twist, 0)
		* CFrame.Angles(-pose.lean, 0, 0)
		* CFrame.new(-PIVOT * rise)

	local function place(at: Vector3, isUpper: boolean): CFrame
		local frame = if isUpper then upper else base
		return frame * CFrame.new(at.X * spread, at.Y * rise, at.Z * spread)
	end

	-- sizes only change while it rises or sinks
	local resize = math.abs(k - body.scale) > 0.004
	if resize then
		body.scale = k
	end
	for i, l in body.lumps do
		if resize then
			local s = l.size * k
			l.part.Size = Vector3.new(s, s, s)
		end
		-- a slow wobble so the heap never sits still
		local wob = math.noise(clock * 0.7, i * 3.1) * 0.22 * rise
		l.part.CFrame = place(l.at + Vector3.new(wob, wob * 0.5, 0), l.upper)
	end

	local headCF = place(body.head.at, true)
	local eyeSize = 0.72 * k
	for i, eye in body.eyes do
		local sx = if i == 1 then -1 else 1
		eye.Size = Vector3.new(eyeSize, eyeSize, eyeSize)
		eye.CFrame = headCF * CFrame.new(sx * 0.85 * k, 0.45 * k, -1.62 * k)
	end
	local gape = (0.5 + 1.7 * math.clamp(pose.mouth, 0, 1)) * k
	body.mouth.Size = Vector3.new(0.5 * k, gape, gape * 1.25)
	body.mouth.CFrame = headCF * CFrame.new(0, -0.75 * k, -1.62 * k) * SIDEWAYS

	local coreSize = 2.3 * k
	body.core.Size = Vector3.new(coreSize, coreSize, coreSize)
	body.core.CFrame = place(Vector3.new(0, 5.7, -3.0), true)

	local pr = 11 * (0.45 + 0.55 * rise)
	body.puddle.Size = Vector3.new(0.3, pr, pr)
	body.puddle.CFrame = base * CFrame.new(0, 0.16, 0) * CFrame.Angles(0, 0, math.rad(90))

	for side, a in body.arms :: { [string]: Arm } do
		local hand = if side == "L" then pose.handL else pose.handR
		local s = (upper * CFrame.new(a.shoulder.X * spread, a.shoulder.Y * rise, 0)).Position
		local h = (base * CFrame.new(hand.X * spread, math.max(0.9, hand.Y) * rise, hand.Z * spread)).Position
		-- elbow sags below the straight line and bows outward
		local out = base.RightVector * (if side == "L" then -1 else 1)
		local e = (s + h) / 2 + (out * 1.1 - Vector3.yAxis * 0.9) * k
		limb(a.upper, s, e, 1.9 * k)
		limb(a.fore, e, h, 1.6 * k)
		local f = 2.7 * k
		a.fist.Size = Vector3.new(f, f, f)
		a.fist.Position = h
	end
end

--- Eye colour by phase, the core's glow, and the pale flash of a hit
--- (`hurt` 0..1).
function Body.tint(body: Body, phase: number, coreOpen: boolean, hurt: number, clock: number)
	local eye = EYE[math.clamp(phase, 1, #EYE)]
	for _, e in body.eyes do
		e.Color = eye
	end
	if coreOpen then
		local pulse = 0.5 + 0.5 * math.sin(clock * 9)
		body.core.Color = CORE_SHUT:Lerp(CORE_OPEN, 0.7 + 0.3 * pulse)
		body.core.Transparency = 0
		body.light.Color = CORE_OPEN
		body.light.Brightness = 1.6 + 0.8 * pulse
	else
		body.core.Color = CORE_SHUT
		body.core.Transparency = 0.25
		body.light.Color = Color3.fromRGB(190, 210, 110)
		body.light.Brightness = 1.1
	end
	local was = body.model:GetAttribute("Hurt") == true
	if hurt > 0.02 then
		body.model:SetAttribute("Hurt", true)
		for _, p in body.skin do
			local own = p:GetAttribute("Own")
			if typeof(own) ~= "Color3" then
				own = p.Color
				p:SetAttribute("Own", own)
			end
			p.Color = (own :: Color3):Lerp(HURT, hurt * 0.8)
		end
	elseif was then
		body.model:SetAttribute("Hurt", false)
		for _, p in body.skin do
			local own = p:GetAttribute("Own")
			if typeof(own) == "Color3" then
				p.Color = own
			end
		end
	end
end

return Body
