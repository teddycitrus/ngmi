# Mistakes and rejected approaches

Read this before changing design, pacing, visuals or tooling. Each entry is something that was tried and rejected by the user, or that broke and cost a debugging round. Do not loop back to these.

## Design and pacing (rejected by the user)

| Date | What was tried | Why it failed | Do instead |
|---|---|---|---|
| before 2026-12 | Multi-day structure (Day 1, Day 2, Night 2, Day 3) with danger only around minute 8 | Boring: no stakes, nothing to do early, no reason to replay | One night per match, commits as the goal, ladder of nights, credits and lore |
| 2026-12-15 | All-Nighter cold open: wake at 11:58 PM, blackout 40 s later, monsters 2 minutes in | "No intro, no buildup, immediately puts you into the game" | Evening act (9 PM keynote, calm lit free roam, escalating beats, doze at 11:54). Never cut the slow build without asking |
| 2026-12-15 | Coder jargon in the goal and UI: "ship commits", git and npm commands to type, "Main is frozen for review", roles named Frontend, DevOps, PM | Most players are kids who do not know what JS or a commit is | Plain words: "Code your app 3/5", tasks like "add a jump button", roles named for what they do. Jargon only as flavour in lore and NPC banter. Update 2026-12-16: plain-word typing tasks were rejected too; the user wants real code to type, kept beginner simple (one short line of Python, JavaScript, React or Java, at most about 30 characters). Git and npm commands stay out |
| 2026-12-16 | Builder Sans for every HUD and menu, Gotham on the loading screen and signs | The user called it the generic AI font and banned it for good | The lobby pairing everywhere: Garamond for titles, subtitles and story text, Roboto Condensed for small UI, Oswald for signs in the building. Never Builder Sans or Gotham |
| 2026-12-16 | A "Watch the opening" lobby button that played Sarah's lines over a still shot | Audio with a frozen picture looked broken and had no point | A Hide menu toggle that leaves only the live backdrop shots and their sound |
| 2026-12-16 | Pizza only as a PA line at 9:45 PM, with nothing to do about it | Players would hear it as background noise and never know there was a reason to go | A BONUS row under the objectives while the slices are out, the player muttering about it, a prompt on every open box on floor 2, and a real reward (sprint drains slower all night) |
| 2026-12-16 | Low sprint energy drove the same red heartbeat pulse as an NGMI closing in | Too extreme; it read as danger, not tiredness | A separate, milder winded look (HUD/Winded): darker soft edges, slight blur and grey that swell with panting breaths. Red stays for monsters only |
| before 2026-12 | Taglines, subtitles, death screen subtext in menus | User rule: no filler subtext in UI | Titles and real content only |
| before 2026-12 | Night transition filmed in a plain-part room off map | Did not look like the venue | Build cutscene sets from the real Venue furniture templates |
| before 2026-12 | Friend avatars as NPCs, short NPCs | Looked wrong | Layered-clothing outfits at adult height |
| 2026-12-17 | The judge looked East Asian (head preset `mei`) but was named Priya with an Indian accent | Unrealistic; names and voices must fit how the character looks | Renamed her Grace, a Korean-American judge with a General American voice. When adding or recasting an NPC, check the head preset in `Rig/Looks` against the name and the voice description in `tools/audio/design_voices.py` |
| 2026-12-17 | Bonus objectives with no way to hide them and no world marker | Players expect a bonus toggle, and a bonus with no marker is easy to miss | B (or the header button) toggles bonus rows and the gold BonusBeacon markers together. New bonuses tag their target part `BonusTarget` |

## Visual bugs the user reported

- Flickering corners and doorposts (z-fighting). Run `scripts/zfight-detector.luau` after any venue change; covering pieces reach 0.05 past the edge they cover.
- Blocky organizer model, shins through seats, floating laptops, bald hair, NPCs climbing each other leaving the auditorium, knees bent after the opening, a flash before the opening, crowd popping in during the opening.
- Missing objectives; system cursor showing over buttons; lobby menu hiding the dot cursor; ending screens that kept the cursor locked.

## Engine limits learned the hard way

