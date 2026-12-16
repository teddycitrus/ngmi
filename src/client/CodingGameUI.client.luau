--!strict
--------------------------------------------------------------------------------
-- CodingGameUI.client.luau
-- The commit terminal on the client. TerminalManager owns the session (lines,
-- cursor, progress); this script shows it, checks each key against the line
-- right away so a typo beeps and locks without waiting for the server, and
-- sends what was typed in small batches (TerminalInput "keys", batch, seq).
-- The server echoes the last batch it handled; once it has handled them all,
-- its cursor is taken as the truth.
--
-- Typing happens in a TextBox, so the phone keyboard works. The panel does not
-- free the cursor or cover the screen: the typist can still look around.
-- Leaving: Esc or Tab, the close button on touch, or walking away.
--
-- The old Day 2 desk minigames are gone; a "start_coding" from an admin jump
-- to DAY2 is ignored here.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local View = require(script.Parent:WaitForChild("Terminal"):WaitForChild("View"))
local Captions = require(script.Parent:WaitForChild("Cutscene"):WaitForChild("Captions"))

local SessionRemote = Net.remote("TerminalSession")
local InputRemote = Net.remote("TerminalInput")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local FLUSH_SECONDS = 0.1
local MAX_BATCH = 24
local OPEN_GRACE = 0.25 -- the first moment after the box takes focus

type Session = {
	id: string,
	lines: { string },
	line: number,
	pos: number,
	work: number,
	need: number,
	role: string, -- "type" or "watch"
	partner: string?,
	lockUntil: number,
	graceUntil: number,
	heldKeys: { Enum.KeyCode }, -- keys down when typing began (the held E); ignored until let go
	seq: number,
	buffer: string,
	lastFlush: number,
	settingText: boolean,
	refocusAt: number,
	refocusCount: number,
	promptsWere: boolean,
	view: View.View,
	conns: { RBXScriptConnection },
}

local session: Session? = nil
local windowFocused = true

--------------------------------------------------------------------------------
-- Input mode and sounds
--------------------------------------------------------------------------------
local function isTouch(): boolean
	local ok, touch = pcall(function()
		return UserInputService.PreferredInput == Enum.PreferredInput.Touch
	end)
	if ok then
		return touch
	end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function reportTouch()
	InputRemote:FireServer("touch", isTouch())
end

local function playFirst(keys: { string }, opts: AudioPlayer.Opts?)
	for _, key in keys do
		if AudioPlayer.play(key, opts) then
			return
		end
	end
end

local function keySound()
	local pack = player:GetAttribute("KeyboardPack")
	local name = if typeof(pack) == "string" and string.match(pack, "^%w+$") then pack else "laptop"
	local opts = { volume = 0.55, speed = 0.94 + math.random() * 0.12 }
	if AudioPlayer.playAny("sfx_key_" .. name .. "_", opts) or AudioPlayer.playAny("sfx_key_laptop_", opts) then
		return
	end
	-- Until the packs are uploaded: the existing key click, quieter and higher.
	AudioPlayer.playAny("sfx_key_enter_", { volume = 0.22, speed = 1.25 + math.random() * 0.2 })
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------
local function commitText(): string
	local folder = ReplicatedStorage:FindFirstChild("Night")
	local done = folder and folder:GetAttribute("Commits")
	local needed = folder and folder:GetAttribute("CommitsNeeded")
	if typeof(done) ~= "number" then
		return "part"
	end
	local target = if typeof(needed) == "number" and needed > 0 then needed else NightConfig.Project.commits
	return string.format("part %d/%d", math.min(done + 1, target), target)
end

local function typedPrefix(s: Session): string
	return string.sub(s.lines[s.line] or "", 1, s.pos)
end

local function setBoxText(s: Session, text: string)
	local box = s.view.box
	if box.Text ~= text then
		s.settingText = true
		box.Text = text
		box.CursorPosition = #text + 1
		s.settingText = false
	end
end

local function render(s: Session)
	local view = s.view
	view.setLine(s.lines[s.line] or "", s.pos, s.lines[s.line + 1])
	view.setProgress(if s.need > 0 then s.work / s.need else 0)
	local partner = s.partner
	local right = ""
	if partner then
		right = if s.role == "type" then "pairing with " .. partner else partner .. " is typing"
	end
	view.setHeader(commitText(), right)
	if s.role == "watch" then
		view.setHint("Watching. Walk away to leave.")
	elseif isTouch() then
		view.setHint("")
	else
		view.setHint("Esc or Tab to leave")
	end
end

--------------------------------------------------------------------------------
-- Session lifecycle
--------------------------------------------------------------------------------
local function teardown()
	local s = session
	if not s then
		return
	end
	session = nil
	for _, conn in s.conns do
		conn:Disconnect()
	end
	s.view.destroy()
	if s.promptsWere then
		ProximityPromptService.Enabled = true
	end
end

local function leaveSession()
	if session then
		InputRemote:FireServer("leave")
		teardown()
	end
end

local function focus(s: Session)
	if s.role ~= "type" then
		return
	end
	task.defer(function()
		if session == s and s.role == "type" and not s.view.box:IsFocused() then
			s.view.box:CaptureFocus()
		end
	end)
