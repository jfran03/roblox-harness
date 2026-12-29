local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Release = require("./support/release")

local checks = 0
local function check(name: string, condition: boolean)
	checks += 1
	assert(condition, "FAILED: " .. name)
end

local function has(text: string, part: string): boolean
	return string.find(text, part, 1, true) ~= nil
end

local REPO = "team/game"
local SHA = "abc123"
local LIVE_UNIVERSE = "10000000001"
local LIVE_PLACE = "90000000000001"
local DEV_UNIVERSE = "11000000001"
local DEV_PLACE = "120000000000002"

local CONFIG = `\{"universeId":{LIVE_UNIVERSE},"startPlaceId":{LIVE_PLACE},"ownerType":"Group","ownerId":7,`
	.. `"dev":\{"universeId":{DEV_UNIVERSE},"startPlaceId":{DEV_PLACE}},"restartMinutes":\{"live":15,"dev":1}}`

local function config(): any
	return serde.decode("json", CONFIG)
end

local function pull(head: string, base: string, headRepo: string?, mergeSha: string?, mergedAt: string?): any
	return {
		number = 12,
		merged_at = mergedAt or "2026-12-29T10:00:00Z",
		merge_commit_sha = mergeSha or SHA,
		base = { ref = base },
		head = { ref = head, repo = { full_name = headRepo or REPO } },
	}
end

local function input(changes: { [string]: any }?): any
	local made: any = {
		event = "push",
		branch = "main",
		sha = SHA,
		tip = SHA,
		attempt = "1",
		repository = REPO,
		config = config(),
		pulls = { pull("feature", "main") },
		unpublished = {},
		key = true,
	}
	for name, value in changes or {} do
		made[name] = if value == false then nil else value
	end
	return made
end

local function plan(changes: { [string]: any }?): any
	return Release.Plan(input(changes))
end

local function publishes(label: string, made: any, target: string, map: string)
	check(`{label}: publishes`, made.result == "publish")
	check(`{label}: target`, made.target == target)
	check(`{label}: universe`, made.universeId == (if target == "live" then LIVE_UNIVERSE else DEV_UNIVERSE))
	check(`{label}: place`, made.placeId == (if target == "live" then LIVE_PLACE else DEV_PLACE))
	check(`{label}: map place`, made.mapPlaceId == (if map == "live" then LIVE_PLACE else DEV_PLACE))
	check(`{label}: map`, made.map == map)
	check(`{label}: restart minutes`, made.restartMinutes == (if target == "live" then "15" else "1"))
	check(`{label}: item check`, made.checkItems == (target == "live"))
end

local function ends(label: string, made: any, result: string, part: string)
	check(`{label}: {result}`, made.result == result)
	check(`{label}: says {part}`, has(made.reason, part))
	check(
		`{label}: names no target`,
		made.target == "" and made.placeId == "" and made.universeId == "" and made.mapPlaceId == ""
	)
end

local devPush = { branch = "dev/summer", pulls = { pull("feature", "dev/summer") } }
publishes("dev push", plan(devPush), "dev", "dev")
publishes("urgent fix", plan(), "live", "live")
publishes("release", plan({ pulls = { pull("dev/summer", "main") } }), "live", "dev")
publishes("fork's dev branch", plan({ pulls = { pull("dev/summer", "main", "someone/game") } }), "live", "live")
local orphan = pull("dev/summer", "main")
orphan.head.repo = nil
publishes("deleted fork", plan({ pulls = { orphan } }), "live", "live")
publishes("devtools is not dev/", plan({ pulls = { pull("devtools", "main") } }), "live", "live")
publishes(
	"prefers the merge commit",
	plan({
		pulls = {
			pull("dev/summer", "main", REPO, "other", "2026-12-29T12:00:00Z"),
			pull("fix", "main", REPO, SHA, "2026-12-29T09:00:00Z"),
		},
	}),
	"live",
	"live"
)
publishes(
	"prefers the merge commit whatever the order",
	plan({ pulls = { pull("fix", "main", REPO, "other"), pull("dev/summer", "main") } }),
	"live",
	"dev"
)
publishes(
	"else the latest merged",
	plan({
		pulls = {
			pull("fix", "main", REPO, "x", "2026-12-28T09:00:00Z"),
			pull("dev/summer", "main", REPO, "y", "2026-12-29T09:00:00Z"),
		},
	}),
	"live",
	"dev"
)
publishes(
	"ignores a PR into another branch",
	plan({ pulls = { pull("dev/summer", "dev/other"), pull("fix", "main", REPO, "other") } }),
	"live",
	"live"
)

local open = pull("fix", "main")
open.merged_at = nil
for label, pulls in
	{ ["no PR"] = {}, ["unmerged PR"] = { open }, ["wrong base"] = { pull("fix", "dev/x") } } :: { [string]: { any } }
do
	local made = plan({ pulls = pulls })
	ends(label, made, "skip", "No merged pull request was found")
	check(`{label}: what next`, has(made.reason, "Rerun this run if you merged one"))
	check(`{label}: worth a retry`, made.retry)
end
local unread = plan({ pulls = false })
ends("unreadable PR list", unread, "stop", "could not be read")
check("unreadable PR list: worth a retry", unread.retry)
ends("PR list is an error body", plan({ pulls = { message = "Server Error" } }), "stop", "could not be read")
ends("unreadable PR list, dev", plan({ branch = "dev/summer", pulls = false }), "stop", "could not be read")
check("a publish is not retried", not plan().retry)

