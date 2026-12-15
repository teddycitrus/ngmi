--!strict
--------------------------------------------------------------------------------
-- InventoryUI.client.luau
-- The hotbar at the bottom centre of the screen.
--
--   * One slot per inventory slot the server grants (InventoryUpdated sends
--     { capacity, slots }): four, or five for the Stack "intern".
--   * Each slot shows the item's short name, its stack count and an ammo bar;
--     a ring of ticks around the selected slot shows spray ammo.
--   * Keyboard and mouse: number keys select, E or left click uses, Q drops.
--   * Touch (UserInputService.PreferredInput is Touch): tap a slot to select
--     it, tap it again or the USE button to use it, DROP to drop it. The two
--     buttons sit in StaminaController's cluster above the jump button.
--   * A thrown item (rubber duck) sends the camera's look direction with the
--     use; the server validates and throws.
--   * Downed players can't use or drop; a Turned player has no hotbar.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local InventoryUpdated = Remotes:WaitForChild("InventoryUpdated") :: RemoteEvent
local UseItem = Remotes:WaitForChild("UseItem") :: RemoteEvent
local DropItem = Remotes:WaitForChild("DropItem") :: RemoteEvent
local EquipItem = Remotes:WaitForChild("EquipItem") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local BASE_SLOTS = GameConfig.Player.inventorySlots
local MAX_SLOTS = BASE_SLOTS + ItemConfig.internBonusSlots
local SLOT_SIZE = 52
local SLOT_PADDING = 6
local BOTTOM = UITheme.Margin
local SELECTED_ALPHA = 0.25
local NAME_HOLD_TIME = 1.6

local METER_SEGMENTS = 20
local METER_RADIUS = SLOT_SIZE / 2 + 7

-- StaminaController's touch cluster: 64 px round buttons on a 72 px grid.
local TOUCH_SIZE = 64
local TOUCH_STEP = 72

local QUICK = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local BOUNCE = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local KEY_SLOT: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
}

local USE_TEXT: { [string]: string } = { spray = "SPRAY", throw = "THROW", melee = "SWING" }

type Slot = { itemId: string, count: number, ammo: number? }
type SlotUI = {
	frame: Frame,
	icon: TextLabel,
	stack: TextLabel,
	number: TextLabel,
	ammoBg: Frame,
	ammoFill: Frame,
	stroke: UIStroke,
}

local capacity = BASE_SLOTS
local selected = 1
local inventory: { [number]: Slot } = {}
local slotUIs: { SlotUI } = {}

local function selectedDef(): (Slot?, ItemConfig.ItemDefinition?)
	local slot = inventory[selected]
	return slot, if slot then ItemConfig.items[slot.itemId] else nil
end

local function canAct(): boolean
	return player:GetAttribute("Downed") ~= true and player:GetAttribute("Turned") ~= true
end

local function isTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

--------------------------------------------------------------------------------
-- GUI
--------------------------------------------------------------------------------

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "InventoryHotbarGui"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 50
screenGui.IgnoreGuiInset = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local hotbar = Instance.new("Frame")
hotbar.Name = "Hotbar"
hotbar.AutomaticSize = Enum.AutomaticSize.X
hotbar.Size = UDim2.fromOffset(0, SLOT_SIZE)
hotbar.Position = UDim2.new(0.5, 0, 1, -BOTTOM)
hotbar.AnchorPoint = Vector2.new(0.5, 1)
hotbar.BackgroundTransparency = 1
hotbar.Parent = screenGui

local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, SLOT_PADDING)
layout.VerticalAlignment = Enum.VerticalAlignment.Center
layout.Parent = hotbar

local nameLabel = UITheme.label(screenGui, {
	size = 13,
	font = UITheme.Font.Medium,
	transparency = 1,
	alignX = Enum.TextXAlignment.Center,
})
nameLabel.Name = "ItemName"
nameLabel.AnchorPoint = Vector2.new(0.5, 1)
nameLabel.Size = UDim2.fromOffset(240, 18)
nameLabel.Position = UDim2.new(0.5, 0, 1, -(BOTTOM + SLOT_SIZE + 10))
local nameToken = 0

