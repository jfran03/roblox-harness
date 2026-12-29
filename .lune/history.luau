--!strict
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")

local History = require("./support/history")
local Release = require("./support/release")

local command = process.args[1] or ""
local flags: { [string]: string } = {}
for index = 2, #process.args, 2 do
	local name = string.match(process.args[index], "^%-%-(.+)$")
	if name then
		flags[name] = process.args[index + 1] or ""
	end
end

local function flag(name: string): string
	local value = flags[name]
	if not value or value == "" then
		error(`--{name} is missing`, 0)
	end
	return value
end

local function oneLine(value: any): string
	local text = string.split(tostring(value), "\nstack traceback")[1]
	return (string.gsub(string.gsub(text, "%s+$", ""), "%c+", " "))
end

local function get(path: string): (boolean, string)
	local result = process.exec("gh", { "api", path })
	return result.ok, if result.ok then result.stdout else oneLine(result.stderr)
end

local function git(args: { string }): (number, string)
	local result = process.exec("git", args)
	return result.code, result.stdout
end

local function wait()
	task.wait(tonumber(flags.wait) or 5)
end

local function output(name: string, value: string)
	local line = `{name}={oneLine(value)}\n`
	local file = process.env.GITHUB_OUTPUT
	if file and file ~= "" then
		local before = if fs.isFile(file) then fs.readFile(file) else ""
		fs.writeFile(file, before .. line)
	end
	print((string.gsub(line, "\n$", "")))
end

local function warn(message: string)
	print(Release.Annotation("warning", message))
end

local function hasNoDevGame(): boolean
	local read, alone = pcall(function()
		return Release.HasNoDevGame(Release.Config(fs.readFile("roblox.json")))
	end)
	return read and alone
end

local commands: { [string]: () -> () } = {}

function commands.look()
	local repository, branch, sha = flag("repository"), flag("branch"), flag("sha")
	local event, runId = flag("event"), flag("run")
	local pullsFile, unpublishedFile = flag("pulls"), flag("unpublished")

	local tip = History.Tip(get, repository, branch)
	output("tip", tip or "")

	local merged: { any }? = nil
	local mergedProblem = ""
	if event == "push" then
		local mine: { any } = {}
		for try = 1, 3 do
			if try > 1 then
				wait()
			end
			local ok, result = pcall(History.Merged, get, repository, branch)
			merged = if ok then result else nil
			mergedProblem = if ok then "" else oneLine(result)
			mine = if ok then History.Introduced(result, sha) else {}
			if #mine > 0 then
				break
			end
		end
		if merged then
			fs.writeFile(pullsFile, History.Encode(mine))
		else
			warn(`The merged pull request is unknown: {mergedProblem}`)
		end
	end

	local found, published = pcall(History.Retry, function()
		return History.Published(get, repository, branch, runId)
	end, wait)
	if not found then
		output("order", "unknown")
		output("order_reason", `it could not be checked what was published before: {oneLine(published)}`)
		return
	end
	output("last_published", published.last or "")

	local problem = History.Order(git, {
		tried = published.tried,
		sha = sha,
		tip = tip,
		branch = branch,
		event = event,
	})
	output("order", if problem then "refused" else "ok")
	output("order_reason", problem or "")

	if branch ~= "main" or event ~= "push" or hasNoDevGame() then
		return
	end
	local listed, waiting = pcall(function()
		return History.Unpublished(git, published.last, sha, merged or error(mergedProblem, 0))
	end)
	if listed then
		fs.writeFile(unpublishedFile, History.Encode(waiting))
	else
		warn(`The pull requests waiting to be published are unknown: {oneLine(waiting)}`)
	end
end

function commands.merged()
	local repository, base, out = flag("repository"), flag("base"), flag("out")
	local merged = History.Retry(function()
		return History.Merged(get, repository, base)
	end, wait)
	fs.writeFile(out, History.Encode(merged))
end

local run = commands[command]
local ran, problem = pcall(run or function()
	error("the command must be look or merged", 0)
end)
if not ran then
	print(Release.Annotation("error", `GitHub's history could not be read: {oneLine(problem)}`))
	process.exit(1)
end
