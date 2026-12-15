--!strict
--------------------------------------------------------------------------------
-- LifeSafety.luau
-- The code-required hardware a real university corridor is full of: exit
-- signs, fire alarm pull stations, horn/strobes, emergency twin-head lights,
-- smoke detectors, sprinkler heads and HVAC supply diffusers. Also the stair
-- doors' leaves (held open against the stairwell wall, with closers).
--
-- Night hooks: twin-head clones are tagged EmergencyLight with a NightColor
-- attribute (cold white) and Steady = true (the strobe leaves them alone);
-- exit sign faces are tagged ExitSign (see Decor.exitSign). VenueLights
-- switches their lights on for Night 2. By day every light added here is off.
--
-- Placement is fixed per layout; nothing here stands on the corridor floor.
-- Ceiling devices sit in the middle of a ceiling grid cell, never on a T-bar.
--------------------------------------------------------------------------------

local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Decor = require(script.Parent.Decor)

local V = Vector3.new
local M = Enum.Material
local TAGS = Kit.TAGS
local SHAFT = Layout.SHAFT
local WALL_T = Layout.WALL_T

local LifeSafety = {}

local WHITE = Color3.fromRGB(238, 238, 234)
local CHROME = Color3.fromRGB(200, 204, 210)
local FIRE_LEAF = Color3.fromRGB(140, 42, 38)
local STEEL = Color3.fromRGB(168, 172, 178)
local GLASS = Color3.fromRGB(190, 210, 225)
local COLD = Color3.fromRGB(220, 230, 255)

-- The suspended ceiling's T-bars run on x, z = 2.5 (mod 4) (Shell.ceiling).
local GRID, GRID0 = 4, 2.5

--- Centre of the ceiling grid cell that contains `v`.
function LifeSafety.cell(v: number): number
	return math.floor((v - GRID0) / GRID) * GRID + GRID0 + GRID / 2
end
local cell = LifeSafety.cell

--- Small fixtures: no collisions, invisible to raycasts, no shadow.
local function small(p: BasePart): BasePart
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end
LifeSafety.small = small

--- A template's invisible Root is only needed to place it; drop it after.
local function settle(m: Model?): Model?
	if m then
		local root = m:FindFirstChild("Root")
		if root then
			root:Destroy()
		end
	end
	return m
end
LifeSafety.settle = settle

export type Door = { x: number, wallZ: number, out: Vector3, index: number }

