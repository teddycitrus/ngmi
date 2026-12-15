--!strict
--------------------------------------------------------------------------------
-- Terminals/Lines.luau
-- The code a commit is typed from. Lines are short, ASCII, with no leading or
-- trailing spaces and no doubled spaces, so a TextBox (and a phone keyboard)
-- can type them. The touch set avoids brackets and quotes.
--------------------------------------------------------------------------------

local Lines = {}

local DESKTOP: { string } = {
	"git add -A",
	"git commit -m 'ship it'",
	"git push origin main",
	"git pull --rebase",
	"git stash pop",
	"npm run build",
	"npm install express",
	"docker compose up -d",
	"kubectl get pods",
	"const app = express();",
	"app.use(cors());",
	"app.listen(8080);",
	"let retries = 0;",
	"if (!user) return null;",
	"await db.connect();",
	"return res.json(data);",
	"export default App;",
	"import os, sys",
	"def main(argv):",
	"for row in rows:",
	"print(len(queue))",
	"raise NotReady(demo)",
	"local ok = pcall(run)",
	"while true do tick() end",
	"fn main() -> Result<()>",
	"let mut bugs = 99;",
	"SELECT * FROM teams;",
	"DROP TABLE sleep;",
	"chmod +x deploy.sh",
	"ssh deploy@prod",
	"tail -f server.log",
	"rm -rf node_modules",
	"setTimeout(panic, 0);",
	"throw new Error(e);",
	"useEffect(load, []);",
	"const [n, setN] = useState(0);",
	"// TODO: sleep",
	"# works on my machine",
	"make clean && make",
	"go test ./...",
}

local TOUCH: { string } = {
	"git add all",
	"git commit",
	"git push origin main",
	"git pull",
	"git stash pop",
	"npm run build",
	"npm install",
	"npm run deploy",
	"docker compose up",
	"kubectl get pods",
	"yarn start",
	"make clean",
	"cargo build",
	"go test",
	"ssh deploy",
	"import os",
	"return data",
	"while true",
	"end loop",
	"fix login bug",
	"merge main",
	"ship the demo",
	"run tests",
	"deploy to prod",
	"restart server",
	"clear cache",
	"todo sleep",
}

--- Lines for one commit: random, no immediate repeats, at least `chars`
--- characters in total.
function Lines.pick(chars: number, touch: boolean, rng: Random): { string }
	local pool = if touch then TOUCH else DESKTOP
	local out: { string } = {}
	local total = 0
	local last = 0
	while total < chars do
		local i = rng:NextInteger(1, #pool)
		if i == last then
			i = i % #pool + 1
		end
		last = i
		table.insert(out, pool[i])
		total += #pool[i]
	end
	return out
end

return Lines
