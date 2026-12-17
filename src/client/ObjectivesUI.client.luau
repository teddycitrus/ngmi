--!strict
--[[
	ObjectivesUI.client.luau
	Persistent objectives / quest-guide panel anchored to the right side of the
	screen. Shows phase-specific objectives that update as the game phase changes.

	Behaviour:
	  * The night (NIGHT2, the whole match): restore power, ship commits, get to
	    the demo room. Built from replicated state by Objectives/NightObjectives.
	  * The admin-only day phases: generated per phase from a plan of anchors,
	    required tasks and shuffled bonus tasks (Objectives/ObjectivePlan), with
	    a gated final coding task that appears once everything required is done.
	  * Toggle with J: press J to hide/show the whole panel. A small hint above
	    the panel always shows the keybind while objectives are active.
	  * Bonus objectives (optional rows) toggle with B or the BONUS button in
	    the header. The choice is the local player attribute ShowBonus (false
	    when off), which BonusBeacon reads to show or hide its markers.
	  * Collapsible via header click; checkboxes fill green on completion.
	  * Red-tinted border during NIGHT2; mobile gets a narrower, collapsed panel.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local Objectives = script.Parent:WaitForChild("Objectives")
local ObjectivePlan = require(Objectives:WaitForChild("ObjectivePlan"))
local ObjectivesPanel = require(Objectives:WaitForChild("ObjectivesPanel"))
local NightObjectives = require(Objectives:WaitForChild("NightObjectives"))

type Objective = ObjectivePlan.Objective

-- ============================================================
-- REMOTES
-- ============================================================
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local GameStateChanged = Remotes:WaitForChild("GameStateChanged") :: RemoteEvent
local CodingProgress = Remotes:WaitForChild("CodingProgress") :: RemoteEvent
local QuestUpdate = Remotes:WaitForChild("QuestUpdate") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local isMobile: boolean = UserInputService.TouchEnabled

-- ============================================================
-- CONSTANTS
-- ============================================================
local PANEL_WIDTH = if isMobile then 200 else 260
local PANEL_MARGIN = UITheme.Margin
local PANEL_TOP = 72
local HEADER_HEIGHT = 24
local ROW_HEIGHT = 22
local ROW_GAP = 2
local CHECK_SIZE = 8
local TOGGLE_KEY = Enum.KeyCode.J
local BONUS_KEY = Enum.KeyCode.B

local HEADER_COLOR_DEFAULT = UITheme.Color.Dim
local HEADER_COLOR_NIGHT = UITheme.Color.Danger
local TEXT_ACTIVE = UITheme.Color.Text
local TEXT_COMPLETED = UITheme.Color.Faint
local CHECK_PENDING = UITheme.Color.Dim
local CHECK_COMPLETED = UITheme.Color.Good

-- ============================================================
-- STATE
-- ============================================================
local currentPhase: number = 0
local isCollapsed: boolean = isMobile -- mobile starts collapsed
local userHidden: boolean = false -- toggled by the J key
local objectives: { Objective } = {}
local rowById: { [string]: Frame } = {}

-- ============================================================
-- OBJECTIVE LOOKUP
-- ============================================================
--- The objectives currently eligible to render (non-gated, or revealed gated).
local function bonusShown(): boolean
	return player:GetAttribute("ShowBonus") ~= false
end

local function visibleObjectives(): { Objective }
	local out: { Objective } = {}
	local bonus = bonusShown()
	for _, obj in objectives do
		if obj.revealed and (bonus or not obj.optional) then
			table.insert(out, obj)
		end
	end
	return out
end

local function findObjective(id: string): Objective?
	for _, obj in objectives do
		if obj.id == id then
			return obj
		end
	end
	return nil
end

-- ============================================================
-- GUI CREATION
-- ============================================================
local SCRIM_BLEED = 48 -- how far the edge wash reaches past the text, in px

local parts = ObjectivesPanel.build(playerGui, {
	width = PANEL_WIDTH,
	margin = PANEL_MARGIN,
	top = PANEL_TOP,
	headerHeight = HEADER_HEIGHT,
	rowGap = ROW_GAP,
	collapsed = isCollapsed,
})
local hintLabel = parts.hintLabel
local panel = parts.panel
local scrim = parts.scrim
local headerBtn = parts.headerBtn
local headerLabel = parts.headerLabel
local arrowLabel = parts.arrowLabel
local separator = parts.separator
local content = parts.content

-- BONUS ON / OFF in the header, for touch (B on a keyboard does the same).
local bonusBtn = Instance.new("TextButton")
bonusBtn.Name = "BonusToggle"
bonusBtn.AnchorPoint = Vector2.new(1, 0)
bonusBtn.Size = UDim2.new(0, 120, 1, 0)
bonusBtn.Position = UDim2.new(1, -40, 0, 0)
bonusBtn.BackgroundTransparency = 1
bonusBtn.TextSize = 11
bonusBtn.FontFace = UITheme.Font.Bold
bonusBtn.TextXAlignment = Enum.TextXAlignment.Right
bonusBtn.ZIndex = 3
bonusBtn.Visible = false
bonusBtn.Parent = headerBtn
UITheme.textShadow(bonusBtn)

-- ============================================================
-- LAYOUT HELPERS
-- ============================================================
local function computePanelHeight(): number
	if isCollapsed then
		return HEADER_HEIGHT
	end
	local rows = #visibleObjectives()
	return HEADER_HEIGHT + 6 + rows * ROW_HEIGHT + math.max(0, rows - 1) * ROW_GAP + 4
end

local function layoutPanel(animate: boolean)
	local h = computePanelHeight()
	local targetSize = UDim2.new(0, PANEL_WIDTH, 0, h)
	local targetPos = UDim2.new(1, -(PANEL_WIDTH + PANEL_MARGIN), 0, PANEL_TOP)
	local scrimSize = UDim2.fromOffset(PANEL_WIDTH + PANEL_MARGIN + SCRIM_BLEED, h + SCRIM_BLEED / 2)
	scrim.Position = UDim2.new(1, 0, 0, PANEL_TOP - SCRIM_BLEED / 4)

	if animate then
		local info = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(panel, info, {
			Size = targetSize,
			Position = targetPos,
		}):Play()
		TweenService:Create(scrim, info, { Size = scrimSize }):Play()
	else
		panel.Size = targetSize
		panel.Position = targetPos
		scrim.Size = scrimSize
	end
end

-- ============================================================
-- ROW RENDERING
-- ============================================================
--- Small square marker: outlined while pending, filled once complete.
local function styleCheckbox(checkbox: Frame, completed: boolean)
	checkbox.BackgroundColor3 = CHECK_COMPLETED
	checkbox.BackgroundTransparency = if completed then 0 else 1
	local stroke = checkbox:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if completed then CHECK_COMPLETED else CHECK_PENDING
	end
end

local BONUS_TAG = '<font color="#E8B25C">BONUS</font>  '

local function labelText(obj: Objective): string
	local text = obj.dynamicText or obj.text
	text = if obj.completed then "<s>" .. text .. "</s>" else text
	return if obj.optional then BONUS_TAG .. text else text
end

local function createRow(order: number, obj: Objective): Frame
	local row = Instance.new("Frame")
	row.Name = "Row_" .. obj.id
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundTransparency = 1
	row.LayoutOrder = order
	row.Parent = content

	local checkbox = Instance.new("Frame")
	checkbox.Name = "Checkbox"
	checkbox.AnchorPoint = Vector2.new(0, 0.5)
	checkbox.Size = UDim2.fromOffset(CHECK_SIZE, CHECK_SIZE)
	checkbox.Position = UDim2.new(0, 1, 0.5, 0)
	checkbox.BorderSizePixel = 0
	checkbox.Parent = row
	UITheme.outline(checkbox, 0)
	styleCheckbox(checkbox, obj.completed)

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.new(1, -18, 1, 0)
	label.Position = UDim2.new(0, 18, 0, 0)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.Text = labelText(obj)
	label.TextSize = if isMobile then 12 else 14
	label.FontFace = UITheme.Font.Regular
	label.TextColor3 = if obj.completed then TEXT_COMPLETED else TEXT_ACTIVE
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = row
	UITheme.textShadow(label)

	return row
end

local function clearRows()
	for _, rf in rowById do
		if rf.Parent then
			rf:Destroy()
		end
	end
	table.clear(rowById)
end

local function rebuildRows()
	clearRows()
	local order = 0
	for _, obj in visibleObjectives() do
		order += 1
		rowById[obj.id] = createRow(order, obj)
	end
end

--- Push an objective's current state into its row (if it has one on screen).
local function refreshObjective(id: string)
	local obj = findObjective(id)
	local row = rowById[id]
	if not obj or not row then
		return
	end
	local checkbox = row:FindFirstChild("Checkbox") :: Frame?
	local label = row:FindFirstChild("Label") :: TextLabel?
	if not checkbox or not label then
		return
	end
	styleCheckbox(checkbox, obj.completed)
	label.Text = labelText(obj)
	label.TextColor3 = if obj.completed then TEXT_COMPLETED else TEXT_ACTIVE
end

local function pulseRow(id: string)
	local row = rowById[id]
	if not row then
		return
	end
	local label = row:FindFirstChild("Label") :: TextLabel?
	if not label then
		return
	end
	task.spawn(function()
		for _ = 1, 3 do
			TweenService:Create(label, TweenInfo.new(0.25, Enum.EasingStyle.Sine), {
				TextColor3 = UITheme.Color.Warn,
			}):Play()
			task.wait(0.3)
			TweenService:Create(label, TweenInfo.new(0.25, Enum.EasingStyle.Sine), {
				TextColor3 = TEXT_ACTIVE,
			}):Play()
			task.wait(0.3)
		end
	end)
end

-- ============================================================
-- GATED FINAL TASK
-- ============================================================
--- Every required (non-gated, non-bonus) objective is complete?
local function allRequiredComplete(): boolean
	local hasRequired = false
	for _, obj in objectives do
		if not obj.gated and not obj.optional and not obj.passive then
			hasRequired = true
			if not obj.completed then
				return false
			end
		end
	end
	return hasRequired
end

--- Reveal the gated final task once everything required is done.
local function maybeRevealGated()
	for _, obj in objectives do
		if obj.gated and not obj.revealed and allRequiredComplete() then
			obj.revealed = true
			rebuildRows()
			layoutPanel(true)
			refreshObjective(obj.id)
			pulseRow(obj.id)
		end
	end
end

-- ============================================================
-- VISIBILITY (phase gate + J toggle)
-- ============================================================
--- Bonus objectives in the current list, and how many are still open.
local function bonusCount(): (number, number)
	local total, open = 0, 0
	for _, obj in objectives do
		if obj.optional and obj.revealed then
			total += 1
			if not obj.completed then
				open += 1
			end
		end
	end
	return total, open
end

local function applyVisibility()
	local shouldShow = currentPhase >= 1 and currentPhase <= 3
	local total, open = bonusCount()
	local bonus = bonusShown()
	hintLabel.Visible = shouldShow
	hintLabel.Text = if userHidden then "J  objectives" else "J"
	panel.Visible = shouldShow and not userHidden
	scrim.Visible = panel.Visible
	-- the key rides on the button itself; touch players just tap it
	local key = if UserInputService.KeyboardEnabled then "B  " else ""
	bonusBtn.Visible = total > 0
	bonusBtn.Text = if bonus then key .. "BONUS ON" else string.format("%sBONUS OFF (%d)", key, open)
	bonusBtn.TextColor3 = if bonus then UITheme.Color.Warn else UITheme.Color.Faint
end

local function setBonusShown(on: boolean)
	player:SetAttribute("ShowBonus", on)
	rebuildRows()
	layoutPanel(true)
	applyVisibility()
end

-- ============================================================
-- PHASE TRANSITION
-- ============================================================
local PHASE_NIGHT = 3

local function setPhase(phase: number)
	currentPhase = phase

	-- Header turns red during NIGHT2.
	local headerTarget = if phase == PHASE_NIGHT then HEADER_COLOR_NIGHT else HEADER_COLOR_DEFAULT
	TweenService:Create(headerLabel, TweenInfo.new(0.5), { TextColor3 = headerTarget }):Play()

	-- The night's list comes from replicated state; the day phases generate
	-- theirs procedurally.
	objectives = if phase == PHASE_NIGHT then NightObjectives.list() else ObjectivePlan.generate(phase)
	rebuildRows()
	layoutPanel(false)
	applyVisibility()

	-- Fade the new rows in and pulse the first one.
	if panel.Visible then
		for _, rf in rowById do
			local lbl = rf:FindFirstChild("Label") :: TextLabel?
			if lbl then
				lbl.TextTransparency = 1
				TweenService:Create(lbl, TweenInfo.new(0.3), { TextTransparency = 0 }):Play()
			end
		end
		local first = visibleObjectives()[1]
		if first then
			task.delay(0.4, function()
				if currentPhase == phase then
					pulseRow(first.id)
				end
			end)
		end
	end
end

-- Night state changed: update rows in place, or rebuild when a row was added
-- or dropped (the new one pulses).
NightObjectives.watch(function()
	if currentPhase ~= PHASE_NIGHT then
		return
	end
	local fresh = NightObjectives.list()
	local same = #fresh == #objectives
	for i, obj in fresh do
		if not same or objectives[i].id ~= obj.id then
			same = false
			break
		end
	end
	if same then
		objectives = fresh
		for _, obj in fresh do
			refreshObjective(obj.id)
		end
		applyVisibility()
		return
	end
	local had: { [string]: boolean } = {}
	for _, obj in objectives do
		had[obj.id] = true
	end
	objectives = fresh
	rebuildRows()
	layoutPanel(true)
	for _, obj in fresh do
		if not had[obj.id] then
			pulseRow(obj.id)
		end
	end
	applyVisibility()
end)

-- ============================================================
-- COLLAPSE / EXPAND + J TOGGLE
-- ============================================================
headerBtn.Activated:Connect(function()
	isCollapsed = not isCollapsed
	arrowLabel.Text = if isCollapsed then "+" else "-"
	content.Visible = not isCollapsed
	separator.Visible = not isCollapsed
	layoutPanel(true)
end)

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.KeyCode == TOGGLE_KEY then
		userHidden = not userHidden
		applyVisibility()
	elseif input.KeyCode == BONUS_KEY and bonusCount() > 0 then
		setBonusShown(not bonusShown())
	end
end)

bonusBtn.Activated:Connect(function()
	setBonusShown(not bonusShown())
end)

-- ============================================================
-- REMOTE EVENT LISTENERS
-- ============================================================
-- A phase change fired before this script connected goes to whichever
-- listener connected first, so on a slow load the opening's DAY1 never
-- reaches here. ReplicatedStorage.CurrentPhase mirrors the phase and covers
-- both that and joining mid-match; the remote is kept as the fast path.
local function onPhase(phase: number?)
	if typeof(phase) == "number" and phase ~= currentPhase then
		setPhase(phase)
	end
end
GameStateChanged.OnClientEvent:Connect(function(data: { phase: number })
	if typeof(data) == "table" then
		onPhase(data.phase)
	end
end)
task.spawn(function()
	local phaseValue = ReplicatedStorage:WaitForChild("CurrentPhase", 30)
	if phaseValue and phaseValue:IsA("IntValue") then
		phaseValue.Changed:Connect(onPhase)
		onPhase(phaseValue.Value)
	end
end)

-- Coding progress drives the coding objectives (and the gated final task).
CodingProgress.OnClientEvent:Connect(function(data: { completion: number?, blocked: boolean? })
	-- Desk start/stop signals share this remote and carry no completion.
	if type(data) ~= "table" or type(data.completion) ~= "number" then
		return
	end
	local pct = math.floor(data.completion)

	local w1 = findObjective("code_wave1")
	if w1 then
		w1.dynamicText = string.format("Coding sprint I: reach 50%% (%d%%)", pct)
		if pct >= 50 then
			w1.completed = true
		end
		refreshObjective("code_wave1")
	end

	local w2 = findObjective("code_wave2")
	if w2 then
		w2.dynamicText = string.format("Ship it: finish your project (%d%%)", pct)
		if pct >= 100 then
			w2.completed = true
		end
		refreshObjective("code_wave2")
	end

	maybeRevealGated()
end)

-- Generic objective updates from the server (ProgressionManager, QuestManager):
-- addressed by id, with an optional fresh label and/or completion flag.
QuestUpdate.OnClientEvent:Connect(function(data: {
	id: string,
	progress: number?,
	target: number?,
	completed: boolean?,
	text: string?,
})
	if typeof(data) ~= "table" or typeof(data.id) ~= "string" then
		return
	end
	local obj = findObjective(data.id)
	if not obj then
		return
	end
	if typeof(data.text) == "string" then
		obj.dynamicText = data.text
	elseif typeof(data.progress) == "number" and typeof(data.target) == "number" and data.target > 1 then
		obj.dynamicText = string.format("%s (%d/%d)", obj.text, math.min(data.progress, data.target), data.target)
	end
	if data.completed then
		obj.completed = true
	end
	refreshObjective(data.id)
	maybeRevealGated()
end)

-- ============================================================
-- INITIAL LAYOUT
-- ============================================================
content.Visible = not isCollapsed
separator.Visible = not isCollapsed
layoutPanel(false)
applyVisibility()

print("[ObjectivesUI] Initialized - procedural objectives ready (J to toggle)")
