--!strict
local serde = require("@lune/serde")

export type Get = (path: string) -> (boolean, string)
export type Git = (args: { string }) -> (number, string)
export type Published = { last: string?, tried: { string } }
export type OrderInput = { tried: { string }, sha: string, tip: string?, branch: string, event: string }

local History = {}

local WORKFLOW = "publish.yml"
local JOB = "publish"
local STEP = "Publish"
local MOST_RUNS_SHOWN = 1000
local TRIES = 3

local function encoded(value: string): string
	return (
		string.gsub(value, "[^%w%-%._~]", function(character)
			return string.format("%%%02X", string.byte(character))
		end)
	)
end

local function isSha(value: any): boolean
	return type(value) == "string" and #value == 40 and string.match(value, "^%x+$") ~= nil
end

local function moment(value: any): string?
	return if type(value) == "string" then string.match(value, "^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d") else nil
end

local function unreadable(what: string): never
	return error(`GitHub's {what} could not be read`, 0)
end

local function request(get: Get, path: string, what: string): (any, string)
	local ok, text = get(path)
	if not ok then
		error(`GitHub's {what} could not be fetched: {text}`, 0)
	end
	local read, body = pcall(serde.decode, "json" :: "json", text)
	if not read or type(body) ~= "table" then
		unreadable(what)
	end
	return body, text
end

