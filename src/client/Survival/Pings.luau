--!strict
--------------------------------------------------------------------------------
-- Survival/Pings.luau
-- Client side of pings. G (or the PING touch button) asks the server for a
-- marker where the camera is looking; PingShown draws it for pingSeconds.
-- A normal marker is depth-tested, so walls hide it; a PM's marker arrives
-- with `through` set and draws on top of everything. Turned players cannot
-- ping (the server drops theirs and sends them none).
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local NightConfig = require(Shared:WaitForChild("NightConfig"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Net = require(Shared:WaitForChild("Net"))
local AudioPlayer = require(Shared:WaitForChild("Audio"):WaitForChild("Player"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local CFG = NightConfig.Survival
local PING_KEY = Enum.KeyCode.G
local RAY_LENGTH = 300
local SURFACE_LIFT = 0.75 -- studs off the surface, so the wall it sits on does not hide it
local MAX_MARKERS = 8

type Marker = { part: Part, label: TextLabel, name: string, dieAt: number }

local Pings = {}

local markers: { Marker } = {}
local lastSent = 0
local folder: Folder? = nil
local phaseValue: IntValue? = nil
local pingRemote: RemoteEvent? = nil

local function nightActive(): boolean
	return phaseValue ~= nil and phaseValue.Value == GameConfig.Phase.NIGHT2
end

local function canPing(): boolean
	return nightActive() and player:GetAttribute("Turned") ~= true
end

local function markerFolder(): Folder
	local f = folder
	if not (f and f.Parent) then
		f = Instance.new("Folder")
		f.Name = "PingMarkers"
		f.Parent = workspace
		folder = f
	end
	return f
end

local function request()
	if not canPing() then
		return
	end
	local now = os.clock()
	if now - lastSent < CFG.pingCooldown then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { markerFolder() }
	if player.Character then
		table.insert(ignore, player.Character)
	end
	params.FilterDescendantsInstances = ignore
	local origin = camera.CFrame.Position
	local hit = workspace:Raycast(origin, camera.CFrame.LookVector * RAY_LENGTH, params)
	if not hit then
		return
	end
	local remote = pingRemote
	if not remote then
		return
	end
	lastSent = now
	remote:FireServer(hit.Position + hit.Normal * SURFACE_LIFT)
end

local function removeMarker(marker: Marker)
	local index = table.find(markers, marker)
	if index then
		table.remove(markers, index)
	end
	marker.part:Destroy()
end

local function show(userId: unknown, pos: unknown, through: unknown, seconds: unknown)
	if typeof(pos) ~= "Vector3" or player:GetAttribute("Turned") == true then
		return
	end
	local life = if type(seconds) == "number" then seconds else CFG.pingSeconds
	local sender = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	local name = if sender then sender.DisplayName else "Ping"

	-- One marker per sender, and a cap on the total.
	for i = #markers, 1, -1 do
		if markers[i].name == name then
			removeMarker(markers[i])
		end
	end
	while #markers >= MAX_MARKERS do
		removeMarker(markers[1])
	end

	local part = Instance.new("Part")
	part.Name = "Ping"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Position = pos :: Vector3

	local board = Instance.new("BillboardGui")
	board.Name = "Marker"
	board.Size = UDim2.fromOffset(140, 46)
	board.StudsOffsetWorldSpace = Vector3.new(0, 0.6, 0)
	board.AlwaysOnTop = through == true
	board.LightInfluence = 0
	board.MaxDistance = RAY_LENGTH + 100
	board.ResetOnSpawn = false
	board.Adornee = part
	board.Parent = part

	local diamond = Instance.new("Frame")
	diamond.Name = "Diamond"
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Position = UDim2.new(0.5, 0, 0, 12)
	diamond.Size = UDim2.fromOffset(12, 12)
	diamond.Rotation = 45
	diamond.BackgroundColor3 = UITheme.Color.Warn
	diamond.BorderSizePixel = 0
	diamond.Parent = board
	UITheme.outline(diamond, 0.4, UITheme.Color.Shadow)

	local label = UITheme.label(board, {
		text = name,
		size = 13,
		font = UITheme.Font.Medium,
		alignX = Enum.TextXAlignment.Center,
	})
	label.Name = "Label"
	label.Position = UDim2.fromOffset(0, 24)
	label.Size = UDim2.new(1, 0, 0, 18)

	part.Parent = markerFolder()

	-- A small pop so a new marker catches the eye.
	diamond.Size = UDim2.fromOffset(26, 26)
	TweenService:Create(diamond, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(12, 12),
	}):Play()

	table.insert(markers, { part = part, label = label, name = name, dieAt = os.clock() + life })
	AudioPlayer.play("sfx_ping", { volume = 0.6 })
end

local function buildTouchButton()
	local gui = Instance.new("ScreenGui")
	gui.Name = "PingTouch"
	gui.DisplayOrder = 20
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui

	local button = Instance.new("TextButton")
	button.Name = "Ping"
	button.AutoButtonColor = false
	button.AnchorPoint = Vector2.new(1, 0.5)
	button.Size = UDim2.fromOffset(56, 56)
	button.Position = UDim2.new(1, -(UITheme.Margin + 12), 0.5, -30)
	button.BorderSizePixel = 0
	button.BackgroundColor3 = UITheme.Color.Surface
	button.BackgroundTransparency = UITheme.Alpha.Surface
	button.TextColor3 = UITheme.Color.Text
	button.Text = "PING"
	button.TextSize = 12
	button.FontFace = UITheme.Font.Bold
	button.Parent = gui
	UITheme.corner(button, 28)
	UITheme.outline(button)
	button.Activated:Connect(request)

	local function sync()
		gui.Enabled = UserInputService.PreferredInput == Enum.PreferredInput.Touch and canPing()
	end
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(sync)
	player:GetAttributeChangedSignal("Turned"):Connect(sync)
	sync()
	return sync
end

function Pings.start()
	local syncButton = buildTouchButton()

	task.spawn(function()
		local value = ReplicatedStorage:WaitForChild("CurrentPhase", 60)
		if value and value:IsA("IntValue") then
			phaseValue = value
			value.Changed:Connect(function()
				syncButton()
				if not nightActive() then
					for i = #markers, 1, -1 do
						removeMarker(markers[i])
					end
				end
			end)
			syncButton()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if not gameProcessed and input.KeyCode == PING_KEY then
			request()
		end
	end)

	-- Net.remote waits for the server to create each remote.
	task.spawn(function()
		pingRemote = Net.remote("Ping")
		Net.remote("PingShown").OnClientEvent:Connect(show)
	end)

	-- Distance readout and expiry, a few times a second.
	local since = 0
	RunService.Heartbeat:Connect(function(dt: number)
		if #markers == 0 then
			return
		end
		since += dt
		if since < 0.2 then
			return
		end
		since = 0
		local camera = workspace.CurrentCamera
		local now = os.clock()
		for i = #markers, 1, -1 do
			local marker = markers[i]
			if now >= marker.dieAt then
				removeMarker(marker)
			elseif camera then
				local dist = (marker.part.Position - camera.CFrame.Position).Magnitude
				marker.label.Text = string.format("%s  %d", marker.name, math.floor(dist + 0.5))
			end
		end
	end)
end

return Pings
