--!strict
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

if process.os == "windows" then
	print("publish checks skipped: the workflow's steps need a Unix shell")
	process.exit(0)
end

local REPOSITORY = "owner/game"
local SHA = "abc123"
local KEY = "spec-key-5up3r"
local DOWNLOAD = "https://files.example.com/map"
local LIVE = { universe = "111", place = "112", minutes = "7" }
local DEV = { universe = "221", place = "222", minutes = "3" }
local CONFIG = {
	state = "LIVE",
	universeId = 111,
	startPlaceId = 112,
	ownerType = "Group",
	ownerId = 5,
	dev = { universeId = 221, startPlaceId = 222 },
	restartMinutes = { live = 7, dev = 3 },
}

local PRODUCTS = {
	["Products.luau"] = 'return { Packs = { { Name = "Pack", ProductId = 1 } }, Passes = { { Name = "Pass", PassId = 2 } } }\n',
}

local STAND_INS = {
	curl = [[#!/bin/bash
printf '%s\n' "$*" >> "$FAKE/arguments"
out=""; format=""; key=no; method=GET; form=""; url=""
while [ $# -gt 0 ]; do
	case "$1" in
		-o) out="$2"; shift 2 ;;
		-w) format="$2"; shift 2 ;;
		-X) method="$2"; shift 2 ;;
		--max-time) shift 2 ;;
		-H) if [ "$(cat "${2#@}")" = "x-api-key: $FAKE_KEY" ]; then key=yes; fi; shift 2 ;;
		--form-string) form="$2"; shift 2 ;;
		-F) file="${2#*@}"; cat "${file%%;*}" > "$FAKE/uploaded"; shift 2 ;;
		-*) shift ;;
		*) url="$1"; shift ;;
	esac
done
printf '%s %s key=%s %s\n' "$method" "$url" "$key" "$form" >> "$FAKE/calls"
case "$url" in
	*/asset-delivery-api/*) name=delivery ;;
	https://files.example.com/*) printf map > "$out"; exit 0 ;;
	*/assets/v1/assets/*) name=send ;;
	*/assets/v1/operations/1) name=poll ;;
	*) echo "unexpected address" >&2; exit 9 ;;
esac
status=$(cat "$FAKE/$name.status")
if [ "$status" = "none" ]; then exit 7; fi
cat "$FAKE/$name.body" > "$out"
if [ -n "$format" ]; then printf '%s' "$status"; fi
]],
	rojo = [[#!/bin/sh
printf built > "$3"
]],
	sleep = [[#!/bin/sh
exec /bin/sleep 0.2
]],
}

local NET = [[
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local folder = process.env.FAKE :: string
local net = {}
function net.request(sent: any): any
	local file = `{folder}/calls`
	local before = if fs.isFile(file) then fs.readFile(file) else ""
	local key = if sent.headers["x-api-key"] == process.env.FAKE_KEY then "yes" else "no"
	fs.writeFile(file, `{before}{sent.method} {sent.url} key={key} {sent.body or ""}\n`)
	if sent.method == "POST" then
		return { statusCode = tonumber(fs.readFile(`{folder}/restart.status`)), body = "{}" }
	end
	local body = if string.find(sent.url, "game-passes", 1, true)
		then { gamePasses = { { gamePassId = 2, isForSale = true } } }
		else { developerProducts = { { productId = 1, isForSale = true } } }
	return { statusCode = 200, body = serde.encode("json", body) }
end
return net
]]

local SWAP = [[
local fs = require("@lune/fs")
local process = require("@lune/process")
local map, built = fs.readFile(process.args[1]), fs.readFile(process.args[2])
fs.writeFile(process.args[4], `map={map} scripts={built} project={process.args[3]}`)
]]

local failures: { string } = {}
local count = 0

local function check(label: string, condition: boolean)
	count += 1
	if not condition then
		table.insert(failures, label)
	end
end

local function has(text: string, part: string): boolean
	return string.find(text, part, 1, true) ~= nil
end

