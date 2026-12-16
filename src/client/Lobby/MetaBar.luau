--!strict
--------------------------------------------------------------------------------
-- Lobby/MetaBar.luau
-- The strip along the bottom of the lobby menu and the panel it opens:
--
--   CREDITS | NIGHT n: name | ROLE: name | SWAG TABLE | LEADERBOARD
--           | LORE n/16 | HIDE MENU
--
-- Each button except the last opens its panel above the bar (Lobby/
-- NightPicker, Locker, Boards); pressing it again or CLOSE shuts it. "Hide
-- menu" tucks the whole menu away so only the backdrop shots and their sound
-- are left, with one "SHOW MENU" button to bring it back (`onHide`).
--
-- The bar is in real pixels (44 px buttons) across the full width of the
-- screen, not on the menu's scaled stage, so it stays tappable on a phone.
-- LobbyUI leaves MetaBar.HEIGHT free under the stage.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MetaConfig = require(Shared:WaitForChild("MetaConfig"))
local LoreConfig = require(Shared:WaitForChild("LoreConfig"))
local Parts = require(script.Parent:WaitForChild("Parts"))
local PanelKit = require(script.Parent:WaitForChild("PanelKit"))
local Locker = require(script.Parent:WaitForChild("Locker"))
local NightPicker = require(script.Parent:WaitForChild("NightPicker"))
local Boards = require(script.Parent:WaitForChild("Boards"))
local ProfileClient = require(script.Parent.Parent:WaitForChild("Meta"):WaitForChild("ProfileClient"))

local INK, MUTED = Parts.INK, Parts.MUTED

local MetaBar = {}

MetaBar.HEIGHT = 56
local PAD = 6
local GAP = 6
local HEADER_H = 48

export type Bar = {
	update: (state: any) -> (),
	destroy: () -> (),
}

type Tab = { id: string, width: number, title: string }

local TABS: { Tab } = {
	{ id = "night", width = 0.20, title = "Night ladder" },
	{ id = "stack", width = 0.17, title = "Role" },
	{ id = "swag", width = 0.12, title = "Swag table" },
	{ id = "ranks", width = 0.13, title = "Leaderboard" },
	{ id = "lore", width = 0.10, title = "Lore board" },
	{ id = "hide", width = 0.16, title = "" },
}
local CREDITS_WIDTH = 0.12

local function fitText(obj: TextLabel | TextButton, max: number)
	obj.TextScaled = true
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = max
	limit.MinTextSize = 8
	limit.Parent = obj
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = obj
end