-- Ring of ticks around the selected slot: spray ammo at a glance.
local meter = Instance.new("Frame")
meter.Name = "AmmoMeter"
meter.Size = UDim2.fromOffset(SLOT_SIZE + 16, SLOT_SIZE + 16)
meter.AnchorPoint = Vector2.new(0.5, 0.5)
meter.BackgroundTransparency = 1
meter.Visible = false
meter.Parent = screenGui
local meterTicks: { Frame } = {}
for i = 1, METER_SEGMENTS do
	local angle = (i - 1) / METER_SEGMENTS * math.pi * 2 - math.pi / 2
	local tick = Instance.new("Frame")
	tick.Size = UDim2.fromOffset(2, 5)
	tick.Position = UDim2.new(0.5, math.cos(angle) * METER_RADIUS, 0.5, math.sin(angle) * METER_RADIUS)
	tick.AnchorPoint = Vector2.new(0.5, 0.5)
	tick.Rotation = math.deg(angle) + 90
	tick.BorderSizePixel = 0
	tick.Parent = meter
	table.insert(meterTicks, tick)
end

-- Touch buttons, in StaminaController's cluster (RUN is column 0, row 0).
local touchGui = Instance.new("ScreenGui")
touchGui.Name = "InventoryTouch"
touchGui.DisplayOrder = 20
touchGui.ResetOnSpawn = false
touchGui.IgnoreGuiInset = true
touchGui.Parent = playerGui

local function touchButton(name: string, text: string, column: number, row: number): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AutoButtonColor = false
	b.AnchorPoint = Vector2.new(1, 1)
	b.Size = UDim2.fromOffset(TOUCH_SIZE, TOUCH_SIZE)
	b.Position = UDim2.new(1, -(UITheme.Margin + 12 + column * TOUCH_STEP), 1, -(170 + row * TOUCH_STEP))
	b.BorderSizePixel = 0
	b.BackgroundColor3 = UITheme.Color.Surface
	b.BackgroundTransparency = UITheme.Alpha.Surface
	b.TextColor3 = UITheme.Color.Text
	b.Text = text
	b.TextSize = 12
	b.FontFace = UITheme.Font.Bold
	b.Visible = false
	b.Parent = touchGui
	UITheme.corner(b, TOUCH_SIZE / 2)
	UITheme.outline(b)
	return b
end
local useButton = touchButton("Use", "USE", 0, 1)
local dropButton = touchButton("Drop", "DROP", 0, 2)

--------------------------------------------------------------------------------
-- Display
--------------------------------------------------------------------------------