local function manual(branch: string, action: string?, map: string?, changes: { [string]: any }?): any
	local made: { [string]: any } =
		{ event = "workflow_dispatch", branch = branch, action = action, map = map, pulls = false, unpublished = false }
	for name, value in changes or {} do
		made[name] = value
	end
	return plan(made)
end

local HOW = "after checking the live place's version history in Roblox: "
	.. "`live` if every release in main went out or was undone, otherwise `dev`"
for label, map in { ["no map"] = false, ["empty map"] = "", ["choose"] = "choose" } :: { [string]: any } do
	for _, action in { "", "publish" } do
		local made = manual("main", action, map or nil)
		ends(`manual main, {label}, action '{action}'`, made, "stop", "Choose the map")
		check(`manual main, {label}: which one`, has(made.reason, HOW))
	end
	publishes(`manual dev, {label}`, manual("dev/summer", "publish", map or nil), "dev", "dev")
	local only = manual("main", "restart only", map or nil)
	check(`restart only, {label}`, only.result == "publish" and only.action == "restart")
	publishes(`push ignores {label}`, plan({ map = map }), "live", "live")
end
publishes("push ignores the dev map", plan({ map = "dev" }), "live", "live")
publishes("manual main, live map", manual("main", "publish", "live"), "live", "live")
publishes("manual main, dev map", manual("main", "publish", "dev"), "live", "dev")
publishes("manual dev ignores the map", manual("dev/summer", "publish", "live"), "dev", "dev")
ends("manual on a feature branch", manual("feature"), "stop", "main")
ends("manual on a bare dev/", manual("dev/"), "stop", "main")
ends("push on a feature branch", plan({ branch = "feature" }), "stop", "main")
ends("unknown event", plan({ event = "pull_request" }), "stop", "pull_request")
ends("unknown action", manual("main", "deploy"), "stop", "deploy")
ends("unknown map", manual("main", "publish", "studio"), "stop", "studio")

local restart = manual("main", "restart only", "dev", { tip = "def456" })
check("restart only: goes ahead", restart.result == "publish" and restart.action == "restart")
check("restart only: live place", restart.universeId == LIVE_UNIVERSE and restart.placeId == LIVE_PLACE)
check("restart only: no map", restart.map == "" and restart.mapPlaceId == "")
check("restart only: minutes, no item check", restart.restartMinutes == "15" and not restart.checkItems)
local devRestart = manual("dev/summer", "restart only")
check("restart only on dev", devRestart.placeId == DEV_PLACE and devRestart.target == "dev")
check("a publish says so", plan().action == "publish")

local MOVED = "def456"
local RELEASE = { pull("dev/summer", "main") }
publishes("first attempt after the tip moved", plan({ tip = MOVED }), "live", "live")
publishes("first attempt of a release after the tip moved", plan({ tip = MOVED, pulls = RELEASE }), "live", "dev")
publishes("first attempt needs no tip", plan({ tip = false }), "live", "live")
publishes("rerun at the tip", plan({ attempt = "2" }), "live", "live")
for label, attempt in { rerun = "2", ["no attempt"] = false, ["odd attempt"] = "first" } :: { [string]: any } do
	ends(`{label} after the tip moved`, plan({ attempt = attempt, tip = MOVED }), "stop", "no longer the tip")
end
ends("manual run after the tip moved", manual("main", nil, "live", { tip = MOVED }), "stop", "no longer the tip")
for _, attempt in { "1 ", "01", "1.0" } do
	ends(
		`attempt '{attempt}' after the tip moved`,
		plan({ attempt = attempt, tip = MOVED }),
		"stop",
		"no longer the tip"
	)
end
for label, tip in { ["no tip"] = false, ["empty tip"] = "", ["error as the tip"] = "null" } :: { [string]: any } do
	local made = plan({ attempt = "2", tip = tip })
	ends(label, made, "stop", "could not be read")
	check(`{label}: does not claim the branch moved`, not has(made.reason, "no longer the tip"))
	check(
		`{label}: what next`,
		has(made.reason, "Rerun this run, or use Run workflow on main and choose the map " .. HOW)
	)
	local release = plan({ attempt = "2", tip = tip, pulls = RELEASE })
	ends(`{label}, release`, release, "stop", "choose the `dev` map")
	check(`{label}, release: what next`, has(release.reason, "Rerun this run, or use Run workflow on main"))
	local onDev = plan({ attempt = "2", tip = tip, branch = "dev/summer", pulls = devPush.pulls })
	ends(`{label}, dev`, onDev, "stop", "Rerun this run, or use Run workflow on dev/summer.")
end
local refused = plan({ attempt = "2", tip = MOVED, pulls = RELEASE })
ends("refused release", refused, "stop", "no longer the tip")
check("refused release: only if it isn't out", has(refused.reason, "If the live place's version history"))
check("refused release: how to ship it", has(refused.reason, "Run workflow on main and choose the `dev` map"))
ends("refused fix", plan({ attempt = "2", tip = MOVED }), "stop", "Use Run workflow on main and choose the map " .. HOW)
ends(
	"refused dev push",
	plan({ attempt = "2", tip = MOVED, branch = "dev/summer", pulls = devPush.pulls }),
	"stop",
	"Use Run workflow on dev/summer."
)

