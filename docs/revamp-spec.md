# The All-Nighter: implementation spec

The design is in the proposal doc ("Not Gonna Make It: audit and revamp
proposal"). This file is the build contract: what each system owns, the state
it publishes and the buses and remotes between systems. Tunables live in
`src/shared/NightConfig.luau`. Read `HANDOFF.md` sections 2 and 3 before
touching code; its facts (R15 rigs have no Motor6D, render budgets, the client
remote rule in 3.7, one phase per server in 3.8) all still hold.

## 1. Match flow

A match is one night. `GameStateManager.startMatch` goes straight from LOBBY to
NIGHT2; DAY1 and DAY2 stay in the code for the admin panel and the later
daytime hub, but no match passes through them. NIGHT2 opens with the evening
act, a slow build before anything can hurt you (tunables in
`NightConfig.Clock` and `NightConfig.Evening`).

| Real time | Clock | What happens |
|---|---|---|
| 0 s | 9:00 PM | Night 1: Sarah's keynote in the auditorium (OpeningSequence), then the player is let out into the hallway. Later nights skip it: players start at their desks and Sarah says "welcome back". Lights on, crowd hacking, day music, the named NPCs walking the floors and talkable. |
| ~55 s on | 9:30 to 11:50 PM | Free roam. Objectives: find your desk (the beacon marks it), then ship your first commit. After `Evening.commitCap` commits, main is frozen until midnight. Beats: pizza (9:45), the weather and thunder (10:10), the Nimbus sponsor message (10:35), Ron says the doors lock (10:55, the clunk at 11:00), a dark figure at the end of the corridor the player is looking down, gone in a light stutter (11:03, Cutscene/Glimpse), the music fades (11:10), the lights stutter and Dev, Sam and Alex start muttering (11:20), Sarah tells everyone to stay at their desks (11:35), someone whimpering (11:46), the lights again (11:50). |
| ~330 s | 11:54 PM | The player dozes off (Cutscene/Doze). With the lids shut the server stands every human at their desk (DirectorEvening). |
| 340 s | 11:58 PM | Cold open. You wake at your desk. Sarah on the PA. |
| 370 s | 12:00 AM | Thunder, every floor blacks out, `NightReleased` is set, the named NPCs are gone. The hacker at the desk next to a player says "I'm not gonna make it" and turns in about 8 s. The Crunch is loose. |
| +120 s per hour | 1 to 4 AM | One NGMI type joins per hour (NightConfig.Monsters.unlockHour). The storm trips a breaker on one powered floor each hour. Sarah announces each hour. 1:45 AM: a monitor the player is looking at types "hi <display name>.", then "i read your commits." (Cutscene/NimbusHello, client only, once). 4 AM: Jordan's voicemail. |
| 970 s | 5:00 AM | Crunch time: alarm loop, alive cap +2, every type active, the demo room (auditorium) unlocks. |
| 1090 s | 6:00 AM | Demo. Evaluate the outcome. |

NIGHT2 lasts 1090 s (`coldOpen + 6 * secondsPerHour`); Overtime has no end time.
DAY3 is the results phase: ending cutscene, then the results screen, then back
to the lobby.

Outcome, decided by the Director:

- **Won:** all commits shipped and at least one human in the demo room at 6:00.
  If all commits are shipped after 5 AM and every human who is not downed is in
  the demo room, the demo starts at once. Humans in the demo room made it;
  humans elsewhere and turned players did not.
- **True ending:** won, and all server racks were shut down this run (the
  existing rack repair, retold as rebooting Nimbus into safe mode).
- **Lost:** 6:00 without a win, or every human downed or turned at the same
  moment.

## 2. Ownership

Every file belongs to exactly one system. Edit only your own files plus files
you create. If you need a change in someone else's file, use a bus, attribute
or remote from this spec, or note it in your report for the lead.

| System | Owns |
|---|---|
| Director | `server/GameStateManager`, `server/ProgressionManager`, `server/QuestManager`, `server/NightEncounter.server`, `server/NightBodies`, `server/OpeningSequence`, `server/LobbyReturn`, new `server/Night/Director*.luau`, `shared/GameConfig` (except the NGMI block), `client/HUDController`, `client/HUD/*`, `client/ObjectivesUI`, `client/Objectives/*`, `client/QuestUI`, `client/GameStateClient`, `client/LightingController`, `client/Lighting/*`, `shared/LightingProfiles`, `client/AtmosphereFX`, `client/StormAmbience`, `client/AdminPanel`, `shared/DebugConfig` |
| Cinematics | `client/CutsceneManager`, `client/Cutscene/*`, `client/CutsceneHide`, `client/NightEncounter.client`, `shared/OpeningCinematic`, `shared/Opening/*`, `shared/SpeakerChoreo`, `shared/NGMIChoreo`, `shared/CutsceneActors`, `shared/Cinematic/*`, `shared/CinematicCamera`, new `server/Night/SkipVote.luau` (a Script), new client cutscene files |
| Survival | `server/SurvivalManager`, `client/CameraController`, `client/Camera/*`, `client/CharacterAnimator`, `server/CrouchReplicator`, `client/HeartbeatMinigame`, new downed, revive, turned-player and ping files (server and client) |
| Terminals | `server/CodingGameServer`, `client/CodingGameUI`, `client/DeskBeacon`, `server/InteractionManager`, `server/PowerManager`, `server/Power/*`, `client/ElectricalPanelUI`, `server/ElevatorController`, new terminal and power-status files |
| Monsters | `server/NGMIController`, `server/NGMI/*`, `client/NGMIClient`, `client/NGMIAnimator`, `client/NGMIVoice`, `client/NGMI/*`, `shared/NGMIStyles`, `shared/NGMIMutation`, `shared/NGMIFit`, `server/AmbientPopulation`, `server/Ambient/*`, `client/CrowdAnimator`, `client/Crowd/*`, `client/NightScreams`, `client/Footsteps`, new `server/Night/Noise.luau` and flicker files |
| Meta | `server/LobbyManager`, `server/Lobby/*`, `client/LobbyUI`, `client/Lobby/*`, `server/BadgeManager`, `first/LoadingScreen`, new `server/Meta/*`, `client/Meta/*`, `shared/LoreConfig`, `shared/MetaConfig`, results screen, shop, leaderboard, lore pickups |
| Items | `server/InventoryManager`, `client/InventoryUI`, `shared/ItemConfig`, `shared/ItemDefinitions`, `client/FlashlightController`, `client/Flashlight/*`, `client/StaminaController`, `server/Boss/*`, new boss renderer and touch-control files |
| Lead (audio) | `client/AudioManager`, `client/Ambience`, `client/NPCVoice`, `client/NPCDialogue`, `shared/Audio/*`, `tools/audio/*` |

Shared and read-only for everyone: `shared/NightConfig` (edit only your own
section), `shared/Net`, `shared/RigPose`, `server/RigFactory`, `server/Venue/*`,
`server/ServerComm`. Nobody edits `default.project.json`, `HANDOFF.md` or
`README.md`.

## 3. Replicated state

`ReplicatedStorage.Night` (Folder, created by the Director at match start,
attributes reset on LOBBY):

| Attribute | Type | Writer | Meaning |
|---|---|---|---|
| `Clock` | number | Director | In-game hour, 23.97 at the start, then 0 to 6 (Overtime keeps counting) |
| `Hour` | number | Director | -1 before midnight, then 0, 1, 2 ... |
| `Level` | number | Director | Night ladder level 1 to 6 (from `ServerComm` attribute `NightLevel`, default 1) |
| `Modifier` | string | Director | `""`, `prod_down`, `lights_out`, `double_storm`, `everyone`, `overtime` |
| `Crunch` | boolean | Director | 5 AM reached |
| `DemoOpen` | boolean | Director | Demo room unlocked |
| `ActiveTypes` | string | Director | Comma list of unlocked NGMI types, e.g. `crunch,merge` |
| `Outcome` | string | Director | `""` while playing, then `won`, `true`, `lost` |
| `Commits` | number | Terminals | Commits shipped |
| `CommitsNeeded` | number | Director | 5, or 7 on `prod_down` and `everyone` |

Night ladder (Director applies, others read `Modifier`):

| Level | Name | Modifier |
|---|---|---|
| 1 | Crunch | none |
| 2 | Prod Is Down | 7 commits |
| 3 | Lights Out | no flashlights (Items) |
| 4 | Double Storm | a breaker trips every half hour |
| 5 | Everyone's NGMI | every type from midnight, 7 commits |
| 6 | Overtime | no 6 AM, +1 alive cap per hour, score is hours survived |

Player attributes:

| Attribute | Writer | Meaning |
|---|---|---|
| `Downed` (bool), `BleedOutAt` (server time) | Survival | Downed and crawling |
| `Turned` (bool) | Survival | Became an NGMI; hunts humans |
| `UndoLeft` (number) | Survival | Solo self-revives left |
| `InDemoRoom` (bool) | Director | Standing in the auditorium |
| `Stack` (string) | Meta | `frontend`, `backend`, `devops`, `designer`, `pm`, `intern` |
| `KeyboardPack` (string) | Meta | `laptop` (default), `thock`, `clicky`, `typewriter` |
| `Credits` (number) | Meta | Display copy of the saved balance |

Existing state that keeps its meaning: workspace `NightReleased`,
`FloorPower0/1/2`, `FloorSecured0/1/2`, `AllServersRestored`; player `Hiding`,
`Crouching`, `Sprinting`, `AssignedDeskId`.

## 4. Server buses

All through `ServerComm.bus(name)`.

| Bus | Args | Fired by | Heard by |
|---|---|---|---|
| `NightHour` | hour: number | Director, at 0, 1, 2 ... and 5.5 (`lastCallHour`) | everyone |
| `TripBreaker` | floor: number | Director | Terminals (PowerManager) |
| `Noise` | pos: Vector3, radius: number, source: Player?, kind: string | anyone (`typo`, `sprint`, `duck`, `alarm`, `scream`) | Monsters |
| `CommitShipped` | typers: {Player} | Terminals | Director, Meta |
| `PlayerDowned` | player | Survival | Director, Meta |
| `PlayerRevived` | player, reviver: Player? | Survival | Meta |
| `PlayerTurned` | player | Survival | Director, Monsters, Meta |
| `MatchEnded` | results: {outcome: string, level: number, hours: number, players: {[Player]: {human: boolean, inDemo: boolean}}} | Director | Meta, Cinematics |
| `Stat` | player, key: string, amount: number | anyone (`revive`, `lore`, `bossKill`, `commitTyped`) | Meta |
| `FirstTurn` | humanoidRootPart of the player to stage it beside | Director at midnight | Monsters |

Existing buses (`PhaseChanged`, `WeaponUsed`, `GrantItem`,
`PoopMonsterDefeated`, `SabotageTriggered`, ...) keep working.

## 5. Remotes

New remotes go through `Shared.Net` (`Net.remote(name)`), created by the
owning server script. Every `OnServerEvent` follows HANDOFF 3.7.

| Remote | Direction | Owner |
|---|---|---|
| `CutsceneSkipVote`, `CutsceneSkipped` | both | Cinematics |
| `Ping`, `PingShown`, `SoloUndo`, `ReviveState`, `TurnedSwipe` | both | Survival |
| `MatchResults` (credits breakdown), `ProfileSync`, `ShopRequest` (RemoteFunction), `LoreFound` | both | Meta |
| Terminal session remotes | both | Terminals |

Client-side handoff: the Cinematics ending sets the LocalPlayer attribute
`EndingDone = true` when its ending (and the cursor unlock) finishes; the Meta
results screen waits for it (40 s timeout). The Meta lobby has a "Watch the
opening" button that fires the client BindableEvent
`ReplicatedStorage.Shared.PlayIntro` (created by whichever side runs first);
Cinematics plays the intro when it fires.

## 6. Systems

**Director.** Clock, hours, the storm schedule, crunch time, demo room
detection (auditorium rectangle, `Venue/Layout`), outcome, night ladder,
objectives text, HUD clock (shows 11:58 PM style time and commits, e.g.
"3:12 AM  Commits 2/5"), lighting by hour (lights on at 11:58, blackout at
midnight, alarm strobes at 5 AM), objective list: restore power, ship commits,
get to the demo room. Retires NightEncounter's staff scene and the Day 2
corruption timing from the match path. Admin panel: buttons for hour skips and
setting the night level.

**Cinematics.** Cold open (wake at your desk, short and controllable, Sarah's
PA lines), the midnight first-turn presentation (look-at hint toward the
turning hacker, scream, captions), PA captions for every hour, Jordan's
voicemail, ending cutscenes for `won`, `true`, `lost` (reuse the existing true
and bad endings; `true` gets the Nimbus shutdown variant), majority skip vote
on every non-gameplay cutscene, the lobby intro.

**Survival.** At 0 HP a human is downed: crawls at 3, can't use items or
terminals, bleeds out in 30 s. A teammate holds E (or a touch button) for 4 s
within 7 studs to revive at 50 HP. Bleeding out turns them: a playable NGMI
with a mutated look, walk 15 / sprint 21, a swipe that deals 34 and never kills
(it downs), no items, no terminals, sees humans who make noise. Solo players
get one "Ctrl+Z" self-revive (key Z or a touch button). NGMIs ignore downed
players. Pings: G or a touch button places a marker for 6 s that teammates see
in line of sight; a PM's pings show through walls. Replaces the death and
auto-respawn flow during the night.

**Terminals.** About 4 terminals per floor (tag `Terminal`, chosen from real
workstations at night start, spread across rooms). A terminal works while its
floor has power. Shipping one commit takes about 20 s of typing a short code
line shown on screen; score matters (accuracy gates the commit, typos cost
time). A typo plays an error beep and fires `Noise` (radius 40). A second
player at the same terminal pair-programs: progress 1.6x. Frontend types 1.25x.
Commits are shared by the team (`Night.Commits`). Power: panels as now, but
at midnight every floor goes dark and `TripBreaker` can turn a fixed floor off
again; Backend repairs a panel by holding for 1.5 s with no puzzle; DevOps
sees a small power and terminal map on the HUD. Keyboard sound packs: play
`sfx_key_<pack>_` clips (fall back to the existing typing sounds).

**Monsters.** Four named types built on the existing styles, each with one
rule: The Crunch (bloated) is blind and hunts `Noise`; Merge Conflict
(splitter) always spawns as a pair, and when one is in a player's view the
other approaches from behind, spraying one makes the other flee; Infinite Loop
(glitch) flickers the lights along a corridor for 2 s, then rushes it end to
end, anyone in the corridor and not in a room or closet is hit; Bloom (bloom)
turns sleeping hackers into husks from 2 AM, running within 10 studs or
shining a flashlight on one wakes it. Chase speed 21. Spawns follow
`Night.ActiveTypes` and the alive cap. Sprinting emits `Noise` (radius 28,
Designer 0.4x, also quieter footsteps). The midnight first turn on
`FirstTurn`. NGMIs ignore downed players. Per-type mutters (voice lines below)
through NGMIVoice.

**Meta.** DataStore profile keyed by user id: credits, owned stacks and
cosmetics, equipped stack and cosmetics, highest night won, lore found, stats.
Credits paid on `MatchEnded` (NightConfig.Credits), with a results screen.
Lobby: stack picker (Frontend and Intern free, the rest 250 credits), swag
table shop (hoodie colours, lanyards, keyboard packs), night ladder picker for
the party leader (passed to the match server in teleport data, written to the
`ServerComm` attribute `NightLevel`), leaderboard (OrderedDataStore: wins, and
best Overtime hours), lore board. Lore pickups: 3 per night, preferring ones
the players have not found. Cosmetics show on the character in the night.
Badge ids for new nights stay 0 (creating badges is the user's call).

**Items.** The night starts with a flashlight and nothing else; items spawn
around the venue at night start (deodorant, energy drink, battery, rubber
duck). Energy drinks refill sprint. The rubber duck can be thrown; it squeaks
where it lands and fires `Noise` (radius 50, kind `duck`). Intern gets one
extra slot. `lights_out` removes flashlights. The bathroom boss gets a client
renderer and lives in one restroom during the night as an optional fight
(`Stat` bossKill). Touch buttons for crouch, peek and item use (shown only when
`UserInputService.PreferredInput == Enum.PreferredInput.Touch`).

## 7. Voice lines and sounds

Play voice with `AudioPlayer.voice(caption, speaker)` using these captions
exactly; it returns nil until the clip is uploaded, so code must work silently.
Sound effects with `AudioPlayer.play(key)` or `AudioPlayer.playAny(prefix)`.

PA (`sarah`):
- "Attention hackers. It is eleven fifty-eight. Demos are at six A.M. sharp."
- "Commit early, commit often. And stay at your desks."
- "We seem to have lost power. Breaker panels are in the supply rooms on every floor."
- "It's one A.M. The storm may trip a breaker or two. Please don't panic."
- "Two A.M. Please don't wake the sleeping hackers. They need their rest."
- "Three A.M. If the lights flicker, step into a room. Don't ask why."
- "Four A.M. Jordan from NimbusCloud left a message for all of you."
- "Crunch time. The demo room is open in the auditorium. Ship it."
- "Thirty minutes to demos. Get to the auditorium."
- "Project shipped. Get to the auditorium before six."
- "Time. Pencils down. Let's see what you made."

Jordan's voicemail (`jordan`): "Hey, it's Jordan. Listen. Don't take the
credits. Whatever Nimbus offers you tonight, don't say the words. The racks.
Shut the racks down."

Nimbus (`nimbus`), whispered to a downed player:
- "You're not going to make it. Let me finish that for you."
- "Accept the terms?"
- "Terms accepted."

Ron on the radio (`ron`):
- "Ron, night security. Somebody's typing on the ground floor. Loud. Keep it down."
- "Server room's humming again. On a floor that isn't on the plans."

NGMI mutters (`ngmi`; NGMIVoice picks by type):
- crunch: "Shh. Somebody's typing." / "I can hear you compiling." / "Keep it down. Keep it down."
- merge: "Accept theirs." / "Accept ours." / "We both changed the same line."
- loop: "Again." / "One more time." / "While true. While true."
- bloom: "Five more minutes." / "Just resting my eyes." / "Don't wake me up."

Sound keys: `sfx_typo_beep`, `sfx_commit_ship`, `sfx_duck_squeak_`,
`sfx_breaker_trip`, `sfx_alarm_crunch` (loop), `sfx_flicker_buzz`,
`sfx_revive_done`, `sfx_downed`, `sfx_turn_transform`, `sfx_ping`,
`sfx_hour_chime`, `sfx_pa_chime`, `sfx_demo_door`, `sfx_lore_pickup`,
`sfx_key_thock_`, `sfx_key_clicky_`, `sfx_key_typewriter_`, `sfx_key_laptop_`,
`music_crunch_time` (loop).

## 8. Rules for every change

- Luau `--!strict`, LF line endings, files you create or rewrite stay under
  500 lines (split into modules). `selene src` adds no warnings in your files.
- No emojis or em dashes in code, comments or UI text. No taglines.
- Every ending screen unlocks the cursor.
- Anything visual stays inside the light (~300) and SurfaceGui (~900) budgets.
- Code must not error when an audio clip, a tagged part or another system's
  attribute is missing; wait or fall back.
