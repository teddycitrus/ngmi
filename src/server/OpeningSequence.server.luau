--!strict
--------------------------------------------------------------------------------
-- OpeningSequence.server.luau
-- The keynote that opens the evening act at 9 PM (and the admin-only DAY1).
-- It plays on the ladder levels in NightConfig.Evening.keynoteLevels; later
-- nights skip straight to the evening. When it plays, the named NPCs (and the player)
-- are gathered in the ground-floor auditorium: the organizer gives a short
-- welcome talk at the lectern while everyone else is seated facing the stage.
-- A cinematic plays on each client (CutsceneManager "opening", shot list in
-- Shared.OpeningCinematic): an establishing crane on the building, then cuts
-- around the hall while the organizer gestures through each line. Afterwards
-- the NPCs get up and disperse to their own floors so the hackathon can begin.
--
-- This script only repositions the NPC models that NPCManager spawns; it never
-- owns their lifecycle, so the two scripts don't fight.
--------------------------------------------------------------------------------

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local NightConfig = require(ReplicatedStorage.Shared.NightConfig)
local RigFactory = require(script.Parent.RigFactory)
local NPCSteer = require(script.Parent.NPCSteer)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local CutsceneTrigger = Remotes:WaitForChild("CutsceneTrigger") :: RemoteEvent
local OpeningReady = Remotes:WaitForChild("OpeningReady") :: RemoteEvent

--------------------------------------------------------------------------------
-- Auditorium geometry — mirrors MapBuilder's AUD block on the ground floor.
--------------------------------------------------------------------------------
local AUD = { minX = -152, maxX = 48, minZ = -92, maxZ = -17 }
local FLOOR_Y = 0
local CX = (AUD.minX + AUD.maxX) / 2 -- -52
local STAGE_Z1 = AUD.minZ + 19 -- -73  (front edge of the stage)
-- The organizer stands ON the stage, just BEHIND the lectern (which is placed at
-- x=CX-14 by MapBuilder) so the podium reads as in front of her, not covering her.
-- y≈5 puts an R15 rig's feet on the 2-high stage.
local SPEAKER_POS = Vector3.new(CX - 14, FLOOR_Y + 5, STAGE_Z1 - 5.5)

-- The organizer's welcome lines (shown as captions during the cinematic).
-- The opening is a new-player guide in plain words, for players who have
-- never coded: the goal, your desk, mentors, running. (Deliberately says
-- nothing about the NGMIs.) Each line is recorded (tools/audio/keynote.py);
-- the caption text must match the recording's caption exactly.
local ORG_LINES = {
	"Welcome to VesperHacks! Tonight you build an app, and at six A.M. you show it off.",
	"Your desk has a glowing marker over it. Go there and type the code on the screen.",
	"Finish five parts of your app before six A.M., then bring it back to this stage.",
	"Stuck? Ask a mentor. There's one on every floor.",
	"Hold Shift to run. Just watch your energy bar.",
	"And a huge thank you to our sponsor, NimbusCloud. Their AI is helping every team tonight.",
	"That's it! Demos are at six. Now go build something. Good luck, everyone!",
}

-- What the projector shows behind her, one slide per line.
local ORG_SLIDES = {
	"VesperHacks 2026\nBuild an app tonight.",
	"Find your desk.\nFollow the marker.",
	"Finish 5 parts.\nDemos at 6:00 AM.",
	"Stuck?\nAsk a mentor.",
	"Hold SHIFT to run.\nWatch your energy.",
	"Powered by\nNimbusCloud",
	"Go build something.",
}

-- The organizer's body language, one gesture per line (SpeakerChoreo.GESTURES).
-- "sprint" also walks her out from behind the lectern to SPEAKER_MARK.
local ORG_GESTURES = { "welcome", "point", "emphasis", "shrug_sweep", "sprint", "present", "cheer" }

