--!strict
--------------------------------------------------------------------------------
-- NightConfig.luau
-- Tunables for The All-Nighter: one match is one night. The evening act runs
-- 9:00 PM to 11:58 PM (keynote, free roam, things slowly going wrong), the
-- cold open 11:58 to midnight, then the night to 6:00 AM.
-- See docs/revamp-spec.md for how the systems use these. Each section names
-- the system that owns it; change a value only in your own section.
--------------------------------------------------------------------------------

local NightConfig = {}

-- Clock (owner: Director). Real seconds from the start of the night phase.
NightConfig.Clock = table.freeze({
	eveningStartHour = 21, -- the night phase opens at 9:00 PM
	eveningSeconds = 340, -- 9:00 PM to 11:58 PM
	coldOpen = 370, -- seconds from the phase start to midnight (the last 30 are 11:58 to 12:00)
	secondsPerHour = 120, -- midnight to 6 AM takes 6 * 120 = 720 s
	startHour = 23 + 58 / 60, -- 11:58 PM: the cold open, the player wakes at their desk
	endHour = 6,
	crunchHour = 5, -- demo room unlocks, alarms, every type active
	lastCallHour = 5.5,
	overtimeHourCap = 99, -- Overtime has no 6 AM
})

-- Evening act (owner: Director, Cinematics). Clock hours, 21 to 23.97.
NightConfig.Evening = table.freeze({
	keynoteLevels = table.freeze({ [1] = true }), -- ladder levels that open with Sarah's keynote
	commitCap = 1, -- commits that can ship before midnight; then main is frozen
	musicFadeHour = 23 + 10 / 60, -- the day music fades out, the building goes quiet
	corruptionHour = 23 + 20 / 60, -- the mentors start muttering to themselves
	dozeHour = 23 + 54 / 60, -- the player nods off; placed at their desk while out
	dozeBlackSeconds = 2.6, -- lids shut before the server moves anyone
	deskFoundRange = 12, -- studs from the assigned desk that count as found
})

-- The evening's pizza bonus (owner: Director, Night/DirectorPizza). Floor is
-- the level index: 1 is the second floor.
NightConfig.Pizza = table.freeze({
	floor = 1,
	outHour = 21 + 45 / 60, -- Sarah's announcement
	goneHour = NightConfig.Evening.dozeHour,
	drainScale = 0.65, -- sprint energy drain after a slice, for the rest of the night
})

-- Project (owner: Terminals).
NightConfig.Project = table.freeze({
	commits = 5, -- commits to ship before 6 AM (night modifiers may raise it)
	commitSeconds = 20, -- typing time for one commit at 1x
	pairMultiplier = 1.6, -- two players at one terminal
	frontendMultiplier = 1.25,
	terminalsPerFloor = 4,
	typoNoiseRadius = 40, -- studs; an error beep is heard this far
	typoLockSeconds = 1.5, -- a typo freezes the input this long
})

-- Power and storm (owner: Terminals for panels, Director for the schedule).
NightConfig.Power = table.freeze({
	blackoutAtMidnight = true, -- every floor goes dark at 12:00
	tripEveryHours = 1, -- from 1 AM, the storm trips one powered floor per hour
	tripJitter = 25, -- seconds of random offset inside the hour
	backendRepairSeconds = 1.5, -- Backend stack: hold to repair, no puzzle
})

-- Survival (owner: Survival).
NightConfig.Survival = table.freeze({
	maxHealth = 100,
	bleedOutSeconds = 30,
	reviveSeconds = 4,
	reviveRange = 7,
	downedCrawlSpeed = 3,
	soloUndoRevives = 1, -- "Ctrl+Z": a solo player picks themselves up once
	reviveHealth = 50,
	pingSeconds = 6,
	pingCooldown = 2,
	turnedWalkSpeed = 15,
	turnedSprintSpeed = 21,
	turnedSwipeDamage = 34, -- three swipes down a human; turned players never kill
	turnedSwipeCooldown = 1.1,
})

-- Monsters (owner: Monsters). Speeds in studs/s; a human sprints at 24.
NightConfig.Monsters = table.freeze({
	chaseSpeed = 21,
	-- Hour each type joins (0 = midnight). Night modifiers can override.
	unlockHour = table.freeze({ crunch = 0, merge = 1, bloom = 2, loop = 3 }),
	-- Style each named type is built from (NGMIStyles names).
	style = table.freeze({ crunch = "bloated", merge = "splitter", bloom = "bloom", loop = "glitch" }),
	maxAlive = table.freeze({ [1] = 3, [2] = 4, [3] = 5, [4] = 6 }), -- by human count, before crunch
	crunchBonus = 2, -- extra alive cap from 5 AM
	sprintNoiseRadius = 28,
	walkNoiseRadius = 0, -- walking is silent
	designerNoiseScale = 0.4,
	loopFlickerSeconds = 2,
	loopIntervalMin = 35,
	loopIntervalMax = 60,
	bloomWakeRadius = 10, -- running within this of a husk wakes it
})

-- Credits (owner: Meta). Paid to each player at the end of the night.
NightConfig.Credits = table.freeze({
	perCommitTeam = 20, -- every player, per commit the team shipped
	perCommitTyped = 5, -- the player who typed it
	perRevive = 15,
	survived = 40,
	won = 100,
	trueEnding = 150,
	perLore = 10,
	bossKill = 75,
	nightBonus = 0.25, -- +25% per night level above 1
})

return table.freeze(NightConfig)