local waiting = plan({ unpublished = { pull("fix", "main"), pull("dev/summer", "main") } })
ends("fix after an unpublished release", waiting, "stop", "#12 (dev/summer)")
check("fix after an unpublished release: why", has(waiting.reason, "whose publish was never confirmed"))
check("fix after an unpublished release: how", has(waiting.reason, "Run workflow on main and choose the map " .. HOW))
local second = pull("dev/winter", "main")
second.number = 15
local several = plan({ unpublished = { RELEASE[1], second, RELEASE[1] } })
ends("two unpublished releases, one listed twice", several, "stop", "#12 (dev/summer), #15 (dev/winter):")
ends(
	"rerun of a fix after an unpublished release",
	plan({ attempt = "2", tip = MOVED, unpublished = RELEASE }),
	"stop",
	"never confirmed"
)
local unmerged = pull("dev/summer", "main")
unmerged.merged_at = nil
publishes(
	"nothing in the list is a release",
	plan({
		unpublished = {
			unmerged,
			pull("fix", "main"),
			pull("dev/summer", "dev/other"),
			pull("dev/summer", "main", "someone/game"),
			orphan,
		},
	}),
	"live",
	"live"
)
local headless = pull("dev/summer", "main")
headless.head = nil
local baseless = pull("dev/summer", "main")
baseless.base = 5
local numberedBase = pull("dev/summer", "main")
numberedBase.base.ref = 5
local emptyBase = pull("dev/summer", "main")
emptyBase.base = {}
local numberedMerge = pull("dev/summer", "main")
numberedMerge.merged_at = 5
local flaggedMerge = pull("dev/summer", "main")
flaggedMerge.merged_at = false
for label, unpublished in
	{
		["base ref that is a number"] = { numberedBase },
		["base without a ref"] = { emptyBase },
		["merge time that is a number"] = { numberedMerge },
		["merge time that is false"] = { flaggedMerge },
		["no list"] = false,
		["error body"] = { message = "Server Error" },
		["odd entry"] = { "x" },
		["entry without a head"] = { headless },
		["entry with an odd base"] = { baseless },
	} :: { [string]: any }
do
	local made = plan({ unpublished = unpublished })
	ends(`unpublished, {label}`, made, "stop", "could not be checked")
	check(
		`unpublished, {label}: what next`,
		has(made.reason, "Rerun this run, or use Run workflow on main and choose the map " .. HOW)
	)
	publishes(`release, {label}`, plan({ unpublished = unpublished, pulls = RELEASE }), "live", "dev")
	publishes(
		`dev push, {label}`,
		plan({ branch = "dev/summer", pulls = devPush.pulls, unpublished = unpublished }),
		"dev",
		"dev"
	)
end
for _, map in { "live", "dev" } do
	publishes(`manual {map} map`, manual("main", "publish", map, { unpublished = RELEASE }), "live", map)
end

local refless = pull("dev/summer", "main")
refless.head.ref = nil
local nameless = pull("dev/summer", "main")
nameless.head.repo = {}
for label, unreadable in { ["no head"] = headless, ["no head ref"] = refless, ["no repo name"] = nameless } do
	ends(`merged PR with {label}`, plan({ pulls = { unreadable } }), "stop", "branch could not be read")
end
ends("PR with an odd base", plan({ pulls = { baseless } }), "skip", "merged pull request")

local function broken(change: (any) -> ()): any
	local made = config()
	change(made)
	return made
end

for label, change in
	{
		["no universe"] = function(c)
			c.universeId = 0
		end,
		["text place"] = function(c)
			c.startPlaceId = "123"
		end,
		["negative owner"] = function(c)
			c.ownerId = -1
		end,
		["fractional universe"] = function(c)
			c.universeId = 1.5
		end,
	} :: { [string]: (any) -> () }
do
	ends(label, plan({ config = broken(change) }), "skip", "roblox.json")
end
ends(
	"owner type",
	plan({ config = broken(function(c)
		c.ownerType = "Team"
	end) }),
	"skip",
	"ownerType"
)
local NO_KEY = "The ROBLOX_OPEN_CLOUD_API_KEY repo secret is not set."
ends("no key", plan({ key = false }), "skip", NO_KEY)
ends("no key for a release", plan({ key = false, pulls = { pull("dev/summer", "main") } }), "skip", NO_KEY)
ends("no key for dev", plan({ key = false, branch = "dev/summer", pulls = devPush.pulls }), "skip", NO_KEY)
ends("no key, by hand", manual("main", "publish", "dev", { key = false }), "skip", NO_KEY)
for _, branch in { "main", "dev/summer" } do
	ends(`restart without a key on {branch}`, manual(branch, "restart only", nil, { key = false }), "stop", NO_KEY)
end

local noDevIds = broken(function(c)
	c.dev = { universeId = 0, startPlaceId = 0 }
end)
local noDev = broken(function(c)
	c.dev = nil
end)
for label, changes in
	{
		["no dev IDs"] = { config = noDevIds },
		["no dev section"] = { config = noDev },
	} :: { [string]: { [string]: any } }
