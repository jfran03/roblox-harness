--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Release = require("./support/release")

local PRODUCTS = "src/shared/Modules/Products.luau"
local OTHER_PRODUCTS = { "src/shared/Modules/Products", "src/shared/Modules/Products.lua" }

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

local function key(): string?
	local value = string.match(process.env[Release.KEY_NAME] or "", "^%s*(.-)%s*$") :: string
	return if value == "" then nil else value
end

local function withoutKey(message: string): string
	local value = key()
	return if value then table.concat(string.split(message, value), "(key)") else message
end

local function readJson(path: string): any
	return serde.decode("json", fs.readFile(path))
end

local function readOptionalJson(path: string?): any
	if not path then
		return nil
	end
	local read, decoded = pcall(readJson, path)
	return if read then decoded else nil
end

local function request(method: "GET" | "POST", url: string, body: any?): Release.Response
	local secret = key()
	if not secret then
		error(`The {Release.KEY_NAME} environment variable is not set.`, 0)
	end
	local headers: { [string]: string } = { ["x-api-key"] = secret }
	if body then
		headers["content-type"] = "application/json"
	end
	local response = net.request({
		url = url,
		method = method,
		headers = headers,
		body = if body then serde.encode("json", body) else nil,
	})
	local read, decoded = pcall(serde.decode, "json" :: "json", response.body)
	return { status = response.statusCode, body = if read then decoded else nil }
end

local function fail(message: string)
	print(Release.Annotation("error", withoutKey(message)))
	process.exit(1)
end

local function notice(message: string)
	print(Release.Annotation("notice", message))
end

local commands: { [string]: () -> () } = {}

function commands.plan()
	local plan = Release.Plan({
		event = flag("event"),
		branch = flag("branch"),
		sha = flag("sha"),
		tip = flags.tip,
		attempt = flags.attempt,
		repository = flag("repository"),
		config = Release.Config(fs.readFile(flags.config or "roblox.json")),
		pulls = readOptionalJson(flags.pulls),
		unpublished = readOptionalJson(flags.unpublished),
		action = flags.action,
		map = flags.map,
		key = key() ~= nil,
	})

	local outputs = Release.Outputs(plan)
	local file = process.env.GITHUB_OUTPUT
	if file and file ~= "" then
		local before = if fs.isFile(file) then fs.readFile(file) else ""
		fs.writeFile(file, before .. outputs)
	end
	print((string.gsub(outputs, "\n$", "")))

	if plan.result == "stop" then
		fail(`Not published: {plan.reason}`)
	elseif plan.result == "skip" then
		notice(`Not published: {plan.reason}`)
	elseif plan.reason ~= "" then
		notice(plan.reason)
	end
end

function commands.gate()
	local passed, message = Release.Gate({
		base = flag("base"),
		head = flag("head"),
		headRepository = flags["head-repository"] or "",
		repository = flag("repository"),
		config = Release.Config(fs.readFile(flags.config or "roblox.json")),
	})
	if not passed then
		fail(message)
	end
	print((string.gsub(message, "[\r\n]", " ")))
end

function commands.items()
	if not fs.isFile(PRODUCTS) then
		for _, path in OTHER_PRODUCTS do
			if fs.isDir(path) or fs.isFile(path) then
				error(`the items on sale could not be read from {path}. Move them to {PRODUCTS}`, 0)
			end
		end
		notice(`No {PRODUCTS} in this game, so there are no items to check.`)
		return
	end
	local universeId = flag("universe")
	if not string.match(universeId, "^[1-9]%d*$") then
		error("--universe must be a positive number", 0)
	end
	local products = luau.load(fs.readFile(PRODUCTS), { debugName = PRODUCTS })()
	local ok, message = Release.CheckItems(universeId, products, function(url)
		return request("GET", url)
	end)
	if not ok then
		fail(`Not published: {message}`)
	end
	print(message)
end

function commands.restart()
	local ok, message = Release.Restart({
		universeId = flag("universe"),
		placeId = flag("place"),
		minutes = flag("minutes"),
		after = flag("after"),
	}, function(url, body)
		return request("POST", url, body)
	end)
	if not ok then
		fail(message)
	end
	notice(message)
end

function commands.notes()
	local body = Release.Notes(readJson(flag("pr")), readJson(flag("merged")))
	fs.writeFile(flag("out"), body)
	print(`Wrote {flags.out}`)
end

local run = commands[command]
if not run then
	fail("Not published: the command must be plan, gate, items, restart or notes.")
end

local ran, problem = pcall(run)
if not ran then
	local message = string.split(tostring(problem), "\nstack traceback")[1]
	if command == "restart" then
		if flags.after == "publish" or flags.after == "nothing" then
			fail(Release.RestartFailed(flags.after, message))
		end
		fail(`Restart not run: {message}. The publish step shows whether the game was published.`)
	elseif command == "gate" then
		fail(`The branch check could not run: {message}`)
	elseif command == "notes" then
		fail(`The pull request list was not updated, and nothing was published by this step: {message}`)
	end
	fail(`Not published: {message}`)
end