--- Every room door that opens onto the central corridor on this level, in
--- Layout.cells order. `index` counts from 1, the same order Halls uses.
function LifeSafety.corridorDoors(level: number): { Door }
	local out: { Door } = {}
	for _, c in Layout.cells(level) do
		local onCorridor = (c.side == "south" and c.minZ < 20) or (c.side == "north" and c.maxZ > -20)
		if onCorridor then
			local wallZ = if c.side == "south" then c.minZ else c.maxZ
			for _, dx in c.doorXs do
				table.insert(out, { x = dx, wallZ = wallZ, out = V(0, 0, if c.side == "south" then -1 else 1), index = #out + 1 })
			end
		end
	end
	return out
end

--------------------------------------------------------------------------------
-- Ceiling
--------------------------------------------------------------------------------

--- A square louvred supply diffuser filling one ceiling grid cell.
function LifeSafety.diffuser(parent: Instance, x: number, ceilY: number, z: number)
	small(Kit.trim(parent, "Diffuser", V(3.8, 0.06, 3.8), V(x, ceilY - 0.04, z), WHITE, M.SmoothPlastic))
	small(Kit.trim(parent, "DiffuserLouvre", V(2.6, 0.05, 2.6), V(x, ceilY - 0.085, z), Color3.fromRGB(196, 196, 194), M.SmoothPlastic))
	small(Kit.trim(parent, "DiffuserCore", V(1.2, 0.05, 1.2), V(x, ceilY - 0.12, z), WHITE, M.SmoothPlastic))
end

function LifeSafety.smokeDetector(parent: Instance, x: number, ceilY: number, z: number)
	small(Kit.cylY(parent, "SmokeDetector", 0.2, 0.6, V(x, ceilY - 0.06, z), WHITE, M.SmoothPlastic))
end

local function sprinkler(parent: Instance, x: number, ceilY: number, z: number)
	small(Kit.cylY(parent, "Sprinkler", 0.22, 0.3, V(x, ceilY - 0.07, z), CHROME, M.Metal))
end

local function corridorCeiling(folder: Instance, level: number)
	local ceilY = Layout.floorY(level) + Layout.CEIL_H
	-- sprinklers in two staggered rows, about 20 apart
	local k = 0
	for x = -139.5, 121, 20 do
		k += 1
		sprinkler(folder, x, ceilY, if k % 2 == 0 then 8.5 else -7.5)
	end
	for x = -119.5, 121, 40 do
		LifeSafety.smokeDetector(folder, x, ceilY, 4.5)
	end
	-- diffusers replace a tile every 24, alternating sides of the troffer run
	k = 0
	for x = -131.5, 110, 24 do
		k += 1
		LifeSafety.diffuser(folder, x, ceilY, if k % 2 == 0 then -11.5 else 12.5)
	end
end

--------------------------------------------------------------------------------
-- Walls
--------------------------------------------------------------------------------

local function twinHead(folder: Instance, wallPos: Vector3, out: Vector3)
	local m = settle(Decor.onWall(folder, "TwinHead", wallPos, out))
	if m then
		m:SetAttribute("NightColor", COLD)
		m:SetAttribute("Steady", true)
		Kit.tag(m, TAGS.EMERGENCY_LIGHT)
	end
end

--- Nearest corridor door to world X `x`.
local function nearest(doors: { Door }, x: number): Door?
	local best: Door? = nil
	for _, d in doors do
		if not best or math.abs(d.x - x) < math.abs(best.x - x) then
			best = d
		end
	end
	return best
end

local function corridorWalls(folder: Instance, level: number)
	local y = Layout.floorY(level)
	local doors = LifeSafety.corridorDoors(level)
	-- horn/strobes beside every other door, about 50-60 apart
	for _, d in doors do
		if d.index % 2 == 1 then
			settle(Decor.onWall(folder, "HornStrobe", V(d.x - 6, y, d.wallZ), d.out))
		end
	end
	-- emergency twin-heads at the two halves' midpoints, high beside a door
	local used: { [Door]: boolean } = {}
	for _, tx in { -70, 56 } do
		local d = nearest(doors, tx)
		if d and not used[d] then
			used[d] = true
			twinHead(folder, V(d.x + 7, y, d.wallZ), d.out)
		end
	end
	-- double-faced exit signs hung over the corridor, readable both ways
	for _, x in { -50, 58 } do
		Decor.exitSignHanging(folder, V(x, y + 12.6, 0), V(1, 0, 0), y + Layout.CEIL_H)
	end
	-- signage screen by the elevator lobby
	settle(Decor.onWall(folder, "SignageTV", V(-149.4, y, 17), V(0, 0, -1)))
end

--------------------------------------------------------------------------------
-- Stair doors
--------------------------------------------------------------------------------

--- One fire-door leaf held open flat against the stairwell side of the
--- corridor wall, from z0 to z1 (hinge at z0), with a closer at the head.
local function stairLeaf(folder: Instance, y: number, z0: number, z1: number)
	local h = 10 - 0.15
	local w = math.abs(z1 - z0)
	local s = if z1 > z0 then 1 else -1
	local x = SHAFT.xMin + WALL_T / 2 + 0.13 + 0.14 -- clear of the chair rail
	local mid = (z0 + z1) / 2
	Kit.trim(folder, "DoorLeaf", V(0.16, h, w), V(x, y + h / 2, mid), FIRE_LEAF, M.Metal)
	Kit.trim(folder, "KickPlate", V(0.2, 0.8, w - 0.3), V(x, y + 0.5, mid), STEEL, M.Metal)
	Kit.trim(folder, "VisionPanel", V(0.2, 2.7, 0.45), V(x, y + h * 0.66, z1 - s * 0.6), GLASS, M.Glass, { transparency = 0.45 })
	Kit.trim(folder, "PushBar", V(0.22, 0.22, w * 0.72), V(x + 0.2, y + 3.4, mid), STEEL, M.Metal)
	-- surface closer on the leaf by the hinge, arm folded back to the frame
	small(Kit.trim(folder, "Closer", V(0.3, 0.35, 1.1), V(x + 0.23, y + h - 0.45, z0 + s * 0.75), Color3.fromRGB(150, 152, 156), M.Metal))
	small(Kit.trim(folder, "CloserArm", V(0.08, 0.08, 0.9), V(x + 0.23, y + h - 0.32, z0 - s * 0.2), Color3.fromRGB(110, 112, 116), M.Metal))
end

function LifeSafety.stairs(root: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "StairDoors"
	folder.Parent = root
	for level = 0, Layout.FLOORS - 1 do
		local y = Layout.floorY(level)
		-- the 6-wide opening (z -3..3) gets a pair of 3-wide leaves
		stairLeaf(folder, y, 3.6, 6.6)
		stairLeaf(folder, y, -3.6, -6.6)
		settle(Decor.onWall(folder, "PullStation", V(SHAFT.xMin, y, 4.4), V(-1, 0, 0)))
	end
end

--------------------------------------------------------------------------------
-- Main entrance
--------------------------------------------------------------------------------

function LifeSafety.entrance(root: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "EntranceSafety"
	folder.Parent = root
	local wallZ = -(Layout.FZ + WALL_T)
	-- over the storefront doors, on the header above the glass
	Decor.exitSign(folder, V(Layout.ENTRY_X, 12.3, wallZ), V(0, 0, 1))
	-- pull station on the pier east of the door bay
	settle(Decor.onWall(folder, "PullStation", V(59.6, 0, wallZ), V(0, 0, 1)))
	-- hanging exit sign in the cross hall that leads to the doors
	Decor.exitSignHanging(folder, V(Layout.ENTRY_X, 12.6, -30), V(0, 0, 1), Layout.CEIL_H)
end

--- Corridor ceiling devices, wall devices and hung exit signs for one level.
function LifeSafety.halls(root: Instance, level: number)
	local folder = Instance.new("Folder")
	folder.Name = "Safety_" .. level
	folder.Parent = root
	corridorCeiling(folder, level)
	corridorWalls(folder, level)
end

--- Ceiling services for one room: a supply diffuser and a smoke detector,
--- kept off the room's troffer positions (Builder.roomShell).
function LifeSafety.room(parent: Instance, c: Layout.Cell, level: number)
	local ceilY = Layout.floorY(level) + Layout.CEIL_H
	local cx, cz = (c.minX + c.maxX) / 2, (c.minZ + c.maxZ) / 2
	LifeSafety.diffuser(parent, cell(cx + 5.5), ceilY, cell(cz + 11))
	LifeSafety.smokeDetector(parent, cell(cx - 5.5), ceilY, cell(cz - 11))
end

return LifeSafety