do
	local name = "dev.universeId"
	local push = table.clone(devPush) :: any
	local release: any = { pulls = { pull("dev/summer", "main") } }
	for key, value in changes do
		push[key] = value
		release[key] = value
	end
	ends(`dev publish, {label}`, plan(push), "skip", name)
	local shipped = plan(release)
	publishes(`release, {label}`, shipped, "live", "live")
	check(`release, {label}: says which map`, has(shipped.reason, "no dev game") and has(shipped.reason, "live map"))
	check(`release, {label}: names the branch`, has(shipped.reason, "dev/summer"))
	check(`urgent fix, {label}: nothing to say`, plan(changes).reason == "")
	ends(`manual dev map, {label}`, manual("main", "publish", "dev", changes), "stop", name)
	publishes(`urgent fix, {label}`, plan(changes), "live", "live")
	publishes(`by hand, {label}`, manual("main", "publish", "choose", changes), "live", "live")
	for _, history in { false, { message = "Server Error" } } :: { any } do
		local unsure = table.clone(changes)
		unsure.unpublished = history
		publishes(`unknown history, {label}`, plan(unsure), "live", "live")
	end
	for _, from in { "fix/b", "feature", "dev/summer" } do
		local held = table.clone(changes)
		held.unpublished = RELEASE
		held.pulls = { pull(from, "main") }
		publishes(`{from} after an unpublished release, {label}`, plan(held), "live", "live")
	end
	local unnamed = table.clone(changes)
	unnamed.pulls = { headless }
	publishes(`unreadable branch, {label}`, plan(unnamed), "live", "live")
	for tip, problem in { [MOVED] = "no longer the tip", [""] = "could not be read" } do
		local late = table.clone(release)
		late.attempt, late.tip = "2", tip
		local made = plan(late)
		ends(`rerun of a release, tip '{tip}', {label}`, made, "stop", problem)
		check(
			`rerun of a release, tip '{tip}', {label}: no map to choose`,
			has(made.reason, "se Run workflow on main.") and not has(made.reason, "choose")
		)
	end
end
for label, dev in
	{
		["only a dev universe"] = { universeId = 11000000001, startPlaceId = 0 },
		["only a dev place"] = { universeId = 0, startPlaceId = 120000000000002 },
		["text dev IDs"] = { universeId = "1", startPlaceId = "2" },
		["dev that is a number"] = 5,
	} :: { [string]: any }
do
	local partly = broken(function(c)
		c.dev = dev
	end)
	ends(`release, {label}`, plan({ config = partly, pulls = RELEASE }), "stop", "needs the dev game's map")
	ends(`fix after a release, {label}`, plan({ config = partly, unpublished = RELEASE }), "stop", "never confirmed")
	ends(`dev publish, {label}`, plan({ config = partly, branch = "dev/summer", pulls = devPush.pulls }), "skip", "dev")
	ends(`unknown history, {label}`, plan({ config = partly, unpublished = false }), "stop", "could not be checked")
	ends(`by hand, {label}`, manual("main", "publish", "choose", { config = partly }), "stop", "Choose the map")
end
ends(
	"dev restart without its IDs",
	manual("dev/summer", "restart only", nil, { config = noDevIds }),
	"stop",
	"dev.universeId"
)
for part, name in { ownerId = "ownerId", ownerType = "ownerType" } do
	local odd = broken(function(c)
		c[part] = "odd"
	end)
	ends(`live restart with an odd {part}`, manual("main", "restart only", nil, { config = odd }), "stop", name)
end
for _, branch in { "main", "dev/summer" } do
	local target = if branch == "main" then "live" else "dev"
	local universe = if branch == "main" then LIVE_UNIVERSE else DEV_UNIVERSE
	local place = if branch == "main" then LIVE_PLACE else DEV_PLACE
	for _, action in { "publish", "restart only" } do
		for _, map in { "live", "dev", "choose" } do
			local made = manual(branch, action, map)
			local stops = branch == "main" and action == "publish" and map == "choose"
			check(`{branch}, {action}, {map}: runs`, made.result == (if stops then "stop" else "publish"))
			if not stops then
				check(`{branch}, {action}, {map}: game`, made.target == target)
				check(`{branch}, {action}, {map}: ids`, made.universeId == universe and made.placeId == place)
			end
		end
	end
end
local samePlace = broken(function(c)
	c.dev.startPlaceId = c.startPlaceId
end)
ends(
	"dev place is the live one",
	plan({ branch = "dev/summer", pulls = devPush.pulls, config = samePlace }),
	"skip",
	"live"
)
ends("dev restart on the live place", manual("dev/summer", "restart only", nil, { config = samePlace }), "stop", "live")
local sameGame = broken(function(c)
	c.dev.universeId = c.universeId
end)
ends(
	"dev IDs are the live game's",
	plan({ branch = "dev/summer", pulls = devPush.pulls, config = sameGame }),
	"skip",
	"live"
)
ends(
	"release with the live game as dev",
	plan({ config = sameGame, pulls = { pull("dev/x", "main") } }),
	"stop",
	"live"
)

for _, minutes in { -1, 241, 1.5, "15" } :: { any } do
	local bad = broken(function(c)
		c.restartMinutes.live = minutes
	end)
	ends(`restart minutes {minutes}`, plan({ config = bad }), "stop", "restartMinutes")
end
local never = broken(function(c)
	c.restartMinutes = nil
end)
check("no restartMinutes means never", plan({ config = never }).restartMinutes == "0")

local outputs = Release.Outputs(plan({ pulls = { pull("dev/summer", "main") } }))
check(
	"outputs",
	outputs
		== "result=publish\nreason=\nretry=false\naction=publish\ntarget=live\n"
			.. `universe_id={LIVE_UNIVERSE}\nplace_id={LIVE_PLACE}\nmap_place_id={DEV_PLACE}\n`
			.. "map=dev\nrestart_minutes=15\ncheck_items=true\n"
)
local injected = Release.Outputs(manual("x\nresult=publish\r\nplace_id=1"))
check("outputs cannot gain lines", select(2, string.gsub(injected, "\n", "")) == 11 and not has(injected, "\r"))
check("annotation escapes", Release.Annotation("error", "50%\r\n::x") == "::error::50%25%0D%0A::x")

