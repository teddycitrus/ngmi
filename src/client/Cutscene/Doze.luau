--!strict
--------------------------------------------------------------------------------
-- Cutscene/Doze.luau
-- 11:54 PM. The player nods off: the eyes droop, fight it once, and shut.
-- Controls go while the lids close, and the screen stays black until the
-- cold open (Cutscene/ColdOpen) wakes them at their desk at 11:58. The server
-- moves every player to their desk while the screen is black
-- (Night/DirectorEvening).
--
--   Doze.play()     -- yields about 2.6 s, until the lids are shut
--   Doze.release()  -- the cold open has the screen: drop the black cover
--------------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")

local Common = require(script.Parent:WaitForChild("Common"))
local Lids = require(script.Parent:WaitForChild("Lids"))

local HOLD_LIMIT = 20 -- give control back even if the cold open never comes

local Doze = {}

local gui: ScreenGui? = nil
local blur: BlurEffect? = nil
local generation = 0

function Doze.isDozing(): boolean
	return gui ~= nil
end

function Doze.release()
	generation += 1
	local g, b = gui, blur
	gui, blur = nil, nil
	-- a frame later, so the cold open's own black is up first
	task.delay(0.15, function()
		if g then
			g:Destroy()
		end
		if b then
			b:Destroy()
		end
	end)
end

function Doze.play()
	if gui then
		return
	end
	generation += 1
	local mine = generation
	local g = Common.overlay("Doze", 590)
	gui = g
	local b = Instance.new("BlurEffect")
	b.Name = "DozeBlur"
	b.Size = 0
	b.Parent = Lighting
	blur = b
	local lids = Lids.new(g)
	lids.set(0, 0)

	TweenService:Create(b, TweenInfo.new(2.4, Enum.EasingStyle.Quad), { Size = 18 }):Play()
	lids.set(0.55, 0.9)
	task.wait(0.95)
	lids.set(0.2, 0.25) -- fights it
	task.wait(0.4)
	Common.disableControls()
	lids.set(1, 1.1)
	task.wait(1.2)

	-- Safety: never leave a player blind and frozen.
	task.delay(HOLD_LIMIT, function()
		if generation == mine and gui then
			Doze.release()
			Common.enableControls()
		end
	end)
end

return Doze