end

local function startLock(s: Session, seconds: number)
	s.lockUntil = os.clock() + seconds
	s.view.setLocked(true)
	task.delay(seconds, function()
		if session == s and os.clock() >= s.lockUntil - 0.02 then
			s.view.setLocked(false)
		end
	end)
end

local function flush(s: Session)
	if s.buffer == "" then
		return
	end
	local batch = string.sub(s.buffer, 1, MAX_BATCH)
	s.buffer = string.sub(s.buffer, MAX_BATCH + 1)
	s.seq += 1
	s.lastFlush = os.clock()
	InputRemote:FireServer("keys", batch, s.seq)
end

local function straightQuotes(text: string): string
	text = string.gsub(text, "\u{201C}", '"')
	text = string.gsub(text, "\u{201D}", '"')
	text = string.gsub(text, "\u{2018}", "'")
	text = string.gsub(text, "\u{2019}", "'")
	return text
end

-- True while any key that was down when typing began is still held. Holding
-- E to open the computer would otherwise auto-repeat "e" into the box.
local function stillHeld(s: Session): boolean
	if #s.heldKeys == 0 then
		return false
	end
	for _, key in s.heldKeys do
		if UserInputService:IsKeyDown(key) then
			return true
		end
	end
	table.clear(s.heldKeys)
	return false
end

