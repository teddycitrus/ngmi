# Art and animation reference

Real-world reference for venue dressing, night lighting, NGMI attacks, typing and
crowd idles. 1 stud = 0.28 m (studs = m x 3.57). If props look oversized next to
characters, scale stud values by 0.875. Joint angles: + is flexion / forward
pitch, abduction, yaw to the character's left. Apply all poses through
`Shared.RigPose` (AnimationConstraint rigs, inverted pitch axes).

Sizes, mounting heights, attack timing rules and measured posture angles come
from sources (building codes, ADA guides, ergonomics studies, GDC write-ups).
Keyframe angles, noise frequencies, light values and the flicker profile are
design values: tune them in Studio.

## 1. Corridor and interior dressing

### Shell

| Element | Studs | Height / spacing | Material, colour |
|---|---|---|---|
| Corridor | 8.6-12.9 wide | ceiling 9.6-10.7 | |
| Painted CMU wall | block 0.71 x 1.46 | joint lines every 0.71 | semi-gloss off-white (235,230,215) |
| Wainscot band | to 3.6-4.3 | 0.36 accent stripe | darker paint or glazed tile |
| Rubber cove base | 0.36 high, 0.03 deep | continuous | black, brown or grey rubber |
| Acoustic tile + T-bar | 2.18 square, grid 0.085 | full ceiling | tile (240,240,235), grid white |
| Troffer | 2.18 x 4.36 | centre row every 8.6-10.7 | 4000K (255,244,229) |
| Sprinkler head | 0.2 | max 16 apart | chrome or white |
| Smoke detector | 0.5 dia | ~32 apart | white, tiny blinking LED |
| HVAC diffuser | 2.18 square | every 11-21, replaces a tile | white louvred |
| Floor VCT | 1.09 square | checker or speckle, 2-tile border | cream/grey, Reflectance 0.1-0.2 |
| Carpet tile | 2.18 square | lounges, meeting rooms | charcoal / teal |

### Doors

| Item | Studs | Mounting |
|---|---|---|
| Classroom door | 3.25 x 7.6 | every 32-36, hollow-metal frame, veneer leaf |
| Vision lite | 0.36 x 2.27 glass | latch side, bottom at 3.6 |
| Kick plate | 0.9 x 3.07 | floor, brushed steel |
| Lever / panic bar | 3.1-4.4 / 3.5 | stair and exit doors: push bar + closer arm |
| Room plaque | 0.71 square | latch side, top at 5.4 |

### Life safety and equipment (by realism impact)

| Item | Studs | Mount height | Frequency |
|---|---|---|---|
| Exit sign | 1.07 x 0.71 x 0.18, letters 0.54 | bottom >= 7.3 over doors | every exit, stair, corridor turn; red text |
| Pull station | 0.46 x 0.36 x 0.2 | handle 3.8-4.4 | each exit and stair door |
| Horn/strobe | 0.46 square | 7.3-8.7 | every 54-71 in corridors |
| Extinguisher cabinet | 2.7 x 1.07, 0.36 proud | bottom ~3.2 | every 71-82 |
| Emergency twin-head | 1.07 x 0.36 | 8.2 | one per corridor midpoint, heads aimed apart |
| Double-tier lockers | 1.07 x 1.36 x 6.5 on 0.36 base | floor | banks of 10-30, louvres top and bottom |
| Cork board | 4.36 x 3.26 or 6.5 x 4.36 | bottom ~3.2 | 1-2 per 54; flyers 0.77 x 1.0 tilted 0-8 deg |
| Hi-lo fountain + bottle filler | spouts 3.3 / 3.5-3.9, bowl 1.64 | | 1 per floor near restrooms, stainless |
| Trophy case | 6.5 x 4.36 x 1.46 | base ~2.9 | near lobby |
| Signage TV (55 in) | 4.36 x 2.5 x 0.2 | bottom 5.4-6.4 | lobby, elevators, lounges |
| Trash + recycling | 2.0 dia x 2.5; slim 1.0 x 1.8 x 2.7 | floor | every 54-107, grey + blue |
| Clock / PA speaker | 1.07 dia | 7.5-8.6 | one per room |
| Wet floor sign | 1.07 x 2.3 | floor | near restrooms, yellow |

