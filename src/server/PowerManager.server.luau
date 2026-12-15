--!strict
--------------------------------------------------------------------------------
-- PowerManager.server.luau
-- Floor power for the night.
--
-- The night opens with the lights on. At midnight (NightHour bus with 0, or
-- workspace NightReleased turning true) every floor goes dark: FloorPower0/1/2
-- become false, the ceiling lights die and each floor's electrical panel is
-- outlined. Solving a panel's wire puzzle (or a Backend player's hold) repairs
-- it; once every panel on a floor is repaired the floor has power again, on a
-- limping grid. The storm can trip a powered floor off again at any time
-- (TripBreaker bus, floor index), which resets that floor's panels, so a panel
-- can be repaired many times in one night.
--
-- Terminals and elevators gate on FloorPower<n>. Server racks are the
-- optional objective (Power/Racks): repairable on a powered floor, and
-- AllServersRestored is the signal that every one is done. Nothing else waits
-- on them.
--
-- A puzzle repair counts only for the panel InteractionManager opened it on
-- (see Wiring). The sabotage brown-out lives in Power/Flicker.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local NightConfig = require(ReplicatedStorage.Shared.NightConfig)
local AudioPlayer = require(ReplicatedStorage.Shared.Audio.Player)
local ServerComm = require(script.Parent:WaitForChild("ServerComm"))
local TAGS = GameConfig.TAGS
local NIGHT2 = GameConfig.Phase.NIGHT2

