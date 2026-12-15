--!strict
--------------------------------------------------------------------------------
-- Clutter.luau
-- Thirty hours into a hackathon: power strips and extension cords under the
-- desks, gaffer tape over the cords that cross the floor, energy drink cans,
-- pizza boxes, cases of water, hoodies over chair backs, backpacks under
-- desks, taped paper signs in the corridor, flyers on the notice boards and
-- wet floor signs outside the restrooms.
--
-- Rules: clutter stays against walls or under tables, never in a doorway, an
-- aisle between desk rows or the corridor's walking line. Everything small is
-- non-colliding and invisible to raycasts (prompts and line-of-sight checks
-- see straight through it). Player desks are left clean.
--------------------------------------------------------------------------------

local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local LifeSafety = require(script.Parent.LifeSafety)
local AssetLibrary = require(script.Parent.Parent.AssetLibrary)

local V = Vector3.new
local CF = CFrame.new
local M = Enum.Material
local TAGS = Kit.TAGS
local small = LifeSafety.small
local settle = LifeSafety.settle

local Clutter = {}

-- One RNG per server boot, like Builder's LAYOUT_RNG.
local RNG = Random.new()

local CANS = {
	Color3.fromRGB(30, 30, 34),
	Color3.fromRGB(40, 120, 220),
	Color3.fromRGB(60, 180, 90),
	Color3.fromRGB(200, 40, 40),
	Color3.fromRGB(240, 200, 40),
	Color3.fromRGB(226, 228, 232),
}
local FABRIC = {
	Color3.fromRGB(40, 42, 48),
	Color3.fromRGB(110, 28, 40),
	Color3.fromRGB(60, 70, 90),
	Color3.fromRGB(120, 124, 128),
	Color3.fromRGB(40, 90, 70),
	Color3.fromRGB(150, 110, 60),
}
local PAPER = Color3.fromRGB(246, 245, 240)
local TAPE = Color3.fromRGB(58, 58, 62)
local CORD = { Color3.fromRGB(230, 110, 30), Color3.fromRGB(28, 28, 32) }

