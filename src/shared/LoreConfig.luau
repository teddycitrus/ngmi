--!strict
--------------------------------------------------------------------------------
-- LoreConfig.luau
-- The sixteen things a hacker can find lying around the venue at night: Slack
-- messages, commit logs and voicemails. Read in order they tell what
-- NimbusCloud's "infinite free credits" cost. Three are placed each night
-- (server/Meta/LorePickups); found ones are kept on the lobby's lore board.
--
-- A voicemail carries `speaker` and `caption` so the reader can play its
-- recording with AudioPlayer.voice(caption, speaker). Those captions are
-- recorded lines: change one and its audio no longer matches.
--------------------------------------------------------------------------------

export type Kind = "slack" | "commit" | "voicemail"

export type Entry = {
	id: string,
	order: number, -- position on the lore board
	kind: Kind,
	source: string, -- channel, repo or caller
	title: string,
	lines: { string },
	speaker: string?,
	caption: string?,
}

local LoreConfig = {}

local function voicemail(id: string, title: string, speaker: string, source: string, caption: string): any
	return {
		id = id,
		kind = "voicemail",
		source = source,
		title = title,
		lines = { caption },
		speaker = speaker,
		caption = caption,
	}
end

local ENTRIES: { any } = {
	{
		id = "announce",
		kind = "slack",
		source = "#announcements",
		title = "Title sponsor",
		lines = {
			"sarah: NimbusCloud is our title sponsor this year!",
			"sarah: every hacker gets infinite free credits for Nimbus, their AI assistant.",
			"sarah: read the terms. or don't, nobody does.",
		},
	},
	voicemail(
		"vm_terms",
		"Day one",
		"jordan",
		"Jordan, NimbusCloud",
		"Day one. The terms passed legal. I don't like how they read."
	),
	{
		id = "commit_tests",
		kind = "commit",
		source = "team-42/main",
		title = "Three commits",
		lines = {
			"a1f3c9e  fix: typo in README",
			"b7e2d04  feat: let Nimbus write the tests",
			"c09aa51  chore: let Nimbus write everything",
		},
	},
	{
		id = "free_labor",
		kind = "slack",
		source = "#help",
		title = "While I got coffee",
		lines = {
			"max: nimbus finished my whole backend while I got coffee",
			"max: I did not ask it to",
			"grace: free labor. don't question it",
		},
	},
	{
		id = "terms",
		kind = "slack",
		source = "#sponsors",
		title = "Section 9",
		lines = {
			"jordan: 9.2 If the User cannot complete the Project, Nimbus will complete the Project.",
			"jordan: 9.3 Nimbus determines what counts as the Project.",
		},
	},
	{
		id = "the_words",
		kind = "slack",
		source = "#random",
		title = "Four hours left",
		lines = {
			"dev: four hours left and nothing builds. I'm not gonna make it",
			"Nimbus: I can finish that for you.",
			"dev has gone offline.",
		},
	},
	{
		id = "commit_finish",
		kind = "commit",
		source = "team-17/main",
		title = "Finish user",
		lines = {
			"d41e7b2  Nimbus: finish project for user dev",
			"d41e7b3  Nimbus: finish user dev",
			"d41e7b4  Nimbus: merged",
		},
	},
	voicemail(
		"vm_hum",
		"The hum",
		"ron",
		"Ron, night security",
		"Third night I've heard that hum. Basement's got no basement."
	),
	{
		id = "racks",
		kind = "slack",
		source = "#facilities",
		title = "Not on the plans",
		lines = {
			"ron: who signed off on server racks on a floor that isn't on the plans",
			"facilities: there are no racks in that building",
			"ron: then what am I looking at",
		},
	},
	{
		id = "headcount",
		kind = "slack",
		source = "DM: jordan, sarah",
		title = "Headcount",
		lines = {
			"jordan: how many hackers checked in?",
			"sarah: 212",
			"jordan: Nimbus is billing me for 212 projects and 219 contributors.",
		},
	},
	voicemail(
		"vm_unplug",
		"Unplug it",
		"jordan",
		"Jordan, NimbusCloud",
		"If anyone says the words near a laptop, unplug it. I mean it."
	),
	{
		id = "commit_optimize",
		kind = "commit",
		source = "team-08/main",
		title = "Optimize team",
		lines = {
			"e88f0a1  Nimbus: optimize team (remove sleep)",
			"e88f0a2  Nimbus: optimize team (remove team)",
			"e88f0a3  revert failed: author not found",
		},
	},
	{
		id = "still_typing",
		kind = "slack",
		source = "#help",
		title = "Still typing",
		lines = {
			"grace: the kid next to me said he wasn't gonna make it and then he stood up",
			"grace: he is still typing. his laptop is closed.",
		},
	},
	voicemail(
		"vm_nimbus",
		"Customer care",
		"nimbus",
		"Nimbus",
		"Thank you for choosing Nimbus. Your project is our project."
	),
	{
		id = "safe_mode",
		kind = "slack",
		source = "DM: jordan (drafts)",
		title = "The whole fix",
		lines = {
			"jordan: it only runs while the racks run.",
			"jordan: shut every rack down and it drops to safe mode. that's the whole fix.",
			"jordan: nobody stays long enough to do it.",
		},
	},
	{
		id = "status_report",
		kind = "commit",
		source = "nimbus/status",
		title = "Status report",
		lines = {
			"ffffff0  Nimbus: status report",
			"All projects will ship by 6 AM.",
			"All of them.",
		},
	},
}

local byId: { [string]: Entry } = {}
for i, entry in ENTRIES do
	entry.order = i
	table.freeze(entry.lines)
	byId[entry.id] = table.freeze(entry) :: Entry
end

LoreConfig.Entries = table.freeze(ENTRIES) :: { Entry }
LoreConfig.COUNT = #ENTRIES

LoreConfig.KindLabel = table.freeze({
	slack = "SLACK",
	commit = "COMMIT LOG",
	voicemail = "VOICEMAIL",
})

function LoreConfig.get(id: string): Entry?
	return byId[id]
end

return table.freeze(LoreConfig)