local Flicker = require(script.Parent:WaitForChild("Power"):WaitForChild("Flicker"))
local Lights = require(script.Parent:WaitForChild("Power"):WaitForChild("Lights"))
local Racks = require(script.Parent:WaitForChild("Power"):WaitForChild("Racks"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local PanelRepaired = Remotes:WaitForChild("PanelRepaired") :: RemoteEvent
local QuestUpdate = Remotes:WaitForChild("QuestUpdate") :: RemoteEvent

--- Push an objective's live state to every client's objectives panel.
local function fireObjective(id: string, text: string, completed: boolean)
	for _, plr in Players:GetPlayers() do
		QuestUpdate:FireClient(plr, {
			id = id,
			name = id,
			description = "",
			progress = completed and 1 or 0,
			target = 1,
			completed = completed,
			active = true,
			text = text,
		})
	end
end

local function floorIndex(y: number): number
	return math.clamp(math.floor(y / 18), 0, 2)
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
type LightState = Flicker.LightState
type PanelState = { part: BasePart, floor: number, fixed: boolean, highlight: Highlight? }

local lights: { LightState } = {}
local panels: { PanelState } = {}
-- Colour each panel had before its first repair, so it can go back to grey.
local panelBaseColor: { [BasePart]: Color3 } = {}
local active = false
local blackedOut = false -- midnight has happened this night

local FIXED_COLOR = Color3.fromRGB(80, 200, 80)
-- Even with a floor's power restored the grid is limping: only this fraction
-- of its lights come back. A floor whose racks are all shut down gets them all.
local FLOOR_LIT_FRACTION = 0.35

local function floorPowered(f: number): boolean
	return workspace:GetAttribute("FloorPower" .. f) == true
end

local function panelsFixed(): number
	local n = 0
	for _, panel in panels do
		if panel.fixed then
			n += 1
		end
	end
	return n
end

local function panelObjText(): string
	return string.format("Restore the power: fix panels (%d/%d)", panelsFixed(), #panels)
end
local function serverObjText(): string
	return string.format("Repair the servers (%d/%d)", Racks.fixed(), Racks.count())
end

--- Publish whether every panel and every rack is done. AllServersRestored is
--- the optional objective's signal; the other two are kept for older readers.
local function refreshNightSystems()
	local allPower = panelsFixed() >= #panels
	-- Never vacuously true: the Director reads AllServersRestored as the true ending.
	local allServers = Racks.count() > 0 and Racks.fixed() >= Racks.count()
	workspace:SetAttribute("AllPowerRestored", allPower)
	workspace:SetAttribute("AllServersRestored", allServers)
	workspace:SetAttribute("NightSystemsRestored", allPower and allServers)
end

local function isHuman(player: Player): boolean
	return player:GetAttribute("Downed") ~= true and player:GetAttribute("Turned") ~= true
end

local function playAt(part: BasePart, key: string, fallback: string)
	pcall(function()
		local opts = { parent = part, maxDistance = 240, volume = 1 }
		if not AudioPlayer.play(key, opts) then
			AudioPlayer.play(fallback, opts)
		end
	end)
end

--------------------------------------------------------------------------------
-- Lights
--------------------------------------------------------------------------------
local function lightFloor(f: number)
	if workspace:GetAttribute("FloorSecured" .. f) == true then
		Lights.restore(lights, f)
		return
	end
	Lights.partial(lights, f, FLOOR_LIT_FRACTION)
end

--------------------------------------------------------------------------------
-- Panels
--------------------------------------------------------------------------------
local function dropHighlight(panel: PanelState)
	if panel.highlight then
		panel.highlight:Destroy()
		panel.highlight = nil
	end
end

--- A panel in its working state: prompt off, no outline.
local function markPanelFixed(panel: PanelState, color: Color3?)
	panel.fixed = true
	dropHighlight(panel)
	panel.part:SetAttribute("IsRepaired", true)
	local prompt = panel.part:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = false
	end
	panel.part.Color = color or panelBaseColor[panel.part] or panel.part.Color
end

--- A tripped panel: grey, outlined through walls, prompt on.
local function markPanelBroken(panel: PanelState)
	panel.fixed = false
	panel.part:SetAttribute("IsRepaired", nil)
	panel.part.Color = panelBaseColor[panel.part] or panel.part.Color
	local prompt = panel.part:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = true
	end
	if not panel.highlight then
		local hl = Instance.new("Highlight")
		hl.Name = "PanelHighlight"
		hl.FillColor = Color3.fromRGB(255, 95, 40)
		hl.OutlineColor = Color3.fromRGB(255, 210, 130)
		hl.FillTransparency = 0.45
		hl.OutlineTransparency = 0
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Adornee = panel.part
		hl.Parent = panel.part
		panel.highlight = hl
	end
end

local function setupPanels()
	for _, panel in panels do
		dropHighlight(panel)
	end
	table.clear(panels)
	for _, p in CollectionService:GetTagged(TAGS.ELECTRICAL_PANEL) do
		if p:IsA("BasePart") then
			if not panelBaseColor[p] then
				panelBaseColor[p] = p.Color
			end
			local panel: PanelState = { part = p, floor = floorIndex(p.Position.Y), fixed = true, highlight = nil }
			table.insert(panels, panel)
			markPanelFixed(panel) -- the power is on until midnight
		end
	end
end

local function floorPanel(f: number): BasePart?
	for _, panel in panels do
		if panel.floor == f then
			return panel.part
		end
	end
	return nil
end

local function fireObjectives()
	if not blackedOut then
		return
	end
	fireObjective("repair_panels", panelObjText(), panelsFixed() >= #panels)
	fireObjective("repair_servers", serverObjText(), Racks.count() > 0 and Racks.fixed() >= Racks.count())
end

local function restoreFloorPower(f: number)
	lightFloor(f)
	workspace:SetAttribute("FloorPower" .. f, true)
	Racks.enableFloor(f)
	local part = floorPanel(f)
	if part then
		playAt(part, "sfx_breaker_on", "sfx_power_up")
	end
	print(string.format("[PowerManager] Floor %d power restored.", f))
end

--- Cut a powered floor: lights out, panels reset, racks dead.
local function tripFloor(f: number)
	if not active or not floorPowered(f) then
		return
	end
	workspace:SetAttribute("FloorPower" .. f, false)
	for _, ls in lights do
		if ls.floor == f then
			Lights.set(ls, "off")
		end
	end
	local any = false
	for _, panel in panels do
		if panel.floor == f then
			any = true
			markPanelBroken(panel)
		end
	end
	Racks.disableFloor(f)
	local part = floorPanel(f)
	if part then
		playAt(part, "sfx_breaker_trip", "sfx_power_down")
	end
	refreshNightSystems()
	fireObjectives()
	print(string.format("[PowerManager] Floor %d breaker tripped.", f))
	if not any then
		-- No panel to repair on this floor: don't leave it dark for the night.
		warn(string.format("[PowerManager] Floor %d has no electrical panel; restoring its power.", f))
		task.delay(8, function()
			if active and not floorPowered(f) then
				restoreFloorPower(f)
			end
		end)
	end
end

--- Repair one panel: backup lights nearby, then the whole floor once every
--- panel on it is repaired.
local function applyPanelFix(best: PanelState)
	if best.fixed or not active then
		return
	end
	markPanelFixed(best, FIXED_COLOR)

	local floorDone = true
	for _, panel in panels do
		if panel.floor == best.floor and not panel.fixed then
			floorDone = false
		end
	end
	if floorDone then
		restoreFloorPower(best.floor)
	else
		-- backup power: about a fifth of the floor's dark lights, nearest first
		local dark: { LightState } = {}
		for _, ls in lights do
			if ls.floor == best.floor and not ls.on then
				table.insert(dark, ls)
			end
		end
		table.sort(dark, function(a, b)
			return (a.part.Position - best.part.Position).Magnitude < (b.part.Position - best.part.Position).Magnitude
		end)
		for i = 1, math.min(math.max(1, math.floor(#dark / 5)), #dark) do
			Lights.set(dark[i], "backup")
		end
	end
	refreshNightSystems()
	fireObjectives()
end

local function fixPanelByPart(part: Instance)
	for _, panel in panels do
		if panel.part == part then
			applyPanelFix(panel)
			return
		end
	end
end

--------------------------------------------------------------------------------
-- Racks
--------------------------------------------------------------------------------
local function onRackFixed(rack: Racks.Rack)
	refreshNightSystems()
	fireObjectives()
	-- Every rack on this floor shut down: the floor is secured (NGMIController
	-- drives the NGMIs off it) and its lights come all the way back.
	if Racks.floorDone(rack.floor) then
		workspace:SetAttribute("FloorSecured" .. rack.floor, true)
		if floorPowered(rack.floor) then
			Lights.restore(lights, rack.floor)
		end
	end
end

--------------------------------------------------------------------------------
-- Wiring
--------------------------------------------------------------------------------
-- The puzzle runs on the client, so its "solved" report is only accepted for
-- the panel InteractionManager opened it on (prompt range, wall check), from
-- that player, once, no sooner than PUZZLE_MIN_SECONDS and while still nearby.
local PUZZLE_MIN_SECONDS = 1.5
local PUZZLE_MAX_SECONDS = 180
local PUZZLE_REACH = 16
local openPuzzles: { [Player]: { part: BasePart, openedAt: number } } = {}

local function nearPart(player: Player, part: BasePart): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return hrp ~= nil and hrp:IsA("BasePart") and (hrp.Position - part.Position).Magnitude <= PUZZLE_REACH
end

ServerComm.bus("PanelPuzzleOpened").Event:Connect(function(player: Player, part: Instance)
	if typeof(part) == "Instance" and part:IsA("BasePart") then
		openPuzzles[player] = { part = part, openedAt = os.clock() }
	end
end)

PanelRepaired.OnServerEvent:Connect(function(player: Player, panelId: unknown)
	local session = openPuzzles[player]
	openPuzzles[player] = nil
	if not (active and session) or panelId ~= session.part.Name then
		return
	end
	local elapsed = os.clock() - session.openedAt
	if elapsed < PUZZLE_MIN_SECONDS or elapsed > PUZZLE_MAX_SECONDS then
		return
	end
	if not isHuman(player) or not nearPart(player, session.part) then
		return
	end
	fixPanelByPart(session.part)
end)

-- Backend stack: InteractionManager fires this when a Backend player's prompt
-- on a panel completes (their client holds it backendRepairSeconds). No puzzle.
ServerComm.bus("PanelBypass").Event:Connect(function(player: Player, part: Instance)
	if not active or typeof(part) ~= "Instance" or not part:IsA("BasePart") then
		return
	end
	if player:GetAttribute("Stack") ~= "backend" or not isHuman(player) or not nearPart(player, part) then
		return
	end
	fixPanelByPart(part)
end)

Players.PlayerRemoving:Connect(function(player: Player)
	openPuzzles[player] = nil
end)

--------------------------------------------------------------------------------
-- Night
--------------------------------------------------------------------------------
local function blackout()
	if not active or blackedOut then
		return
	end
	blackedOut = true
	if not NightConfig.Power.blackoutAtMidnight then
		for f = 0, 2 do
			Racks.enableFloor(f)
		end
		fireObjectives()
		return
	end
	for f = 0, 2 do
		tripFloor(f)
	end
	print("[PowerManager] Midnight: every floor is dark.")
end

local function onNight()
	active = true
	blackedOut = false
	table.clear(openPuzzles)
	lights = Lights.gather(TAGS.CEILING_LIGHT)
	Lights.restore(lights)
	for f = 0, 2 do
		workspace:SetAttribute("FloorPower" .. f, true)
		workspace:SetAttribute("FloorSecured" .. f, nil)
	end
	setupPanels()
	Racks.setup(function(player: Player)
		return active and isHuman(player)
	end, onRackFixed)
	refreshNightSystems()

	print("[PowerManager] Night started with the power on.")
end

local function onLeaveNight()
	if not active then
		return
	end
	active = false
	blackedOut = false
	for _, panel in panels do
		dropHighlight(panel)
		panel.part:SetAttribute("IsRepaired", nil)
		panel.part.Color = panelBaseColor[panel.part] or panel.part.Color
	end
	Racks.teardown()
	Lights.restore(lights)
	for f = 0, 2 do
		workspace:SetAttribute("FloorPower" .. f, true)
		workspace:SetAttribute("FloorSecured" .. f, nil)
	end
end

workspace:GetAttributeChangedSignal("NightReleased"):Connect(function()
	if workspace:GetAttribute("NightReleased") == true then
		blackout()
	end
end)

ServerComm.bus("NightHour").Event:Connect(function(hour: unknown)
	if typeof(hour) == "number" and hour >= 0 then
		blackout() -- a no-op after the first
	end
end)

ServerComm.bus("TripBreaker").Event:Connect(function(floor: unknown)
	if typeof(floor) == "number" and floor == math.floor(floor) and floor >= 0 and floor <= 2 then
		tripFloor(floor)
	end
end)

ServerComm.bus("PhaseChanged").Event:Connect(function(phase: unknown)
	if phase == NIGHT2 then
		onNight()
	else
		onLeaveNight()
	end
end)

-- Sabotage brown-out, published server-side by GameStateManager.
ServerComm.bus("SabotageTriggered").Event:Connect(function(floor: number?, duration: number?)
	if active then
		Flicker.start(lights, duration or Flicker.DEFAULT_SECONDS, floor)
	end
end)

print("[PowerManager] Ready, waiting for NIGHT2.")
