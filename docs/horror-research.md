# Horror research notes (2026-12-15)

Player counts come from third-party trackers and are approximate.

## What the current hits share

- **99 Nights in the Forest** (peak about 14M): up to 4 players, gather by day, survive the night, one signature monster (the Deer).
- **Dandy's World**: repair machines while monsters hunt by sound, scent and sight; lore unlocked by research.
- **Doors and Pressure**: each entity has one sense and one counter (Rush flickers lights so you hide, Figure is blind so you stay quiet, Eyes punishes looking at it).
- **Road-Side Shawarma**: a night shift with a rulebook; went viral on TikTok in late 2025.
- **Forsaken**: killers built from Roblox myths, prestige skins.

Common pattern: small co-op groups, survive until dawn or a shift structure, one iconic meme-able antagonist, learnable rules, steady updates.

## Scare craft

- **Monster rules.** One sense-based rule per monster, telegraphed by a light or audio tell. Occasional rule breaks stop players from memorizing everything.
- **Director (Alien: Isolation).** Track a menace gauge from distance, line of sight and reachability. Hold it near medium and leave calm valleys. The monster never cheats; it only knows what it can sense.
- **Jumpscares.** Use them rarely and at unpredictable times; sometimes withhold them. Vary death scares. Prefer damage and near misses over instant kills. Do not start the horror at once.
- **Lighting.**
  - Total darkness is annoying, not scary. Use light to guide players and to mislead them.
  - The flashlight should cost something.
  - Use Atmosphere `StartDistance` to keep the foreground clear.
  - `LightingStyle` replaced `Technology`.
- **Sound** matters most: quiet ambience, directional random sounds, silence before peaks.
- **Camera:** first person, vignette as fear rises.

## Roblox rules that apply

- **Maturity questionnaire.** Frequent jumpscares and sustained tension count as "horrifying", which means a Moderate label (ages 9 and up in Select). Keep blood unrealistic.
- **Brands.** Only fictional brands (NimbusCloud is fine).
- **Player text.** Any free text a player types that others see must be filtered with `TextService` on the server.
- **Generative AI.** A live generative AI that talks to players must be disclosed. Pre-recorded lines do not count.
- **Chat.** Since January 2026, chat needs an age check, so many players cannot chat. Pings and on-screen shared status matter.
- **Discovery.** Ranking scores 28-day retention and co-play. Use at least 2 thumbnails and test each for about 7 days.

## Applied to this game

1. Each NGMI type keeps one sense rule with a visible tell (Crunch hears, Merge watches pairs, Loop repeats, Bloom grows).
2. Director holds menace near medium, with calm valleys (powered floors, desks).
3. A harmless monster glimpse in the evening act, so the slow build still hints at what is coming.
4. Rare, varied jumpscares; downed instead of instant death.
5. Readable darkness: emergency lighting and lit exit signs, a flashlight with a battery cost, fog that starts past arm's reach.
6. Co-op first: pings, revives, shared commit count.
