--!strict
local fs = require("@lune/fs")
local process = require("@lune/process")

local publish = fs.readFile(".github/workflows/publish.yml")
local gate = fs.readFile(".github/workflows/branch-check.yml")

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

local function between(text: string, from: string, to: string): string
	local _, start = string.find(text, from, 1, true)
	local stop = if start then string.find(text, to, start, true) else nil
	return if start and stop then string.sub(text, start + 1, stop - 1) else ""
end

local function names(text: string, indent: number): string
	local found = {}
	for _, line in string.split(text, "\n") do
		local name = string.match(line, `^{string.rep(" ", indent)}([%w_-]+):`)
		if name then
			table.insert(found, name)
		end
	end
	return table.concat(found, ",")
end

local function step(name: string): string
	return between(`{publish}\n      - `, `      - name: {name}\n`, "\n      - ")
end

local look = step("Look up what was published before")
check("look: this branch and commit", has(look, '--branch "$GITHUB_REF_NAME" --sha "$GITHUB_SHA" \\\n'))
for _, name in { "Look up what was published before", "Plan" } do
	check(
		`{name}: the same two lists`,
		has(step(name), '--pulls "$RUNNER_TEMP/pulls.json" --unpublished "$RUNNER_TEMP/unpublished.json"')
	)
end

local SECRET = "secrets.ROBLOX_OPEN_CLOUD_API_KEY"
local PASSED = `ROBLOX_OPEN_CLOUD_API_KEY: $\{\{ {SECRET} }}`
local KEYS = {
	["Plan"] = `ROBLOX_OPEN_CLOUD_API_KEY: $\{\{ {SECRET} != '' && 'available-to-later-steps' || '' }}`,
	["Check the items on sale"] = PASSED,
	["Download the latest saved map"] = PASSED,
	["Publish"] = PASSED,
	["Restart servers on an older version"] = PASSED,
}
local expected = 0
for name, line in KEYS do
	expected += 1
	check(`{name}: gets the key`, has(step(name), `\n          {line}\n`))
end
local mentions = 0
for _, line in string.split(publish, "\n") do
	if has(line, "secrets") then
		mentions += 1
	end
end
check("no other line uses a secret", mentions == expected)
check("no second key", not has(publish, "DEV_OPEN_CLOUD") and not has(publish, "_KEY: ${{ steps"))

local UNCOVERED = {
	["Download the latest saved map"] = '401 | 403 | 404) stop "Roblox returned HTTP $status. The key may not cover the $MAP experience,',
	["Publish"] = '401 | 403 | 404) refused "Roblox returned HTTP $status ($(said "$answer")). The key may not cover the $TARGET experience,',
}
for name, message in UNCOVERED do
	local text = step(name)
	check(`{name}: stops without a key`, has(text, 'if [ -z "$ROBLOX_OPEN_CLOUD_API_KEY" ]; then'))
	check(
		`{name}: the key goes only into the headers file`,
		has(text, '\n          printf \'x-api-key: %s\\n\' "$ROBLOX_OPEN_CLOUD_API_KEY" > "$headers"\n')
			and select(2, string.gsub(text, "%$ROBLOX_OPEN_CLOUD_API_KEY", "")) == 2
	)
	check(
		`{name}: the headers file is private and emptied`,
		has(text, "\n          umask 077\n") and has(text, "\n          trap ': > \"$headers\"' EXIT\n")
	)
	check(`{name}: says when the key may not cover the game`, has(text, message))
end

local PLAN = "steps.plan.outputs"
local WIRES = {
	["Check the items on sale"] = { UNIVERSE_ID = "universe_id" },
	["Download the latest saved map"] = { MAP = "map", MAP_PLACE_ID = "map_place_id" },
	["Publish"] = { TARGET = "target", MAP = "map", UNIVERSE_ID = "universe_id", PLACE_ID = "place_id" },
	["Restart servers on an older version"] = { UNIVERSE_ID = "universe_id", PLACE_ID = "place_id" },
}
for name, wires in WIRES :: { [string]: { [string]: string } } do
	for variable, output in wires do
		check(`{name}: {variable} is the plan's`, has(step(name), `\n          {variable}: $\{\{ {PLAN}.{output} }}\n`))
	end