local function stated(state: any): any
	return broken(function(c)
		c.state = state
	end)
end

publishes("LIVE state", plan({ config = stated("LIVE") }), "live", "live")
for _, changes in
	{
		{},
		{ pulls = { pull("dev/summer", "main") } },
		devPush,
		{ unpublished = RELEASE },
		{ pulls = false },
		{ key = false, pulls = { pull("dev/summer", "main") } },
		{ event = "workflow_dispatch", map = "dev" },
		{ event = "workflow_dispatch", action = "restart only" },
	} :: { { [string]: any } }
do
	local indevChanges = table.clone(changes)
	indevChanges.config = stated("INDEV")
	local live, indev = plan(changes), plan(indevChanges)
	check("INDEV: no item check", indev.checkItems == false)
	indev.checkItems = live.checkItems
	check("INDEV: otherwise the same", Release.Outputs(indev) == Release.Outputs(live))
end
for _, state in { "indev", "Live", "DEV", "", 1, true } :: { any } do
	ends(`state '{state}'`, plan({ config = stated(state) }), "stop", "must be INDEV or LIVE")
	ends(
		`state '{state}', restart only`,
		manual("main", "restart only", nil, { config = stated(state) }),
		"stop",
		"must be INDEV or LIVE"
	)
end

local function gate(head: string, changes: { [string]: any }?): (boolean, string)
	local made: any = { base = "main", head = head, headRepository = REPO, repository = REPO, config = config() }
	for name, value in changes or {} do
		made[name] = value
	end
	return Release.Gate(made)
end

local REFUSAL = "This game is LIVE, so features go into the open `dev/` branch and are tried in the dev game first; "
	.. "urgent fixes use a `fix/` branch; merging this PR anyway will publish it to players."
for _, head in { "dev/summer", "fix/crash", "revert-12-dev/summer" } do
	local passed, said = gate(head)
	check(`gate: {head} passes`, passed and has(said, `{head} may go into main`))
	passed, said = gate(head, { headRepository = "someone/game" })
	check(`gate: a fork's {head} fails`, not passed and has(said, REFUSAL))
end
for _, head in
	{
		"feature",
		"feature/x",
		"hotfix/x",
		"dev",
		"dev/",
		"fix/",
		"revert-",
		"devtools",
		"fixes/a",
		"revert/a",
		"x/dev/a",
		"Dev/a",
	}
do
	local passed, said = gate(head)
	check(`gate: {head} fails`, not passed and has(said, REFUSAL) and has(said, head))
	check(`gate: {head} into another branch`, (gate(head, { base = "dev/summer" })))
	check(`gate: {head} in INDEV`, (gate(head, { config = stated("INDEV") })))
end
local ALONE = "This game is LIVE, so features go into the open `dev/` branch and ship together when it is merged; "
	.. "urgent fixes use a `fix/` branch; merging this PR anyway will publish it to players."
for label, alone in { ["no dev IDs"] = noDevIds, ["no dev section"] = noDev } do
	local passed, said = gate("feature", { config = alone })
	check(`gate, {label}: fails`, not passed and has(said, ALONE))
	check(`gate, {label}: no dev game to try it in`, not has(said, "dev game"))
	for _, head in { "dev/summer", "fix/crash", "revert-12-dev/summer" } do
		check(`gate, {label}: {head} passes`, (gate(head, { config = alone })))
	end
end
check("gate: a fork in INDEV", (gate("x", { config = stated("INDEV"), headRepository = "someone/game" })))
check("gate: LIVE state is LIVE", not gate("feature", { config = stated("LIVE") }))
for _, changes in { {}, { base = "dev/summer" } } :: { { [string]: any } } do
	changes.config = stated("indev")
	local passed, said = gate("dev/summer", changes)
	check("gate: odd state fails", not passed and has(said, "must be INDEV or LIVE"))
end
for _, base in { "Main", "main2", "maintenance", "x/main" } do
	check(`gate: {base} is not main`, (gate("feature", { base = base })))
end
for _, other in { "Team/game", "team/Game", "team/other", "team/game-fork", "" } do
	local passed, said = gate("dev/summer", { headRepository = other })
	check(`gate: '{other}' is another repository`, not passed and has(said, REFUSAL))
end

local STATE_PROBLEM = "state in roblox.json must be INDEV or LIVE."
local function written(state: string): string
	return (string.gsub(CONFIG, "^{", function()
		return `\{"state":{state},`
	end))
end

for _, state in
	{
		"null",
		" null ",
		"false",
		'" LIVE "',
		'"LIVE "',
		'" INDEV"',
		'"INDEV "',
		"[]",
		'["LIVE"]',
		"{}",
		'{"state":"LIVE"}',
	}
do
	local read = Release.Config(written(state))
	local made = plan({ config = read })
	check(`written state {state}: plan stops`, made.result == "stop" and made.reason == STATE_PROBLEM)
	local passed, said = gate("dev/summer", { config = read })
	check(`written state {state}: gate fails`, not passed and said == STATE_PROBLEM)
end
for _, text in { `\{"st\\u0061te":null}`, `\{"state"\n:\tnull}`, `\{"state":"INDEV","state":null}` } do
	check(`{text}: gate fails`, not gate("dev/summer", { config = Release.Config(text) }))
