--!strict
local serde = require("@lune/serde")

export type Plan = {
	result: "publish" | "skip" | "stop",
	reason: string,
	retry: boolean,
	action: string,
	target: string,
	universeId: string,
	placeId: string,
	mapPlaceId: string,
	map: string,
	restartMinutes: string,
	checkItems: boolean,
}

export type Input = {
	event: string,
	branch: string,
	sha: string,
	tip: string?,
	attempt: string?,
	repository: string,
	config: any,
	pulls: any,
	unpublished: any,
	action: string?,
	map: string?,
	key: boolean,
}

export type GateInput = {
	base: string,
	head: string,
	headRepository: string,
	repository: string,
	config: any,
}

export type Response = { status: number, body: any? }

local Release = {}

Release.KEY_NAME = "ROBLOX_OPEN_CLOUD_API_KEY"

local API = "https://apis.roblox.com"
local MAX_RESTART_MINUTES = 240
local START = "<!-- release-list:start -->"
local END = "<!-- release-list:end -->"
local ZERO_WIDTH_SPACE = "\u{200B}"
local STATE_PROBLEM = "state in roblox.json must be INDEV or LIVE."
local LIVE_BRANCHES = { "^dev/.", "^fix/.", "^revert%-." }
local WHICH_MAP = "after checking the live place's version history in Roblox: "
	.. "`live` if every release in main went out or was undone, otherwise `dev`"

local function whole(value: any): boolean
	return type(value) == "number" and value % 1 == 0 and value >= 0 and value < 2 ^ 53
end

local function id(value: any): string?
	return if whole(value) and value > 0 then string.format("%.0f", value) else nil
end

local function halted(result: "skip" | "stop", reason: string, retry: boolean?): Plan
	return {
		result = result,
		reason = reason,
		retry = retry == true,
		action = "",
		target = "",
		universeId = "",
		placeId = "",
		mapPlaceId = "",
		map = "",
		restartMinutes = "",
		checkItems = false,
	}
end

local function gameState(config: any): ("INDEV" | "LIVE")?
	local state = config.state
	if state == nil then
		return "LIVE"
	end
	return if state == "INDEV" or state == "LIVE" then state else nil
end

local function mergedInto(pull: any, branch: string): boolean
	return type(pull) == "table"
		and type(pull.merged_at) == "string"
		and type(pull.base) == "table"
		and pull.base.ref == branch
end

local function mergedPull(pulls: { any }, branch: string, sha: string): any
	local latest: any = nil
	for _, pull in pulls do
		if mergedInto(pull, branch) then
			if pull.merge_commit_sha == sha then
				return pull
			end
			if latest == nil or pull.merged_at > latest.merged_at then
				latest = pull
			end
		end
	end
	return latest
end

local function fromDevBranch(pull: any, repository: string): boolean?
	local head = pull.head
	if type(head) ~= "table" or type(head.ref) ~= "string" then
		return nil
	end
	if head.repo == nil then
		return false
	end
	if type(head.repo) ~= "table" or type(head.repo.full_name) ~= "string" then
		return nil
	end
	return string.sub(head.ref, 1, 4) == "dev/" and head.repo.full_name == repository
end

