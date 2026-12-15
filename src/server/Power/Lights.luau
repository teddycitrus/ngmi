--!strict
--------------------------------------------------------------------------------
-- Power/Lights.luau
-- The power states of PowerManager's ceiling lights: off, backup (a dim cold
-- trickle), floor (the limping partial grid) and full (the fixture as built).
--------------------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")

local Flicker = require(script.Parent:WaitForChild("Flicker"))

type LightState = Flicker.LightState

local Lights = {}

local OFF_COLOR = Color3.fromRGB(40, 42, 46)
local BACKUP_COLOR = Color3.fromRGB(120, 135, 160)

--- Put one light in a power state: "off", "backup", "floor" or "full".
function Lights.set(ls: LightState, mode: string)
	if mode == "off" then
		if ls.light then
			ls.light.Enabled = false
		end
		ls.part.Material = Enum.Material.SmoothPlastic
		ls.part.Color = OFF_COLOR
		ls.level = 0
		ls.on = false
		return
	end
	local level = if mode == "backup" then 0.35 elseif mode == "floor" then 0.6 else 1
	if ls.light then
		ls.light.Enabled = true
		ls.light.Brightness = ls.brightness * level
	end
	ls.part.Material = if mode == "full" then ls.material else Enum.Material.Neon
	ls.part.Color = if mode == "backup" then BACKUP_COLOR else ls.color
	ls.level = level
	ls.on = true
end

--- Every ceiling light carrying `tag`, as built, with its floor index.
function Lights.gather(tag: string): { LightState }
	local lights: { LightState } = {}
	for _, p in CollectionService:GetTagged(tag) do
		if p:IsA("BasePart") then
			local pl = p:FindFirstChildOfClass("PointLight")
			table.insert(lights, {
				part = p,
				light = pl,
				brightness = pl and pl.Brightness or 1,
				level = 1,
				color = p.Color,
				material = p.Material,
				floor = math.clamp(math.floor(p.Position.Y / 18), 0, 2),
				on = true,
			})
		end
	end
	return lights
end

--- The limping grid: a scattered `fraction` of one floor's lights on at
--- "floor" level, the rest dark.
function Lights.partial(lights: { LightState }, floor: number, fraction: number)
	local floorLights: { LightState } = {}
	for _, ls in lights do
		if ls.floor == floor then
			table.insert(floorLights, ls)
		end
	end
	for i = #floorLights, 2, -1 do
		local j = math.random(1, i)
		floorLights[i], floorLights[j] = floorLights[j], floorLights[i]
	end
	local litCount = math.max(1, math.floor(#floorLights * fraction))
	for i, ls in floorLights do
		Lights.set(ls, if i <= litCount then "floor" else "off")
	end
end

--- Every light (or every light on `floor`) back to full.
function Lights.restore(lights: { LightState }, floor: number?)
	for _, ls in lights do
		if floor == nil or ls.floor == floor then
			Lights.set(ls, "full")
		end
	end
end

return Lights