- Past about 600 local lights the renderer silently drops lights. Keep the venue near 300.
- Past about 900 SurfaceGuis some stop rendering. Use glowing strips for desk screens.
- R15 rigs from `CreateHumanoidModelFromDescription` have no Motor6Ds. Pose through `Shared.RigPose`.
- Off-map cutscene sets render black while the ambient rigs are in the workspace. Park the folder in ReplicatedStorage while filming, and hold black for about 1.5 s after a big camera jump.
- `Clone()` of a named NPC comes out black. Copy part colours from the source.
- Roblox draws at most 31 Highlights at once. Server-side AlwaysOnTop panel highlights with a fill showed every tripped panel on every floor as unexplained orange boxes and used up that budget. Panel markers are now client-side, outline only, same floor and within 90 studs.
- A UIStroke ignores TextTransparency, so faded labels left a dark ghost of the text. `UITheme.textShadow` now ties the stroke to the text.

## Audio sync

- Voice lines "cut out" in the keynote. `AudioPlayer.play` started its Debris timer at the Play call, so a sheet still loading lost the end of its line, and captions hid on the same clock. The clean-up and captions now start from `AudioPlayer.waitLoaded`, and the opening preloads its voice sheet under the cover.
- The real cause of lines starting late and running into the next line: `pack.py` measured each clip with ffprobe's container duration, which runs up to 0.1 s past the decoded audio on some clips. The errors summed along each sheet, so regions landed up to 0.9 s late (vo_night) and every voice sheet drifted. Studio timing traces looked fine because they only checked when a region played, not what was in it. Clip lengths now come from decoded sample counts. To check a sheet, compare `AudioPlayer.TimeLength` in Roblox (or the decoded PCM length) with the last region end plus the gap, and listen with an AudioAnalyzer: the gap after every region must be silent.
- Applause swelled over the organizer's first and last lines and buried her words. Crowd reactions start when the line ends.

## Input

- A fixed 0.25 s grace after the terminal opened did not stop the held prompt key: keyboard auto-repeat kept typing "e" into the focused box after the grace, which counted as a typo and locked the player out. The box now ignores input until every key that was down when typing began is released.

## Tooling mistakes

- AI-generated PBR materials (Studio `generate_material`) for the venue lost an A/B test on 2026-12-15: the carpet rendered near black indoors, with or without its metalness map, while the stock Carpet material read clearly. Stock materials plus good lighting beat generated textures here. A running game also cannot create a MaterialVariant (plugin capability only). Running several `generate_material` jobs at once failed two of four, and later calls kept failing.
- Coordinate clicks with `user_mouse_input` missed buttons; clicking by `instance_path` works.

- Studio MCP upload with directory approval hung for a long time. Upload audio with `tools/audio/upload.py` and the Open Cloud key.
- Rojo edits do not reach a running Play session. Stop and start Play.
- A client `execute_luau` leaves the camera Scriptable, which hides camera-dependent UI such as the DeskBeacon. Set `CameraType = Custom` before screenshots.
- `NightGrace` removes the player from `Core.humans`, so the spawner stops too. To keep a tester safe, anchor the character high up instead.
- Typing tests with forged remote input failed for reasons of my own (chunk misalignment), not the game. Drive the real UI or the server bus.
- Python one-liners in a bash heredoc mangle non-ASCII; put edit scripts in a file.
- Do not reformat files you did not change with stylua; many committed files are unformatted on purpose.
- The Studio Rojo plugin can sit at "Synced 21 hours ago" while still showing Disconnect, and stop applying changes. Check that a fresh edit reached Studio (search a new string in the script Source) before trusting a Play test. Clicks into the plugin window did not register through MCP; the user has to reconnect it.
- `tools/audio/build_voice_manifest.py` no longer matches the NGMI source and crashes. For a recast, rewrite the speaker's entries in `vo.json` in place and move the old renders to `out/retired/` so `pack.py` stops building the old sheet.
- Studio screenshots did not show any BillboardGui label, not even a plain test one. Verify beacons by their state (Enabled, Adornee, text) instead.

## Logic bugs I introduced and fixed

- A monster release failsafe of 120 s fired at 10:18 PM once the evening act was added. Timers must be measured from `NightConfig.Clock.coldOpen`, not from night start.
- An admin hour skip queued every evening beat at once. Beats older than `BEAT_STALE_HOURS` are dropped.
- The keynote exit left the player facing a wall. Cinematics that hand control back must set the look direction.
- HUD/Winded put its BlurEffect and ColorCorrectionEffect under Lighting, and LightingController's startup sweep destroyed them whenever it loaded second. Any new effect under Lighting needs its name prefix in `OWNED_PREFIXES`.
