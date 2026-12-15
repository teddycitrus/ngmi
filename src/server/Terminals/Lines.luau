--!strict
--------------------------------------------------------------------------------
-- Terminals/Lines.luau
-- What a part of the app is typed from: short tasks in plain words, so a
-- player who has never coded knows what they are building. Lowercase ASCII,
-- no punctuation, no leading, trailing or doubled spaces, so a TextBox and a
-- phone keyboard can type them. A few late-night lines are not the player's.
--------------------------------------------------------------------------------

local Lines = {}

local TASKS: { string } = {
	"add a jump button",
	"make the logo bigger",
	"fix the login page",
	"save the high score",
	"add dark mode",
	"play a sound on click",
	"show the player name",
	"make the menu blue",
	"add a pause button",
	"load the next level",
	"count the coins",
	"spawn more enemies",
	"add a chat box",
	"make it work on phones",
	"draw the main menu",
	"add a settings page",
	"fix the broken link",
	"show a loading bar",
	"add a friends list",
	"turn on the music",
	"make the text bigger",
	"add a shop page",
	"give the player a hat",
	"check the password",
	"say hi to new players",
	"move the button left",
	"add a timer",
	"show the leaderboard",
	"fix the typo",
	"make it run faster",
	"add a profile picture",
	"stop the crash",
	"make the cat dance",
	"add more colors",
	"let players upload a photo",
	"add a like button",
}

-- After midnight one line in about twelve is one nobody on the team wrote.
local LATE: { string } = {
	"do not fall asleep",
	"who else is typing",
	"let nimbus finish it",
	"you are not alone in here",
	"save me before six",
}
local LATE_CHANCE = 1 / 12

--- Lines for one part of the app: random, no immediate repeats, at least
--- `chars` characters in total. `late` lets the odd line not be the player's.
--- `touch` is kept for callers; every line is phone-friendly now.
function Lines.pick(chars: number, _touch: boolean, rng: Random, late: boolean?): { string }
	local out: { string } = {}
	local total = 0
	local last = 0
	local lateLeft = if late then 1 else 0
	while total < chars do
		local line: string
		if lateLeft > 0 and #out > 0 and rng:NextNumber() < LATE_CHANCE then
			lateLeft -= 1
			line = LATE[rng:NextInteger(1, #LATE)]
		else
			local i = rng:NextInteger(1, #TASKS)
			if i == last then
				i = i % #TASKS + 1
			end
			last = i
			line = TASKS[i]
		end
		table.insert(out, line)
		total += #line
	end
	return out
end

return Lines