local function counted(get: Get, path: string, field: string, what: string): ({ any }, boolean)
	local found: { any } = {}
	local page = 1
	while true do
		local body = request(get, `{path}&per_page=100&page={page}`, what)
		local items, total = body[field], body.total_count
		if type(items) ~= "table" or type(total) ~= "number" then
			unreadable(what)
		end
		table.move(items, 1, #items, #found + 1, found)
		if #found >= total then
			return found, true
		elseif #items == 0 then
			return found, false
		end
		page += 1
	end
end

function History.Published(get: Get, repository: string, branch: string, runId: string): Published
	local runs, all = counted(
		get,
		`repos/{repository}/actions/workflows/{WORKFLOW}/runs?branch={encoded(branch)}`,
		"workflow_runs",
		"publish runs"
	)
	if not all and #runs < MOST_RUNS_SHOWN then
		error("GitHub's list of publish runs is incomplete", 0)
	end

	local listed = false
	for _, run in runs do
		if
			type(run) ~= "table"
			or type(run.id) ~= "number"
			or not isSha(run.head_sha)
			or run.head_branch ~= branch
			or not moment(run.updated_at)
		then
			unreadable("publish runs")
		end
		run.name = string.format("%.0f", run.id)
		if run.name == runId then
			listed = true
		elseif run.status == "in_progress" then
			error(`publish run {run.name} on this branch is still going`, 0)
		end
	end
	if not listed then
		error("GitHub's list of publish runs does not show this run yet", 0)
	end
	table.sort(runs, function(a, b)
		return a.updated_at > b.updated_at
	end)

	local last: string? = nil
	local lastAt = ""
	local failures: { { sha: string, at: string } } = {}
	for _, run in runs do
		if (moment(run.updated_at) :: string) < lastAt then
			break
		end
		local what = `jobs of publish run {run.name}`
		local jobs, complete = counted(get, `repos/{repository}/actions/runs/{run.name}/jobs?filter=all`, "jobs", what)
		if not complete then
			error(`GitHub's list of {what} is incomplete`, 0)
		end
		for _, job in jobs do
			if type(job) ~= "table" or type(job.name) ~= "string" or type(job.status) ~= "string" then
				unreadable(what)
			end
			if job.name ~= JOB or job.status ~= "completed" then
				continue
			end
			if type(job.steps) ~= "table" then
				unreadable(what)
			end
			local publish: any = nil
			for _, step in job.steps do
				if type(step) == "table" and step.name == STEP then
					publish = step
				end
			end
			if not publish then
				if job.conclusion == "success" then
					error(`publish run {run.name} has no {STEP} step, so it is unknown whether it published`, 0)
				end
			elseif publish.conclusion == "success" then
				local at = moment(publish.completed_at) or unreadable(what)
				if at > lastAt then
					last, lastAt = run.head_sha, at
				end
			elseif
				publish.conclusion ~= "skipped" and (publish.conclusion ~= nil or publish.status == "in_progress")
			then
				table.insert(failures, {
					sha = run.head_sha,
					at = moment(publish.completed_at) or (moment(run.updated_at) :: string),
				})
			end
		end
	end
	if not last and not all then
		error("GitHub's list of publish runs is incomplete, and no publish is in the part it shows", 0)
	end

	local tried: { string } = if last then { last } else {}
	for _, failure in failures do
		if failure.at >= lastAt and not table.find(tried, failure.sha) then
			table.insert(tried, failure.sha)
		end
	end
	return { last = last, tried = tried }
end

function History.Merged(get: Get, repository: string, base: string): { any }
	local what = `pull requests into {base}`
	local merged = {}
	local page = 1
	while true do
		local pulls, text =
			request(get, `repos/{repository}/pulls?state=closed&base={encoded(base)}&per_page=100&page={page}`, what)
		if #pulls == 0 then
			if not string.match(text, "^%s*%[%s*%]%s*$") then
				unreadable(what)
			end
			return merged
		end
		for _, pull in pulls do
			if type(pull) ~= "table" or type(pull.base) ~= "table" or pull.base.ref ~= base then
				unreadable(what)
			end
			if pull.merged_at ~= nil then
				if not moment(pull.merged_at) or not isSha(pull.merge_commit_sha) then
					unreadable(what)
				end
				table.insert(merged, pull)
			end
		end
		page += 1
	end
end

function History.Introduced(merged: { any }, sha: string): { any }
	local found = {}
	for _, pull in merged do
		if pull.merge_commit_sha == sha then
			table.insert(found, pull)
		end
	end
	return found
end

function History.Order(git: Git, input: OrderInput): string?
	for _, published in input.tried do
		local rewritten = git({ "cat-file", "-e", published .. "^{commit}" }) ~= 0
		if not rewritten then
			local newer = git({ "merge-base", "--is-ancestor", published, input.sha })
			if newer == 0 then
				continue
			end
			local older = git({ "merge-base", "--is-ancestor", input.sha, published })
			if newer ~= 1 or (older ~= 0 and older ~= 1) then
				return `this commit could not be compared with {published}, the last one sent to Roblox`
			end
			if older == 0 then
				return `a newer commit of {input.branch}, {published}, was already sent to Roblox. To undo it, merge a revert`
			end
			rewritten = true
		end
		if rewritten and (input.sha ~= input.tip or (input.branch == "main" and input.event == "push")) then
			return `{input.branch} was rewritten since {published} was sent to Roblox, so it is unknown which is newer. Use Run workflow on {input.branch}`
		end
	end
	return nil
end

function History.Unpublished(git: Git, last: string?, sha: string, merged: { any }): { any }
	local function commits(...: string): { [string]: boolean }
		local code, text = git({ "rev-list", ... })
		if code ~= 0 then
			error(`the commits up to {sha} could not be listed`, 0)
		end
		local found = {}
		for commit in string.gmatch(text, "%x+") do
			found[commit] = true
		end
		return found
	end
	if last and git({ "merge-base", "--is-ancestor", last, sha }) ~= 0 then
		error(`this commit could not be compared with {last}, the last one published`, 0)
	end

	local range = if last then `{last}..{sha}` else sha
	local since = commits(range)
	local unlisted = if last then commits("--first-parent", range) else {}
	local waiting = {}
	for _, pull in merged do
		if since[pull.merge_commit_sha] then
			table.insert(waiting, pull)
			unlisted[pull.merge_commit_sha] = nil
		end
	end
	local unknown = next(unlisted)
	if unknown then
		error(
			`no merged pull request was found for {unknown}, which may be a direct push or part of a rebase merge. If a rerun says this again, use Run workflow on main and choose the map`,
			0
		)
	end
	return waiting
end

function History.Tip(get: Get, repository: string, branch: string): string?
	local parts = string.split(branch, "/")
	for index, part in parts do
		parts[index] = encoded(part)
	end
	local ok, body = pcall(request, get, `repos/{repository}/git/ref/heads/{table.concat(parts, "/")}`, "branch")
	if not ok or body.ref ~= `refs/heads/{branch}` or type(body.object) ~= "table" then
		return nil
	end
	return if isSha(body.object.sha) then body.object.sha else nil
end

function History.Retry<T>(attempt: () -> T, wait: () -> ()): T
	for _ = 2, TRIES do
		local ok, result = pcall(attempt)
		if ok then
			return result
		end
		wait()
	end
	return attempt()
end

function History.Encode(list: { any }): string
	return if #list == 0 then "[]" else serde.encode("json", list)
end

return History
