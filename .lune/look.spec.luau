--!strict
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

if process.os == "windows" then
	print("look checks skipped: the stand-in for gh needs a Unix shell")
	process.exit(0)
end

local REPOSITORY = "owner/game"
local EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
local CURRENT = 9

local base = process.env.TMPDIR or process.env.TEMP or process.env.TMP or "/tmp"
local workDir = `{base}/look-spec-{os.time()}-{math.random(1, 1000000)}`
local bin = `{workDir}/bin`
local work = `{workDir}/work`
fs.writeDir(bin)
fs.writeDir(work)
fs.writeFile(`{work}/aftman.toml`, fs.readFile("aftman.toml"))
fs.writeFile(
	`{bin}/gh`,
	[[#!/bin/sh
file="$FAKE_GH/$(printf %s "$2" | tr -c 'A-Za-z0-9' '_')"
if [ "$1" = "api" ] && [ -f "$file" ]; then
	cat "$file"
else
	echo "gh: Not Found (HTTP 404)" >&2
	exit 1
fi
]]
)
assert(process.exec("chmod", { "+x", `{bin}/gh` }).ok, "the stand-in for gh could not be made")

local failures: { string } = {}
local count = 0

local function check(label: string, condition: boolean)
	count += 1
	if not condition then
		table.insert(failures, label)
	end
end

local function git(args: { string }): string
	local result = process.exec("git", args, {
		cwd = work,
		env = {
			GIT_CONFIG_GLOBAL = "/dev/null",
			GIT_AUTHOR_NAME = "spec",
			GIT_AUTHOR_EMAIL = "spec@example.com",
			GIT_COMMITTER_NAME = "spec",
			GIT_COMMITTER_EMAIL = "spec@example.com",
		},
	})
	assert(result.ok, result.stderr)
	return (string.gsub(result.stdout, "%s+$", ""))
end

local function commit(message: string, ...: string): string
	local args = { "commit-tree", EMPTY_TREE, "-m", message }
	for _, parent in { ... } do
		table.insert(args, "-p")
		table.insert(args, parent)
	end
	return git(args)
end

git({ "init", "-q" })
local first = commit("first")
local release = commit("release", first, commit("release work", first))
local fix = commit("fix", release, commit("fix work", release))
local newer = commit("newer", fix, commit("newer work", fix))

type Step = "success" | "failure" | "skipped"
type Run = { id: number, sha: string, attempts: { Step } }
type Case = {
	runs: { Run },
	sha: string?,
	tip: string?,
	pulls: { any }?,
	runsTotal: number?,
	jobsTotal: number?,
	missing: string?,
	config: string?,
}

local function at(run: number, attempt: number): string
	return string.format("2026-12-29T%02d:%02d:00Z", run, attempt)
end

local function pull(number: number, sha: string, head: string): any
	return {
		number = number,
		title = head,
		merged_at = at(number, 0),
		merge_commit_sha = sha,
		base = { ref = "main" },
		head = { ref = head, repo = { full_name = REPOSITORY } },
	}
end

local PULLS = { pull(1, release, "dev/one"), pull(2, fix, "fix/two"), pull(3, newer, "fix/three") }
local PUBLISHED: Run = { id = 1, sha = first, attempts = { "success" } }
local STOPPED: Run = { id = 2, sha = release, attempts = { "skipped" } }

local function numbers(file: string): string?
	if not fs.isFile(file) then
		return nil
	end
	local found = {}
	for _, item in serde.decode("json", fs.readFile(file)) do
		table.insert(found, tostring(item.number))
	end
	table.sort(found)
	return table.concat(found, ",")
end

local BOTH = '{"dev":{"universeId":221,"startPlaceId":222}}'