--- Fade the selected item's name in above the hotbar, then out again.
local function showItemName()
	local _, def = selectedDef()
	nameToken += 1
	local token = nameToken
	if not def then
		TweenService:Create(nameLabel, QUICK, { TextTransparency = 1 }):Play()
		return
	end
	nameLabel.Text = def.displayName
	TweenService:Create(nameLabel, QUICK, { TextTransparency = 0 }):Play()
	task.delay(NAME_HOLD_TIME, function()
		if token == nameToken then
			TweenService:Create(nameLabel, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
		end
	end)
end

local function updateMeter()
	local slot, def = selectedDef()
	local ui = slotUIs[selected]
	if not (slot and def and ui and def.sprayCost and def.ammoCapacity and slot.ammo) then
		meter.Visible = false
		return
	end
	local pct = slot.ammo / def.ammoCapacity
	local filled = math.ceil(pct * METER_SEGMENTS)
	local color = if pct > 0.5 then UITheme.Color.Text elseif pct > 0.2 then UITheme.Color.Warn else UITheme.Color.Danger
	for i, tick in meterTicks do
		tick.BackgroundColor3 = if i <= filled then color else UITheme.Color.Line
		tick.BackgroundTransparency = if i <= filled then 0 else UITheme.Alpha.Track
	end
	local pos, size = ui.frame.AbsolutePosition, ui.frame.AbsoluteSize
	meter.Position = UDim2.fromOffset(pos.X + size.X / 2, pos.Y + size.Y / 2)
	meter.Visible = true
end

local function updateTouchButtons()
	local slot, def = selectedDef()
	local show = isTouch() and canAct() and screenGui.Enabled
	useButton.Visible = show and def ~= nil and def.isUsable
	dropButton.Visible = show and slot ~= nil
	if def and def.useEffect then
		useButton.Text = USE_TEXT[def.useEffect] or "USE"
	end
end

local function slotSize(index: number): UDim2
	local s = if index == selected then SLOT_SIZE + 2 else SLOT_SIZE
	return UDim2.fromOffset(s, s)
end

local function updateSlot(index: number)
	local ui = slotUIs[index]
	local slot = inventory[index]
	local def = if slot then ItemConfig.items[slot.itemId] else nil
	if not ui then
		return
	end
	if not slot then
		ui.icon.Text = ""
		ui.stack.Visible = false
		ui.ammoBg.Visible = false
		return
	end
	local text = if def then def.icon else "?"
	if ui.icon.Text ~= text then
		-- a new item pops into the slot
		ui.icon.Text = text
		ui.icon.TextTransparency = 0.5
		TweenService:Create(ui.icon, BOUNCE, { TextTransparency = 0 }):Play()
		ui.frame.Size = UDim2.fromOffset(SLOT_SIZE - 4, SLOT_SIZE - 4)
		TweenService:Create(ui.frame, BOUNCE, { Size = slotSize(index) }):Play()
	end
	ui.stack.Text = tostring(slot.count)
	ui.stack.Visible = slot.count > 1
	if def and def.ammoCapacity and slot.ammo then
		local pct = math.clamp(slot.ammo / def.ammoCapacity, 0, 1)
		ui.ammoBg.Visible = true
		TweenService:Create(ui.ammoFill, QUICK, {
			Size = UDim2.fromScale(pct, 1),
			BackgroundColor3 = if pct > 0.3 then UITheme.Color.Text else UITheme.Color.Danger,
		}):Play()
	else
		ui.ammoBg.Visible = false
	end
end

--------------------------------------------------------------------------------
-- Select, use, drop
--------------------------------------------------------------------------------

-- The server shows a selected plunger in the player's hand for everyone.
local function notifyEquip()
	local slot = inventory[selected]
	EquipItem:FireServer({ itemId = if slot then slot.itemId else nil })
end

local function paintSelection(index: number, on: boolean)
	local ui = slotUIs[index]
	if not ui then
		return
	end
	TweenService:Create(ui.stroke, QUICK, { Transparency = if on then SELECTED_ALPHA else UITheme.Alpha.Line }):Play()
	TweenService:Create(ui.frame, QUICK, {
		BackgroundTransparency = if on then SELECTED_ALPHA else UITheme.Alpha.Surface,
		Size = slotSize(index),
	}):Play()
	TweenService:Create(ui.number, QUICK, { TextColor3 = if on then UITheme.Color.Text else UITheme.Color.Faint })
		:Play()
end

local function selectSlot(index: number)
	if index < 1 or index > capacity then
		return
	end
	local previous = selected
	selected = index
	if previous ~= index then
		paintSelection(previous, false)
	end
	paintSelection(index, true)
	if previous ~= index then
		showItemName()
	end
	updateMeter()
	updateTouchButtons()
	notifyEquip()
end

local function useSelected()
	local _, def = selectedDef()
	if not (def and def.isUsable) or not canAct() then
		return
	end
	local camera = workspace.CurrentCamera
	UseItem:FireServer({
		slotIndex = selected,
		-- where a thrown item goes; the server checks it and ignores it otherwise
		dir = if def.useEffect == "throw" and camera then camera.CFrame.LookVector else nil,
	})
end

local function dropSelected()
	if inventory[selected] and canAct() then
		DropItem:FireServer({ slotIndex = selected })
	end
end

useButton.Activated:Connect(useSelected)
dropButton.Activated:Connect(dropSelected)

local function createSlot(index: number): SlotUI
	local frame = Instance.new("Frame")
	frame.Name = "Slot_" .. tostring(index)
	frame.Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE)
	frame.BackgroundColor3 = UITheme.Color.Surface
	frame.BackgroundTransparency = UITheme.Alpha.Surface
	frame.BorderSizePixel = 0
	frame.LayoutOrder = index
	frame.Visible = index <= capacity
	frame.Parent = hotbar
	UITheme.corner(frame, 6)
	local stroke = UITheme.outline(frame)

	local number = UITheme.label(
		frame,
		{ text = tostring(index), size = 10, font = UITheme.Font.Mono, color = UITheme.Color.Faint, shadow = false }
	)
	number.Name = "SlotNumber"
	number.Size = UDim2.fromOffset(16, 14)
	number.Position = UDim2.fromOffset(5, 3)
	number.TextYAlignment = Enum.TextYAlignment.Top

	local icon = UITheme.label(
		frame,
		{ size = 12, font = UITheme.Font.Bold, alignX = Enum.TextXAlignment.Center, shadow = false }
	)
	icon.Name = "ItemIcon"
	icon.Size = UDim2.new(1, -6, 0, 16)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)

	local stack = UITheme.label(
		frame,
		{ size = 11, font = UITheme.Font.MonoMedium, alignX = Enum.TextXAlignment.Right, shadow = false }
	)
	stack.Name = "StackCount"
	stack.Size = UDim2.fromOffset(20, 14)
	stack.Position = UDim2.new(1, -5, 0, 3)
	stack.AnchorPoint = Vector2.new(1, 0)
	stack.Visible = false

	local ammoBg = Instance.new("Frame")
	ammoBg.Name = "AmmoBarBg"
	ammoBg.Size = UDim2.new(1, -12, 0, 2)
	ammoBg.Position = UDim2.new(0.5, 0, 1, -4)
	ammoBg.AnchorPoint = Vector2.new(0.5, 1)
	ammoBg.BackgroundColor3 = UITheme.Color.Line
	ammoBg.BackgroundTransparency = UITheme.Alpha.Track
	ammoBg.BorderSizePixel = 0
	ammoBg.Visible = false
	ammoBg.Parent = frame
	local ammoFill = Instance.new("Frame")
	ammoFill.Name = "AmmoFill"
	ammoFill.Size = UDim2.fromScale(1, 1)
	ammoFill.BackgroundColor3 = UITheme.Color.Text
	ammoFill.BorderSizePixel = 0
	ammoFill.Parent = ammoBg

	-- tap to select; on touch a second tap uses it
	local click = Instance.new("TextButton")
	click.Name = "ClickTarget"
	click.Size = UDim2.fromScale(1, 1)
	click.BackgroundTransparency = 1
	click.Text = ""
	click.Parent = frame
	click.Activated:Connect(function()
		if selected ~= index then
			selectSlot(index)
		elseif isTouch() then
			useSelected()
		end
	end)

	return {
		frame = frame,
		icon = icon,
		stack = stack,
		number = number,
		ammoBg = ammoBg,
		ammoFill = ammoFill,
		stroke = stroke,
	}
