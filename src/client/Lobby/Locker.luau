--!strict
--------------------------------------------------------------------------------
-- Lobby/Locker.luau
-- The stack picker and the swag table: one list of items per kind (stack,
-- hoodie, lanyard, keyboard), each row with its name, its one-line effect and
-- a button that says what pressing it does: EQUIP, BUY <price>, or EQUIPPED.
--
-- The button only sends the item's kind and id (Meta/ProfileClient ->
-- ShopRequest). The server decides whether it goes through and answers with
-- the new profile or the reason it didn't.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MetaConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MetaConfig"))
local Parts = require(script.Parent:WaitForChild("Parts"))
local PanelKit = require(script.Parent:WaitForChild("PanelKit"))
local ProfileClient = require(script.Parent.Parent:WaitForChild("Meta"):WaitForChild("ProfileClient"))

local ROW_H = 60
local BUTTON_W = 128

local Locker = {}

type ItemRow = {
	kind: string,
	item: MetaConfig.Item,
	frame: Frame,
	button: Parts.Button,
}

--- Build the list for `kinds` in `parent`. Section headings are shown when
--- there is more than one kind.
function Locker.build(parent: Instance, kinds: { string }, ctx: PanelKit.Context): PanelKit.Panel
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	local list = PanelKit.scroll(frame)

	local rows: { ItemRow } = {}
	local busy = false

	local function press(row: ItemRow)
		if busy then
			return
		end
		local profile = ProfileClient.get()
		local owned = ProfileClient.owns(row.kind, row.item.id)
		if owned and profile.equipped[row.kind] == row.item.id then
			return
		end
		busy = true
		task.spawn(function()
			local ok, err = ProfileClient.request(if owned then "equip" else "buy", row.kind, row.item.id)
			busy = false
			if not ok then
				ctx.toast(err or "That didn't work", "warn")
			elseif not owned then
				ctx.toast(string.format("%s is yours", row.item.name), "good")
			end
		end)
	end

	local order = 0
	for _, kind in kinds do
		if #kinds > 1 then
			order += 1
			PanelKit.heading(list, order, MetaConfig.KindTitle[kind] or kind)
		end
		for _, item in MetaConfig.items(kind) do
			order += 1
			local rowFrame = PanelKit.row(list, order, ROW_H)
			local x = 14
			local color = item.color
			if color then
				local swatch = Instance.new("Frame")
				swatch.AnchorPoint = Vector2.new(0, 0.5)
				swatch.Position = UDim2.new(0, 14, 0.5, 0)
				swatch.Size = UDim2.fromOffset(28, 28)
				swatch.BackgroundColor3 = color
				swatch.BorderSizePixel = 0
				local round = Instance.new("UICorner")
				round.CornerRadius = UDim.new(0, 6)
				round.Parent = swatch
				swatch.Parent = rowFrame
				x = 54
			end
			local effect = item.effect
			PanelKit.line(rowFrame, item.name, 20, x, if effect then 8 else 18, BUTTON_W + 20)
			if effect then
				PanelKit.line(rowFrame, effect, 14, x, 34, BUTTON_W + 20, Parts.MUTED, Parts.BODY)
			end
			local row: ItemRow
			local button = PanelKit.sideButton(rowFrame, "", BUTTON_W, function()
				press(row)
			end)
			row = { kind = kind, item = item, frame = rowFrame, button = button }
			table.insert(rows, row)
		end
	end

	local function refresh()
		local profile = ProfileClient.get()
		for _, row in rows do
			local item = row.item
			local equipped = profile.equipped[row.kind] == item.id
			local owned = ProfileClient.owns(row.kind, item.id)
			if equipped then
				row.button.set("EQUIPPED", false)
				row.button.button.TextColor3 = Parts.GOOD
				row.button.button.TextTransparency = 0
			elseif owned then
				row.button.set("EQUIP", true)
				row.button.button.TextColor3 = Parts.INK
			else
				row.button.set("BUY  " .. ProfileClient.formatNumber(item.price), true)
				row.button.button.TextColor3 = if profile.credits >= item.price then Parts.INK else Parts.WARN
			end
			row.frame.BackgroundTransparency = if equipped then 0.9 else 0.96
		end
	end
	refresh()

	return { frame = frame, refresh = refresh }
end

return Locker