local cases = 0
local function look(case: Case)
	cases += 1
	local answers = `{workDir}/answers-{cases}`
	fs.writeDir(answers)
	local function answer(path: string, body: string)
		if not case.missing or not string.find(path, case.missing, 1, true) then
			fs.writeFile(`{answers}/{(string.gsub(path, "%W", "_"))}`, body)
		end
	end

	fs.writeFile(`{work}/roblox.json`, case.config or BOTH)
	local sha = case.sha or fix
	local runs: { any } = {
		{ id = CURRENT, head_sha = sha, head_branch = "main", status = "in_progress", updated_at = at(CURRENT, 0) },
	}
	for _, run in case.runs do
		table.insert(runs, {
			id = run.id,
			head_sha = run.sha,
			head_branch = "main",
			status = "completed",
			updated_at = at(run.id, #run.attempts),
		})
		local jobs = {}
		for attempt, step in run.attempts do
			table.insert(jobs, {
				name = "publish",
				status = "completed",
				conclusion = if step == "success" then "success" else "failure",
				steps = {
					{ name = "Publish", status = "completed", conclusion = step, completed_at = at(run.id, attempt) },
				},
			})
		end
		local path = `repos/{REPOSITORY}/actions/runs/{run.id}/jobs?filter=all&per_page=100&page=`
		local total = case.jobsTotal or #jobs
		answer(path .. "1", serde.encode("json", { total_count = total, jobs = jobs }))
		answer(path .. "2", `\{"total_count": {total}, "jobs": []}`)
	end
	answer(
		`repos/{REPOSITORY}/actions/runs/{CURRENT}/jobs?filter=all&per_page=100&page=1`,
		'{"total_count": 1, "jobs": [{"name": "publish", "status": "in_progress", "steps": []}]}'
	)
	local runsPath = `repos/{REPOSITORY}/actions/workflows/publish.yml/runs?branch=main&per_page=100&page=`
	local total = case.runsTotal or #runs
	answer(runsPath .. "1", serde.encode("json", { total_count = total, workflow_runs = runs }))
	answer(runsPath .. "2", `\{"total_count": {total}, "workflow_runs": []}`)
	local pullsPath = `repos/{REPOSITORY}/pulls?state=closed&base=main&per_page=100&page=`
	answer(pullsPath .. "1", serde.encode("json", case.pulls or PULLS))
	answer(pullsPath .. "2", "[]")
	answer(
		`repos/{REPOSITORY}/git/ref/heads/main`,
		serde.encode("json", { ref = "refs/heads/main", object = { sha = case.tip or sha } })
	)

	local pullsFile, unpublishedFile = `{answers}/pulls.json`, `{answers}/unpublished.json`
	local result = process.exec("lune", {
		"run",
		`{process.cwd}/.lune/history.luau`,
		"look",
		"--repository",
		REPOSITORY,
		"--branch",
		"main",
		"--sha",
		sha,
		"--event",
		"push",
		"--run",
		tostring(CURRENT),
		"--pulls",
		pullsFile,
		"--unpublished",
		unpublishedFile,
		"--wait",
		"0",
	}, {
		cwd = work,
		env = { PATH = `{bin}:{process.env.PATH}`, FAKE_GH = answers, GITHUB_OUTPUT = `{answers}/output` },
	})
	assert(result.ok, result.stdout .. result.stderr)
	local outputs: { [string]: string } = {}
	for name, value in string.gmatch(fs.readFile(`{answers}/output`), "([%w_]+)=([^\n]*)") do
		outputs[name] = value
	end
	return {
		order = outputs.order,
		reason = outputs.order_reason or "",
		last = outputs.last_published,
		mine = numbers(pullsFile),
		waiting = numbers(unpublishedFile),
		text = result.stdout,
	}
end

local function has(text: string, part: string): boolean
	return string.find(text, part, 1, true) ~= nil
end

local stopped = look({ runs = { PUBLISHED, STOPPED } })
check("failed release then a fix: order", stopped.order == "ok")
check("failed release then a fix: last publish", stopped.last == first)
check("failed release then a fix: its pull request", stopped.mine == "2")
check("failed release then a fix: the release waits", stopped.waiting == "1,2")

local unconfirmed = look({ runs = { PUBLISHED, { id = 2, sha = release, attempts = { "failure" } } } })
check("release never confirmed: order", unconfirmed.order == "ok")
check("release never confirmed: it waits", unconfirmed.waiting == "1,2")

local shipped = look({ runs = { PUBLISHED, { id = 2, sha = release, attempts = { "success" } } } })
check("published release: only the fix is new", shipped.last == release and shipped.waiting == "2")

local retried = look({ runs = { PUBLISHED, { id = 2, sha = release, attempts = { "success", "skipped" } } } })
check("published on an earlier attempt: counts", retried.last == release and retried.waiting == "2")
local second = look({ runs = { PUBLISHED, { id = 2, sha = release, attempts = { "failure", "success" } } } })
check("published on a later attempt: counts", second.last == release and second.waiting == "2")

local new = look({ runs = { STOPPED } })
check("no last publish: order", new.order == "ok" and new.last == "")
check("no last publish: everything merged waits", new.waiting == "1,2")

for label, case in
	{
		["runs lookup failed"] = { runs = { PUBLISHED, STOPPED }, missing = "/workflows/" },
		["job lookup failed"] = { runs = { PUBLISHED, STOPPED }, missing = "/runs/2/jobs" },
		["short list of runs"] = { runs = { PUBLISHED, STOPPED }, runsTotal = 4 },
		["short list of jobs"] = { runs = { PUBLISHED, STOPPED }, jobsTotal = 2 },
	} :: { [string]: Case }
do
	local made = look(case)
	check(`{label}: order unknown`, made.order == "unknown")
	check(`{label}: says why`, has(made.reason, "could not be checked what was published before"))
	check(`{label}: nothing is said to wait`, made.waiting == nil)
end

for label, case in
	{
		["pull request lookup failed"] = { runs = { PUBLISHED, STOPPED }, missing = "/pulls" },
		["second page of pull requests failed"] = {
			runs = { PUBLISHED, STOPPED },
			missing = "/pulls?state=closed&base=main&per_page=100&page=2",
		},
		["pull request lookup failed, no last publish"] = { runs = { STOPPED }, missing = "/pulls" },
	} :: { [string]: Case }
do
	local made = look(case)
	check(`{label}: no pull requests written`, made.mine == nil)
	check(`{label}: nothing is said to wait`, made.waiting == nil)
	check(`{label}: warns`, has(made.text, "::warning::"))
end

local unlisted = look({ runs = { PUBLISHED, STOPPED }, pulls = { PULLS[2] } })
check("release without a pull request: nothing is said to wait", unlisted.waiting == nil)
check("release without a pull request: names it", has(unlisted.text, release))

for label, config in
	{
		["no dev IDs"] = '{"dev":{"universeId":0,"startPlaceId":0}}',
		["no dev section"] = "{}",
	}
do
	local alone = look({ runs = { PUBLISHED, STOPPED }, pulls = { PULLS[2] }, config = config })
	check(`{label}, release without a pull request: no warning`, not has(alone.text, "::warning::"))
	check(`{label}, release without a pull request: still in order`, alone.order == "ok" and alone.mine == "2")
	local lost = look({ runs = { PUBLISHED, STOPPED }, missing = "/pulls", config = config })
	check(`{label}, pull request lookup failed: still warns`, has(lost.text, "::warning::The merged pull request"))
end
for label, config in { ["half a dev game"] = '{"dev":{"universeId":221,"startPlaceId":0}}', ["bad config"] = "{" } do
	local strict = look({ runs = { PUBLISHED, STOPPED }, pulls = { PULLS[2] }, config = config })
	check(`{label}, release without a pull request: warns`, has(strict.text, "::warning::The pull requests waiting"))
end

local older = look({ runs = { PUBLISHED, { id = 3, sha = newer, attempts = { "success" } } }, tip = newer })
check("older commit: refused", older.order == "refused")
check("older commit: names the newer one", has(older.reason, newer))

fs.removeDir(workDir)

if #failures > 0 then
	print(`FAILED: {table.concat(failures, "\nFAILED: ")}`)
	process.exit(1)
end
print(`{count} look checks passed`)
