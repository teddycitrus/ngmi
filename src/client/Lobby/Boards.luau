--!strict
--------------------------------------------------------------------------------
-- Lobby/Boards.luau
-- Two read-only panels of the lobby's Meta bar:
--   * the leaderboard: nights won and best Overtime run, top ten each, from
--     the server's cached copy of the ordered data stores (refreshed there
--     once a minute), with the player's own numbers underneath
--   * the lore board: the sixteen entries in story order. Found ones show
--     their text (voicemails can be played again); the rest show as blanks.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoreConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoreConfig"))
local Parts = require(script.Parent:WaitForChild("Parts"))
local PanelKit = require(script.Parent:WaitForChild("PanelKit"))
local MetaFolder = script.Parent.Parent:WaitForChild("Meta")
local ProfileClient = require(MetaFolder:WaitForChild("ProfileClient"))
local LoreReader = require(MetaFolder:WaitForChild("LoreReader"))

local RANK_ROW_H = 30
local OWN_H = 30

local Boards = {}

--------------------------------------------------------------------------------
-- Leaderboard
--------------------------------------------------------------------------------

type Column = { list: ScrollingFrame, empty: TextLabel }

local function column(parent: Instance, x: number, title: string): Column
	local frame = Instance.new("Frame")
	frame.Position = UDim2.new(x, if x > 0 then 8 else 0, 0, 0)
	frame.Size = UDim2.new(0.5, -8, 1, -OWN_H)
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	local heading = Parts.text(frame, title, 14, Parts.BOLD, Parts.MUTED)
	heading.Size = UDim2.new(1, 0, 0, 22)
	local holder = Instance.new("Frame")
	holder.Position = UDim2.fromOffset(0, 26)
	holder.Size = UDim2.new(1, 0, 1, -26)
	holder.BackgroundTransparency = 1
	holder.Parent = frame
	local list = PanelKit.scroll(holder)
	local empty = Parts.text(holder, "No runs recorded yet", 16, Parts.BODY, Parts.MUTED)
	empty.Position = UDim2.fromOffset(0, 4)
	return { list = list, empty = empty }
end

local function fill(col: Column, rows: { ProfileClient.Row }, format: (number) -> string)
	for _, child in col.list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	col.empty.Visible = #rows == 0
	local me = Players.LocalPlayer.UserId
	for i, entry in rows do
		if typeof(entry) ~= "table" then
			continue
		end
		local mine = entry.userId == me
		local row = PanelKit.row(col.list, i, RANK_ROW_H)
		row.BackgroundTransparency = if mine then 0.88 else 0.97
		local rank = Parts.text(row, tostring(i), 16, Parts.MONO, Parts.MUTED)
		rank.Position = UDim2.fromOffset(8, 5)
		rank.Size = UDim2.fromOffset(26, 20)
		PanelKit.line(row, tostring(entry.name), 17, 38, 4, 84, Parts.INK, if mine then Parts.BOLD else Parts.LABEL)
		local value = Parts.text(row, format(tonumber(entry.value) or 0), 16, Parts.MONO, Parts.INK)
		value.AnchorPoint = Vector2.new(1, 0)
		value.Position = UDim2.new(1, -8, 0, 5)
		value.Size = UDim2.fromOffset(76, 20)
		value.TextXAlignment = Enum.TextXAlignment.Right
	end
end

function Boards.leaderboard(parent: Instance): PanelKit.Panel
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Parent = parent

	local wins = column(frame, 0, "NIGHTS WON")
	local overtime = column(frame, 0.5, "BEST OVERTIME")
	local own = Parts.text(frame, "", 16, Parts.LABEL, Parts.INK)
	own.AnchorPoint = Vector2.new(0, 1)
	own.Position = UDim2.fromScale(0, 1)
	own.Size = UDim2.new(1, 0, 0, OWN_H - 6)
	own.TextTruncate = Enum.TextTruncate.AtEnd

	local function refresh()
		local boards = ProfileClient.boards()
		fill(wins, boards.wins, function(n)
			return ProfileClient.formatNumber(n)
		end)
		fill(overtime, boards.overtime, ProfileClient.formatHours)
		local profile = ProfileClient.get()
		own.Text = string.format(
			"You: %d won of %d nights played, best Overtime %s",
			profile.stats.wins,
			profile.stats.runs,
			if profile.overtimeBest > 0 then ProfileClient.formatHours(profile.overtimeBest) else "none"
		)
	end
	refresh()

	return { frame = frame, refresh = refresh }
end

--------------------------------------------------------------------------------
-- Lore board
--------------------------------------------------------------------------------

type LoreRow = {
	entry: LoreConfig.Entry,
	frame: Frame,
	source: TextLabel,
	title: TextLabel,
	lines: { TextLabel },
	play: TextButton?,
}

function Boards.lore(parent: Instance): PanelKit.Panel
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	local list = PanelKit.scroll(frame)

	local rows: { LoreRow } = {}
	local playing: Sound? = nil

	for _, entry in LoreConfig.Entries do
		local row = PanelKit.row(list, entry.order, 0)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 14)
		pad.PaddingRight = UDim.new(0, 14)
		pad.PaddingTop = UDim.new(0, 8)
		pad.PaddingBottom = UDim.new(0, 8)
		pad.Parent = row
		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 2)
		layout.Parent = row

		local source = Parts.text(row, "", 13, Parts.BOLD, Parts.MUTED)
		source.LayoutOrder = 1
		source.Size = UDim2.new(1, 0, 0, 16)
		source.TextTruncate = Enum.TextTruncate.AtEnd
		local title = Parts.text(row, "", 19, Parts.LABEL, Parts.INK)
		title.LayoutOrder = 2
		title.Size = UDim2.new(1, 0, 0, 24)

		local lines: { TextLabel } = {}
		for i, text in entry.lines do
			local line = Parts.text(row, text, 15, LoreReader.fontFor(entry), Parts.INK)
			line.LayoutOrder = 2 + i
			line.Size = UDim2.new(1, 0, 0, 0)
			line.AutomaticSize = Enum.AutomaticSize.Y
			line.TextWrapped = true
			line.TextYAlignment = Enum.TextYAlignment.Top
			lines[i] = line
		end

		local play: TextButton? = nil
		if entry.kind == "voicemail" then
			local button = Parts.button(row, "PLAY VOICEMAIL", PanelKit.TOUCH, false, function()
				if playing and playing.Parent then
					playing:Stop()
				end
				playing = LoreReader.playVoice(entry)
			end)
			button.button.LayoutOrder = 40
			button.button.Size = UDim2.fromOffset(180, PanelKit.TOUCH)
			button.button.TextSize = 15
			play = button.button
		end
		table.insert(rows, { entry = entry, frame = row, source = source, title = title, lines = lines, play = play })
	end

	local function refresh()
		local found = ProfileClient.get().loreFound
		for _, row in rows do
			local has = found[row.entry.id] == true
			row.source.Text = if has
				then LoreReader.sourceLine(row.entry)
				else string.format("ENTRY %02d", row.entry.order)
			row.title.Text = if has then row.entry.title else "Not found yet"
			row.title.TextColor3 = if has then Parts.INK else Parts.MUTED
			for _, line in row.lines do
				line.Visible = has
			end
			if row.play then
				row.play.Visible = has
			end
			row.frame.BackgroundTransparency = if has then 0.94 else 0.98
		end
	end
	refresh()

	return { frame = frame, refresh = refresh }
end

return Boards