### Hackathon clutter

| Item | Studs | Placement |
|---|---|---|
| Sponsor banner | 3.26 x 6.5 | zip-tied to stair rails, lobby walls |
| Pull-up stand | 3.0 x 7.1, base 0.32 | entrances, stage edges |
| Folding table | 6.5 x 2.7, top 2.64 | swag, check-in, food, plastic cloth |
| Power strip | 1.0 x 0.18 x 0.1 | under every table |
| Extension cord | 0.06-0.08 thick | orange/black runs across floors |
| Gaffer tape | 0.18 wide | over cords every 3.5-7 |
| Energy drink can | 0.24 dia x 0.56 | 3-10 per table, some crushed or tipped |
| Pizza box | 1.46 x 1.46 x 0.18 | stacks of 5-15, some open |
| Laptop | 1.1 x 0.79 x 0.06, lid 105-115 deg | stickers, screen glow |
| Whiteboard | 4.36 x 8.7, tray at 3.2 | diagrams, boxes, arrows |
| Sleeping bag | 2.7 x 6.8; rolled 0.9 x 1.6 | lounges, under tables, aisles |
| Arrow / Wi-Fi signs | 0.77 x 1.0 sheet, or 1.64 x 2.18 board on easel | at 5.4, every junction |
| Also | hoodies on chair backs, backpacks, water cases, coffee airpots, chargers, headphones, mentor tent cards | |

## 2. After-hours horror lighting

