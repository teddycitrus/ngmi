--!strict
--------------------------------------------------------------------------------
-- Lobby/NightPicker.luau
-- The night ladder: six levels, each with its name and what it changes. The
-- party leader picks one, up to one past the highest night they have won
-- (Overtime opens after night 5); everyone else sees what was picked. The
-- pick is sent as the lobby action "night" and checked by LobbyManager.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MetaConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MetaConfig"))
local Parts = require(script.Parent:WaitForChild("Parts"))
local PanelKit = require(script.Parent:WaitForChild("PanelKit"))

local ROW_H = 60
local NOTE_H = 26

local NightPicker = {}

type NightRow = {
	night: MetaConfig.Night,
	button: TextButton,
	name: TextLabel,
	effect: TextLabel,
	tag: TextLabel,
}

function NightPicker.build(parent: Instance, ctx: PanelKit.Context): PanelKit.Panel
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Parent = parent

	local list = PanelKit.scroll(frame, NOTE_H)
	local note = Parts.text(frame, "", 15, Parts.LABEL, Parts.MUTED)
	note.AnchorPoint = Vector2.new(0, 1)
	note.Position = UDim2.fromScale(0, 1)
	note.Size = UDim2.new(1, 0, 0, NOTE_H - 4)
	note.TextTruncate = Enum.TextTruncate.AtEnd

	local canPick = false
	local maxLevel = 1
	local rows: { NightRow } = {}

	for _, night in MetaConfig.Nights do
		local button = Instance.new("TextButton")
		button.LayoutOrder = night.level
		button.Size = UDim2.new(1, 0, 0, ROW_H)
		button.AutoButtonColor = false
		button.BackgroundColor3 = Parts.INK
		button.BackgroundTransparency = 0.96
		button.BorderSizePixel = 0
		button.Text = ""
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = button
		button.Parent = list

		local number = Parts.text(button, tostring(night.level), 30, Parts.SERIF, Parts.INK)
		number.Position = UDim2.fromOffset(14, 12)
		number.Size = UDim2.fromOffset(30, 36)
		local name = PanelKit.line(button, night.name, 20, 52, 8, 130)
		local effect = PanelKit.line(button, night.effect, 14, 52, 34, 130, Parts.MUTED, Parts.BODY)
		local tag = Parts.text(button, "", 14, Parts.BOLD, Parts.MUTED)
		tag.AnchorPoint = Vector2.new(1, 0.5)
		tag.Position = UDim2.new(1, -14, 0.5, 0)
		tag.Size = UDim2.fromOffset(110, 20)
		tag.TextXAlignment = Enum.TextXAlignment.Right

		button.Activated:Connect(function()
			if not canPick then
				ctx.toast("The party leader picks the night", "warn")
			elseif night.level > maxLevel then
				ctx.toast(string.format("Win %s first", MetaConfig.night(night.level - 1).name), "warn")
			else
				ctx.send("night", { level = night.level })
			end
		end)
		table.insert(rows, { night = night, button = button, name = name, effect = effect, tag = tag })
	end

	local function refresh(state: any?)
		local party = if typeof(state) == "table" then state.party else nil
		if typeof(party) ~= "table" then
			return
		end
		local picked = if typeof(party.night) == "number" then party.night else 1
		maxLevel = if typeof(party.nightMax) == "number" then party.nightMax else 1
		local leader = party.leaderId == Players.LocalPlayer.UserId
		canPick = leader and party.status == "idle"
		note.Text = if not leader
			then "The party leader picks the night"
			elseif party.status ~= "idle" then "Cancel the search to change the night"
			else ""
		for _, row in rows do
			local level = row.night.level
			local locked = level > maxLevel
			local selected = level == picked
			row.button.BackgroundTransparency = if selected then 0.86 else 0.96
			row.name.TextTransparency = if locked then 0.55 else 0
			row.effect.Text = if locked
				then string.format("Win %s to unlock", MetaConfig.night(level - 1).name)
				else row.night.effect
			row.tag.Text = if selected then "TONIGHT" elseif locked then "LOCKED" else ""
			row.tag.TextColor3 = if selected then Parts.RED else Parts.MUTED
		end
	end

	return { frame = frame, refresh = refresh }
end

return NightPicker