local function onTextChanged(s: Session)
	if s.settingText then
		return
	end
	-- Phone keyboards type curly quotes; the lines use straight ones.
	local text = straightQuotes(s.view.box.Text)
	if string.find(text, "\t", 1, true) then
		leaveSession()
		return
	end
	local line = s.lines[s.line] or ""
	local typed = string.sub(line, 1, s.pos)
	local now = os.clock()
	-- Deletions, edits in the middle, a locked input, the first moment after
	-- opening and the held prompt key repeating all just put the box back.
	if
		s.role ~= "type"
		or now < s.lockUntil
		or now < s.graceUntil
		or stillHeld(s)
		or #text <= #typed
		or string.sub(text, 1, #typed) ~= typed
	then
		setBoxText(s, typed)
		return
	end

	local madeTypo = false
	for i = #typed + 1, #text do
		local want = string.sub(line, s.pos + 1, s.pos + 1)
		if want == "" then
			break
		end
		local got = string.sub(text, i, i)
		s.buffer ..= got
		if string.lower(got) ~= string.lower(want) then
			madeTypo = true
			break
		end
		s.pos += 1
		keySound()
		if s.pos >= #line then
			s.line += 1
			s.pos = 0
			break
		end
	end

	if madeTypo then
		playFirst({ "sfx_typo_beep", "sfx_key_error" }, { volume = 0.9 })
		startLock(s, NightConfig.Project.typoLockSeconds)
		flush(s)
	end
	setBoxText(s, typedPrefix(s))
	render(s)
end

local function onFocusLost(s: Session, enterPressed: boolean, input: InputObject?)
	if session ~= s or s.role ~= "type" then
		return
	end
	if not enterPressed then
		if isTouch() or (input and input.KeyCode == Enum.KeyCode.Escape) then
			leaveSession()
			return
		end
		if not windowFocused then
			return -- picked up again when the window comes back
		end
	end
	-- Enter and stray clicks keep the terminal; a runaway loop does not.
	local now = os.clock()
	if now - s.refocusAt > 1 then
		s.refocusAt = now
		s.refocusCount = 0
	end
	s.refocusCount += 1
	if s.refocusCount > 8 then
		leaveSession()
		return
	end
	focus(s)
end

local function applyRole(s: Session)
	local box = s.view.box
	local typing = s.role == "type"
	box.TextEditable = typing
	box.Active = typing
	box.Selectable = typing
	s.seq = 0
	s.buffer = ""
	if typing then
		s.graceUntil = os.clock() + OPEN_GRACE
		s.heldKeys = {}
		for _, input in UserInputService:GetKeysPressed() do
			table.insert(s.heldKeys, input.KeyCode)
		end
		focus(s)
	elseif box:IsFocused() then
		box:ReleaseFocus()
	end
end

local function open(data: { [string]: any })
	teardown()
	if typeof(data.lines) ~= "table" or typeof(data.id) ~= "string" then
		return
	end
	local view = View.create(playerGui, isTouch())
	local s: Session = {
		id = data.id,
		lines = data.lines,
		line = tonumber(data.line) or 1,
		pos = tonumber(data.pos) or 0,
		work = tonumber(data.work) or 0,
		need = tonumber(data.need) or 1,
		role = if data.role == "watch" then "watch" else "type",
		partner = if typeof(data.partner) == "string" then data.partner else nil,
		lockUntil = 0,
		graceUntil = 0,
		heldKeys = {},
		seq = 0,
		buffer = "",
		lastFlush = 0,
		settingText = false,
		refocusAt = 0,
		refocusCount = 0,
		promptsWere = ProximityPromptService.Enabled,
		view = view,
		conns = {},
	}
	session = s
	-- No prompt should fire (or show) over the terminal while it is open.
	ProximityPromptService.Enabled = false

	local box = view.box
	table.insert(
		s.conns,
		box:GetPropertyChangedSignal("Text"):Connect(function()
			onTextChanged(s)
		end)
	)
	table.insert(
		s.conns,
		box.FocusLost:Connect(function(enterPressed: boolean, input: InputObject?)
			onFocusLost(s, enterPressed, input)
		end)
	)
	table.insert(s.conns, view.close.Activated:Connect(leaveSession))

	setBoxText(s, typedPrefix(s))
	applyRole(s)
	local lock = tonumber(data.lock) or 0
	if lock > 0.05 then
		startLock(s, lock)
	end
	render(s)
end

local function onSync(s: Session, data: { [string]: any })
	s.work = tonumber(data.work) or s.work
	s.need = tonumber(data.need) or s.need
	s.partner = if typeof(data.partner) == "string" then data.partner else nil
	local role = if data.role == "watch" then "watch" else "type"
	if role ~= s.role then
		s.role = role
		applyRole(s)
	end
	local lock = tonumber(data.lock) or 0
	if lock > 0.05 and os.clock() >= s.lockUntil then
		startLock(s, lock)
	end
	-- A watcher follows the server. The typist does once it has caught up.
	if s.role == "watch" or (data.ack == s.seq and s.buffer == "") then
		local line, pos = tonumber(data.line), tonumber(data.pos)
		if line and pos and (line ~= s.line or pos ~= s.pos) then
			s.line, s.pos = line, pos
			setBoxText(s, typedPrefix(s))
		end
	end
	render(s)
end

local CLOSE_TOAST: { [string]: { text: string, bad: boolean } } = {
	shipped = { text = "Part finished", bad = false },
	done = { text = "App finished", bad = false },
	power = { text = "Power lost", bad = true },
	frozen = { text = "Next part unlocks at midnight", bad = false },
}

-- Sarah explains the freeze once a night, the first time anyone hits it.
local FROZEN_LINE = "Nice work! That's all you can code for now. The next part unlocks at midnight."
local frozenSaid = false
task.spawn(function()
	local night = ReplicatedStorage:WaitForChild("Night", 120)
	if night then
		-- a new night starts the count at 0: Sarah may explain again
		night:GetAttributeChangedSignal("Commits"):Connect(function()
			if night:GetAttribute("Commits") == 0 then
				frozenSaid = false
			end
		end)
	end
end)
local function onFrozen()
	View.toast(playerGui, CLOSE_TOAST.frozen.text, nil)
	if not frozenSaid then
		frozenSaid = true
		Captions.say({ speaker = "sarah", label = "PA", text = FROZEN_LINE, chime = "sfx_pa_chime" })
	end
end

local function onFx(data: { [string]: any })
	local part = data.part
	local mine = typeof(data.by) == "table" and table.find(data.by, player.UserId) ~= nil
	local at = if typeof(part) == "Instance" and part:IsA("BasePart") then part else nil
	if data.kind == "ship" then
		local keys = { "sfx_commit_ship", "sfx_compile_success" }
		if mine then
			playFirst(keys)
		elseif at then
			playFirst(keys, { parent = at, maxDistance = 90 })
		end
	elseif data.kind == "typo" and not mine and at then
		-- The typist already heard their own beep.
		playFirst(
			{ "sfx_typo_beep", "sfx_key_error" },
			{ parent = at, maxDistance = NightConfig.Project.typoNoiseRadius * 1.5 }
		)
	end
end

SessionRemote.OnClientEvent:Connect(function(data: unknown)
	if typeof(data) ~= "table" then
		return
	end
	local msg = data :: { [string]: any }
	local op = msg.op
	if op == "open" then
		open(msg)
	elseif op == "frozen" then
		onFrozen()
	elseif op == "fx" then
		onFx(msg)
	elseif session and session.id == msg.id then
		local s = session
		if op == "sync" then
			onSync(s, msg)
		elseif op == "typo" then
			if s.role == "watch" or os.clock() >= s.lockUntil then
				if s.role == "type" then
					playFirst({ "sfx_typo_beep", "sfx_key_error" }, { volume = 0.9 })
				end
				startLock(s, tonumber(msg.lock) or NightConfig.Project.typoLockSeconds)
			end
		elseif op == "close" then
			teardown()
			if msg.reason == "frozen" then
				onFrozen()
				return
			end
			local toast = CLOSE_TOAST[msg.reason]
			if toast then
				View.toast(playerGui, toast.text, if toast.bad then UITheme.Color.Danger else nil)
			end
		end
	end
end)

RunService.Heartbeat:Connect(function()
	local s = session
	if s and s.buffer ~= "" and os.clock() - s.lastFlush >= FLUSH_SECONDS then
		flush(s)
	end
end)

UserInputService.WindowFocusReleased:Connect(function()
	windowFocused = false
end)
UserInputService.WindowFocused:Connect(function()
	windowFocused = true
	if session then
		focus(session)
	end
end)

-- Dying or respawning drops the terminal (the server does the same).
player.CharacterRemoving:Connect(leaveSession)

reportTouch()
pcall(function()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(reportTouch)
end)
