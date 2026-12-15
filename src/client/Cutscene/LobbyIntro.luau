--!strict
--------------------------------------------------------------------------------
-- Cutscene/LobbyIntro.luau
-- The lobby's "Watch the opening" reel (BindableEvent Shared.PlayIntro). The
-- opening ceremony needs the venue and a server-staged cast, which a lobby
-- does not have, so this is a short client-only reel over the lobby backdrop:
-- the title card, then Sarah's opening lines with captions. Any key, click or
-- tap skips it.
--
-- Other ScreenGuis are hidden while it plays and exactly those are restored.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local Common = require(script.Parent:WaitForChild("Common"))
local SkipVote = require(script.Parent:WaitForChild("SkipVote"))

-- Captions recorded in the "opening" voice group (tools/audio/manifests/vo.json)
local LINES = {
	"Welcome to VesperHacks! Forty-eight hours, one demo, no sleep.",
	"That is everything. Demos are Sunday. Now go build something. Good luck, hackers!",
}
local SKIP_GUARD = 0.35 -- ignore the press that opened the reel

local LobbyIntro = {}

local playing = false

function LobbyIntro.play()
	if playing then
		return
	end
	playing = true
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	local gui, bg = Common.overlay("LobbyIntro", 700)
	bg.BackgroundTransparency = 1
	local hidden: { ScreenGui } = {}
	for _, g in playerGui:GetChildren() do
		if g:IsA("ScreenGui") and g ~= gui and g.Enabled then
			g.Enabled = false
			table.insert(hidden, g)
		end
	end

	local function bar(anchorY: number): Frame
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0, anchorY)
		f.Position = UDim2.fromScale(0, anchorY)
		f.Size = UDim2.fromScale(1, 0)
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.BorderSizePixel = 0
		f.Parent = gui
		return f
	end
	local top, bottom = bar(0), bar(1)

	local title = Common.text(gui, "NOT GONNA MAKE IT", 54, UITheme.Color.Text, 0.4)
	UITheme.textShadow(title)
	local caption = UITheme.label(gui, { size = 24, font = UITheme.Font.Medium, alignX = Enum.TextXAlignment.Center })
	caption.AnchorPoint = Vector2.new(0.5, 1)
	caption.Position = UDim2.fromScale(0.5, 0.84)
	caption.Size = UDim2.new(0.76, 0, 0, 96)
	caption.TextWrapped = true
	caption.TextYAlignment = Enum.TextYAlignment.Bottom
	caption.TextTransparency = 1

	local hint = UITheme.label(gui, {
		text = if SkipVote.isTouch() then "Tap to skip" else "Press any key to skip",
		size = 14,
		color = UITheme.Color.Dim,
		alignX = Enum.TextXAlignment.Right,
	})
	hint.AnchorPoint = Vector2.new(1, 1)
	hint.Position = UDim2.new(1, -UITheme.Margin, 1, -UITheme.Margin)
	hint.Size = UDim2.fromOffset(240, 20)
	hint.ZIndex = 10

	local voice: Sound? = nil
	local thread: thread? = nil
	local skipConn: RBXScriptConnection? = nil
	local ended = false
	local function finish()
		if ended then
			return
		end
		ended = true
		if skipConn then
			skipConn:Disconnect()
		end
		if thread and thread ~= coroutine.running() then
			pcall(task.cancel, thread)
		end
		if voice then
			voice:Stop()
		end
		gui:Destroy()
		for _, g in hidden do
			if g.Parent then
				g.Enabled = true
			end
		end
		playing = false
	end

	local opened = os.clock()
	skipConn = UserInputService.InputBegan:Connect(function(input: InputObject)
		if os.clock() - opened < SKIP_GUARD then
			return
		end
		local t = input.UserInputType
		if
			t == Enum.UserInputType.Keyboard
			or t == Enum.UserInputType.MouseButton1
			or t == Enum.UserInputType.Touch
			or input.KeyCode == Enum.KeyCode.ButtonA
			or input.KeyCode == Enum.KeyCode.ButtonB
		then
			finish()
		end
	end)

	local function fadeText(label: TextLabel, transparency: number, seconds: number)
		TweenService:Create(label, TweenInfo.new(seconds, Enum.EasingStyle.Quad), { TextTransparency = transparency })
			:Play()
	end

	thread = task.spawn(function()
		local ok, err = pcall(function()
			local bars = { Size = UDim2.fromScale(1, 0.11) }
			TweenService:Create(top, TweenInfo.new(0.5), bars):Play()
			TweenService:Create(bottom, TweenInfo.new(0.5), bars):Play()
			TweenService:Create(bg, TweenInfo.new(0.6), { BackgroundTransparency = 0.45 }):Play()
			task.wait(0.6)

			fadeText(title, 0, 0.9)
			task.wait(2.6)
			fadeText(title, 1, 0.7)
			task.wait(0.8)

			for _, line in LINES do
				voice = AudioPlayer.voice(line, "sarah")
				caption.Text = line
				fadeText(caption, 0, 0.3)
				task.wait(Common.lineSeconds(voice, line) + 0.3)
				fadeText(caption, 1, 0.3)
				task.wait(0.45)
			end

			TweenService:Create(bg, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
			local open = { Size = UDim2.fromScale(1, 0) }
			TweenService:Create(top, TweenInfo.new(0.5), open):Play()
			TweenService:Create(bottom, TweenInfo.new(0.5), open):Play()
			task.wait(0.55)
		end)
		if not ok then
			warn("[LobbyIntro] " .. tostring(err))
		end
		finish()
	end)
end

return LobbyIntro