end

for i = 1, MAX_SLOTS do
	table.insert(slotUIs, createSlot(i))
end

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	-- in conversation the number keys pick replies (NPCDialogue)
	if gameProcessed or player:GetAttribute("InDialogue") or not screenGui.Enabled then
		return
	end
	local index = KEY_SLOT[input.KeyCode]
	if index then
		selectSlot(index)
	elseif input.KeyCode == Enum.KeyCode.E then
		-- the plunger only swings on a click
		local slot = inventory[selected]
		if not (slot and slot.itemId == "plunger") then
			useSelected()
		end
	elseif input.KeyCode == Enum.KeyCode.Q then
		dropSelected()
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		-- a stray click must not burn a battery; E uses those deliberately
		local _, def = selectedDef()
		if def and def.useEffect ~= "recharge_flashlight" then
			useSelected()
		end
	end
end)

InventoryUpdated.OnClientEvent:Connect(function(data: any)
	if typeof(data) ~= "table" or typeof(data.slots) ~= "table" then
		return
	end
	capacity = math.clamp(if typeof(data.capacity) == "number" then data.capacity else BASE_SLOTS, 1, MAX_SLOTS)
	for i = 1, MAX_SLOTS do
		local slot = data.slots[i]
		inventory[i] = if typeof(slot) == "table" then slot :: Slot else nil
		slotUIs[i].frame.Visible = i <= capacity
		updateSlot(i)
	end
	if selected > capacity then
		selectSlot(capacity)
	end
	updateMeter()
	updateTouchButtons()
	notifyEquip()
end)

-- A Turned player carries nothing; a Downed one keeps the bar but can't act.
local function syncCondition()
	screenGui.Enabled = player:GetAttribute("Turned") ~= true
	updateTouchButtons()
end
player:GetAttributeChangedSignal("Turned"):Connect(syncCondition)
player:GetAttributeChangedSignal("Downed"):Connect(syncCondition)
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(updateTouchButtons)

selectSlot(1)
syncCondition()

-- The ring follows the selected slot when the layout or the window moves.
hotbar:GetPropertyChangedSignal("AbsolutePosition"):Connect(updateMeter)
hotbar:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateMeter)
