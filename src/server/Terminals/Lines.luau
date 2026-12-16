--!strict
--------------------------------------------------------------------------------
-- Terminals/Lines.luau
-- What a part of the app is typed from: one short line of beginner code each
-- (Python, JavaScript, React, Java), the kind a 12 year old could copy. ASCII
-- only, at most about 30 characters, no tabs and no leading, trailing or
-- doubled spaces, so a TextBox and a phone keyboard can type them. A few
-- late-night lines are not the player's.
--------------------------------------------------------------------------------

local Lines = {}

local TASKS: { string } = {
	-- Python
	'print("hello world")',
	"score = 0",
	"score = score + 1",
	"lives = 3",
	'name = input("name? ")',
	"if lives == 0: game_over()",
	"for i in range(10): jump()",
	'print("you win!")',
	"coins = coins + 5",
	"speed = speed * 2",
	"def jump(): y = y + 10",
	'pets = ["cat", "dog"]',
	"while alive: play()",
	"import random",
	"x = random.randint(1, 6)",
	"if score > 100: level_up()",
	-- JavaScript
	'console.log("hi")',
	"let score = 0;",
	"score++;",
	'alert("game over");',
	"let lives = 3;",
	"player.x += 5;",
	"button.onclick = jump;",
	"if (coins > 10) buy();",
	'document.title = "my app";',
	"const speed = 10;",
	-- React
	"<button>Jump</button>",
	"<h1>My Game</h1>",
	'<img src="cat.png" />',
	"return <App />;",
	"const [n, setN] = useState(0);",
	-- Java
	'System.out.println("hi");',
	"int score = 0;",
	"score = score + 10;",
	'String name = "Sam";',
	"boolean alive = true;",
}

-- After midnight one line in about twelve is one nobody on the team wrote.
local LATE: { string } = {
	'print("do not fall asleep")',
	'print("who else is typing")',
	"nimbus.finish(your_app)",
	"alone = False",
	"save_me(before=6)",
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
