-- Static checks for the whole project. Run from the repo root: lune run check
local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")

local DEFINITIONS = "globalTypes.d.luau"
local DEFINITIONS_URL = "https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.71.0/scripts/globalTypes.d.luau"

-- Roblox API types for luau-lsp. When bumping luau-lsp in aftman.toml, bump the URL and delete the file.
if not fs.isFile(DEFINITIONS) then
	print("Downloading Roblox type definitions...")
	local response = net.request(DEFINITIONS_URL)
	assert(response.ok, "Could not download " .. DEFINITIONS_URL)
	fs.writeFile(DEFINITIONS, response.body)
end

local steps = {
	{ name = "build", program = "rojo", args = { "build", "-o", "build.rbxlx" } },
	{ name = "sourcemap", program = "rojo", args = { "sourcemap", "-o", "sourcemap.json" } },
	{ name = "format", program = "stylua", args = { "--check", "src", ".lune" } },
	{ name = "lint", program = "selene", args = { "src" } },
	{
		name = "types",
		program = "luau-lsp",
		args = {
			"analyze",
			"--sourcemap=sourcemap.json",
			"--definitions=" .. DEFINITIONS,
			"--ignore=**/_Packet/**",
			"--ignore=**/Modules/ProfileStore/**",
			"src",
		},
	},
}

local specs = {}
for _, file in fs.readDir(".lune") do
	local name = string.match(file, "^(.+%.spec)%.luau$")
	if name then
		table.insert(specs, name)
	end
end
table.sort(specs)
for _, name in specs do
	table.insert(steps, { name = name, program = "lune", args = { "run", name } })
end

local failed = {}
for _, step in steps do
	print("\n== " .. step.name)
	local ok, result = pcall(process.exec, step.program, step.args, { stdio = "inherit" })
	if not ok then
		print(step.program .. " could not run. Is it installed? Try: aftman install")
	end
	if not ok or not result.ok then
		table.insert(failed, step.name)
	end
end

if #failed > 0 then
	print("\nFAILED: " .. table.concat(failed, ", "))
	process.exit(1)
end
print("\nAll checks passed")
