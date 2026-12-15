--!strict
--------------------------------------------------------------------------------
-- Cutscene/Lids.luau
-- Eyelids: two black bars that close from the top and bottom of the screen.
--
--   local lids = Lids.new(gui)
--   lids.set(1, 0)      -- shut, at once
--   lids.blinkOpen()    -- crack open, blink twice, open (about 2.1 s, yields)
--------------------------------------------------------------------------------

local TweenService = game:GetService("TweenService")

export type Lids = {
	set: (closed: number, seconds: number) -> (),
	blinkOpen: () -> (),
}

local Lids = {}

function Lids.new(gui: ScreenGui): Lids
	local function bar(anchorY: number): Frame
		local f = Instance.new("Frame")
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0, anchorY)
		f.Position = UDim2.fromScale(0, anchorY)
		f.Size = UDim2.fromScale(1, 0)
		f.ZIndex = 5
		f.Parent = gui
		return f
	end
	local top, bottom = bar(0), bar(1)

	--- `closed` 0 (open) to 1 (shut). The bars overlap slightly when shut.
	local function set(closed: number, seconds: number)
		local goal = { Size = UDim2.fromScale(1, 0.51 * closed) }
		if seconds <= 0 then
			top.Size, bottom.Size = goal.Size, goal.Size
			return
		end
		local info = TweenInfo.new(seconds, Enum.EasingStyle.Sine)
		TweenService:Create(top, info, goal):Play()
		TweenService:Create(bottom, info, goal):Play()
	end

	local function blinkOpen()
		set(0.5, 0.5)
		task.wait(0.55)
		set(0.85, 0.16)
		task.wait(0.18)
		set(0.35, 0.22)
		task.wait(0.5)
		set(0.8, 0.15)
		task.wait(0.16)
		set(0, 0.4)
		task.wait(0.45)
	end

	return { set = set, blinkOpen = blinkOpen }
end

return Lids
