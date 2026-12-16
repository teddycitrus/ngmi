--!strict
--------------------------------------------------------------------------------
-- Cutscene/Endings.luau
-- The three endings of a night, fired by the server's EndingTrigger remote:
--
--   won   the project shipped and the player was in the demo room
--   true  won, and the Nimbus racks were shut down this run: the same morning,
--         with the Nimbus shutdown before the credits
--   lost  no demo, or the player turned
--
-- Every ending frees the cursor the moment it starts and keeps it free until
-- the phase leaves the results (gameplay is LockFirstPerson, so a screen that
-- forgets this cannot be clicked). When the scene has finished, or a skip
-- vote ended it, the overlay drops to a plain backdrop under the results
-- screen and the LocalPlayer attribute EndingDone is set for it.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local CursorManager = require(Shared:WaitForChild("CursorManager"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local Captions = require(script.Parent:WaitForChild("Captions"))
local Common = require(script.Parent:WaitForChild("Common"))
local NightClock = require(script.Parent.Parent:WaitForChild("HUD"):WaitForChild("NightClock"))
local SkipVote = require(script.Parent:WaitForChild("SkipVote"))

export type Kind = "won" | "true" | "lost"

local SKIP_ID = "ending"
local RESULTS_PHASE = 4 -- GameConfig.Phase.DAY3
local BACKDROP_ORDER = 5 -- the finished ending sits under the results screen
local PENCILS_DOWN = "Time. Pencils down. Let's see what you made."

local RACKS = {
	"nimbus-rack-01",
	"nimbus-rack-02",
	"nimbus-rack-03",
	"nimbus-rack-04",
	"nimbus-rack-05",
	"nimbus-rack-06",
}

local Endings = {}

type Scene = {
	gui: ScreenGui,
	bg: Frame,
	alive: boolean, -- false once the scene is finished or skipped
	voice: Sound?,
}

local player = Players.LocalPlayer
local closeCurrent: (() -> ())? = nil

--------------------------------------------------------------------------------
-- Scenes. Each runs in its own thread, which a skip cancels.
--------------------------------------------------------------------------------

local function say(scene: Scene, caption: string, speaker: string)
	scene.voice = AudioPlayer.voice(caption, speaker)
	Common.showText(
		scene.gui,
		caption,
		20,
		UITheme.Color.Text,
		0.86,
		Common.lineSeconds(scene.voice, caption) + 0.4,
		UITheme.Font.Display
	)
end

local function sceneLost(scene: Scene)
	local bg = scene.bg
	local camera = workspace.CurrentCamera
	-- a slow constriction: the frame closes in on a player who did not make it
	camera.FieldOfView = Common.DEFAULT_FOV
	Common.fovPull(52, 10)

	task.wait(0.6)
	-- sunrise
	bg.BackgroundColor3 = Color3.fromRGB(255, 240, 200)
	Common.fade(bg, 0, 0.3)
	task.wait(0.4)
	Common.fade(bg, 1, 1)
	task.wait(1)

	for _ = 1, 8 do
		bg.BackgroundTransparency = 0.3
		bg.BackgroundColor3 = Color3.fromRGB(math.random(100, 255), math.random(0, 50), math.random(100, 255))
		task.wait(0.08)
		bg.BackgroundTransparency = 1
		task.wait(math.random() * 0.25 + 0.08)
	end

	bg.BackgroundColor3 = Color3.fromRGB(20, 0, 30)
	Common.fade(bg, 0, 1)
	task.wait(0.5)

	-- the hour it ended: a wipe at 2:47 says so, not "6 AM"
	local night = ReplicatedStorage:FindFirstChild("Night")
	local clock = night and night:GetAttribute("Clock")
	local when = if typeof(clock) == "number" then NightClock.format(clock) else "6:00 AM"
	Common.showText(bg, when, 32, Color3.fromRGB(200, 200, 200), 0.3, 2.4)
	task.wait(0.4)
	local why = if player:GetAttribute("Turned") == true
		then "You never got back up."
		else "The demo started without you."
	Common.showText(bg, why, 26, Color3.fromRGB(255, 100, 100), 0.42, 2.6)
	task.wait(0.8)

	local ngmi = Common.text(bg, "You are NGMI now.", 56, Color3.fromRGB(255, 0, 0), 0.55)
	ngmi.TextStrokeTransparency = 0.5
	ngmi.TextStrokeColor3 = Color3.fromRGB(100, 0, 0)
	TweenService:Create(ngmi, TweenInfo.new(2, Enum.EasingStyle.Quad), { TextTransparency = 0 }):Play()
	task.wait(4.5)
end

--- The racks go offline one by one, the screen goes dark, one line.
local function nimbusShutdown(scene: Scene)
	local bg = scene.bg
	bg.BackgroundColor3 = Color3.new(0, 0, 0)
	Common.fade(bg, 0, 0.8)

	local rows: { TextLabel } = {}
	for i, name in RACKS do
		local row =
			Common.text(bg, name .. "   ONLINE", 18, Color3.fromRGB(120, 230, 160), 0.24 + i * 0.055, UITheme.Font.Mono)
		row.TextTransparency = 0
		table.insert(rows, row)
	end
	task.wait(0.9)
	for i, row in rows do
		row.Text = RACKS[i] .. "   OFFLINE"
		row.TextColor3 = Color3.fromRGB(90, 90, 96)
		AudioPlayer.play("sfx_breaker_trip", { volume = 0.5 })
		task.wait(0.32)
	end
	task.wait(0.5)
	for _, row in rows do
		TweenService:Create(row, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
	end
	task.wait(0.9)
	for _, row in rows do
		row:Destroy()
	end
	Common.showText(
		bg,
		"NimbusCloud went dark at 6:02 AM. Nobody said the words.",
		24,
		UITheme.Color.Text,
		0.44,
		4,
		UITheme.Font.Display
	)
	task.wait(0.6)
end

local CONFETTI = {
	Color3.fromRGB(255, 214, 92),
	Color3.fromRGB(120, 230, 160),
	Color3.fromRGB(110, 190, 255),
	Color3.fromRGB(255, 120, 150),
}

local function confetti(scene: Scene)
	for _ = 1, 30 do
		if not scene.alive then
			return
		end
		local piece = Instance.new("Frame")
		piece.Size = UDim2.fromOffset(10, 16)
		piece.Position = UDim2.fromScale(math.random() * 0.9 + 0.05, -0.05)
		piece.BackgroundColor3 = CONFETTI[math.random(#CONFETTI)]
		piece.BorderSizePixel = 0
		piece.Rotation = math.random(-30, 30)
		piece.Parent = scene.bg
		local fall = math.random(2, 4)
		TweenService:Create(piece, TweenInfo.new(fall, Enum.EasingStyle.Linear), {
			Position = UDim2.fromScale(piece.Position.X.Scale, 1.1),
			Rotation = piece.Rotation + math.random(-180, 180),
		}):Play()
		task.delay(fall + 0.2, function()
			piece:Destroy()
		end)
		task.wait(0.12)
	end
end

local function sceneWon(scene: Scene, nimbus: boolean)
	local bg = scene.bg
	local camera = workspace.CurrentCamera
	-- the opposite gesture to the lost ending: the lens opens into the morning
	camera.FieldOfView = 58
	Common.fovPull(78, 10)

	bg.BackgroundColor3 = Color3.fromRGB(255, 220, 150)
	bg.BackgroundTransparency = 0
	task.wait(0.4)
	task.spawn(say, scene, PENCILS_DOWN, "sarah")
	Common.fade(bg, 1, 2.2)

	Common.showText(
		scene.gui,
		"The remaining NGMIs dissolve into lines of code...",
		20,
		Color3.fromRGB(100, 255, 150),
		0.06,
		3,
		UITheme.Font.Display
	)
	task.wait(0.6)

	if nimbus then
		nimbusShutdown(scene)
	else
		bg.BackgroundColor3 = Color3.new(0, 0, 0)
		Common.fade(bg, 0, 1)
		task.wait(0.4)
	end

	bg.BackgroundColor3 = Color3.fromRGB(10, 10, 20)
	task.spawn(confetti, scene)

	local prize = Common.text(bg, "$10,000 GRAND PRIZE", 42, Color3.fromRGB(255, 226, 130), 0.22)
	TweenService:Create(prize, TweenInfo.new(1.2, Enum.EasingStyle.Quad), { TextTransparency = 0 }):Play()
	task.wait(1.8)

	Common.showText(bg, "YOU SHIPPED.", 36, Color3.fromRGB(100, 255, 200), 0.45, 1.8)
	Common.showText(bg, "YOU SURVIVED.", 36, Color3.fromRGB(100, 200, 255), 0.53, 1.8)
	Common.showText(bg, "YOU WON.", 42, Color3.fromRGB(255, 255, 100), 0.63, 2.6)
	TweenService:Create(prize, TweenInfo.new(0.7), { TextTransparency = 1 }):Play()
	task.wait(0.9)

	local credits = Instance.new("TextLabel")
	credits.Size = UDim2.fromScale(0.6, 0.3)
	credits.Position = UDim2.fromScale(0.2, 1.05)
	credits.BackgroundTransparency = 1
	credits.Text = table.concat({
		"NOT GONNA MAKE IT",
		"",
		"A game by teddycitrus",
		"",
		"Thank you for playing.",
	}, "\n")
	credits.TextSize = 20
	credits.FontFace = UITheme.Font.Display
	credits.TextColor3 = Color3.fromRGB(200, 200, 220)
	credits.Parent = bg
	TweenService:Create(credits, TweenInfo.new(7, Enum.EasingStyle.Linear), {
		Position = UDim2.fromScale(0.2, -0.32),
	}):Play()
	task.wait(6.6)
end

--------------------------------------------------------------------------------
-- Running an ending
--------------------------------------------------------------------------------

function Endings.play(requested: Kind)
	-- a turned player did not make it, whatever the team did
	local kind: Kind = if player:GetAttribute("Turned") == true then "lost" else requested
	if closeCurrent then
		closeCurrent() -- a second ending replaces the first
	end
	player:SetAttribute("EndingDone", false)
	Captions.clear()
	Common.disableControls()
	workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable

	local gui, bg = Common.overlay(if kind == "lost" then "BadEnding" else "TrueEnding")
	local scene: Scene = { gui = gui, bg = bg, alive = true }
	CursorManager.push()

	local thread: thread? = nil
	local closeVote: (() -> ())? = nil
	local finished, closed = false, false

	local function close()
		if closed then
			return
		end
		closed = true
		scene.alive = false
		if closeCurrent == close then
			closeCurrent = nil
		end
		if closeVote then
			closeVote()
		end
		if thread and thread ~= coroutine.running() then
			pcall(task.cancel, thread)
		end
		if scene.voice then
			scene.voice:Stop()
		end
		gui:Destroy()
		CursorManager.pop()
		Common.resetLens()
		Common.restoreCamera()
		Common.enableControls()
		player:SetAttribute("EndingDone", nil)
	end
	closeCurrent = close

	--- The scene is over (played out, skipped or failed): leave a plain
	--- backdrop with a way out, hand the camera back and tell the results
	--- screen. The cursor stays free until close().
	local function finish()
		if finished or closed then
			return
		end
		finished = true
		scene.alive = false
		if closeVote then
			closeVote()
			closeVote = nil
		end
		if thread and thread ~= coroutine.running() then
			pcall(task.cancel, thread)
		end
		if scene.voice then
			scene.voice:Stop()
		end
		for _, child in gui:GetChildren() do
			if child ~= bg then
				child:Destroy()
			end
		end
		bg:ClearAllChildren()
		bg.BackgroundColor3 = if kind == "lost" then Color3.fromRGB(20, 0, 30) else Color3.fromRGB(10, 10, 20)
		bg.BackgroundTransparency = 0
		gui.DisplayOrder = BACKDROP_ORDER

		local headline = Common.text(
			bg,
			if kind == "lost" then "GAME OVER" else "YOU WON",
			28,
			UITheme.Color.Dim,
			0.4,
			UITheme.Font.Mono
		)
		headline.TextTransparency = 0
		local lobby = UITheme.button(bg, "Return to Lobby", 44)
		lobby.AnchorPoint = Vector2.new(0.5, 0)
		lobby.Position = UDim2.fromScale(0.5, 0.82)
		lobby.Size = UDim2.fromOffset(220, 44)
		lobby.TextSize = 18
		lobby.Activated:Connect(function()
			close()
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local remote = remotes and remotes:FindFirstChild("GameStateChanged")
			if remote and remote:IsA("RemoteEvent") then
				remote:FireServer({ requestLobby = true })
			end
		end)

		Common.resetLens()
		Common.restoreCamera()
		player:SetAttribute("EndingDone", true)
	end

	closeVote = SkipVote.open(SKIP_ID, gui, finish)
	thread = task.spawn(function()
		local ok, err = pcall(function()
			if kind == "lost" then
				sceneLost(scene)
			else
				sceneWon(scene, kind == "true")
			end
		end)
		if not ok then
			warn("[Endings] scene failed: " .. tostring(err))
		end
		finish()
	end)
end

--- Close the ending screen when the phase leaves the results.
function Endings.onPhase(phase: number)
	if phase ~= RESULTS_PHASE and closeCurrent then
		closeCurrent()
	end
end

return Endings