end
check("the download asks for the map's place", has(step("Download the latest saved map"), '/assetId/$MAP_PLACE_ID"'))
check(
	"the publish sends to the plan's place",
	has(step("Publish"), '\\"assetId\\":$PLACE_ID,') and has(step("Publish"), '"$api/assets/$PLACE_ID"')
)
check(
	"the restart is the plan's game",
	has(step("Restart servers on an older version"), '--universe "$UNIVERSE_ID" --place "$PLACE_ID" ')
)

local order = step("Look up what was published before")
check("the order is looked up", has(order, "id: look\n") and has(order, "lune run history look "))
check(
	"only a restart skips the order",
	has(order, "\n        if: inputs.action != 'restart only'\n")
		and select(2, string.gsub(order, "\n        if:", "")) == 1
)
check("a failed lookup stops the run", not has(publish, "continue-on-error") and not has(order, "||"))
local decide = step("Decide")
check("the order is used", has(decide, "\n          ORDER: ${{ steps.look.outputs.order }}\n"))
check(
	"anything but ok stops a publish",
	has(
		decide,
		[[
            publish:publish)
              if [ "$ORDER" != "ok" ]; then
                echo "::error::Not published: ${ORDER_REASON:-it could not be checked what was published before}."
                exit 1
              fi
              echo "publish=true" >> "$GITHUB_OUTPUT"
]]
	)
)
check("one place allows a publish", select(2, string.gsub(publish, "publish=true", "")) == 1)
check(
	"the plan and the decision always run",
	not has(step("Plan"), "\n        if:") and not has(decide, "\n        if:")
)
local ALLOWED = "if: steps.decide.outputs.publish == 'true'"
for name, condition in
	{
		["Check the items on sale"] = `{ALLOWED} && steps.plan.outputs.check_items != 'false'`,
		["Build scripts with Rojo"] = ALLOWED,
		["Download the latest saved map"] = ALLOWED,
		["Swap the built scripts into the map"] = ALLOWED,
		["Publish"] = ALLOWED,
		["Restart servers on an older version"] = "if: steps.publish.outcome == 'success' || steps.decide.outputs.restart == 'true'",
	}
do
	check(`{name}: runs only when allowed`, has(`\n{step(name)}`, `\n        {condition}\n`))
end

local inputs = between(publish, "\n    inputs:\n", "\nconcurrency:")
check("action and map are the only inputs", names(inputs, 6) == "action,map")
local map = between(`{inputs}\nend`, "      map:\n", "\nend")
check("choose is the first map", has(map, "\n        options: [choose, live, dev]\n"))
check("choose is the default map", has(`{map}\n`, "\n        default: choose\n"))
check("the lookup's job name", names(between(`{publish}\nend`, "\njobs:\n", "\nend"), 2) == "publish,notes")
check("the publish job has no other name", not has(publish, "\n    name:"))
check("the lookup's step name", string.sub(`{step("Publish")}\n`, 1, 20) == "        id: publish\n")
check("one step has that name", select(2, string.gsub(publish, "%- name: Publish\n", "")) == 1)

check(
	"the branch check runs on pull_request only",
	names(between(gate, "\non:\n", "\nconcurrency:"), 2) == "pull_request"
)
check("the branch check has no secrets", not has(gate, "secrets") and not has(gate, "github.token"))
check(
	"the branch check reads the base branch",
	has(gate, "\n          ref: refs/heads/${{ github.base_ref }}\n")
		and select(2, string.gsub(gate, "actions/checkout", "")) == 1
)
check(
	"the branch check can only read",
	has(gate, "\npermissions: {}\n")
		and has(gate, "\n    permissions:\n      contents: read\n    steps:\n")
		and not has(gate, "write")
)

for file, text in { ["publish.yml"] = publish, ["branch-check.yml"] = gate } do
	local blocks = 0
	local inside: number? = nil
	for number, line in string.split(text, "\n") do
		local indent = #(string.match(line, "^ *") :: string)
		if inside and line ~= "" and indent <= inside then
			inside = nil
		end
		local lead = string.match(line, "^( *%-? *)run:")
		if lead then
			blocks += 1
			inside = #lead
		end
		if inside then
			check(`{file}:{number} puts no expression in a script`, not has(line, "${{"))
		end
	end
	check(`{file}: its scripts were found`, blocks > 0 and blocks == select(2, string.gsub(text, "%f[%w]run: ", "")))
end

if #failures > 0 then
	print(`FAILED: {table.concat(failures, "\nFAILED: ")}`)
	process.exit(1)
end
print(`{count} workflow checks passed`)
