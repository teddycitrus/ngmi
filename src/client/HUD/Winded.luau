--!strict
--------------------------------------------------------------------------------
-- HUD/Winded.luau
-- Out of breath: as sprint energy runs low the edges of the screen darken and
-- the picture goes a little soft and grey, swelling with each panting breath.
-- Deliberately milder than the red heartbeat, which is kept for an NGMI
-- closing in. Reads the Energy attribute StaminaController publishes (0 to 1).
-- ScreenFX steps it from its RenderStepped connection.
--------------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")

local player = Players.LocalPlayer

local Winded = {}

local LOW_ENERGY = 0.35 -- below this fraction of the bar the effect starts
local EDGE_THICKNESS = 0.38 -- fraction of the screen each dark edge covers
local EDGE_MAX = 0.5 -- edge opacity at an empty bar, before the breath swell
local BLUR_MAX = 3.5 -- BlurEffect.Size at an empty bar
local GREY_MAX = 0.22 -- saturation taken away at an empty bar
local DIM_MAX = 0.05 -- brightness taken away at an empty bar
local BREATH_RATE = 1.25 -- pants per second at an empty bar
local BREATH_SWELL = 0.3 -- how much each breath adds, as a share of intensity
local EASE_IN, EASE_OUT = 2.5, 1.2 -- per second; clears slower than it lands

local gui = Instance.new("ScreenGui")
gui.Name = "Winded"
gui.DisplayOrder = 54
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

-- Four edge bands fading to clear toward the middle (no image asset needed).
local gradients: { UIGradient } = {}
local t = EDGE_THICKNESS
for _, e in
	{
		{ UDim2.new(1, 0, t, 0), UDim2.fromScale(0, 0), 90 },
		{ UDim2.new(1, 0, t, 0), UDim2.new(0, 0, 1 - t, 0), 270 },
		{ UDim2.new(t, 0, 1, 0), UDim2.fromScale(0, 0), 0 },
		{ UDim2.new(t, 0, 1, 0), UDim2.new(1 - t, 0, 0, 0), 180 },
	}
do
	local band = Instance.new("Frame")
	band.Size = e[1]
	band.Position = e[2]
	band.BackgroundColor3 = Color3.fromRGB(6, 6, 10)
	band.BorderSizePixel = 0
	band.Active = false
	band.Parent = gui
	local grad = Instance.new("UIGradient")
	grad.Rotation = e[3]
	grad.Parent = band
	table.insert(gradients, grad)
end

local blur = Instance.new("BlurEffect")
blur.Name = "WindedBlur"
blur.Size = 0
blur.Enabled = false
blur.Parent = Lighting

local grade = Instance.new("ColorCorrectionEffect")
grade.Name = "WindedGrade"
grade.Enabled = false
grade.Parent = Lighting

local intensity = 0
local breath = 0
local shownAlpha = -1

local function apply(i: number)
	local on = i > 0.005
	if gui.Enabled ~= on then
		gui.Enabled = on
		blur.Enabled = on
		grade.Enabled = on
	end
	if not on then
		return
	end
	-- the breath: a quick in, a slower out
	local swell = 0.5 - 0.5 * math.cos(breath * math.pi * 2)
	local level = math.clamp(i * (1 - BREATH_SWELL) + i * BREATH_SWELL * swell, 0, 1)
	local alpha = 1 - EDGE_MAX * level
	if math.abs(alpha - shownAlpha) >= 0.01 then
		shownAlpha = alpha
		local seq = NumberSequence.new({
			NumberSequenceKeypoint.new(0, alpha),
			NumberSequenceKeypoint.new(1, 1),
		})
		for _, g in gradients do
			g.Transparency = seq
		end
	end
	blur.Size = BLUR_MAX * level
	grade.Saturation = -GREY_MAX * i
	grade.Brightness = -DIM_MAX * i
end

--- `active` is false outside gameplay or while dead; the effect clears.
function Winded.step(dt: number, active: boolean)
	local target = 0
	if active then
		local energy = player:GetAttribute("Energy")
		if typeof(energy) == "number" then
			target = math.clamp((LOW_ENERGY - energy) / LOW_ENERGY, 0, 1)
		end
	end
	local rate = if target > intensity then EASE_IN else EASE_OUT
	intensity += (target - intensity) * math.clamp(dt * rate, 0, 1)
	if intensity < 0.005 and target == 0 then
		intensity = 0
		breath = 0
	else
		breath += dt * BREATH_RATE * (0.55 + 0.45 * intensity)
	end
	apply(intensity)
end

return Winded
