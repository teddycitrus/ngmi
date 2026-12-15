--!strict
--------------------------------------------------------------------------------
-- Safety.luau
-- Life-safety and building-services hardware: fire alarm pull station,
-- horn/strobe, emergency twin-head light, slim paper recycling bin, wet floor
-- sign and the digital signage screen by the elevators.
--
-- Origin at floor level, front facing -Z. Wall-hung pieces (PullStation,
-- HornStrobe, TwinHead, SignageTV) have their back on the origin plane and
-- carry their own mounting height; the rest are centred on their footprint.
--
-- Sizes follow docs/reference-art-animation.md section 1, scaled about 1.2x
-- to this venue's 9-stud doors and 14.5-stud ceilings.
--
-- TwinHead: the two "Head" parts each hold a disabled SpotLight (cold white).
-- The placement code tags the clone EmergencyLight with a NightColor
-- attribute; VenueLights switches the lights on for the blackout.
--------------------------------------------------------------------------------

local Kit = require(script.Parent.Parent.Kit)

local V = Vector3.new
local CF = CFrame.new
local M = Enum.Material

local RED = Color3.fromRGB(186, 28, 30)
local WHITE = Color3.fromRGB(236, 236, 232)
local DARK = Color3.fromRGB(34, 35, 40)

--- Every part of a small fixture: no collisions, invisible to raycasts.
local function inert(m: Model): Model
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	return m
end

--- Red manual pull station, handle at about 4.8.
local function pullStation(): Model
	local m = Kit.model("PullStation")
	Kit.trim(m, "Body", V(0.7, 0.9, 0.3), CF(0, 4.8, -0.15), RED, M.SmoothPlastic)
	Kit.trim(m, "Handle", V(0.5, 0.16, 0.1), CF(0, 4.72, -0.33), WHITE, M.SmoothPlastic)
	Kit.trim(m, "Lettering", V(0.5, 0.1, 0.04), CF(0, 5.1, -0.31), WHITE, M.SmoothPlastic)
	return inert(m)
end

--- Wall horn/strobe: red body, clear strobe lens on top, horn grille below.
local function hornStrobe(): Model
	local m = Kit.model("HornStrobe")
	Kit.trim(m, "Body", V(0.65, 0.75, 0.3), CF(0, 10.6, -0.15), RED, M.SmoothPlastic)
	Kit.trim(m, "Lens", V(0.42, 0.24, 0.14), CF(0, 10.82, -0.34), Color3.fromRGB(246, 246, 250), M.Glass, { transparency = 0.15 })
	Kit.trim(m, "Grille", V(0.42, 0.2, 0.04), CF(0, 10.44, -0.31), Color3.fromRGB(120, 20, 22), M.SmoothPlastic)
	return inert(m)
end

local function head(m: Model, x: number, aim: Vector3)
	local pos = V(x, 11.5, -0.32)
	local cf = CFrame.lookAt(pos, pos + aim)
	local h = Kit.trim(m, "Head", V(0.42, 0.42, 0.5), cf, WHITE, M.SmoothPlastic)
	Kit.cyl(m, "HeadLens", 0.04, 0.34, cf * CF(0, 0, -0.26) * CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(250, 246, 226), M.Glass, { collide = false })
	local spot = Instance.new("SpotLight")
	spot.Face = Enum.NormalId.Front
	spot.Angle = 60
	spot.Range = 22
	spot.Brightness = 1.4
	spot.Color = Color3.fromRGB(220, 230, 255)
	spot.Shadows = false
	spot.Enabled = false
	spot.Parent = h
end

--- Battery emergency unit: a white box with two lamp heads aimed apart and
--- down the hall, and a green charge pilot.
local function twinHead(): Model
	local m = Kit.model("TwinHead")
	Kit.trim(m, "Housing", V(1.4, 0.55, 0.45), CF(0, 11.1, -0.225), WHITE, M.SmoothPlastic)
	Kit.trim(m, "Pilot", V(0.08, 0.08, 0.08), CF(0.48, 11.0, -0.45), Color3.fromRGB(60, 220, 90), M.Neon)
	head(m, 0.42, V(0.75, -0.55, -0.37).Unit)
	head(m, -0.42, V(-0.75, -0.55, -0.37).Unit)
	return inert(m)
end

--- Slim blue paper-recycling bin that stands beside the hall trash bins.
local function recycleBin(): Model
	local m = Kit.model("RecycleBin")
	local blue = Color3.fromRGB(36, 92, 168)
	Kit.part(m, "Bin", V(1.3, 3.3, 1.3), CF(0, 1.65, 0), blue, M.SmoothPlastic)
	Kit.trim(m, "BinLid", V(1.4, 0.18, 1.4), CF(0, 3.36, 0), blue:Lerp(Color3.new(), 0.3), M.SmoothPlastic)
	Kit.trim(m, "Slot", V(0.8, 0.04, 0.14), CF(0, 3.46, -0.1), DARK, M.SmoothPlastic)
	Kit.trim(m, "BinBand", V(1.32, 0.3, 1.32), CF(0, 2.5, 0), Color3.new(1, 1, 1), M.SmoothPlastic)
	return m
end

--- Yellow A-frame caution sign.
local function wetFloorSign(): Model
	local m = Kit.model("WetFloorSign")
	local yellow = Color3.fromRGB(240, 196, 30)
	local tilt = math.rad(13)
	local front = Kit.trim(m, "SignPanel", V(1.4, 2.9, 0.06), CF(0, 1.42, -0.33) * CFrame.Angles(-tilt, 0, 0), yellow, M.SmoothPlastic)
	Kit.trim(m, "SignPanel", V(1.4, 2.9, 0.06), CF(0, 1.42, 0.33) * CFrame.Angles(tilt, 0, 0), yellow, M.SmoothPlastic)
	Kit.trim(m, "SignHandle", V(0.9, 0.16, 0.2), CF(0, 2.92, 0), yellow:Lerp(Color3.new(), 0.15), M.SmoothPlastic)
	Kit.label(front, Enum.NormalId.Front, "CAUTION\nWET\nFLOOR", Color3.fromRGB(30, 30, 30), nil, Enum.Font.GothamBlack)
	return inert(m)
end

--- 55-inch signage screen with the overnight schedule, bottom at about 8.
local function signageTV(): Model
	local m = Kit.model("SignageTV")
	Kit.trim(m, "Bracket", V(1.6, 1.4, 0.2), CF(0, 9.6, -0.1), DARK, M.Metal)
	Kit.trim(m, "Frame", V(5.6, 3.3, 0.22), CF(0, 9.6, -0.31), Color3.fromRGB(16, 16, 20), M.SmoothPlastic)
	local screen = Kit.trim(m, "Screen", V(5.3, 3.0, 0.04), CF(0, 9.6, -0.43), Color3.fromRGB(14, 30, 58), M.Neon)
	Kit.label(
		screen,
		Enum.NormalId.Front,
		"VESPERHACKS 2026\n\n02:00  Midnight ramen, Floor 2\n04:00  Mentor office hours\n09:00  Breakfast, Lobby\n16:00  Submissions close",
		Color3.fromRGB(226, 236, 250),
		Color3.fromRGB(14, 30, 58),
		Enum.Font.GothamMedium,
		true
	)
	Kit.tag(screen, Kit.TAGS.EMISSIVE_SCREEN)
	return inert(m)
end

return {
	builders = {
		PullStation = pullStation,
		HornStrobe = hornStrobe,
		TwinHead = twinHead,
		RecycleBin = recycleBin,
		WetFloorSign = wetFloorSign,
		SignageTV = signageTV,
	} :: { [string]: () -> Model },
}