function MetaBar.build(
	screenGui: ScreenGui,
	send: (string, { [string]: any }?) -> (),
	toast: (string, string?) -> (),
	onHide: (hidden: boolean) -> ()
): Bar
	ProfileClient.start()
	local ctx: PanelKit.Context = { send = send, toast = toast }
	local lastState: any = nil
	local active: string? = nil
	local panels: { [string]: PanelKit.Panel } = {}
	local buttons: { [string]: TextButton } = {}

	-- Bar -------------------------------------------------------------------
	local bar = Instance.new("Frame")
	bar.Name = "MetaBar"
	bar.AnchorPoint = Vector2.new(0, 1)
	bar.Position = UDim2.fromScale(0, 1)
	bar.Size = UDim2.new(1, 0, 0, MetaBar.HEIGHT)
	bar.BackgroundColor3 = Parts.PANEL
	bar.BackgroundTransparency = 0.1
	bar.BorderSizePixel = 0
	bar.ZIndex = 6
	bar.Parent = screenGui
	local barPad = Instance.new("UIPadding")
	barPad.PaddingLeft = UDim.new(0, PAD)
	barPad.PaddingRight = UDim.new(0, PAD)
	barPad.PaddingTop = UDim.new(0, PAD)
	barPad.PaddingBottom = UDim.new(0, PAD)
	barPad.Parent = bar
	local barLayout = Parts.hlist(bar, GAP)

	local credits = Parts.text(bar, "", 17, Parts.MONO, INK)
	credits.LayoutOrder = 0
	credits.Size = UDim2.new(CREDITS_WIDTH, -GAP, 1, 0)
	credits.TextXAlignment = Enum.TextXAlignment.Center
	credits.ZIndex = 7
	fitText(credits, 17)

	-- Panel host --------------------------------------------------------------
	local host = Instance.new("Frame")
	host.Name = "MetaPanel"
	host.AnchorPoint = Vector2.new(0.5, 1)
	host.Position = UDim2.new(0.5, 0, 1, -(MetaBar.HEIGHT + 8))
	host.Size = UDim2.new(0.96, 0, 1, -(MetaBar.HEIGHT + 16))
	host.BackgroundColor3 = Parts.PANEL
	host.BackgroundTransparency = 0.03
	host.BorderSizePixel = 0
	host.Visible = false
	host.Active = true -- clicks don't fall through to the menu behind
	host.ZIndex = 7
	local hostCorner = Instance.new("UICorner")
	hostCorner.CornerRadius = UDim.new(0, 8)
	hostCorner.Parent = host
	local hostStroke = Instance.new("UIStroke")
	hostStroke.Color = INK
	hostStroke.Transparency = 0.8
	hostStroke.Parent = host
	local hostLimit = Instance.new("UISizeConstraint")
	hostLimit.MaxSize = Vector2.new(980, 640)
	hostLimit.Parent = host
	local hostPad = Instance.new("UIPadding")
	hostPad.PaddingLeft = UDim.new(0, 16)
	hostPad.PaddingRight = UDim.new(0, 16)
	hostPad.PaddingTop = UDim.new(0, 8)
	hostPad.PaddingBottom = UDim.new(0, 12)
	hostPad.Parent = host
	host.Parent = screenGui

	local title = Parts.text(host, "", 22, Parts.BOLD, INK)
	title.Size = UDim2.new(1, -120, 0, HEADER_H)
	title.ZIndex = 8

	local body = Instance.new("Frame")
	body.Position = UDim2.fromOffset(0, HEADER_H + 4)
	body.Size = UDim2.new(1, 0, 1, -(HEADER_H + 4))
	body.BackgroundTransparency = 1
	body.ZIndex = 8
	body.Parent = host

	local function buildPanel(id: string): PanelKit.Panel?
		if id == "night" then
			return NightPicker.build(body, ctx)
		elseif id == "stack" then
			return Locker.build(body, { "stack" }, ctx)
		elseif id == "swag" then
			return Locker.build(body, { "hoodie", "lanyard", "keyboard" }, ctx)
		elseif id == "ranks" then
			return Boards.leaderboard(body)
		elseif id == "lore" then
			return Boards.lore(body)
		end
		return nil
	end

	local function paint()
		for id, button in buttons do
			local on = id == active
			button.BackgroundTransparency = if on then 0.8 else 0.94
			button.TextColor3 = if on or id == "hide" then INK else MUTED
		end
	end

	local function open(id: string?)
		active = if id == active then nil else id
		for _, panel in panels do
			panel.frame.Visible = false
		end
		host.Visible = active ~= nil
		local now = active
		if now then
			local panel = panels[now]
			if not panel then
				local built = buildPanel(now)
				if built then
					panels[now] = built
					panel = built
				end
			end
			if panel then
				panel.frame.Visible = true
				panel.refresh(lastState)
			end
			for _, tab in TABS do
				if tab.id == now then
					title.Text = string.upper(tab.title)
				end
			end
			if now == "ranks" then
				ProfileClient.resync()
			end
		end
		paint()
	end

	local close = Parts.button(host, "CLOSE", PanelKit.TOUCH, false, function()
		open(nil)
	end)
	close.button.AnchorPoint = Vector2.new(1, 0)
	close.button.Position = UDim2.new(1, 0, 0, 2)
	close.button.Size = UDim2.fromOffset(104, PanelKit.TOUCH)
	close.button.TextSize = 15
	close.button.ZIndex = 8

	-- Hidden: only the toggle is left, at the right end of a see-through bar.
	local hidden = false
	local barTransparency = bar.BackgroundTransparency
	local function setHidden(on: boolean)
		hidden = on
		if on then
			open(nil)
		end
		credits.Visible = not on
		for id, button in buttons do
			if id ~= "hide" then
				button.Visible = not on
			end
		end
		bar.BackgroundTransparency = if on then 1 else barTransparency
		barLayout.HorizontalAlignment = if on then Enum.HorizontalAlignment.Right else Enum.HorizontalAlignment.Left
		local toggle = buttons.hide
		if toggle then
			toggle.Text = if on then "SHOW MENU" else "HIDE MENU"
		end
		onHide(on)
	end

	for i, tab in TABS do
		local button = Instance.new("TextButton")
		button.Name = "Tab_" .. tab.id
		button.LayoutOrder = i
		button.Size = UDim2.new(tab.width, -GAP, 1, 0)
		button.AutoButtonColor = false
		button.BackgroundColor3 = INK
		button.BackgroundTransparency = 0.94
		button.BorderSizePixel = 0
		button.FontFace = Parts.BOLD
		button.TextColor3 = MUTED
		button.Text = ""
		button.ZIndex = 7
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = button
		fitText(button, 16)
		button.Activated:Connect(function()
			if tab.id == "hide" then
				setHidden(not hidden)
			else
				open(tab.id)
			end
		end)
		button.Parent = bar
		buttons[tab.id] = button
	end
	buttons.swag.Text = "SWAG TABLE"
	buttons.ranks.Text = "LEADERBOARD"
	buttons.hide.Text = "HIDE MENU"

	local function refresh()
		local profile = ProfileClient.get()
		credits.Text = ProfileClient.formatNumber(profile.credits) .. " CR"
		local stack = MetaConfig.find("stack", profile.equipped.stack or "")
		buttons.stack.Text = "ROLE: " .. string.upper(if stack then stack.name else "none")
		buttons.lore.Text = string.format("LORE %d/%d", ProfileClient.loreCount(), LoreConfig.COUNT)
		local party = if typeof(lastState) == "table" then lastState.party else nil
		local level = if typeof(party) == "table" and typeof(party.night) == "number" then party.night else 1
		buttons.night.Text = string.format("NIGHT %d: %s", level, string.upper(MetaConfig.night(level).name))
		local now = active
		local panel = if now then panels[now] else nil
		if panel then
			panel.refresh(lastState)
		end
	end

	local stopListening = ProfileClient.onChanged(refresh)
	paint()
	refresh()
	ProfileClient.resync()

	return {
		update = function(state: any)
			lastState = state
			refresh()
		end,
		destroy = function()
			stopListening()
		end,
	}
end

return MetaBar
