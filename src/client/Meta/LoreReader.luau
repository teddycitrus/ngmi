--!strict
--------------------------------------------------------------------------------
-- Meta/LoreReader.luau
-- What a player sees when lore is found during the night:
--   * `open(entry, isNew)`: the reader, a card low on the screen with the
--     entry's text. A voicemail plays its recording. Closes on its button,
--     on E / Esc / gamepad B, or by itself after a while. The player stays in
--     first person: the button is Modal, which frees the mouse without
--     pulling the camera back.
--   * `notice(entry)`: one line at the top for a teammate who was close
--     enough to get the entry without reading it.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local LoreConfig = require(Shared:WaitForChild("LoreConfig"))
local CursorManager = require(Shared:WaitForChild("CursorManager"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))

local C = UITheme.Color
local F = UITheme.Font

local AUTO_CLOSE = 16
local NOTICE_SECONDS = 4
local CLOSE_KEYS = {
	[Enum.KeyCode.E] = true,
	[Enum.KeyCode.Escape] = true,
	[Enum.KeyCode.ButtonB] = true,
}

local LoreReader = {}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local closeCurrent: (() -> ())? = nil
local noticeGui: ScreenGui? = nil

local function screen(name: string, order: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = order
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	return gui
end

--- Text of an entry's lines in the face that suits its kind.
function LoreReader.fontFor(entry: LoreConfig.Entry): Font
	return if entry.kind == "voicemail" then F.Medium else F.Mono
end

--- "VOICEMAIL  /  Jordan, NimbusCloud"
function LoreReader.sourceLine(entry: LoreConfig.Entry): string
	return string.format("%s  /  %s", LoreConfig.KindLabel[entry.kind] or "MESSAGE", entry.source)
end

--- Play a voicemail's recording, if it has one. Silent until it is uploaded.
function LoreReader.playVoice(entry: LoreConfig.Entry): Sound?
	if entry.caption and entry.speaker then
		local ok, sound = pcall(AudioPlayer.voice, entry.caption, entry.speaker)
		return if ok then sound else nil
	end
	return nil
end

function LoreReader.close()
	if closeCurrent then
		closeCurrent()
	end
end

function LoreReader.open(entry: LoreConfig.Entry, isNew: boolean)
	LoreReader.close()
	pcall(AudioPlayer.play, "sfx_lore_pickup")
	local voice = LoreReader.playVoice(entry)

	local gui = screen("LoreReader", 150)

	local card = Instance.new("Frame")
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Position = UDim2.new(0.5, 0, 1, -150)
	card.Size = UDim2.new(0.9, 0, 0, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundColor3 = C.Surface
	card.BackgroundTransparency = 0.12
	card.BorderSizePixel = 0
	UITheme.corner(card, 6)
	UITheme.outline(card, 0.8)
	UITheme.padding(card, 18, 14)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(560, math.huge)
	limit.Parent = card
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 6)
	layout.Parent = card
	card.Parent = gui

	local source = UITheme.label(
		card,
		{ text = LoreReader.sourceLine(entry), size = 13, font = F.Bold, color = C.Dim, shadow = false }
	)
	source.LayoutOrder = 1
	source.Size = UDim2.new(1, 0, 0, 16)
	source.TextTruncate = Enum.TextTruncate.AtEnd

	local title = UITheme.label(card, { text = entry.title, size = 22, font = F.Bold, color = C.Text, shadow = false })
	title.LayoutOrder = 2
	title.Size = UDim2.new(1, 0, 0, 28)

	for i, text in entry.lines do
		local line = UITheme.label(
			card,
			{ text = text, size = 16, font = LoreReader.fontFor(entry), color = C.Text, shadow = false }
		)
		line.LayoutOrder = 2 + i
		line.Size = UDim2.new(1, 0, 0, 0)
		line.AutomaticSize = Enum.AutomaticSize.Y
		line.TextWrapped = true
		line.TextYAlignment = Enum.TextYAlignment.Top
	end

	local state = UITheme.label(card, {
		text = if isNew then "Saved to your lore board" else "Already on your lore board",
		size = 13,
		font = F.Medium,
		color = if isNew then C.Good else C.Faint,
		shadow = false,
	})
	state.LayoutOrder = 50
	state.Size = UDim2.new(1, 0, 0, 20)

	local button = UITheme.button(card, "CLOSE", 48)
	button.LayoutOrder = 51
	button.TextSize = 15
	button.Modal = true -- frees the mouse in first person while the card is up

	CursorManager.holdIcon()
	local open = true
	local inputConn: RBXScriptConnection? = nil
	local function close()
		if not open then
			return
		end
		open = false
		closeCurrent = nil
		CursorManager.releaseIcon()
		if inputConn then
			inputConn:Disconnect()
		end
		if voice and voice.Parent then
			voice:Stop()
		end
		gui:Destroy()
	end
	closeCurrent = close
	button.Activated:Connect(close)
	-- the E that opened the prompt is still down; only later presses count
	task.delay(0.3, function()
		if open then
			inputConn = UserInputService.InputBegan:Connect(function(input: InputObject)
				if CLOSE_KEYS[input.KeyCode] then
					close()
				end
			end)
		end
	end)
	task.delay(AUTO_CLOSE, close)

	gui.Parent = playerGui
end

function LoreReader.notice(entry: LoreConfig.Entry)
	pcall(AudioPlayer.play, "sfx_lore_pickup", { volume = 0.6 })
	if noticeGui then
		noticeGui:Destroy()
	end
	local gui = screen("LoreNotice", 149)
	noticeGui = gui
	local label = UITheme.label(gui, {
		text = "Lore saved: " .. entry.title,
		size = 16,
		font = F.Medium,
		color = C.Text,
		alignX = Enum.TextXAlignment.Center,
	})
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 72)
	label.Size = UDim2.new(0.8, 0, 0, 22)
	gui.Parent = playerGui
	task.delay(NOTICE_SECONDS, function()
		if noticeGui == gui then
			noticeGui = nil
		end
		gui:Destroy()
	end)
end

return LoreReader
