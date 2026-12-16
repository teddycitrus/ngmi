--!strict
--------------------------------------------------------------------------------
-- Cutscene/Captions.luau
-- Voice captions at the bottom of the screen for lines that play over
-- gameplay: the PA, Jordan's voicemail, Ron's radio. One line at a time from a
-- queue, never blocking input. Each line is held for the length of its
-- recording, or for a reading-time estimate while the clip is not uploaded.
--
--   Captions.say({ speaker = "sarah", label = "PA", text = "...", chime = "sfx_pa_chime" })
--   Captions.say({ text = "...", thought = true })   -- the player, to themselves
--   Captions.clear()   -- drop the queue and stop the current line
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local Common = require(script.Parent:WaitForChild("Common"))

export type Line = {
	speaker: string?, -- voice cast name (sarah, jordan, ron); nil is caption only
	label: string?, -- name shown before the text
	text: string,
	chime: string?, -- sound key played before the line
	volume: number?,
	parent: Instance?, -- 3D source for the voice; nil plays 2D
	thought: boolean?, -- the player muttering to themselves: italic, dimmer, no name
}

local MAX_WAIT = 25 -- a queued line older than this is dropped as stale
local LOAD_WAIT = 3 -- longest a caption waits for its voice to start

local Captions = {}

local queue: { { line: Line, at: number } } = {}
local running = false
local generation = 0
local current: Sound? = nil
local label: TextLabel? = nil

local function getLabel(): TextLabel
	if label and label.Parent then
		return label
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "VoiceCaptions"
	gui.DisplayOrder = 60
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local l = UITheme.label(gui, { size = 22, font = UITheme.Font.Display, alignX = Enum.TextXAlignment.Center })
	l.AnchorPoint = Vector2.new(0.5, 1)
	l.Position = UDim2.new(0.5, 0, 1, -132)
	l.Size = UDim2.new(0.62, 0, 0, 72)
	l.TextWrapped = true
	l.RichText = true
	l.TextYAlignment = Enum.TextYAlignment.Bottom
	l.TextTransparency = 1
	label = l
	return l
end

local function escape(text: string): string
	return (string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"))
end

local function show(line: Line)
	local l = getLabel()
	local text = escape(line.text)
	if line.thought then
		text = string.format('<font color="#C9CBD2"><i>%s</i></font>', text)
	elseif line.label and line.label ~= "" then
		text = string.format('<font color="#E8B25C">%s</font>   %s', escape(string.upper(line.label)), text)
	end
	l.Text = text
	TweenService:Create(l, TweenInfo.new(0.25), { TextTransparency = 0 }):Play()
end

local function hide()
	local l = label
	if l and l.Parent then
		TweenService:Create(l, TweenInfo.new(0.3), { TextTransparency = 1 }):Play()
	end
end

local function run()
	running = true
	local mine = generation
	while mine == generation and #queue > 0 do
		local item = table.remove(queue, 1) :: { line: Line, at: number }
		if os.clock() - item.at > MAX_WAIT then
			continue
		end
		local line = item.line
		if line.chime and AudioPlayer.play(line.chime, { volume = 0.7 }) then
			task.wait(0.9)
			if mine ~= generation then
				break
			end
		end
		local sound: Sound? = nil
		if line.speaker then
			sound = AudioPlayer.voice(line.text, line.speaker, { volume = line.volume or 1, parent = line.parent })
		end
		current = sound
		if sound then
			-- Show the caption with the voice, not before it while it loads.
			AudioPlayer.waitLoaded(sound, LOAD_WAIT)
			if mine ~= generation then
				break
			end
		end
		show(line)
		task.wait(Common.lineSeconds(sound, line.text) + 0.35)
		if mine ~= generation then
			break
		end
		current = nil
		hide()
		task.wait(0.35)
	end
	if mine == generation then
		running = false
	end
end

function Captions.say(line: Line)
	table.insert(queue, { line = line, at = os.clock() })
	if not running then
		task.spawn(run)
	end
end

function Captions.clear()
	generation += 1
	table.clear(queue)
	running = false
	if current then
		current:Stop()
		current = nil
	end
	hide()
end

return Captions