local function swapOnce(text: string, from: string, to: string): string
	local parts = string.split(text, from)
	assert(#parts == 2, `FAILED: "{from}" must be written once`)
	return table.concat(parts, to)
end

type Context = { [string]: string }

local function value(term: string, context: Context, ok: boolean): string
	local text = string.match(term, "^'([^']*)'$")
	if text then
		return text
	end
	if term == "!success()" then
		return if ok then "" else "true"
	end
	assert(string.match(term, "^[%a_][%w_%.]*$"), `FAILED: the spec cannot read "{term}"`)
	return context[term] or ""
end

local function evaluate(expression: string, context: Context, ok: boolean): string
	local result = ""
	for _, choice in string.split(expression, " || ") do
		for _, part in string.split(choice, " && ") do
			local left, operator, right = string.match(part, "^(%S+) ([!=]=) (%S.*)$")
			if left and operator and right then
				local same = value(left, context, ok) == value(right, context, ok)
				result = if same == (operator == "==") then "true" else ""
			else
				result = value(part, context, ok)
			end
			if result == "" then
				break
			end
		end
		if result ~= "" then
			break
		end
	end
	return result
end

local function filled(text: string, context: Context, ok: boolean): string
	local expression = string.match(text, "^%${{ (.*) }}$")
	if expression then
		return evaluate(expression, context, ok)
	end
	assert(not has(text, "${{"), `FAILED: the spec cannot read "{text}"`)
	return (string.gsub(text, "^'(.*)'$", "%1"))
end

type Step = { name: string, id: string?, condition: string?, env: { [string]: string }, script: string }

local function readSteps(): { Step }
	local workflow = fs.readFile(".github/workflows/publish.yml")
	local _, first = string.find(workflow, "\n  publish:\n", 1, true)
	local last = string.find(workflow, "\n  notes:\n", 1, true)
	assert(first and last, "FAILED: the publish and notes jobs")
	local steps: { Step } = {}
	local step: Step? = nil
	local inside = ""
	for _, line in string.split(string.sub(workflow, first, last), "\n") do
		local name = string.match(line, "^      %- name: (.+)$")
		local field, rest = string.match(line, "^        ([%w_-]+): ?(.*)$")
		if name then
			step = { name = name, env = {}, script = "" }
			table.insert(steps, step :: Step)
			inside = ""
		elseif string.match(line, "^      %- ") then
			step = nil
		elseif step then
			if field and rest then
				inside = field
				if field == "id" then
					step.id = rest
				elseif field == "if" then
					step.condition = string.match(rest, "^%${{ (.*) }}$") or rest
				elseif field == "run" and rest ~= "|" then
					step.script = rest
				end
			elseif inside == "env" then
				local variable, text = string.match(line, "^          ([%w_]+): (.*)$")
				if variable and text then
					step.env[variable] = text
				end
			elseif inside == "run" then
				step.script ..= string.sub(line, 11) .. "\n"
			end
		end
	end
	return steps
end

local STEPS = readSteps()
local base = process.env.TMPDIR or process.env.TEMP or process.env.TMP or "/tmp"
local workDir = `{base}/publish-spec-{os.time()}-{math.random(1, 1000000)}`
local bin = `{workDir}/bin`
fs.writeDir(bin)
for name, text in STAND_INS do
	fs.writeFile(`{bin}/{name}`, text)
	assert(process.exec("chmod", { "+x", `{bin}/{name}` }).ok, `the stand-in for {name} could not be made`)
end

type Case = {
	branch: string?,
	tag: boolean?,
	event: string?,
	from: string?,
	action: string?,
	map: string?,
	key: string?,
	order: string?,
	tip: string?,
	attempt: string?,
	config: any?,
	answers: { [string]: string }?,
	cancel: boolean?,
	products: { [string]: string }?,
	unlisted: boolean?,
}
type Made = {
	ok: boolean,
	text: string,
	summary: string,
	calls: { string },
	uploaded: string,
	outcomes: { [string]: string },
	published: string,
}

local function leaks(folder: string): boolean
	for _, name in fs.readDir(folder) do
		local path = `{folder}/{name}`
		if fs.isDir(path) then
			if leaks(path) then
				return true
			end
		elseif has(fs.readFile(path), KEY) then
			return true
		end
	end
	return false
end

local cases = 0
local function run(label: string, case: Case): Made
	cases += 1
	local folder = `{workDir}/case-{cases}`
	local work, temp, fake = `{folder}/work`, `{folder}/temp`, `{folder}/fake`
	for _, path in { `{work}/.lune/support`, `{work}/src/shared/Modules`, temp, fake } do
		fs.writeDir(path)
	end
	fs.writeFile(`{work}/aftman.toml`, fs.readFile("aftman.toml"))
	fs.writeFile(`{work}/roblox.json`, serde.encode("json", case.config or CONFIG))
	fs.writeFile(
		`{work}/.lune/release.luau`,
		swapOnce(fs.readFile(".lune/release.luau"), 'require("@lune/net")', 'require("./net")')
	)
	fs.writeFile(`{work}/.lune/net.luau`, NET)
	fs.writeFile(`{work}/.lune/swap.luau`, SWAP)
	fs.writeFile(`{work}/.lune/support/release.luau`, fs.readFile(".lune/support/release.luau"))
	for name, text in case.products or PRODUCTS do
		local path = `{work}/src/shared/Modules/{name}`
		fs.writeDir((string.gsub(path, "/[^/]+$", "")))
		fs.writeFile(path, text)
	end

	local answers: { [string]: string } = {
		["delivery.status"] = "200",
		["delivery.body"] = `\{"location":"{DOWNLOAD}"}`,
		["send.status"] = "200",
		["send.body"] = '{"path":"operations/1"}',
		["poll.status"] = "200",
		["poll.body"] = '{"done":true,"response":{"revisionId":"7"}}',
		["restart.status"] = "200",
	}
	for name, text in case.answers or {} do
		answers[name] = text
	end
	for name, text in answers do
		fs.writeFile(`{fake}/{name}`, text)
	end

	local branch, event = case.branch or "main", case.event or "push"
	local key = case.key or KEY
	local restartOnly = case.action == "restart only"
	local context: Context = {
		["secrets.ROBLOX_OPEN_CLOUD_API_KEY"] = key,
		["github.token"] = "token",
		["inputs.action"] = case.action or "",
		["inputs.map"] = case.map or "",
	}
	if not restartOnly then
		context["steps.look.outputs.tip"] = case.tip or SHA
		context["steps.look.outputs.order"] = case.order or "ok"
		context["steps.look.outputs.order_reason"] = if case.order then "a reason from the lookup" else ""
		fs.writeFile(
			`{temp}/pulls.json`,
			serde.encode("json", {
				{
					number = 1,
					merged_at = "2026-12-29T01:00:00Z",
					merge_commit_sha = SHA,
					base = { ref = branch },
					head = { ref = case.from or "dev/1", repo = { full_name = REPOSITORY } },
				},
			})
		)
		if not case.unlisted then
			fs.writeFile(`{temp}/unpublished.json`, "[]")
		end
	end

	local ok = true
	local text, summaryFile = "", `{folder}/summary`
	fs.writeFile(summaryFile, "")
	local outcomes: { [string]: string } = {}
	for index, step in STEPS do
		if step.id == "look" then
			continue
		end
		local condition = step.condition or "'true'"
		local wanted = (ok or has(condition, "success()")) and evaluate(condition, context, ok) ~= ""
		local outcome = "skipped"
		if wanted then
			local env = {
				PATH = `{bin}:{process.env.PATH}`,
				FAKE = fake,
				FAKE_KEY = KEY,
				RUNNER_TEMP = temp,
				GITHUB_OUTPUT = `{folder}/output-{index}`,
				GITHUB_STEP_SUMMARY = summaryFile,
				GITHUB_REPOSITORY = REPOSITORY,
				GITHUB_REF_NAME = branch,
				GITHUB_REF_TYPE = if case.tag then "tag" else "branch",
				GITHUB_SHA = SHA,
				GITHUB_EVENT_NAME = event,
				GITHUB_RUN_ID = "9",
				GITHUB_RUN_ATTEMPT = case.attempt or "1",
			}
			fs.writeFile(env.GITHUB_OUTPUT, "")
			for name, expression in step.env do
				env[name] = filled(expression, context, ok)
			end
			local script = step.script
			if step.id == "publish" then
				script = swapOnce(script, "SECONDS + 300", "SECONDS + 2")
			end
			fs.writeFile(`{folder}/step-{index}.sh`, script)
			local result = process.exec("bash", { "-e", `{folder}/step-{index}.sh` }, { cwd = work, env = env })
			text ..= result.stdout .. result.stderr
			outcome = if result.ok then "success" else "failure"
			ok = ok and result.ok
			if step.id then
				for name, output in string.gmatch(fs.readFile(env.GITHUB_OUTPUT), "([%w_]+)=([^\n]*)") do
					context[`steps.{step.id}.outputs.{name}`] = output
				end
			end
		end
		if case.cancel and step.id == "publish" then
			outcome, ok = "cancelled", false
			context["steps.publish.outputs.published"] = ""
		end
		outcomes[step.name] = outcome
		if step.id then
			context[`steps.{step.id}.outcome`] = outcome
		end
	end

	check(`{label}: the key is never shown or left behind`, not has(text, KEY) and not leaks(folder))
	local calls: { string } = {}
	if fs.isFile(`{fake}/calls`) then
		calls = string.split((string.gsub(fs.readFile(`{fake}/calls`), "\n$", "")), "\n")
	end
	return {
		ok = ok,
		text = text,
		summary = fs.readFile(summaryFile),
		calls = calls,
		uploaded = if fs.isFile(`{fake}/uploaded`) then fs.readFile(`{fake}/uploaded`) else "",
		outcomes = outcomes,
		published = context["steps.publish.outputs.published"] or "",
	}
end

local ROBLOX = "https://apis.roblox.com"

type Game = { universe: string, place: string, minutes: string }

local function restartCall(game: Game): string
	return `POST {ROBLOX}/server-management/v1/universes/{game.universe}/restarts key=yes `
		.. `\{"bleedOffDurationMinutes":{game.minutes},"places":\{"{game.place}":\{"excludeCurrentVersion":true}}}`
end

local function publishCalls(game: Game, map: Game): { string }
	local calls = {}
	if game == LIVE then
		table.insert(
			calls,
			`GET {ROBLOX}/game-passes/v1/universes/{game.universe}/game-passes/creator?pageSize=50 key=yes `
		)
		table.insert(
			calls,
			`GET {ROBLOX}/developer-products/v2/universes/{game.universe}/developer-products/creator?pageSize=50 key=yes `
		)
	end
	table.insert(calls, `GET {ROBLOX}/asset-delivery-api/v1/assetId/{map.place} key=yes `)
	table.insert(calls, `GET {DOWNLOAD} key=no `)
	table.insert(
		calls,
		`PATCH {ROBLOX}/assets/v1/assets/{game.place} key=yes `
			.. `request=\{"assetId":{game.place},"assetType":"Place","published":true}`
	)
	table.insert(calls, `GET {ROBLOX}/assets/v1/operations/1 key=yes `)
	return calls
end

local function same(calls: { string }, wanted: { string }): boolean
	return table.concat(calls, "\n") == table.concat(wanted, "\n")
end

local function ships(label: string, case: Case, game: Game, map: Game)
	local made = run(label, case)
	local wanted = publishCalls(game, map)
	table.insert(wanted, restartCall(game))
	local name, mapName = if game == LIVE then "live" else "dev", if map == LIVE then "live" else "dev"
	check(`{label}: succeeds`, made.ok and made.published == "yes")
	check(`{label}: touches only the right game`, same(made.calls, wanted))
	check(
		`{label}: uploads the map with the built scripts`,
		made.uploaded == "map=map scripts=built project=default.project.json"
	)
	check(`{label}: names the game and the map`, has(made.text, `Published to the {name} game with the {mapName} map`))
	check(
		`{label}: summary`,
		has(made.summary, `The {name} game (place {game.place} in universe {game.universe}) is now at revision 7`)
	)
end

ships("release into main", {}, LIVE, DEV)
ships("fix into main", { from = "fix/1" }, LIVE, LIVE)
ships("merge into dev/1", { branch = "dev/1", from = "feature" }, DEV, DEV)
ships("run on main with the live map", { event = "workflow_dispatch", action = "publish", map = "live" }, LIVE, LIVE)
ships("run on main with the dev map", { event = "workflow_dispatch", action = "publish", map = "dev" }, LIVE, DEV)
ships("run on dev/1", { branch = "dev/1", event = "workflow_dispatch", action = "publish" }, DEV, DEV)

for branch, game in { main = LIVE, ["dev/1"] = DEV } do
	local label = `restart only on {branch}`
	local case: Case = { branch = branch, event = "workflow_dispatch", action = "restart only" }
	local made = run(label, case)
	check(`{label}: restarts only that game`, made.ok and same(made.calls, { restartCall(game) }))
	check(`{label}: does not publish`, made.outcomes["Publish"] == "skipped" and made.published == "")

	case.answers = { ["restart.status"] = "500" }
	local broken = run(`{label}, refused`, case)
	check(
		`{label}, refused: says nothing was published`,
		not broken.ok
			and has(broken.text, "Not published: this run only restarts servers")
			and has(broken.summary, "Nothing was published.")
	)
end

local calm = table.clone(CONFIG)
calm.restartMinutes = { live = 0, dev = 3 }
local quiet = run("live restarts off", { config = calm })
check("live restarts off: no server restarts", quiet.ok and same(quiet.calls, publishCalls(LIVE, DEV)))

local function stops(label: string, case: Case, green: boolean, reason: string)
	local made = run(label, case)
	check(`{label}: sends nothing`, #made.calls == 0 and made.outcomes["Publish"] == "skipped")
	check(`{label}: says why`, has(made.text, `::{if green then "notice" else "error"}::Not published: {reason}`))
	check(`{label}: result`, made.ok == green)
	check(`{label}: summary`, has(made.summary, "Not published") and not has(made.summary, "WAS"))
end

stops("tag", { tag = true }, false, "publishing works only on branches")
stops("tag named like a dev branch", { tag = true, branch = "dev/1" }, false, "publishing works only on branches")
stops("no key", { key = "" }, true, "The ROBLOX_OPEN_CLOUD_API_KEY repo secret is not set.")
stops("no key on dev/1", { key = "", branch = "dev/1" }, true, "The ROBLOX_OPEN_CLOUD_API_KEY repo secret is not set.")
stops("order refused", { order = "refused" }, false, "a reason from the lookup")
stops("order unknown", { order = "unknown" }, false, "a reason from the lookup")
stops("branch moved on", { attempt = "2", tip = "def456" }, false, "This run's commit is no longer the tip")
stops("no map chosen", { event = "workflow_dispatch", action = "publish" }, false, "Choose the map")

stops("history unknown", { from = "fix/1", unlisted = true }, false, "It could not be checked")

local function with(changes: { [string]: any }): any
	local made: any = table.clone(CONFIG)
	for name, value in changes do
		made[name] = value
	end
	return made
end

local NO_DEV = { universeId = 0, startPlaceId = 0 }
local unfilled = with({ state = "INDEV", universeId = 0, startPlaceId = 0, ownerId = 0, dev = NO_DEV })
stops("unfilled template", { config = unfilled }, true, "roblox.json needs positive numeric universeId")
stops("unfilled template on dev/1", { config = unfilled, branch = "dev/1" }, true, "Dev publishing is off")

local solo = with({ state = "INDEV", dev = NO_DEV, restartMinutes = { live = 0, dev = 1 } })
for label, case in
	{
		["release"] = {},
		["release after an unread history"] = { unlisted = true },
		["fix into main"] = { from = "fix/b" },
		["feature into main"] = { from = "feature" },
		["feature into main after a direct push"] = { from = "feature", unlisted = true },
		["run on main"] = { event = "workflow_dispatch", action = "publish", map = "choose" },
	} :: { [string]: Case }
do
	case.config = solo
	local made = run(`no dev game, {label}`, case)
	local wanted = publishCalls(LIVE, LIVE)
	table.remove(wanted, 1)
	table.remove(wanted, 1)
	check(`no dev game, {label}: publishes live with its own map`, made.ok and same(made.calls, wanted))
	check(
		`no dev game, {label}: a notice only for a release`,
		has(made.text, "::notice::There is no dev game") == (case.event == nil and case.from == nil)
	)
end
stops("no dev game, dev/1", { config = solo, branch = "dev/1" }, true, "Dev publishing is off")
stops(
	"no dev game, LIVE, dev/1",
	{ config = with({ dev = NO_DEV }), branch = "dev/1", from = "feature" },
	true,
	"Dev publishing is off"
)
stops(
	"half a dev game, release",
	{ config = with({ dev = { universeId = 221, startPlaceId = 0 } }) },
	false,
	"This release needs the dev game's map"
)

local bare = run("no Products module", { products = {} })
local bareCalls = publishCalls(LIVE, DEV)
table.remove(bareCalls, 1)
table.remove(bareCalls, 1)
table.insert(bareCalls, restartCall(LIVE))
check("no Products module: publishes without asking about items", bare.ok and same(bare.calls, bareCalls))
check("no Products module: says so", has(bare.text, "::notice::No src/shared/Modules/Products.luau"))
for label, products in
	{
		["a syntax error"] = { ["Products.luau"] = "return {" },
		["a runtime error"] = { ["Products.luau"] = 'return require("./Missing")' },
		["no lists"] = { ["Products.luau"] = "return {}" },
		["no return value"] = { ["Products.luau"] = "local x = 1" },
		["a folder"] = { ["Products/init.luau"] = PRODUCTS["Products.luau"] },
		["a .lua file"] = { ["Products.lua"] = PRODUCTS["Products.luau"] },
	} :: { [string]: { [string]: string } }
do
	stops(`Products with {label}`, { products = products }, false, "")
end
local listless = run("Products without its lists, message", { products = { ["Products.luau"] = "return {}" } })
check(
	"Products without its lists: no script path",
	has(listless.text, "The item check could not finish: Products needs Packs and Passes")
)

local keyless = run("restart only without a key", { event = "workflow_dispatch", action = "restart only", key = "" })
check("restart only without a key: fails and calls nothing", not keyless.ok and #keyless.calls == 0)

local UNKNOWN = "It is unknown whether the game was published."
local function sent(label: string, answers: { [string]: string }, published: string, reason: string)
	local made = run(label, { answers = answers })
	check(`{label}: result`, not made.ok and made.published == published)
	check(`{label}: says why`, has(made.text, reason))
	check(
		`{label}: final message`,
		has(made.summary, if published == "unknown" then UNKNOWN else "Not published: this run stopped")
	)
	check(`{label}: no restart`, not has(table.concat(made.calls, "\n"), "/restarts"))
end

sent(
	"connection lost",
	{ ["send.status"] = "none" },
	"unknown",
	"unknown whether the game was published: the connection"
)
for _, status in { "408", "500", "502", "302" } do
	sent(
		`send answered {status}`,
		{ ["send.status"] = status },
		"unknown",
		`unknown whether the game was published: Roblox returned HTTP {status}`
	)
end
for _, status in { "400", "401", "403", "404", "429" } do
	sent(`send answered {status}`, { ["send.status"] = status }, "no", `Not published: Roblox returned HTTP {status}`)
end
sent("no way to follow it", { ["send.body"] = "{}" }, "unknown", "Roblox gave no way to follow it")
sent("unreadable answer", { ["send.body"] = "<html>" }, "unknown", "Roblox's answer could not be read")
sent("never confirmed", { ["poll.body"] = '{"done":false}' }, "unknown", "Roblox did not confirm it in time")
sent("progress unavailable", { ["poll.status"] = "500" }, "unknown", "Roblox did not confirm it in time")
sent(
	"Roblox could not finish",
	{ ["poll.body"] = '{"done":true,"error":{"message":"bad file"}}' },
	"no",
	"Not published: Roblox could not finish it (bad file"
)

for _, status in { "none", "403", "500" } do
	local label = `map download answered {status}`
	local made = run(label, { answers = { ["delivery.status"] = status } })
	check(`{label}: publishes nothing`, not made.ok and made.outcomes["Publish"] == "skipped")
	check(`{label}: says so`, has(made.text, "::error::Not published: could not download the dev map."))
	check(`{label}: summary`, has(made.summary, "Not published: this run stopped"))
end

local late = run("published, restart refused", { answers = { ["restart.status"] = "500" } })
check("published, restart refused: fails", not late.ok and late.published == "yes")
check(
	"published, restart refused: first error",
	has(late.text, "::error::The game WAS published, but the restart failed")
)
check("published, restart refused: summary", has(late.summary, "The game WAS published, but its servers"))

local cancelled = run("cancelled while publishing", { cancel = true })
check("cancelled while publishing: outcome unknown", has(cancelled.summary, UNKNOWN))

for label, case: Case in
	{
		["no answer"] = { answers = { ["send.status"] = "none" } },
		["never confirmed"] = { answers = { ["poll.body"] = '{"done":false}' } },
		["cancelled"] = { cancel = true },
	}
do
	for branch, restarts in { main = false, ["dev/1"] = true } do
		local each = table.clone(case)
		each.config = calm
		each.branch = branch
		local made = run(`{label} on {branch}, live restarts off`, each)
		check(`{label} on {branch}, live restarts off: outcome unknown`, has(made.summary, UNKNOWN))
		check(
			`{label} on {branch}, live restarts off: suggests a restart only where it works`,
			has(made.summary, "restart only") == restarts
		)
		check(`{label} on {branch}, live restarts off: says when to publish again`, has(made.summary, "publish again"))
	end
	check(
		`{label}, live restarts on: suggests a restart`,
		has(run(`{label}, live restarts on`, case).summary, "restart only")
	)
end

fs.removeDir(workDir)

if #failures > 0 then
	print(`FAILED: {table.concat(failures, "\nFAILED: ")}`)
	process.exit(1)
end
print(`{count} publish checks passed`)