end
publishes("no state in the file", plan({ config = Release.Config(CONFIG) }), "live", "live")
publishes("written LIVE", plan({ config = Release.Config(written('"LIVE"')) }), "live", "live")
check("written INDEV", plan({ config = Release.Config(written('"INDEV"')) }).checkItems == false)
for _, extra in { '"dev":{"state":null}', '"note":"state: null"', '"other":null' } do
	check(`{extra} is not the state`, (gate("dev/summer", { config = Release.Config(`\{{extra}}`) })))
end

local NOT_OBJECT = "roblox.json must be a JSON object"
for _, text in { "null", "5", "true", '"LIVE"', "[]", "[1]", ' [{"state":"INDEV"}]' } do
	local read, problem = pcall(Release.Config, text)
	check(`config {text} is refused`, not read and string.find(tostring(problem), NOT_OBJECT, 1, true) == 1)
end
for _, text in { "{}", " \n{}" } do
	ends(`config {text}`, plan({ config = Release.Config(text) }), "skip", "universeId")
end

local CONFIG_PATH =
	`{process.env.TMPDIR or process.env.TEMP or process.env.TMP or "/tmp"}/release-spec-{os.time()}-{math.random(
		1,
		1000000
	)}.json`
local function run(text: string, arguments: { string }): (number, string)
	local all = { "run", "release" }
	table.move(arguments, 1, #arguments, 3, all)
	table.insert(all, "--config")
	table.insert(all, CONFIG_PATH)
	fs.writeFile(CONFIG_PATH, text)
	local result = process.exec("lune", all, { env = { GITHUB_OUTPUT = "" } })
	fs.removeFile(CONFIG_PATH)
	return result.code, result.stdout
end

local PLAN = { "plan", "--event", "push", "--branch", "main", "--sha", SHA, "--repository", REPO }
local GATE = { "gate", "--base", "main", "--head", "dev/summer", "--repository", REPO, "--head-repository", REPO }
for text, expected in { [written("null")] = STATE_PROBLEM, ["null"] = NOT_OBJECT, ["[]"] = NOT_OBJECT } do
	for _, arguments in { PLAN, GATE } do
		local code, said = run(text, arguments)
		check(`command {arguments[1]}, {expected}`, code == 1 and has(said, "::error::") and has(said, expected))
	end
end
for label, ending in { missing = {}, empty = { "--head-repository", "" } } :: { [string]: { string } } do
	local function deleted(text: string, base: string): (number, string)
		local arguments = { "gate", "--base", base, "--head", "dev/summer", "--repository", REPO }
		table.move(ending, 1, #ending, #arguments + 1, arguments)
		return run(text, arguments)
	end
	check(`command gate, {label} head repository, INDEV`, deleted(written('"INDEV"'), "main") == 0)
	check(`command gate, {label} head repository, other base`, deleted(CONFIG, "dev/summer") == 0)
	local code, said = deleted(CONFIG, "main")
	check(`command gate, {label} head repository, LIVE main`, code == 1 and has(said, REFUSAL))
end
for index = 2, 6, 2 do
	local arguments = table.clone(GATE)
	arguments[index + 1] = ""
	local code, said = run(CONFIG, arguments)
	check(`command gate, empty {arguments[index]}`, code == 1 and has(said, `{arguments[index]} is missing`))
end

local UNIVERSE = LIVE_UNIVERSE
local PASSES = `https://apis.roblox.com/game-passes/v1/universes/{UNIVERSE}/game-passes/creator?pageSize=50`
local PRODUCTS =
	`https://apis.roblox.com/developer-products/v2/universes/{UNIVERSE}/developer-products/creator?pageSize=50`

local ITEMS = {
	Packs = {
		{ Name = "PACK ONE", ProductId = 2000000001 },
		{ Name = "PACK TWO", ProductId = 2000000002 },
		{ Name = "PACK THREE", ProductId = 2000000003 },
		{ Name = "PACK FOUR", ProductId = 2000000004 },
	},
	Passes = {
		{ Name = "PASS ONE", PassId = 1000000001 },
		{ Name = "PASS TWO", PassId = 1000000002 },
	},
}

local function product(index: number, sale: boolean?): any
	return { productId = ITEMS.Packs[index].ProductId, isForSale = sale ~= false }
end

local function pass(index: number, sale: boolean?): any
	return { gamePassId = ITEMS.Passes[index].PassId, isForSale = sale ~= false }
end

local function served(): { [string]: any }
	return {
		[PRODUCTS] = {
			status = 200,
			body = { developerProducts = { product(1), product(2) }, nextPageToken = "a b+/=" },
		},
		[PRODUCTS .. "&pageToken=a%20b%2B%2F%3D"] = {
			status = 200,
			body = { developerProducts = { product(3), product(4) }, nextPageToken = "" },
		},
		[PASSES] = { status = 200, body = { gamePasses = { pass(1) }, nextPageToken = "two" } },
		[PASSES .. "&pageToken=two"] = { status = 200, body = { gamePasses = { pass(2) } } },
	}
end

local function items(change: (({ [string]: any }) -> ())?): (boolean, string)
	local pages = served()
	if change then
		change(pages)
	end
	local asked = 0
	local passed, said = Release.CheckItems(UNIVERSE, ITEMS, function(url)
		asked += 1
		if asked > 20 then
			error("too many requests")
		end
		return pages[url] or { status = 404 }
	end)
	check("items: paging ends", asked <= 20)
	return passed, said
end

local ok, message = items()
check("all on sale across pages", ok and has(message, "6"))
ok, message = items(function(pages)
	pages[PRODUCTS].body.developerProducts = { product(1, false) }
	pages[PASSES .. "&pageToken=two"].body.gamePasses = {}
end)
check("fails when off sale or missing", not ok)
check("names the off-sale pack", has(message, "PACK ONE") and has(message, "2000000001") and has(message, "off sale"))
check("names the missing pack", has(message, "PACK TWO") and has(message, "missing"))
check("names the missing pass", has(message, "PASS TWO") and has(message, "1000000002"))
check("leaves good items out", not has(message, "PACK THREE") and not has(message, "PASS ONE"))
ok, message = items(function(pages)
	pages[PASSES].body.gamePasses = { { gamePassId = ITEMS.Passes[1].PassId } }
end)
check("no isForSale is not on sale", not ok and has(message, "off sale"))

for _, list in
	{
		{ first = PRODUCTS, last = PRODUCTS .. "&pageToken=a%20b%2B%2F%3D", field = "developerProducts" },
		{ first = PASSES, last = PASSES .. "&pageToken=two", field = "gamePasses" },
	}
do
	local address = string.split(list.first, "?")[1]
	local function extra(response: any): (boolean, string)
		return items(function(pages)
			pages[list.last].body.nextPageToken = "extra"
			pages[list.first .. "&pageToken=extra"] = response
		end)
	end
	ok, message = extra({ status = 200, body = { [list.field] = {} } })
	check(`items: {list.field}, a good extra page passes`, ok)
	for label, bad in
		{
			["HTTP error"] = {
				says = "HTTP 403. Check the key's scopes, and that it covers this experience",
				status = 403,
				body = { [list.field] = {} },
			},
			["no body"] = { says = "a page that could not be read", status = 200 },
			["wrong shape"] = { says = "a page that could not be read", status = 200, body = { errorCode = "Unknown" } },
			["text item"] = { says = "an item that could not be read", status = 200, body = { [list.field] = { "x" } } },
			["item without an ID"] = {
				says = "an item that could not be read",
				status = 200,
				body = { [list.field] = { { isForSale = true } } },
			},
			["odd token"] = {
				says = "bad or repeating page token",
				status = 200,
				body = { [list.field] = {}, nextPageToken = 5 },
			},
			["repeating token"] = {
				says = "bad or repeating page token",
				status = 200,
				body = { [list.field] = {}, nextPageToken = "extra" },
			},
		} :: { [string]: any }
	do
		ok, message = extra(bad)
		check(`items: {list.field}, {label} never passes`, not ok)
		check(`items: {list.field}, {label} says why`, has(message, `{address} returned`) and has(message, bad.says))
	end
end
ok, message = Release.CheckItems(UNIVERSE, ITEMS, function(): any
	error("no network")
end)
check("items: a request that throws fails", not ok and has(message, "no network"))

local function restarts(minutes: any, after: string, status: number?): (boolean, string, { any })
	local calls = {}
	local done, said = Release.Restart(
		{ universeId = LIVE_UNIVERSE, placeId = LIVE_PLACE, minutes = minutes, after = after },
		function(url, body)
			table.insert(calls, { url = url, body = body })
			if status == -1 then
				error("timed out")
			end
			return { status = status or 200 }
		end
	)
	return done, said, calls
end

local calls
ok, message, calls = restarts("15", "publish")
check("restart succeeds", ok and #calls == 1)
check("restart url", calls[1].url == `https://apis.roblox.com/server-management/v1/universes/{LIVE_UNIVERSE}/restarts`)
check(
	"restart body",
	serde.encode("json", calls[1].body)
		== `\{"bleedOffDurationMinutes":15,"places":\{"{LIVE_PLACE}":\{"excludeCurrentVersion":true}}}`
)
check("240 is allowed", (restarts(240, "nothing")))

ok, message, calls = restarts("0", "publish")
check("0 after a publish makes no call", ok and #calls == 0 and has(message, "No restart"))
ok, message, calls = restarts("0", "nothing")
check("0 for restart only fails", not ok and #calls == 0 and has(message, "restartMinutes"))
check("0 for restart only claims no publish", not has(message, "WAS published") and has(message, "Not published"))

for _, minutes in { "241", "-1", "1.5", "soon", "" } do
	ok, message, calls = restarts(minutes, "publish")
	check(`minutes '{minutes}' fail`, not ok and #calls == 0 and has(message, "WAS published"))
end
for _, status in { 403, 500, -1 } do
	ok, message = restarts(15, "publish", status)
	check(`{status} after a publish fails`, not ok)
	check(`{status} names the key only when refused`, has(message, "covers this experience") == (status == 403))
	check(
		`{status} after a publish says it was published`,
		has(message, "WAS published") and has(message, "restart only") and has(message, "Run workflow")
	)
	ok, message = restarts(15, "nothing", status)
	check(`{status} on restart only fails`, not ok)
	check(
		`{status} on restart only claims no publish`,
		has(message, "Not published") and not has(message, "WAS published")
	)
end
ok, message, calls = restarts(15, "maybe")
check("an unknown --after makes no call", not ok and #calls == 0 and not has(message, "WAS published"))

local START = "<!-- release-list:start -->"
local END = "<!-- release-list:end -->"

local function merged(number: number, title: string, mergedAt: string?, head: string?, headRepo: string?): any
	return {
		number = number,
		title = title,
		html_url = `https://github.com/{REPO}/pull/{number}`,
		merged_at = mergedAt or `2026-12-29T10:00:{string.format("%02d", number)}Z`,
		base = { ref = "dev/summer" },
		head = { ref = head or `feature-{number}`, repo = { full_name = headRepo or REPO } },
	}
end

local function devPull(body: string?): any
	return {
		number = 20,
		body = body,
		base = { ref = "main" },
		head = { ref = "dev/summer", repo = { full_name = REPO } },
	}
end

local function line(number: number, title: string): string
	return `- [{title}](https://github.com/{REPO}/pull/{number})`
end

local function notes(body: string?, list: { any }): string
	return Release.Notes(devPull(body), list)
end

local two = { merged(3, "Second", "2026-12-29T11:00:00Z"), merged(4, "First", "2026-12-29T09:00:00Z") }
local block = `{START}\n{line(4, "First")}\n{line(3, "Second")}\n{END}`

check("adds to an empty body", notes(nil, two) == block)
check("adds at the end", notes("Intro", two) == "Intro\n\n" .. block)
check("adds after a newline", notes("Intro\n", two) == "Intro\n\n" .. block)
check(
	"rewrites between the markers only",
	notes(`Intro  \n\n{START}\nold\n{END}\n\n  After\n`, two) == `Intro  \n\n{block}\n\n  After\n`
)
check(
	"keeps CRLF",
	notes(`A\r\n{START}\r\nold\r\n{END}\r\nB\r\n`, two)
		== `A\r\n{START}\r\n{line(4, "First")}\r\n{line(3, "Second")}\r\n{END}\r\nB\r\n`
)
check("adds with CRLF", notes("A\r\n", two) == "A\r\n\r\n" .. string.gsub(block, "\n", "\r\n"))
check("running twice changes nothing", notes(notes("Intro", two), two) == "Intro\n\n" .. block)
check("empty list placeholder", notes(`{START}\nold\n{END}`, {}) == `{START}\nNo pull requests merged yet.\n{END}`)

for label, body in
	{
		["start only"] = `mine\n{START}\nkeep me`,
		["end only"] = `mine\n{END}\nkeep me`,
		["reversed"] = `{END}\nkeep me\n{START}\nalso me`,
	}
do
	local once = notes(body, two)
	check(`{label}: keeps the text and appends`, once == body .. "\n\n" .. block)
	check(`{label}: stays put on the next run`, notes(once, two) == once)
end
check(
	"two starts: only the inner pair",
	notes(`{START}\nkeep\n{START}\nold\n{END}\ntail`, two) == `{START}\nkeep\n{block}\ntail`
)
check(
	"two blocks: only the first",
	notes(`{START}\nold\n{END}\nkeep\n{START}\nmine\n{END}`, two) == `{block}\nkeep\n{START}\nmine\n{END}`
)
local quoted = `Use \`{START}\` and \`{END}\` here`
check("markers inside a sentence are text", notes(quoted, two) == quoted .. "\n\n" .. block)

local function titled(title: string): string
	return notes(nil, { merged(1, title) })
end

check("end marker in a title", titled(`a {END} b`) == `{START}\n{line(1, "a &lt;!-- release-list:end --> b")}\n{END}`)
check("open comment in a title", titled("a <!-- b") == `{START}\n{line(1, "a &lt;!-- b")}\n{END}`)
check("brackets in a title", titled("[x](http://e) ]") == `{START}\n{line(1, "(x)(http://e) )")}\n{END}`)
check("backtick and backslash", titled("a `b` c\\") == `{START}\n{line(1, "a b c")}\n{END}`)
check(
	"newlines in a title",
	titled(`a\r\n{END}\nb`) == `{START}\n{line(1, "a  &lt;!-- release-list:end --> b")}\n{END}`
)
local GAP = "\u{200B}"
check(
	"mentions and issue references in a title",
	titled("@someone fixes #12, GH-13 and team/x#14, https://github.com/team/x/issues/15")
		== `{START}\n{line(
			1,
			`@{GAP}someone fixes #{GAP}12, GH-{GAP}13 and team/x#{GAP}14, https://github.com/team/x/issues/{GAP}15`
		)}\n{END}`
)
check(
	"entities in a title stay text",
	titled("&#x40;name &commat;x &#64;y <z")
		== `{START}\n{line(1, `&amp;#x40;name &amp;commat;x &amp;#{GAP}64;y &lt;z`)}\n{END}`
)
check("an empty title", titled("`") == `{START}\n{line(1, "#1")}\n{END}`)

local back = merged(5, "Bring main back", nil, "main")
local forkMain = merged(6, "From a fork", nil, "main", "someone/game")
local closed = merged(7, "Closed")
closed.merged_at = nil
local elsewhere = merged(8, "Other base")
elsewhere.base.ref = "main"
check(
	"lists only what the update added",
	notes(nil, { back, forkMain, closed, elsewhere, merged(20, "Summer") })
		== `{START}\n{line(6, "From a fork")}\n{END}`
)
local hostile = merged(9, "x")
hostile.html_url = "https://github.com/a) <!--"
check("an odd url is refused", not pcall(notes, nil, { hostile }))
check("a list that is not a list is refused", not pcall(notes, nil, { message = "Server Error" } :: any))

print(checks .. " release checks passed")