-- Seconds of exterior establishing shot before the talk begins.
local INTRO_SECONDS = 4.5
-- Each client builds the crowd, downloads every asset and renders every shot
-- once under a black cover, then reports ready. The scene starts when all
-- have (or this many seconds pass, so one stuck client can't hold the rest).
local READY_TIMEOUT = 45
-- Seconds between the go signal and the first frame, so it reaches everyone.
local GO_LEAD = 0.4
-- Seconds each caption stays on screen. Each slot fits Sarah's recorded
-- line (5.8, 4.3, 5.2, 3.2, 2.5, 6.1, 5.1 s) with a breath after it, and is
-- long enough to read.
local LINE_SECONDS = { 7.2, 5.8, 6.6, 4.6, 4.6, 7.6, 7.0 }
local talkSeconds = 0
for _, s in LINE_SECONDS do
	talkSeconds += s
end

-- Centre stage, clear of the lectern, where she delivers the second half.
local SPEAKER_MARK = Vector3.new(CX - 4, FLOOR_Y + 5, STAGE_Z1 - 4)

-- Establishing crane up the south facade, from the plaza.
local EXTERIOR = {
	from = Vector3.new(-70, 4, -228),
	to = Vector3.new(-40, 38, -195),
	look = Vector3.new(-30, 24, -100),
}

-- Where the player is seated for the talk.
local PLAYER_SEAT_NEAR = Vector3.new(CX + 8, 9, -30)

-- the seven NPCs that take a seat (the organizer presents instead)
local SEATED_IDS = {
	"npc_judge_priya",
	"npc_sponsor_jordan",
	"npc_mentor_dev",
	"npc_volunteer_max",
	"npc_hacker_alex",
	"npc_rival_sam",
	"npc_security_ron",
}
local ALL_IDS = {
	"npc_organizer_sarah",
	"npc_judge_priya",
	"npc_sponsor_jordan",
	"npc_mentor_dev",
	"npc_volunteer_max",
	"npc_hacker_alex",
	"npc_rival_sam",
	"npc_security_ron",
}

local playedOpening = false

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------
local function getNPC(id: string): Model?
	local folder = workspace:FindFirstChild("NPCs")
	if not folder then
		return nil
	end
	local m = folder:FindFirstChild(id)
	if m and m:IsA("Model") then
		return m
	end
	return nil
end

local function setPromptEnabled(model: Model, enabled: boolean)
	local root = model:FindFirstChild("HumanoidRootPart")
	local prompt = root and root:FindFirstChild("DialoguePrompt")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Enabled = enabled
	end
end

local function stopAnimTracks(humanoid: Humanoid)
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		for _, t in animator:GetPlayingAnimationTracks() do
			t:Stop()
		end
	end
end

--- Collect the auditorium bench Seats, sorted front (near the stage) → back.
local function collectBenches(): { Seat }
	local benches: { Seat } = {}
	local map = workspace:FindFirstChild("Map")
	if not map then
		return benches
	end
	for _, d in map:GetDescendants() do
		if d:IsA("Seat") and d.Name == "BenchSeat" then
			local p = d.Position
			if p.X >= AUD.minX and p.X <= AUD.maxX and p.Z >= AUD.minZ and p.Z <= AUD.maxZ and p.Y < 16 then
				table.insert(benches, d)
			end
		end
	end
	table.sort(benches, function(a, b)
		return a.Position.Z < b.Position.Z
	end)
	return benches
end

-- Every Seat that has been under the current workspace.Map, so the watchdog and
-- the pew re-enable don't walk the whole venue. A superset: forEachMapBench
-- re-checks the name and that the seat is still inside the Map.
local trackedMap: Instance? = nil
local mapSeats: { [Seat]: true } = {}
local mapSeatConn: RBXScriptConnection? = nil

local function currentMapSeats(): (Instance?, { [Seat]: true })
	local map = workspace:FindFirstChild("Map")
	if map ~= trackedMap then
		if mapSeatConn then
			mapSeatConn:Disconnect()
			mapSeatConn = nil
		end
		table.clear(mapSeats)
		trackedMap = map
		if map then
			for _, d in map:GetDescendants() do
				if d:IsA("Seat") then
					mapSeats[d] = true
				end
			end
			mapSeatConn = map.DescendantAdded:Connect(function(d)
				if d:IsA("Seat") then
					mapSeats[d] = true
				end
			end)
		end
	end
	return map, mapSeats
end

--- Calls fn for each Seat named BenchSeat currently inside workspace.Map.
local function forEachMapBench(fn: (Seat) -> ())
	local map, seats = currentMapSeats()
	if not map then
		return
	end
	local benches: { Seat } = {}
	for seat in seats do
		if not seat:IsDescendantOf(map) then
			seats[seat] = nil
		elseif seat.Name == "BenchSeat" then
			table.insert(benches, seat)
		end
	end
	for _, bench in benches do
		fn(bench)
	end
end

local function homeMarkerFor(id: string): BasePart?
	for _, m in CollectionService:GetTagged(GameConfig.TAGS.NPC_SPAWN) do
		if m:IsA("BasePart") and m.Name == id then
			return m
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- The sequence
--------------------------------------------------------------------------------
local function runOpening()
	-- If the admin jumped straight to a later phase (e.g. skipping to Night 2),
	-- the DAY1 opening would collide with that jump's own cutscene — stand down.
	local sc = ServerStorage:FindFirstChild("ServerComm")
	if sc and sc:GetAttribute("SkipOpening") then
		sc:SetAttribute("SkipOpening", nil)
		print("[OpeningSequence] SkipOpening set — standing down (admin phase skip).")
		return
	end

	-- Wait for NPCManager to have spawned the cast.
	local deadline = os.clock() + 6
	while os.clock() < deadline and not getNPC("npc_organizer_sarah") do
		task.wait(0.2)
	end

	-- Mark the whole cast as cutscene-controlled so NPCManager's idle-wander leaves
	-- them alone while we pose, seat and disperse them. Cleared per-NPC once each is
	-- relocated to its home floor at the end of the sequence.
	for _, id in ALL_IDS do
		local m = getNPC(id)
		if m then
			m:SetAttribute("CutsceneControlled", true)
		end
	end

	-- Organizer presents from the lectern, facing the audience (+Z).
	local org = getNPC("npc_organizer_sarah")
	if org then
		local r = org:FindFirstChild("HumanoidRootPart")
		local h = org:FindFirstChildOfClass("Humanoid")
		org:PivotTo(CFrame.lookAt(SPEAKER_POS, SPEAKER_POS + Vector3.new(0, 0, 1)))
		if r and r:IsA("BasePart") then
			r.Anchored = true
		end
		if h then
			stopAnimTracks(h)
		end
		setPromptEnabled(org, false)
	end

	-- Everyone else takes a front-row bench, seated facing the stage (-Z).
	-- We POSE them seated (anchor + sit animation) rather than using the bench's
	-- real Seat:Sit — a SeatWeld would otherwise stay attached and drag the whole
	-- 89-stud bench along when we later relocate each NPC to their home floor,
	-- leaving giant red benches stuck under every special NPC.
	local benches = collectBenches()
	-- A real Seat auto-grabs (welds) any Humanoid that overlaps it — so posing an
	-- NPC on the pew silently created a SeatWeld that dragged the whole bench off
	-- on dispersal. Disable the pews' auto-sit while the ceremony runs; they're
	-- re-enabled afterward so players can still sit on them.
	for _, b in benches do
		b.Disabled = true
	end
	for i, id in SEATED_IDS do
		local m = getNPC(id)
		local bench = benches[i]
		if m and bench then
			local h = m:FindFirstChildOfClass("Humanoid")
			-- Seat them at the AISLE end of their bench (not mid-pew), so when the
			-- ceremony ends they step straight into the centre aisle rather than
			-- shuffling along the length of a pew to reach it.
			local aisleX = (bench.Position.X < CX) and (CX - 8) or (CX + 8)
			local seatTop = Vector3.new(aisleX, bench.Position.Y + bench.Size.Y / 2 + 1.6, bench.Position.Z)
			m:PivotTo(CFrame.lookAt(seatTop, seatTop + Vector3.new(0, 0, -1)))
			if h then
				stopAnimTracks(h)
				RigFactory.sit(m, h) -- anchors + plays the seated pose (no weld)
			end
			setPromptEnabled(m, false)
		end
	end

	-- Roll the cinematic on every client. Each client builds and loads its set
	-- under a black cover and reports ready; once every one has, the go time
	-- goes out on workspace attributes and they all start together.
	local goId = HttpService:GenerateGUID(false)
	local waiting: { [Player]: boolean } = {}
	for _, plr in Players:GetPlayers() do
		waiting[plr] = true
	end
	local readyConn = OpeningReady.OnServerEvent:Connect(function(plr: Player, id: any)
		if id == goId then
			waiting[plr] = nil
		end
	end)
	local leftConn = Players.PlayerRemoving:Connect(function(plr: Player)
		waiting[plr] = nil
	end)
	-- one seat and one exit spot per player, side by side along the bench and
	-- down the hallway, so nobody is stacked on the same point
	local seated: { Player } = {}
	for plr in waiting do
		table.insert(seated, plr)
	end
	table.sort(seated, function(a, b)
		return a.UserId < b.UserId
	end)
	local seatSpots: { Vector3 } = {}
	for i in seated do
		seatSpots[i] = PLAYER_SEAT_NEAR + Vector3.new((i - 1) * 2.6, 0, 0)
	end
	for slot, plr in seated do
		CutsceneTrigger:FireClient(plr, {
			cutscene = "opening",
			goId = goId,
			lines = ORG_LINES,
			gestures = ORG_GESTURES,
			durations = LINE_SECONDS,
			intro = INTRO_SECONDS,
			aud = AUD,
			speakerPos = SPEAKER_POS,
			speakerMark = SPEAKER_MARK,
			exterior = EXTERIOR,
			seatNear = seatSpots[slot],
			otherSeats = seatSpots,
			slides = ORG_SLIDES,
			-- where to drop the player when the cutscene ends: the hallway just
			-- outside the auditorium's north door, on their feet and free to move.
			exitTo = Vector3.new(CX + (slot - 1) * 3, FLOOR_Y + 4, AUD.maxZ + 4),
			-- facing down the hallway, away from the auditorium wall
			exitLook = Vector3.new(1, 0, 0),
		})
	end

	local readyBy = os.clock() + READY_TIMEOUT
	while next(waiting) ~= nil and os.clock() < readyBy do
		task.wait(0.1)
	end
	readyConn:Disconnect()
	leftConn:Disconnect()
	workspace:SetAttribute("OpeningGoAt", workspace:GetServerTimeNow() + GO_LEAD)
	workspace:SetAttribute("OpeningGoId", goId)

	-- Let the talk play out (intro + one beat per line + the applause outro, to
	-- match the client cinematic), then everyone disperses.
	task.wait(GO_LEAD + INTRO_SECONDS + talkSeconds + 2.8)

	-- Each NPC stands, walks up the centre aisle to the north doorway, steps into
	-- the corridor and rounds the corner, then (now out of sight) is relocated to
	-- their home floor. Paths are hardcoded to the auditorium's north exit.
	-- They file out one at a time, nearest the door first (back row, then
	-- forward, organizer last), each in the aisle lane on their own side and
	-- off to their own spot down the corridor, so no two share a target.
	local order: { string } = {}
	for i = #SEATED_IDS, 1, -1 do
		table.insert(order, SEATED_IDS[i])
	end
	table.insert(order, "npc_organizer_sarah")
	local perSide = { [-1] = 0, [1] = 0 }
	for k, id in order do
		local m = getNPC(id)
		if not m then
			continue
		end
		local h = m:FindFirstChildOfClass("Humanoid")
		local r = m:FindFirstChild("HumanoidRootPart")
		if not (h and r and r:IsA("BasePart")) then
			continue
		end
		-- the side of the aisle they sit on; the organizer takes whichever
		-- side has had fewer
		local side = if r.Position.X < CX - 1
			then -1
			elseif r.Position.X > CX + 1 then 1
			elseif perSide[-1] <= perSide[1] then -1
			else 1
		perSide[side] += 1
		local laneX = CX + side * 2.5
		local cornerX = CX + side * (12 + perSide[side] * 4)
		task.delay((k - 1) * 0.9, function()
			if not m.Parent then
				return
			end
			r.Anchored = false
			setPromptEnabled(m, true)
			RigFactory.unsit(h)
			h.Sit = false
			h.Jump = true -- pops them up out of the bench Seat weld
			-- into their aisle lane at their current row
			NPCSteer.walkTo(h, r, Vector3.new(laneX, FLOOR_Y, math.min(r.Position.Z, AUD.maxZ - 8)), 3)
			-- up to the north doorway
			NPCSteer.walkTo(h, r, Vector3.new(laneX, FLOOR_Y, AUD.maxZ - 3), 5)
			-- step through into the corridor
			NPCSteer.walkTo(h, r, Vector3.new(laneX, FLOOR_Y, AUD.maxZ + 4), 3)
			-- and turn the corner to their own spot
			NPCSteer.walkTo(h, r, Vector3.new(cornerX, FLOOR_Y, AUD.maxZ + 8), 4)
			-- gone from view, send them home to their own floor
			local marker = homeMarkerFor(id)
			if marker and m.Parent then
				m:PivotTo(marker.CFrame + Vector3.new(0, 3, 0))
				h.Sit = false
			end
			-- Hand them back to NPCManager: idle-wander can take over now.
			if m.Parent then
				m:SetAttribute("CutsceneControlled", false)
			end
		end)
	end

	-- Once everyone has cleared out, re-enable the pews so players can sit on them.
	-- (The anti-drift watchdog below still snaps any stray bench home as a backup.)
	-- The last NPC leaves ~6 s after the first, so allow for the stagger.
	task.delay(20, function()
		forEachMapBench(function(bench)
			bench.Disabled = false
		end)
	end)

	print("[OpeningSequence] Opening ceremony complete — NPCs dispersing.")
end

--------------------------------------------------------------------------------
-- Trigger on DAY1 (once per match), listening on the shared phase bus.
--------------------------------------------------------------------------------
task.spawn(function()
	local serverComm = ServerStorage:WaitForChild("ServerComm")
	local phaseBus = serverComm:WaitForChild("PhaseChanged") :: BindableEvent
	phaseBus.Event:Connect(function(phase: number)
		if phase == GameConfig.Phase.LOBBY or phase == GameConfig.Phase.DAY3 then
			playedOpening = false -- once per match
		elseif phase == GameConfig.Phase.DAY1 and not playedOpening then
			playedOpening = true
			task.spawn(runOpening)
		elseif phase == GameConfig.Phase.NIGHT2 and not playedOpening then
			playedOpening = true
			local night = ReplicatedStorage:FindFirstChild("Night")
			local level = night and night:GetAttribute("Level")
			if NightConfig.Evening.keynoteLevels[if typeof(level) == "number" then level else 1] then
				task.spawn(runOpening)
			end
		end
	end)
	print("[OpeningSequence] Ready, waiting for the night to open.")
end)

--------------------------------------------------------------------------------
-- Bench anti-drift watchdog.
-- A SeatWeld can drag an 89-stud auditorium bench across the map when whoever's
-- sitting on it gets teleported. We record each bench's build-time home and snap
-- any drifted bench straight back (clearing the weld/occupant first), so a stray
-- red bench can never end up stuck to an NPC or the player.
--------------------------------------------------------------------------------
task.spawn(function()
	local homes: { [Seat]: CFrame } = {}
	while true do
		forEachMapBench(function(bench)
			if not homes[bench] then
				homes[bench] = bench.CFrame -- first sighting = home (auditorium)
			elseif (bench.Position - homes[bench].Position).Magnitude > 2 then
				local occ = bench.Occupant
				if occ then
					occ.Sit = false
				end
				local weld = bench:FindFirstChild("SeatWeld")
				if weld then
					weld:Destroy()
				end
				bench.Anchored = true
				bench.CFrame = homes[bench]
			end
		end)
		task.wait(2)
	end
end)
