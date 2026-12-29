local serde = require("@lune/serde")

local History = require("./support/history")

local checks = 0
local function check(name: string, condition: boolean)
	checks += 1
	assert(condition, "FAILED: " .. name)
end

local function has(text: string, part: string): boolean
	return string.find(text, part, 1, true) ~= nil
end

local REPO = "team/game"

local function sha(name: string): string
	local text = ""
	for index = 1, 40 do
		text ..= string.format("%x", (string.byte(name, (index - 1) % #name + 1) + index) % 16)
	end
	return text
end

local function at(minute: number): string
	return string.format("2026-12-29T10:%02d:00Z", minute)
end

local function step(name: string, conclusion: string?, minute: number?, status: string?): any
	return {
		name = name,
		status = status or "completed",
		conclusion = conclusion,
		completed_at = if minute then at(minute) else nil,
	}
end

local function publishJob(conclusion: string, publish: string?, minute: number, restart: string?): any
	local steps = { step("Set up job", "success", minute) }
	if publish then
		table.insert(steps, step("Publish", publish, minute))
	end
	if restart then
		table.insert(steps, step("Restart outdated servers", restart, minute))
	end
	return { name = "publish", status = "completed", conclusion = conclusion, steps = steps }
end

local function run(id: number, commit: string, minute: number, jobs: { any }): any
	return {
		id = id,
		head_sha = sha(commit),
		head_branch = "main",
		updated_at = at(minute),
		jobs = jobs,
	}
end

local CURRENT = run(
	900,
	"now",
	59,
	{ { name = "publish", status = "in_progress", steps = { step("Publish", nil, nil, "queued") } } }
)

local function github(runs: { any }, changes: { [string]: any }?): (History.Get, { string })
	local calls: { string } = {}
	local options: any = changes or {}
	return function(path: string): (boolean, string)
		table.insert(calls, path)
		if options.fail and string.find(path, options.fail, 1, true) then
			return false, "HTTP 502"
		end
		local page = tonumber(string.match(path, "[?&]page=(%d+)")) :: number
		local items: { any } = {}
		local field = "workflow_runs"
		local total: number? = nil
		local id = string.match(path, "/runs/(%d+)/jobs%?")
		if id then
			field = "jobs"
			for _, one in runs do
				if tostring(one.id) == id then
					items = one.jobs
				end
			end
		else
			items = runs
			total = options.total
		end
		local shown = {}
		for index = (page - 1) * 100 + 1, math.min(page * 100, #items) do
			table.insert(shown, items[index])
		end
		local body = serde.encode("json", { total_count = total or #items, [field] = shown })
		if #shown == 0 then
			body = `\{"total_count":{total or #items},"{field}":[]}`
		end
		return true, body
	end,
		calls
end

local function published(runs: { any }, changes: any?): (History.Published, { string })
	local get, calls = github(runs, changes)
	return History.Published(get, REPO, "main", "900"), calls
end

local function refused(label: string, part: string, call: () -> ())
	local ok, problem = pcall(call)
	check(`{label}: refused`, not ok)
	check(`{label}: says why ({problem})`, has(tostring(problem), part))
end

local old = run(1, "old", 10, {
	{ name = "preflight", status = "completed", conclusion = "success", steps = {} },
	publishJob("success", "success", 10),
})

local first = published({ CURRENT, old })
check("the old workflow's publish counts", first.last == sha("old"))
check("only what was published is tried", #first.tried == 1 and first.tried[1] == sha("old"))

local none = published({ CURRENT })
check("no earlier publish", none.last == nil and #none.tried == 0)

local greenSkip = run(2, "skip", 20, { publishJob("success", "skipped", 20) })
local oldSkip =
	run(3, "oldskip", 21, { { name = "publish", status = "completed", conclusion = "skipped", steps = {} } })
check("green runs that skipped don't count", published({ CURRENT, oldSkip, greenSkip, old }).last == sha("old"))

local redPublished = run(4, "red", 30, { publishJob("failure", "success", 29, "failure") })
check("a red run that published counts", published({ CURRENT, redPublished, old }).last == sha("red"))

local redFailed = run(5, "failed", 31, { publishJob("failure", "failure", 31) })
local afterFailure = published({ CURRENT, redFailed, old })
check("a failed publish is not the last one", afterFailure.last == sha("old"))
check("a failed publish may have reached players", table.find(afterFailure.tried, sha("failed")) ~= nil)

local itemsFailed = run(6, "items", 32, { publishJob("failure", "skipped", 32) })
local afterItems = published({ CURRENT, itemsFailed, old })
check("a run that stopped earlier", afterItems.last == sha("old") and #afterItems.tried == 1)

local setupFailed = run(7, "setup", 33, { publishJob("failure", nil, 33) })
check("a job that failed while setting up", published({ CURRENT, setupFailed, old }).last == sha("old"))

local lost = run(8, "lost", 34, {
	{
		name = "publish",
		status = "completed",
		conclusion = "failure",
		steps = { step("Publish", nil, nil, "in_progress") },
	},
})
check("a runner lost while publishing", table.find(published({ CURRENT, lost, old }).tried, sha("lost")) ~= nil)

local rerun = run(1, "old", 45, { publishJob("failure", "failure", 10), publishJob("success", "success", 44) })
check("the latest publish wins, not the latest run", published({ CURRENT, redPublished, rerun }).last == sha("old"))

local earlierAttempt = run(900, "now", 59, {
	publishJob("failure", "success", 50, "failure"),
	{ name = "publish", status = "in_progress", steps = { step("Publish", nil, nil, "queued") } },
})
check("this run's earlier attempt counts", published({ earlierAttempt, old }).last == sha("now"))

local many = { CURRENT }
for index = 1, 150 do
	table.insert(many, run(1000 + index, "skip", 20, { publishJob("success", "skipped", 20) }))
end
table.insert(many, old)
local deep, deepCalls = published(many)
check("finds a publish on the second page", deep.last == sha("old"))
check("asks for the second page", has(table.concat(deepCalls, " "), "page=2"))

local _, shortCalls = published({ CURRENT, redPublished, old })
check("stops once nothing later can exist", not has(table.concat(shortCalls, " "), "/runs/1/jobs"))

local manyJobs = {}
for _ = 1, 100 do
	table.insert(manyJobs, { name = "notes", status = "completed", conclusion = "success", steps = {} })
end
table.insert(manyJobs, publishJob("success", "success", 40))
check("reads every page of jobs", published({ CURRENT, run(9, "busy", 41, manyJobs), old }).last == sha("busy"))

refused("runs can't be listed", "HTTP 502", function()
	published({ CURRENT, old }, { fail = "/workflows/" })
end)
refused("jobs can't be listed", "HTTP 502", function()
	published({ CURRENT, old }, { fail = "/runs/1/jobs" })
end)
refused("fewer runs than promised", "incomplete", function()
	published({ CURRENT, old }, { total = 3 })
end)
refused("this run is not listed", "this run", function()
	published({ old })
end)
refused("a green publish job without its step", "Publish step", function()
	published({ CURRENT, run(10, "renamed", 50, { publishJob("success", nil, 50) }), old })
end)
refused("a publish without a time", "could not be read", function()
	local job = publishJob("success", "success", 50)
	job.steps[2].completed_at = nil
	published({ CURRENT, run(11, "timeless", 50, { job }), old })
end)
refused("a run of another branch", "could not be read", function()
	local other = run(12, "other", 50, {})
	other.head_branch = "dev/x"
	published({ CURRENT, other, old })
end)
refused("another run is still going", "still going", function()
	local other = run(13, "busy", 20, {})
	other.status = "in_progress"
	published({ CURRENT, other, old })
end)
local waitingRun = run(14, "later", 58, { { name = "publish", status = "queued", steps = {} } })
waitingRun.status = "pending"
check("a waiting run changes nothing", published({ CURRENT, waitingRun, old }).last == sha("old"))

local endless = { CURRENT, redPublished }
for index = 1, 998 do
	table.insert(endless, run(2000 + index, "skip", 20, { publishJob("success", "skipped", 20) }))
end
check("GitHub shows at most 1000 runs", published(endless, { total = 1500 }).last == sha("red"))
refused("no publish among the 1000 newest runs", "incomplete", function()
	endless[2] = greenSkip
	published(endless, { total = 1500 })
end)

for _, body in { "", "null", "{}", "[]", "[null]", "<html>", '{"message":"Not Found"}', '{"total_count":0}' } do
	refused(`runs answer {body}`, "could not be read", function()
		History.Published(function()
			return true, body
		end, REPO, "main", "900")
	end)
end

local asked = ""
pcall(History.Published, function(path)
	asked = path
	return false, "stop"
end, REPO, "dev/a&b#c", "900")
check("branch names are encoded", has(asked, "branch=dev%2Fa%26b%23c&"))

local function pull(number: number, commit: string, mergedAt: string?, head: string?): any
	return {
		number = number,
		title = "Title",
		merged_at = mergedAt,
		merge_commit_sha = sha(commit),
		base = { ref = "main" },
		head = { ref = head or "fix/a", repo = { full_name = REPO } },
	}
end

local function pullPages(list: { any }): History.Get
	return function(path)
		local page = tonumber(string.match(path, "[?&]page=(%d+)")) :: number
		local shown = {}
		for index = (page - 1) * 100 + 1, math.min(page * 100, #list) do
			table.insert(shown, list[index])
		end
		return true, if #shown == 0 then "[]" else serde.encode("json", shown)
	end
end

local lots = {}
for index = 1, 230 do
	table.insert(lots, pull(index, `c{index}`, at(1)))
end
check("reads every page of pull requests", #History.Merged(pullPages(lots), REPO, "main") == 230)
check("no pull requests", #History.Merged(pullPages({}), REPO, "main") == 0)
check("closed without merging is left out", #History.Merged(pullPages({ pull(1, "a", nil) }), REPO, "main") == 0)
for _, body in { "", "null", "{}", "[null]", '{"message":"Server Error"}', "[1]" } do
	refused(`pull requests answer {body}`, "could not be read", function()
		History.Merged(function()
			return true, body
		end, REPO, "main")
	end)
end
refused("pull requests can't be listed", "HTTP 502", function()
	History.Merged(function()
		return false, "HTTP 502"
	end, REPO, "main")
end)
refused("a merged pull request without its commit", "could not be read", function()
	local odd = pull(1, "a", at(1))
	odd.merge_commit_sha = nil
	History.Merged(pullPages({ odd }), REPO, "main")
end)

local two = { pull(1, "a", at(1)), pull(2, "b", at(2)) }
check("the pull request that made this commit", History.Introduced(two, sha("b"))[1] == two[2])
check("only that pull request", #History.Introduced(two, sha("b")) == 1)
check("a commit without a pull request", #History.Introduced(two, sha("c")) == 0)

local function graph(parents: { [string]: { string } }): History.Git
	local bySha: { [string]: { string } } = {}
	for name, list in parents do
		local shas = {}
		for _, parent in list do
			table.insert(shas, sha(parent))
		end
		bySha[sha(name)] = shas
	end
	local function reach(from: string, firstOnly: boolean): { string }
		local found, queue = {}, { from }
		while #queue > 0 do
			local commit = table.remove(queue, 1) :: string
			if not table.find(found, commit) then
				table.insert(found, commit)
				for index, parent in bySha[commit] do
					if index == 1 or not firstOnly then
						table.insert(queue, parent)
					end
				end
			end
		end
		return found
	end
	return function(args)
		if args[1] == "cat-file" then
			return if bySha[string.sub(args[3], 1, 40)] then 0 else 128, ""
		elseif args[1] == "merge-base" then
			return if table.find(reach(args[4], false), args[3]) then 0 else 1, ""
		end
		local first = table.find(args, "--first-parent") ~= nil
		local mergesOnly = table.find(args, "--merges") ~= nil
		local range = args[#args]
		local from, to = string.match(range, "^(%x+)%.%.(%x+)$")
		to = to or string.match(range, "^%x+$")
		if not to or not bySha[to] then
			return 128, ""
		end
		local excluded = if from then reach(from, false) else {}
		local lines = ""
		for _, commit in reach(to, first) do
			if not table.find(excluded, commit) and (not mergesOnly or #bySha[commit] > 1) then
				lines ..= commit .. "\n"
			end
		end
		return 0, lines
	end
end

local git = graph({
	a = {},
	f = { "a" },
	b = { "a", "f" },
	d = { "b" },
	c = { "b", "d" },
	x = { "a" },
	i = { "b" },
	j = { "i" },
})

local function order(commit: string, tried: { string }, changes: any?): string?
	local options = changes or {}
	local shas = {}
	for _, name in tried do
		table.insert(shas, sha(name))
	end
	return History.Order(git, {
		tried = shas,
		sha = sha(commit),
		tip = if options.tip then sha(options.tip) else nil,
		branch = options.branch or "main",
		event = options.event or "push",
	})
end

check("nothing published yet", order("a", {}) == nil)
check("newer than the last publish", order("c", { "b" }) == nil)
check("the same commit again", order("b", { "b" }) == nil)
check("older than the last publish", has(order("b", { "c" }) or "", "newer commit"))
check("older, though the branch was moved back to it", order("b", { "c" }, { tip = "b" }) ~= nil)
check("older than one of several", order("b", { "a", "c" }) ~= nil)
check("a rewritten main stops a push", has(order("x", { "b" }, { tip = "x" }) or "", "rewritten"))
check(
	"a rewritten main can be published by hand",
	order("x", { "b" }, { tip = "x", event = "workflow_dispatch" }) == nil
)
check("a rewritten main, no tip", order("x", { "b" }, { event = "workflow_dispatch" }) ~= nil)
check("a rewritten dev branch publishes its tip", order("x", { "b" }, { tip = "x", branch = "dev/r" }) == nil)
check("a rewritten dev branch, old commit", order("x", { "b" }, { tip = "c", branch = "dev/r" }) ~= nil)
check("a published commit that is gone, dev", order("x", { "gone" }, { tip = "x", branch = "dev/r" }) == nil)
check("a published commit that is gone, main", order("x", { "gone" }, { tip = "x" }) ~= nil)
check("git fails", History.Order(function(args)
	return if args[1] == "cat-file" then 0 else 128, ""
end, { tried = { sha("a") }, sha = sha("b"), tip = sha("b"), branch = "dev/r", event = "push" }) ~= nil)

local prs = { pull(1, "b", at(1), "dev/one"), pull(2, "c", at(2), "fix/two"), pull(3, "x", at(3)) }
local function waiting(last: string?, commit: string, list: { any }?): string
	local numbers = {}
	for _, one in History.Unpublished(git, if last then sha(last) else nil, sha(commit), list or prs) do
		table.insert(numbers, tostring(one.number))
	end
	return table.concat(numbers, ",")
end
check("only what came after the last publish", waiting("b", "c") == "2")
check("a release that never shipped is listed", waiting("a", "c") == "1,2")
check("nothing after the same commit", waiting("c", "c") == "")
check("no earlier publish lists every merged pull request up to here", waiting(nil, "c") == "1,2")
check("no earlier publish, nothing merged yet", waiting(nil, "a") == "")
refused("no earlier publish, unknown commit", "could not be listed", function()
	waiting(nil, "gone")
end)
check("the whole object is kept", History.Unpublished(git, sha("b"), sha("c"), prs)[1] == prs[2])
refused("a merge without its pull request", "merge", function()
	waiting("a", "c", { prs[2] })
end)
local squashed = { prs[1], pull(4, "i", at(4), "dev/four"), pull(5, "j", at(5), "fix/five") }
check("squash merges are listed", waiting("b", "j", squashed) == "4,5")
for label, part in
	{
		["names the commit"] = sha("i"),
		["may be a direct push"] = "direct push",
		["may be a rebase merge"] = "rebase",
		["says what to do"] = "Run workflow on main and choose the map",
	}
do
	refused(`a commit without a pull request, {label}`, part, function()
		waiting("b", "j", { squashed[1], squashed[3] })
	end)
end
check("a commit is forgotten once a later one is published", waiting("i", "j", { squashed[3] }) == "5")
check("a feature's own commits need no pull request", waiting("b", "c", { prs[2] }) == "2")
refused("the last publish is gone", "could not be compared", function()
	waiting("gone", "c")
end)
refused("the last publish is not an ancestor", "could not be compared", function()
	waiting("x", "c")
end)

local function tip(body: string, worked: boolean?): string?
	return History.Tip(function()
		return worked ~= false, body
	end, REPO, "dev/a")
end
check("reads the tip", tip(`\{"ref":"refs/heads/dev/a","object":\{"sha":"{sha("a")}"}}`) == sha("a"))
check("another ref is not the tip", tip(`\{"ref":"refs/heads/dev/ab","object":\{"sha":"{sha("a")}"}}`) == nil)
check("no tip on an error", tip("HTTP 502", false) == nil)
for _, body in { "", "null", "[]", "{}", '{"ref":"refs/heads/dev/a","object":{"sha":"main"}}' } do
	check(`no tip from {body}`, tip(body) == nil)
end

local tries, waits = 0, 0
local result = History.Retry(function()
	tries += 1
	if tries < 3 then
		error("not yet", 0)
	end
	return "done"
end, function()
	waits += 1
end)
check("tries three times", result == "done" and tries == 3 and waits == 2)
refused("gives up with the reason", "still down", function()
	History.Retry(function()
		error("still down", 0)
	end, function() end)
end)

check("text for a list", History.Encode({}) == "[]")
local copied = serde.decode("json", History.Encode({ prs[1] }))
check("the merge time survives", copied[1].merged_at == at(1) and copied[1].head.repo.full_name == REPO)

print(checks .. " history checks passed")