local function isList(value: any): boolean
	return type(value) == "table" and (#value > 0 or next(value) == nil)
end

local function unpublishedReleases(pulls: any, repository: string): { string }?
	if not isList(pulls) then
		return nil
	end
	local releases = {}
	for _, pull in pulls do
		if type(pull) ~= "table" or type(pull.base) ~= "table" or type(pull.base.ref) ~= "string" then
			return nil
		end
		if pull.merged_at ~= nil and type(pull.merged_at) ~= "string" then
			return nil
		end
		if mergedInto(pull, "main") then
			local release = fromDevBranch(pull, repository)
			if release == nil then
				return nil
			end
			local name = if release then `#{id(pull.number) or "?"} ({pull.head.ref})` else nil
			if name and not table.find(releases, name) then
				table.insert(releases, name)
			end
		end
	end
	return releases
end

local function devPlace(config: any): (string?, string?, string?)
	local dev = if type(config.dev) == "table" then config.dev else {}
	local universeId, placeId = id(dev.universeId), id(dev.startPlaceId)
	if not universeId or not placeId then
		return nil, nil, "set dev.universeId and dev.startPlaceId in roblox.json to the dev game's IDs"
	end
	if universeId == id(config.universeId) or placeId == id(config.startPlaceId) then
		return nil, nil, "dev.universeId and dev.startPlaceId in roblox.json must not be the live game's IDs"
	end
	return universeId, placeId, nil
end

function Release.HasNoDevGame(config: any): boolean
	local dev = config.dev
	if dev == nil then
		return true
	end
	return type(dev) == "table"
		and (dev.universeId == nil or dev.universeId == 0)
		and (dev.startPlaceId == nil or dev.startPlaceId == 0)
end

function Release.Config(text: string): any
	local config: any = serde.decode("json", text)
	if not string.match(text, "^%s*{") then
		error('roblox.json must be a JSON object, like { "state": "LIVE" }.', 0)
	end
	if config.state == nil then
		local nullsAsFalse: any = serde.decode("json", (string.gsub(text, "null", "false")))
		config.state = nullsAsFalse.state
	end
	return config
end

function Release.Plan(input: Input): Plan
	local config = input.config
	local manual = input.event == "workflow_dispatch"
	if not manual and input.event ~= "push" then
		return halted("stop", `Publishing runs on a push or Run workflow, not on {input.event}.`)
	end
	local state = gameState(config)
	if not state then
		return halted("stop", STATE_PROBLEM)
	end

	local dev = string.match(input.branch, "^dev/.") ~= nil
	if not dev and input.branch ~= "main" then
		return halted("stop", `Publishing works only on main and dev/ branches, not on {input.branch}.`)
	end
	local target: "live" | "dev" = if dev then "dev" else "live"

	local action = if manual and input.action and input.action ~= "" then input.action else "publish"
	if action ~= "publish" and action ~= "restart only" then
		return halted("stop", `Unknown action '{action}'. Choose publish or restart only.`)
	end
	local choice = if manual and input.map and input.map ~= "" then input.map else "choose"
	if choice ~= "live" and choice ~= "dev" and choice ~= "choose" then
		return halted("stop", `Unknown map '{choice}'. Choose live or dev.`)
	end

	local off: "stop" | "skip" = if action == "restart only" then "stop" else "skip"
	local universeId: string?, placeId: string?
	if target == "live" then
		universeId, placeId = id(config.universeId), id(config.startPlaceId)
		if not universeId or not placeId or not id(config.ownerId) then
			return halted(off, "roblox.json needs positive numeric universeId, startPlaceId and ownerId.")
		end
		if config.ownerType ~= "Group" and config.ownerType ~= "User" then
			return halted(off, "roblox.json ownerType must be Group or User.")
		end
	else
		local problem
		universeId, placeId, problem = devPlace(config)
		if problem then
			return halted(off, `Dev publishing is off: {problem}.`)
		end
	end
	if not input.key then
		return halted(off, `The {Release.KEY_NAME} repo secret is not set.`)
	end

	local minutes = if type(config.restartMinutes) == "table" then config.restartMinutes[target] else nil
	if minutes == nil then
		minutes = 0
	end
	if not whole(minutes) or minutes > MAX_RESTART_MINUTES then
		return halted("stop", `restartMinutes.{target} in roblox.json must be 0 (never) or 1 to 240.`)
	end

	local plan: Plan = {
		result = "publish",
		reason = "",
		retry = false,
		action = "restart",
		target = target,
		universeId = universeId :: string,
		placeId = placeId :: string,
		mapPlaceId = "",
		map = "",
		restartMinutes = string.format("%.0f", minutes),
		checkItems = false,
	}
	if action == "restart only" then
		return plan
	end

	local onlyLiveMap = Release.HasNoDevGame(config)
	if manual and not dev and choice == "choose" and not onlyLiveMap then
		return halted("stop", `Choose the map {WHICH_MAP}.`)
	end
	local map: "live" | "dev" = if dev or choice == "dev" then "dev" else "live"
	if not manual then
		if not isList(input.pulls) then
			return halted("stop", "The list of merged pull requests could not be read. Rerun this run.", true)
		end
		local pull = mergedPull(input.pulls, input.branch, input.sha)
		if not pull then
			return halted(
				"skip",
				`No merged pull request was found for this push to {input.branch}. Rerun this run if you merged one.`,
				true
			)
		end
		if target == "live" then
			local release = fromDevBranch(pull, input.repository)
			if onlyLiveMap then
				if release then
					plan.reason = `There is no dev game, so {pull.head.ref} uses the live map.`
				end
			elseif release == nil then
				return halted("stop", "The merged pull request's branch could not be read, so the map is unknown.")
			elseif release then
				map = "dev"
			else
				local waiting = unpublishedReleases(input.unpublished, input.repository)
				if not waiting then
					return halted(
						"stop",
						`It could not be checked whether main holds a release that was never published. Rerun this run, or use Run workflow on main and choose the map {WHICH_MAP}.`
					)
				end
				if #waiting > 0 then
					return halted(
						"stop",
						`main holds a release whose publish was never confirmed, {table.concat(waiting, ", ")}: use Run workflow on main and choose the map {WHICH_MAP}.`
					)
				end
			end
		end
	end

	local mapPlaceId = placeId
	if target == "live" and map == "dev" then
		local _, devPlaceId, problem = devPlace(config)
		if problem then
			return halted("stop", `This release needs the dev game's map: {problem}.`)
		end
		mapPlaceId = devPlaceId
	end

	local firstPush = not manual and input.attempt == "1"
	if not firstPush and input.tip ~= input.sha then
		local release = target == "live" and map == "dev"
		local how = if target == "dev"
			then `Run workflow on {input.branch}`
			elseif onlyLiveMap then "Run workflow on main"
			elseif release then "Run workflow on main and choose the `dev` map"
			else `Run workflow on main and choose the map {WHICH_MAP}`
		if not input.tip or not string.match(input.tip, "^%x+$") then
			return halted("stop", `The tip of {input.branch} could not be read. Rerun this run, or use {how}.`)
		end
		local advice = if release
			then `If the live place's version history in Roblox shows that this release never went out, use {how}.`
			else `Use {how}.`
		return halted("stop", `This run's commit is no longer the tip of {input.branch}. {advice}`)
	end

	plan.action = "publish"
	plan.mapPlaceId = mapPlaceId :: string
	plan.map = map
	plan.checkItems = target == "live" and state == "LIVE"
	return plan
end

function Release.Gate(input: GateInput): (boolean, string)
	local state = gameState(input.config)
	if not state then
		return false, STATE_PROBLEM
	end
	if input.base ~= "main" then
		return true, "This pull request does not go into main."
	end
	if state == "INDEV" then
		return true, "This game is INDEV, so any pull request may go into main."
	end
	if input.headRepository == input.repository then
		for _, pattern in LIVE_BRANCHES do
			if string.match(input.head, pattern) then
				return true, `{input.head} may go into main.`
			end
		end
	end
	local features = if Release.HasNoDevGame(input.config)
		then "ship together when it is merged"
		else "are tried in the dev game first"
	return false,
		`{input.head} may not go into main. This game is LIVE, so features go into the open \`dev/\` branch and {features}; urgent fixes use a \`fix/\` branch; merging this PR anyway will publish it to players.`
end

local function oneLine(value: string): string
	return (string.gsub(value, "[\r\n]", " "))
end

function Release.Outputs(plan: Plan): string
	local lines = {
		{ "result", plan.result },
		{ "reason", plan.reason },
		{ "retry", tostring(plan.retry) },
		{ "action", plan.action },
		{ "target", plan.target },
		{ "universe_id", plan.universeId },
		{ "place_id", plan.placeId },
		{ "map_place_id", plan.mapPlaceId },
		{ "map", plan.map },
		{ "restart_minutes", plan.restartMinutes },
		{ "check_items", tostring(plan.checkItems) },
	}
	local text = ""
	for _, line in lines do
		text ..= `{line[1]}={oneLine(line[2])}\n`
	end
	return text
end

function Release.Annotation(kind: string, message: string): string
	local escaped = string.gsub(message, "[%%\r\n]", { ["%"] = "%25", ["\r"] = "%0D", ["\n"] = "%0A" })
	return `::{kind}::{escaped}`
end

local function encoded(value: string): string
	return (
		string.gsub(value, "[^%w%-%._~]", function(character)
			return string.format("%%%02X", string.byte(character))
		end)
	)
end

local function listed(url: string, field: string, key: string, get: (string) -> Response): { [number]: boolean }
	local sale: { [number]: boolean } = {}
	local seen: { [string]: boolean } = {}
	local page = `{url}?pageSize=50`
	while true do
		local response = get(page)
		if response.status ~= 200 then
			local hint = if response.status == 403
				then " Check the key's scopes, and that it covers this experience."
				else ""
			error(`{url} returned HTTP {response.status}.{hint}`, 0)
		end
		local body = response.body
		if type(body) ~= "table" or not isList(body[field]) then
			error(`{url} returned a page that could not be read.`, 0)
		end
		for _, item in body[field] do
			if type(item) ~= "table" or type(item[key]) ~= "number" then
				error(`{url} returned an item that could not be read.`, 0)
			end
			sale[item[key]] = item.isForSale == true
		end
		local token = body.nextPageToken
		if token == nil or token == "" then
			return sale
		end
		if type(token) ~= "string" or seen[token] then
			error(`{url} returned a bad or repeating page token.`, 0)
		end
		seen[token] = true
		page = `{url}?pageSize=50&pageToken={encoded(token)}`
	end
end

function Release.CheckItems(universeId: string, products: any, get: (string) -> Response): (boolean, string)
	local checked, ok, message = pcall(function(): (boolean, string)
		if type(products) ~= "table" or type(products.Packs) ~= "table" or type(products.Passes) ~= "table" then
			error("Products needs Packs and Passes", 0)
		end
		local passes =
			listed(`{API}/game-passes/v1/universes/{universeId}/game-passes/creator`, "gamePasses", "gamePassId", get)
		local packs = listed(
			`{API}/developer-products/v2/universes/{universeId}/developer-products/creator`,
			"developerProducts",
			"productId",
			get
		)
		local problems = {}
		local count = 0
		local function need(kind: string, name: string, itemId: number, sale: { [number]: boolean })
			count += 1
			if not sale[itemId] then
				local state = if sale[itemId] == false then "off sale" else "missing from this game"
				table.insert(problems, `{kind} {name} ({string.format("%.0f", itemId)}) is {state}`)
			end
		end
		for _, pack in products.Packs do
			need("Pack", pack.Name, pack.ProductId, packs)
		end
		for _, pass in products.Passes do
			need("Pass", pass.Name, pass.PassId, passes)
		end
		if #problems > 0 then
			return false, table.concat(problems, "; ") .. "."
		end
		return true, `All {count} items are in this game and on sale.`
	end)
	if not checked then
		return false, `The item check could not finish: {ok}`
	end
	return ok, message
end

function Release.RestartFailed(after: string, problem: string): string
	if after == "publish" then
		return `The game WAS published, but the restart failed: {problem} Use Run workflow with \`restart only\`.`
	end
	return `Not published: this run only restarts servers, and the restart failed: {problem}`
end

function Release.Restart(
	request: { universeId: string, placeId: string, minutes: any, after: string },
	post: (string, any) -> Response
): (boolean, string)
	local after = request.after
	if after ~= "publish" and after ~= "nothing" then
		return false,
			"Restart not run: --after must be publish or nothing. The publish step shows whether the game was published."
	end
	local minutes = tonumber(request.minutes)
	if minutes == 0 then
		if after == "publish" then
			return true, "No restart: restartMinutes is 0, so servers update as they empty."
		end
		return false,
			Release.RestartFailed(after, "restartMinutes is 0, which means never. Set 1 to 240 in roblox.json.")
	end
	if not minutes or not whole(minutes) or minutes > MAX_RESTART_MINUTES then
		return false, Release.RestartFailed(after, "the restart minutes must be 1 to 240.")
	end
	if not string.match(request.universeId, "^[1-9]%d*$") or not string.match(request.placeId, "^[1-9]%d*$") then
		return false, Release.RestartFailed(after, "the universe and place IDs must be positive numbers.")
	end

	local sent, response = pcall(post, `{API}/server-management/v1/universes/{request.universeId}/restarts`, {
		bleedOffDurationMinutes = minutes,
		places = { [request.placeId] = { excludeCurrentVersion = true } },
	})
	if not sent then
		return false, Release.RestartFailed(after, `{response}`)
	end
	local status = (response :: Response).status
	if status ~= 200 then
		local hint = if status == 403 then " Check that the key has universe:write and covers this experience." else ""
		return false, Release.RestartFailed(after, `Roblox returned HTTP {status}.{hint}`)
	end
	return true, `Restart scheduled: outdated servers close in {string.format("%.0f", minutes)} minutes.`
end

local function marker(body: string, text: string, from: number): (number?, number?)
	while true do
		local first, last = string.find(body, text, from, true)
		if not first or not last then
			return nil, nil
		end
		local before = string.sub(body, first - 1, first - 1)
		local after = string.sub(body, last + 1, last + 1)
		if (first == 1 or before == "\n") and (after == "" or after == "\r" or after == "\n") then
			return first, last
		end
		from = last + 1
	end
end

local function block(body: string): (number?, number?)
	local open: number? = nil
	local from = 1
	while true do
		local startFirst, startLast = marker(body, START, from)
		local endFirst, endLast = marker(body, END, from)
		if startFirst and startLast and (not endFirst or startFirst < endFirst) then
			open = startLast
			from = startLast + 1
		elseif endFirst and endLast then
			if open then
				return open, endFirst
			end
			from = endLast + 1
		else
			return nil, nil
		end
	end
end

local function title(value: any, number: string): string
	local cleaned = string.gsub(if type(value) == "string" then value else "", "%c", " ")
	cleaned = string.gsub(cleaned, "[`\\]", "")
	cleaned = string.gsub(cleaned, "&", "&amp;")
	cleaned = string.gsub(cleaned, "[%[%]<]", { ["["] = "(", ["]"] = ")", ["<"] = "&lt;" })
	cleaned = string.gsub(cleaned, "@", "@" .. ZERO_WIDTH_SPACE)
	cleaned = string.gsub(cleaned, "([#/%-])(%d)", `%1{ZERO_WIDTH_SPACE}%2`)
	return if string.match(cleaned, "%S") then cleaned else `#{number}`
end

local function updateLines(devPull: any, merged: any): { string }
	assert(isList(merged), "The merged pull requests are not a list")
	local branch = devPull.head.ref
	local repository = devPull.head.repo.full_name
	local added = {}
	for _, pull in merged do
		local mainComingBack = pull.head.ref == "main"
			and type(pull.head.repo) == "table"
			and pull.head.repo.full_name == repository
		if
			type(pull.merged_at) == "string"
			and pull.base.ref == branch
			and pull.number ~= devPull.number
			and not mainComingBack
		then
			table.insert(added, pull)
		end
	end
	table.sort(added, function(a, b)
		if a.merged_at == b.merged_at then
			return a.number < b.number
		end
		return a.merged_at < b.merged_at
	end)

	local lines = {}
	for _, pull in added do
		local number = string.format("%.0f", pull.number)
		local url = pull.html_url
		assert(type(url) == "string" and string.match(url, "^https://[%w%./_%-]+$"), `#{number} has an odd URL`)
		table.insert(lines, `- [{title(pull.title, number)}]({url})`)
	end
	return lines
end

function Release.Notes(devPull: any, merged: any): string
	local body: string = if type(devPull.body) == "string" then devPull.body else ""
	local newline = if string.find(body, "\r\n", 1, true) then "\r\n" else "\n"
	local lines = updateLines(devPull, merged)
	local list = if #lines > 0 then table.concat(lines, newline) else "No pull requests merged yet."
	local inside = newline .. list .. newline

	local open, close = block(body)
	if open and close then
		return string.sub(body, 1, open) .. inside .. string.sub(body, close)
	end
	local gap = if body == "" then "" elseif string.sub(body, -1) == "\n" then newline else newline .. newline
	return body .. gap .. START .. inside .. END
end

return Release
