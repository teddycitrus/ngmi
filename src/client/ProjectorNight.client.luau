--!strict
--------------------------------------------------------------------------------
-- ProjectorNight.client.luau
-- The auditorium projector after the keynote. The building loses power at
-- midnight, but the screen keeps glowing Nimbus blue:
--
--   Hour 0 to 4   "nimbus is still running."
--   Crunch (5 AM, the demo room opens)   "demos at 6:00. i finished yours."
--
-- Outside the night it goes back to the welcome slide. Client only: the label
-- is the one Venue/Auditorium builds, so this only changes what each player
-- sees, the same way the keynote slides do.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NIGHT2 = 3 -- GameConfig.Phase.NIGHT2
local WELCOME = "VesperHacks 2026\nWelcome, hackers."
local PAPER = Color3.fromRGB(235, 238, 245)
local INK = Color3.fromRGB(30, 32, 40)
local NIMBUS_BG = Color3.fromRGB(8, 18, 56)
local NIMBUS_INK = Color3.fromRGB(120, 170, 255)

local night = ReplicatedStorage:WaitForChild("Night")
local phase = ReplicatedStorage:WaitForChild("CurrentPhase") :: IntValue

local function label(): TextLabel?
	local screen = workspace:FindFirstChild("ProjectorScreen", true)
	return if screen then screen:FindFirstChildWhichIsA("TextLabel", true) else nil
end

local function show(text: string, bg: Color3, ink: Color3, font: Enum.Font, glowing: boolean)
	local l = label()
	if l then
		-- self-lit at night, so it still glows with the power out
		local gui = l:FindFirstAncestorWhichIsA("SurfaceGui")
		if gui then
			local screen = gui.Parent
			if screen then
				-- Lighting/Blackout leaves a KeepsGlow screen alone
				screen:SetAttribute("KeepsGlow", if glowing then true else nil)
				-- and it throws a faint blue wash over the empty seats
				local wash = screen:FindFirstChild("NimbusWash") :: SurfaceLight?
				if glowing and not wash then
					local light = Instance.new("SurfaceLight")
					light.Name = "NimbusWash"
					light.Face = gui.Face
					light.Color = NIMBUS_INK
					light.Brightness = 0.7
					light.Range = 22
					light.Angle = 80
					light.Shadows = false
					light.Parent = screen
				elseif not glowing and wash then
					wash:Destroy()
				end
			end
			gui.LightInfluence = if glowing then 0 else 1
		end
		l.Text = text
		l.BackgroundColor3 = bg
		l.TextColor3 = ink
		l.Font = font
	end
end

local lastKey = ""

local function refresh()
	local hour = night:GetAttribute("Hour")
	local key: string
	if phase.Value ~= NIGHT2 or typeof(hour) ~= "number" or hour < 0 then
		key = "day"
	elseif night:GetAttribute("Crunch") == true then
		key = "crunch"
	else
		key = "dark"
	end
	if key == lastKey then
		return
	end
	-- before midnight the keynote owns the screen; only reset it once a night ends
	if key == "day" then
		if lastKey == "dark" or lastKey == "crunch" then
			show(WELCOME, PAPER, INK, Enum.Font.GothamBold, false)
		end
	elseif key == "dark" then
		show("nimbus is still running.", NIMBUS_BG, NIMBUS_INK, Enum.Font.Code, true)
	else
		show("demos at 6:00.\ni finished yours.", NIMBUS_BG, NIMBUS_INK, Enum.Font.Code, true)
	end
	lastKey = key
end

night:GetAttributeChangedSignal("Hour"):Connect(refresh)
night:GetAttributeChangedSignal("Crunch"):Connect(refresh)
phase.Changed:Connect(refresh)
refresh()