References: DOORS (flicker before Rush, sometimes a false alarm), Pressure (visible
searchlight cones), Apeirophobia (harsh fluorescent next to black voids), The
Mimic (an ordinary school gone quietly wrong), Little Nightmares (one exaggerated
monster feature; the Janitor's arms sweeping surfaces), Alien: Isolation (a
director nudges the creature toward the player's area, never the exact spot).

- Ambient 10-20 grey under Future lighting.
- Exit signs: red PointLight (255,30,20), Range 8-10, Brightness 0.6-1.0. The main colour note.
- Emergency twin-heads: SpotLight (220,230,255), Angle 60, Range 18-24, pools 4-6 across with darkness between (code allows 40:1 max/min).
- Troffers: 1 in 4 lit.
- Flicker: bursts of 2-5 off-pulses of 40-120 ms every 3-12 s; a failing ballast dims to 30-60% at 0.5-2 Hz.
- Entity warning: 1.5-3 s of flicker before an NGMI arrives.
- Clutter: chairs knocked over 70-90 deg, papers fanned out near doors, wet-floor sign, one locker ajar, a projector left on in a dark room, a laptop screen as a desk's only light.

## 3. NGMI attacks

Rules: anticipation (signal + attack) at least 0.34 s (human perceive-act ~0.24 s;
faster reads unfair). Hit window 2-4 frames. Hold the end pose 0.17-0.24 s or
more as a readable opening. Slow approach, instant strike. Snap the head to the
target ~0.5 s before the body moves. Ease anticipation sine in-out; strike quad
in to contact then cubic out; 2-3 deg 12 Hz tremble during holds.

### A. Fast swipe, right arm (1.25 s)

| t | Waist | Neck | R shoulder | R elbow | L sh / elbow | Hips | Knees | Note |
|---|---|---|---|---|---|---|---|---|
| 0.00 | flex 15 | ext 10 | flex 20, abd 20 | 30 | flex 20 / 30 | 15 | 25 | hunched idle |
| 0.15 | flex 25, yaw +35 | yaw -35 (on target) | ext 40, abd 100 | 70 | flex 40 / 60 | 25 | 40 | coil |
| 0.38 | same + tremble | roll 15 | ext 50, abd 105 | 80 | same | 25 | 45 | anticipation peak |
| 0.46 | flex 28, yaw -10 | 0 | flex 80, abd 70 | 25 | flex 10 / 40 | 20 | 35 | hit on |
| 0.52 | flex 30, yaw -40 | flex 10 | flex 95, abd 20 | 10 | ext 20 / 50 | 20 | 30 | contact; hit off 0.56 |
| 0.62 | flex 32, yaw -50 | flex 10 | flex 70, adducted | 35 | ext 25 / 50 | 22 | 35 | overshoot |
| 0.62-0.90 | hold, drift 5 | tilt snap 25 | slow drop | 40 | | | | opening |
| 1.25 | idle | | | | | | | |

### B. Lunge and grab (1.4 s + hold)

| t | Waist | Neck | Shoulders | Elbows | Hips | Knees | Root |
|---|---|---|---|---|---|---|---|
| 0.00 | 15 | ext 10 | flex 20 | 30 | 15 | 25 | |
| 0.15 | flex 35 | ext 30 | ext 30 | 60 | 45 | 70 | drop 0.6 |
| 0.40 | same | 2-frame roll snap 20 | | | 45 | 70 | frozen |
| 0.55 | 30 | ext 25 | ext 35 | 65 | 50 | 75 | |
| 0.70 | flex 20 | ext 20 | flex 100, abd 30 | 15 | ext 10 | 10 | +8-12 forward over 0.55-0.80 |
| 0.80 | flex 30 | ext 10 | flex 85, abd 10 | 70 | 10 | 30 | hit 0.72-0.85 |
| hit 0.8-1.3 | flex 25 | flex 20, yaw +-8 at 6 Hz | flex 60 | 110 | 15 | 30 | pull victim to 2.5 |
| miss 0.8-1.4 | flex 50 | flex 20 | flex 40 | 20 | 40 | one knee 80 | stumble, 0.6 s punish window |

### C. Pounce from crawl (1.0 s + maul)

Crawl base: LowerTorso pitched forward 75, waist +10, hips 90, knees 95,
shoulders flex 75, elbows 15, neck ext 65. Diagonal gait (L arm with R leg),
cycle 0.7 s slow / 0.35 s fast, shoulders +-25, hips +-20.

| t | Waist | Neck | Shoulders | Elbows | Hips | Knees | Root |
|---|---|---|---|---|---|---|---|
| 0.00-0.25 | dead stop | head yaws to target over 3 frames | | | | | stillness |
| 0.45 | flex 15 | ext 75 | flex 60 | 70 | 120 | 130 | chest 1 off floor, shiver |
| 0.60 | ext 10 | ext 30 | flex 160 | 20 | ext 10 | 5 | arc +3-4 up, +12-16 forward over 0.35 s |
| 0.95 | flex 40 | flex 10 | flex 110 | 60 | 60 | 90 | land; hit 0.85-1.0, camera shake |
| 1.0-1.6 | maul: shoulders alternate +-30 at 4 Hz | | | | | | miss: 0.4 s skid back to crawl |

### Creepy idle and locomotion

| Technique | Numbers |
|---|---|
| Head-tilt snap | roll 25-40 in 0.05-0.08 s, hold 0.6-2 s, release over 0.4 s |
| Gaze decoupled | head yaw tracks the player; over-rotate to 120-150 |
| Stutter-step | anim speed bursts 0 -> 1.6 -> 0; freezes of 0.1-0.3 s every 1-3 s |
| Unnatural speed | stalk 6-8 studs/s; burst 26-30 for 0.5-1 s when unobserved |
| Asymmetric gait | steps alternate 0.35 / 0.65 s; left stride 15% longer; head trails a beat |
| Limp | bad-leg stance 60% longer, knee locked at 5, toe drags; hip hike 8, lean 10-15 |
| Dead arm | one arm limp (shoulder 0, elbow 5) on a spring lag; other twitches |
| Hyperextension | elbows -20, knee -10 for 1-2 frames; neck ext 80 |
| Tremor | +-2 deg at 8-12 Hz on hands and head |
| Breathing | 1 Hz shallow pant, or total stillness (humans 0.25 Hz) |
| Searching | arms sweep along walls and floor |

## 4. Typing

Measured: wrist extension 17-21, ulnar deviation 10-15, forearm pronation 62-66
(bake into the hand), laptops add ~11 deg neck flexion.

| Joint | Desktop | Laptop |
|---|---|---|
| Hips / knees | 95 / 95 | 95 / 95 |
| Waist | flex 5 | flex 12 |
| Neck | flex 12 | flex 25 |
| Shoulders | flex 15, abd 12 | flex 20, abd 10 |
| Elbows | 95 | 105 |
| Wrist | ext 19, ulnar yaw 12 | ext 20, yaw 12 |

| Layer | Amplitude | Frequency |
|---|---|---|
| Keystrokes, hands alternating | wrist pitch 2-3, elbow 0.5-1, 60 ms decay | 3-6 Hz total |
| Spacebar dip (R) | wrist 3 | every ~5 keys |
| Forearm slide | shoulder yaw +-2 | noise 0.3-1 Hz |
| Head bob | neck pitch +-1.5 | noise 0.3 Hz |
| Burst / pause | type 2-8 s, pause 1-4 s (wrist ext 10) | random |
| Keyboard glance | neck flex +12 in 0.15 s, hold 0.3-1 s | every 5-20 s |
| Trackpad | R hand 0.3 toward body, circles +-1 | 15-25% of the time |

Gestures, weighted up as the night goes on: lean back hands behind head (waist
ext 12, shoulders flex 150 abd 60, elbows 140, 3-8 s); chin on hand (shoulder
flex 40, elbow 140, head roll 8); rub eyes (shoulders flex 70 adducted, elbows
140, neck flex 20, hand jitter +-5 at 3 Hz, 1.5-3 s); stretch (shoulders flex
170, elbows 10, waist ext 10, neck ext 15, 2-3 s); neck roll (roll +-20, yaw
+-30, 2 s).

## 5. Overnight crowd idles

| Behaviour | Pose | Motion |
|---|---|---|
| Phone, standing | neck flex 35-45, shoulders flex 30, elbows 105 | thumb flick (hand +-3) every 1-3 s; hip roll +-4 every 4-10 s |
| Phone, sitting | neck flex 45-50, waist flex 15 | same |
| Group chat | 3-5 in a circle of radius 2.5-3.5 | speaker gestures 0.5-1.5 Hz; listeners nod +-6 at 1.5 Hz; one arms crossed |
| Pacing on a call | phone hand: shoulder flex 30 abd 40, elbow 140 | 14-21 stud line at 0.6x walk, turn, repeat |
| Asleep on desk | waist flex 55, forearms folded (shoulders 70, elbows 130), neck flex 30 yaw 60 | breathing +-1.5 at 0.2 Hz |
| Asleep in chair | pelvis forward, waist ext 20, head dropped or back, arms dangling | 0.2 Hz, occasional head jerk |
| Floor sleeper | side-lying hips 60 knees 80, or supine forearm over eyes | breathing only |
| Laptop on lap against wall | hips 70, knees 90, neck flex 40 | typing layers at 50% |
| Eating pizza | plate hand shoulder 20 / elbow 90; bite hand 60 / 130 | bite every 15-30 s, chew bob +-2 at 1.5 Hz |
| Drinking a can | shoulder 50, elbow 140, neck ext 20 | 1.5 s sip every 30-90 s |
| Standing stretch | overhead reach, side bend waist roll +-18 | 3 s, every few minutes |
| Wall lean | shoulder on wall, ankles crossed | with phone scrolling |

## Sources

Building and safety: accessibilitychecker.org (extinguishers), ecmag.com
(alarm heights, detector spacing), iccsafe.org and exitsignwarehouse.com (exit
signs), access-board.gov (signs, fountains), csemag.com (emergency lighting),
cps.edu (corridors), kanopibyarmstrong.com (ceiling tiles), guide.mlh.io
(hackathon logistics). Design: endsights.com/horror-game-design,
destructoid.com (DOORS entities), gamesradar.com (Little Nightmares),
gamedeveloper.com (Alien: Isolation AI, Dark Souls 3 enemy attack anatomy, DOOM
glory kills), mocaponline.com (horror animation). Ergonomics: stacks.cdc.gov
191620, PubMed 30373975, 20069483, 25323467.