local function pick<T>(t: { T }): T
	return t[RNG:NextInteger(1, #t)]
end

local function chance(p: number): boolean
	return RNG:NextNumber() < p
end

--------------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------------

--- An energy drink can standing on (or tipped over on) the surface at `at`.
local function can(parent: Instance, at: CFrame)
	local turned = at * CFrame.Angles(0, RNG:NextNumber(0, math.pi * 2), 0)
	if chance(0.3) then
		small(Kit.cyl(parent, "Can", 0.6, 0.3, turned * CF(0, 0.15, 0), pick(CANS), M.Metal))
	else
		small(Kit.cylY(parent, "Can", 0.62, 0.3, turned * CF(0, 0.31, 0), pick(CANS), M.Metal))
	end
end

--- A floor cord from `a` to `b` (same height), gaffer-taped every ~4 studs
--- between `tapeFrom` and `tapeTo` (distances along the run).
local function cord(parent: Instance, a: Vector3, b: Vector3, tapeFrom: number, tapeTo: number)
	local len = (b - a).Magnitude
	if len < 0.5 then
		return
	end
	local mid = (a + b) / 2
	local cf = CFrame.lookAt(mid, b)
	small(Kit.cyl(parent, "ExtensionCord", len, 0.07, cf * CFrame.Angles(0, math.pi / 2, 0), pick(CORD), M.Rubber))
	local d = tapeFrom
	while d <= tapeTo do
		local p = a:Lerp(b, d / len)
		local tilt = math.rad(RNG:NextNumber(-8, 8))
		small(Kit.trim(parent, "GafferTape", V(0.9, 0.05, 0.25), CFrame.lookAt(p, p + (b - a)) * CFrame.Angles(0, tilt, 0) * CF(0, 0.01, 0), TAPE, M.Fabric))
		d += 3.5 + RNG:NextNumber(0, 1.5)
	end
end

--- A hoodie thrown over a workstation chair back (`chair` = chair origin).
local function hoodie(parent: Instance, chair: CFrame)
	local col = pick(FABRIC)
	-- the chair back's own centre and tilt (Office.chair)
	local back = chair * CF(0, 2.97, 1.08) * CFrame.Angles(math.rad(9), 0, 0)
	small(Kit.blob(parent, "Hoodie", V(1.95, 1.5, 0.42), back * CF(0, 0.05, 0.3), col, M.Fabric))
	small(Kit.blob(parent, "HoodieHood", V(1.0, 0.45, 0.75), back * CF(0, 0.98, 0.05), col:Lerp(Color3.new(), 0.1), M.Fabric))
	for _, sx in { -1, 1 } do
		small(Kit.trim(parent, "HoodieSleeve", V(0.32, 1.3, 0.3), back * CF(sx * 0.82, -0.45, 0.32) * CFrame.Angles(0, 0, math.rad(sx * 6)), col, M.Fabric))
	end
end

--- A backpack slumped on the floor at `at` (facing along its LookVector).
local function backpack(parent: Instance, at: CFrame)
	local col = pick(FABRIC)
	local cf = at * CFrame.Angles(math.rad(-8), 0, 0)
	small(Kit.trim(parent, "Backpack", V(1.1, 1.4, 0.6), cf * CF(0, 0.7, 0), col, M.Fabric))
	small(Kit.trim(parent, "BackpackPocket", V(0.8, 0.6, 0.22), cf * CF(0, 0.5, -0.36), col:Lerp(Color3.new(), 0.2), M.Fabric))
end

--- Coffee airpot.
local function airpot(parent: Instance, at: CFrame)
	small(Kit.cylY(parent, "Airpot", 1.4, 0.7, at * CF(0, 0.7, 0), Color3.fromRGB(36, 36, 40), M.Metal))
	small(Kit.cylY(parent, "AirpotPump", 0.2, 0.5, at * CF(0, 1.5, 0), Color3.fromRGB(150, 30, 30), M.SmoothPlastic))
end

--- A template standing on a surface at `at`.
local function put(parent: Instance, name: string, at: CFrame): Model?
	local m = settle(AssetLibrary.clone(name, at))
	if m then
		m.Parent = parent
	end
	return m
end

--- Food table: a folding table against a wall with pizza, water and coffee.
--- `cf` is the table's floor origin; its long axis runs along cf's X.
local function foodTable(parent: Instance, cf: CFrame)
	put(parent, "FoldingTable", cf)
	local top = cf * CF(0, 2.75, 0)
	put(parent, if chance(0.5) then "PizzaStack" else "PizzaStackShort", top * CF(-2.2, 0, -0.4) * CFrame.Angles(0, math.rad(RNG:NextNumber(-10, 10)), 0))
	put(parent, "PizzaOpen", top * CF(-0.1, 0, -0.4) * CFrame.Angles(0, math.rad(RNG:NextNumber(-15, 15)), 0))
	put(parent, "WaterCase", top * CF(2.3, 0, -0.2))
	airpot(parent, top * CF(3.1, 0, 0.95))
	for _ = 1, RNG:NextInteger(2, 4) do
		can(parent, top * CF(RNG:NextNumber(-3.2, 2.4), 0, RNG:NextNumber(1.0, 1.2)))
	end
end

--------------------------------------------------------------------------------
-- Desks
--------------------------------------------------------------------------------

type Row = { z: number, minX: number, maxX: number }

--- Strip, cans, hoodie and backpack for each Workstation in the room. Returns
--- the under-desk strip rows so the room can run cords to them.
local function desks(parent: Instance): { Row }
	local rows: { [number]: Row } = {}
	for _, m in parent:GetChildren() do
		if not (m:IsA("Model") and m.Name == "Workstation") then
			continue
		end
		local top = m:FindFirstChild("Desk")
		if top and top:HasTag(TAGS.PLAYER_DESK) then
			continue
		end
		local cf = m:GetPivot()
		-- power strip on the floor under the desk, behind the knees
		local strip = cf * CF(-0.9, 0.165, -0.95)
		small(Kit.trim(parent, "PowerStrip", V(1.3, 0.12, 0.26), strip, Color3.fromRGB(236, 236, 232), M.SmoothPlastic))
		local key = math.floor(strip.Position.Z * 10 + 0.5)
		local r = rows[key]
		if not r then
			r = { z = strip.Position.Z, minX = math.huge, maxX = -math.huge }
			rows[key] = r
		end
		r.minX = math.min(r.minX, strip.Position.X)
		r.maxX = math.max(r.maxX, strip.Position.X)
		local deskTop = cf * CF(0, 2.75, 0)
		for _, spot in { V(2.35, 0, 0.6), V(-2.5, 0, 0.75), V(2.4, 0, -0.55) } do
			if chance(0.35) then
				can(parent, deskTop * CF(spot))
			end
		end
		if chance(0.22) then
			hoodie(parent, cf * CF(0, 0, 1.95))
		end
		if chance(0.3) then
			backpack(parent, cf * CF(-1.95, 0.1, 0.6) * CFrame.Angles(0, math.pi + math.rad(RNG:NextNumber(-20, 20)), 0))
		end
	end
	local out = {}
	for _, r in rows do
		table.insert(out, r)
	end
	return out
end

--- Cords along each strip row, from the pod's power pole end, plus one taped
--- run across the floor from the side wall to the pod centred on `podZ`.
local function cords(parent: Instance, rows: { Row }, y: number, wallX: number, podEndX: number, podZ: number)
	for _, r in rows do
		small(Kit.cyl(parent, "ExtensionCord", r.maxX - r.minX + 1.4, 0.07, CF((r.minX + r.maxX) / 2, y + 0.135, r.z), Color3.fromRGB(28, 28, 32), M.Rubber))
	end
	local a, b = V(wallX, y + 0.135, podZ), V(podEndX, y + 0.135, podZ)
	cord(parent, a, b, 1.2, (b - a).Magnitude - 1)
end

--------------------------------------------------------------------------------
-- Rooms
--------------------------------------------------------------------------------

local function farSide(c: Layout.Cell): (number, number)
	if c.side == "south" then
		return c.maxZ, -1
	end
	return c.minZ, 1
end

local function lab(parent: Instance, c: Layout.Cell, y: number)
	local cx = (c.minX + c.maxX) / 2
	local farZ, inDir = farSide(c)
	local nearZ = if inDir < 0 then c.minZ else c.maxZ
	local face = Layout.WALL_T / 2
	-- cords: the far pod is fed across the open west band
	cords(parent, desks(parent), y, c.minX + face + 0.1, cx - 9.4, farZ + inDir * 9.8)
	-- food table on the near half of a side wall, clear of the bins and door
	local tz = nearZ - inDir * 7.25
	if c.side == "south" then
		foodTable(parent, CF(c.minX + face + 1.55, y, tz) * CFrame.Angles(0, math.rad(-90), 0))
	else
		foodTable(parent, CF(c.maxX - face - 1.55, y, tz) * CFrame.Angles(0, math.rad(90), 0))
	end
end

local function hackhall(parent: Instance, c: Layout.Cell, y: number)
	local cx = (c.minX + c.maxX) / 2
	local farZ, inDir = farSide(c)
	local nearZ = if inDir < 0 then c.minZ else c.maxZ
	local face = Layout.WALL_T / 2
	-- one taped run to the far pod: the near pod's row lines up with the west
	-- door's leaf, which folds back against that wall
	cords(parent, desks(parent), y, c.minX + face + 0.1, cx - 30.9, farZ + inDir * 9.8)
	-- food tables along the near wall at both ends, beyond the door leaves
	local tz = nearZ - inDir * (face + 1.55)
	-- table back (its +Z) to the wall
	local yaw = if inDir < 0 then 180 else 0
	for _, dx in { -39, 39 } do
		foodTable(parent, CF(cx + dx, y, tz) * CFrame.Angles(0, math.rad(yaw), 0))
	end
	for _, dx in { -36, 36 } do
		backpack(parent, CF(cx + dx, y, nearZ - inDir * (face + 3.6)) * CFrame.Angles(0, math.rad(RNG:NextNumber(0, 360)), 0))
	end
end

local function lounge(parent: Instance, c: Layout.Cell, y: number)
	local cx = (c.minX + c.maxX) / 2
	local farZ, inDir = farSide(c)
	local face = Layout.WALL_T / 2
	-- along the far wall, off the 21 x 16 rug in front of the TV
	put(parent, "PizzaStack", CF(cx - 12.5, y, farZ + inDir * (face + 1.9)) * CFrame.Angles(0, math.rad(RNG:NextNumber(-20, 20)), 0))
	put(parent, "WaterCase", CF(cx + 12, y, farZ + inDir * (face + 0.85)))
	put(parent, "PizzaOpen", CF(cx + 1.2, y + 1.725, farZ + inDir * 9) * CFrame.Angles(0, math.rad(RNG:NextNumber(-25, 25)), 0))
	for _, dx in { -15, 14.5 } do
		local p = V(cx + dx, y, farZ + inDir * (face + 1.2))
		backpack(parent, CFrame.lookAt(p, p + V(0, 0, inDir)) * CFrame.Angles(0, math.rad(RNG:NextNumber(-25, 25)), 0))
	end
	-- cans on the coffee table (CoffeeTable top at 1.725), clear of the box
	for _ = 1, RNG:NextInteger(2, 4) do
		can(parent, CF(cx + RNG:NextNumber(-2.4, -0.4), y + 1.725, farZ + inDir * (9 + RNG:NextNumber(-1, 1))))
	end
end

--- Wet floor sign outside each restroom door.
local function bath(parent: Instance, c: Layout.Cell, y: number)
	local wallZ = if c.side == "south" then c.minZ else c.maxZ
	local out = if c.side == "south" then -1 else 1
	for _, dx in c.doorXs do
		local p = V(dx + 5.6, y, wallZ + out * (Layout.WALL_T / 2 + 1.5))
		put(parent, "WetFloorSign", CFrame.lookAt(p, p + V(0, 0, out)) * CFrame.Angles(0, math.rad(RNG:NextNumber(-35, 35)), 0))
	end
end

--- Room clutter, after the room's own content is in.
function Clutter.room(parent: Instance, c: Layout.Cell, level: number, kind: string)
	local y = Layout.floorY(level)
	if kind == "lab" then
		lab(parent, c, y)
	elseif kind == "hackhall" then
		hackhall(parent, c, y)
	elseif kind == "lounge" then
		lounge(parent, c, y)
	elseif kind == "bath" then
		bath(parent, c, y)
	end
	if kind ~= "bath" then
		LifeSafety.room(parent, c, level)
	end
end

--------------------------------------------------------------------------------
-- Corridor
--------------------------------------------------------------------------------

local FLYER_INK = {
	Color3.fromRGB(200, 40, 40),
	Color3.fromRGB(40, 110, 200),
	Color3.fromRGB(40, 150, 80),
	Color3.fromRGB(150, 60, 190),
	Color3.fromRGB(230, 150, 30),
}

--- Three flyers pinned over a NoticeBoard's cork at slight random tilts.
function Clutter.flyers(parent: Instance, board: Model)
	local cf = board:GetPivot()
	for _, spot in { V(-1.7, 4.5, 0), V(0.9, 6.3, 0), V(2.6, 4.7, 0) } do
		local at = cf * CF(spot.X, spot.Y, -0.37) * CFrame.Angles(0, 0, math.rad(RNG:NextNumber(-8, 8)))
		small(Kit.trim(parent, "Flyer", V(0.95, 1.25, 0.02), at, PAPER, M.SmoothPlastic))
		small(Kit.trim(parent, "FlyerHeader", V(0.95, 0.3, 0.01), at * CF(0, 0.47, -0.015), pick(FLYER_INK), M.SmoothPlastic))
	end
end

--- A sheet of printer paper taped to a corridor wall at eye height.
local function paperSign(parent: Instance, wallPos: Vector3, out: Vector3, text: string)
	local p = wallPos + out * (Layout.WALL_T / 2 + 0.05)
	local cf = CFrame.lookAt(p, p + out) * CFrame.Angles(0, 0, math.rad(RNG:NextNumber(-4, 4)))
	local sheet = small(Kit.trim(parent, "PaperSign", V(1.0, 1.3, 0.02), cf, PAPER, M.SmoothPlastic))
	Kit.label(sheet, Enum.NormalId.Front, text, Color3.fromRGB(30, 30, 40), nil, Enum.Font.PermanentMarker)
	for _, sx in { -0.4, 0.4 } do
		small(Kit.trim(parent, "Tape", V(0.32, 0.12, 0.01), cf * CF(sx, 0.62, -0.015) * CFrame.Angles(0, 0, math.rad(sx * 90)), Color3.fromRGB(226, 222, 200), M.SmoothPlastic))
	end
end

--- Taped arrow and Wi-Fi signs near the corridor's cross-hall junctions.
function Clutter.halls(root: Instance, level: number)
	local folder = Instance.new("Folder")
	folder.Name = "Clutter_" .. level
	folder.Parent = root
	local y = Layout.floorY(level)
	for _, d in LifeSafety.corridorDoors(level) do
		-- east is the viewer's right on the north wall, left on the south wall
		local east = if d.out.Z < 0 then ">>" else "<<"
		local west = if d.out.Z < 0 then "<<" else ">>"
		local k = (d.index + level) % 4
		if k == 0 then
			paperSign(folder, V(d.x + 21.3, y + 6.5, d.wallZ), d.out, "STAIRS " .. east)
		elseif k == 1 then
			paperSign(folder, V(d.x - 20.6, y + 6.5, d.wallZ), d.out, "WiFi\nVesperHacks_5G\npw: hunter2")
		elseif k == 2 then
			paperSign(folder, V(d.x + 21.3, y + 6.5, d.wallZ), d.out, west .. " ELEVATORS")
		else
			paperSign(folder, V(d.x - 20.6, y + 6.5, d.wallZ), d.out, "FREE PIZZA\nFLOOR 2")
		end
	end
end

return Clutter
