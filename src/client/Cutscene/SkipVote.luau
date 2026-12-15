--!strict
--------------------------------------------------------------------------------
-- Cutscene/SkipVote.luau
-- The "Hold X to skip (1/3)" prompt on a non-gameplay cutscene, and the
-- client half of the majority vote (server/Night/SkipVote).
--
--   local close = SkipVote.open("ending", gui, function() ... end)
--   ...
--   close()   -- the cutscene ended by itself
--
-- The callback runs once, when the server reports that a majority voted. If
-- the server never answers a vote (its script is missing, or it does not know
-- this cutscene is playing), the vote skips for this player only, so nobody is
-- ever stuck in a scene they asked to leave.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local UITheme = require(Shared:WaitForChild("UITheme"))

local HOLD_SECONDS = 0.7
local ACK_SECONDS = 2.5

local SkipVote = {}

type Active = {
	id: string,
	votes: number,
	needed: number,
	voted: boolean,
	acked: boolean,
	refresh: () -> (),
	skip: () -> (),
}

local active: Active? = nil
local voteRemote: RemoteEvent? = nil

-- Net.remote waits for the server to create the remote, so resolve both off
-- the main thread; until then a vote falls back to a local skip.
task.spawn(function()
	local vote = Net.remote("CutsceneSkipVote")
	voteRemote = vote
	vote.OnClientEvent:Connect(function(data: any)
		local a = active
		if not a or typeof(data) ~= "table" or data.id ~= a.id then
			return
		end
		if typeof(data.votes) == "number" and typeof(data.needed) == "number" then
			a.votes, a.needed = data.votes, data.needed
			if a.voted and data.votes > 0 then
				a.acked = true
			end
			a.refresh()
		end
	end)
end)
task.spawn(function()
	Net.remote("CutsceneSkipped").OnClientEvent:Connect(function(id: any)
		local a = active
		if a and id == a.id then
			a.skip()
		end
	end)
end)

--- True when the player's main input is a touch screen.
function SkipVote.isTouch(): boolean
	local ok, touch = pcall(function(): boolean
		return (UserInputService :: any).PreferredInput == (Enum :: any).PreferredInput.Touch
	end)
	if ok then
		return touch
	end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

function SkipVote.open(id: string, gui: ScreenGui, onSkipped: () -> ()): () -> ()
	local conns: { RBXScriptConnection } = {}
	local closed = false
	local touch = SkipVote.isTouch()

	local holder = Instance.new("Frame")
	holder.Name = "SkipVote"
	holder.AnchorPoint = Vector2.new(1, 1)
	holder.Position = UDim2.new(1, -UITheme.Margin, 1, -UITheme.Margin)
	holder.Size = UDim2.fromOffset(240, 36)
	holder.BackgroundTransparency = 1
	holder.ZIndex = 50
	holder.Parent = gui

	local text: TextLabel | TextButton
	if touch then
		local button = UITheme.button(holder, "", 36)
		button.ZIndex = 50
		text = button
	else
		local l = UITheme.label(holder, { size = 14, color = UITheme.Color.Dim, alignX = Enum.TextXAlignment.Right })
		l.Size = UDim2.new(1, 0, 1, -4)
		l.ZIndex = 50
		text = l
	end

	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(1, 1)
	bar.Position = UDim2.fromScale(1, 1)
	bar.Size = UDim2.new(0, 0, 0, 2)
	bar.BackgroundColor3 = UITheme.Color.Text
	bar.BorderSizePixel = 0
	bar.ZIndex = 51
	bar.Parent = holder

	local function close()
		if closed then
			return
		end
		closed = true
		for _, c in conns do
			c:Disconnect()
		end
		table.clear(conns)
		holder:Destroy()
	end

	local state: Active
	state = {
		id = id,
		votes = 0,
		needed = #Players:GetPlayers() // 2 + 1,
		voted = false,
		acked = false,
		refresh = function()
			if closed then
				return
			end
			local count = string.format("(%d/%d)", state.votes, state.needed)
			if state.voted then
				text.Text = "Skip vote sent " .. count
			elseif touch then
				text.Text = "Skip " .. count
			else
				text.Text = "Hold X to skip " .. count
			end
		end,
		skip = function()
			if closed then
				return
			end
			if active == state then
				active = nil
			end
			close()
			onSkipped()
		end,
	}
	active = state
	state.refresh()

	local function vote()
		if closed or state.voted then
			return
		end
		state.voted = true
		state.refresh()
		local remote = voteRemote
		if not remote then
			state.skip()
			return
		end
		remote:FireServer(id)
		task.delay(ACK_SECONDS, function()
			if not closed and not state.acked then
				state.skip()
			end
		end)
	end

	if touch then
		table.insert(conns, (text :: TextButton).Activated:Connect(vote))
	else
		local heldSince: number? = nil
		local function isSkipKey(input: InputObject): boolean
			return input.KeyCode == Enum.KeyCode.X or input.KeyCode == Enum.KeyCode.ButtonX
		end
		table.insert(
			conns,
			UserInputService.InputBegan:Connect(function(input: InputObject)
				if isSkipKey(input) and not state.voted then
					heldSince = os.clock()
				end
			end)
		)
		table.insert(
			conns,
			UserInputService.InputEnded:Connect(function(input: InputObject)
				if isSkipKey(input) then
					heldSince = nil
				end
			end)
		)
		table.insert(
			conns,
			RunService.Heartbeat:Connect(function()
				local since = heldSince
				local u = if since then math.clamp((os.clock() - since) / HOLD_SECONDS, 0, 1) else 0
				bar.Size = UDim2.new(u, 0, 0, 2)
				if u >= 1 then
					heldSince = nil
					vote()
				end
			end)
		)
	end

	return function()
		if active == state then
			active = nil
		end
		close()
	end
end

return SkipVote
