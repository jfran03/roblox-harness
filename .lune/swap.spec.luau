-- Specs for swap.luau. Run from the repo root: lune run swap.spec
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Instance = roblox.Instance

local base = process.env.TMPDIR or process.env.TEMP or process.env.TMP or "/tmp"
local workDir = base .. "/swap-spec-" .. tostring(os.time()) .. "-" .. tostring(math.random(1, 1000000))
fs.writeDir(workDir)

local function newPlace(): any
	return Instance.new("DataModel")
end

local function service(place: any, name: string): any
	return place:GetService(name)
end

local function add(parent: any, className: string, name: string, props: { [string]: any }?): any
	local child = Instance.new(className)
	child.Name = name
	for key, value in props or {} do
		child[key] = value
	end
	child.Parent = parent
	return child
end

local function script(parent: any, name: string, source: string): any
	return add(parent, "ModuleScript", name, { Source = source })
end

local function find(root: any, path: string): any?
	local current = root
	for segment in string.gmatch(path, "[^/]+") do
		current = current:FindFirstChild(segment)
		if current == nil then
			return nil
		end
	end
	return current
end

local function execSwap(live: any, built: any, project: { [string]: any }): any
	local livePath, builtPath, projectPath, outPath =
		workDir .. "/live.rbxl", workDir .. "/built.rbxl", workDir .. "/project.json", workDir .. "/out.rbxl"
	fs.writeFile(livePath, roblox.serializePlace(live))
	fs.writeFile(builtPath, roblox.serializePlace(built))
	local serde = require("@lune/serde")
	fs.writeFile(projectPath, serde.encode("json", project))
	if fs.isFile(outPath) then
		fs.removeFile(outPath)
	end
	return process.exec("lune", { "run", "swap", livePath, builtPath, projectPath, outPath }), outPath
end

local function runSwap(live: any, built: any, project: { [string]: any }): any
	local result, outPath = execSwap(live, built, project)
	assert(result.ok, "swap failed: " .. result.stderr .. result.stdout)
	return roblox.deserializePlace(fs.readFile(outPath))
end

local failures = {}
local function test(name: string, body: () -> ())
	local ok, err = pcall(body)
	if ok then
		print("PASS " .. name)
	else
		print("FAIL " .. name .. ": " .. tostring(err))
		table.insert(failures, name)
	end
end

local standardProject = {
	name = "game",
	tree = {
		["$className"] = "DataModel",
		ReplicatedStorage = { Shared = { ["$path"] = "src/shared" } },
		ServerScriptService = { Server = { ["$path"] = "src/server" } },
		Workspace = { ["$properties"] = { FilteringEnabled = true } },
	},
}

test("replaces mapped folders", function()
	local live, built = newPlace(), newPlace()
	local liveServer = add(service(live, "ServerScriptService"), "Folder", "Server")
	script(liveServer, "Main", "old")
	add(service(live, "Workspace"), "Part", "World")
	local builtServer = add(service(built, "ServerScriptService"), "Folder", "Server")
	script(builtServer, "Main", "new")
	script(add(service(built, "ReplicatedStorage"), "Folder", "Shared"), "Util", "shared")

	local out = runSwap(live, built, standardProject)

	assert(find(out, "ServerScriptService/Server/Main").Source == "new", "Source was not replaced")
	assert(find(out, "ReplicatedStorage/Shared/Util") ~= nil, "Shared was not added")
	assert(find(out, "Workspace/World") ~= nil, "Workspace part did not survive")
end)

test("nested mapping", function()
	local project = {
		name = "game",
		tree = {
			["$className"] = "DataModel",
			StarterPlayer = {
				StarterPlayerScripts = {
					Client = { ["$path"] = "src/client" },
					Deep = { Inner = { Custom = { ["$path"] = "src/custom" } } },
				},
			},
		},
	}
	local live, built = newPlace(), newPlace()
	local liveScripts = add(service(live, "StarterPlayer"), "StarterPlayerScripts", "StarterPlayerScripts")
	script(add(liveScripts, "Folder", "Client"), "Old", "old")
	add(liveScripts, "LocalScript", "Keep", { Source = "keep" })

	local builtScripts = add(service(built, "StarterPlayer"), "StarterPlayerScripts", "StarterPlayerScripts")
	script(add(builtScripts, "Folder", "Client"), "New", "new")
	local builtInner = add(add(builtScripts, "Folder", "Deep"), "Folder", "Inner")
	script(add(builtInner, "Folder", "Custom"), "Deepest", "deepest")

	local out = runSwap(live, built, project)

	assert(find(out, "StarterPlayer/StarterPlayerScripts/Client/New") ~= nil, "Client was not replaced")
	assert(find(out, "StarterPlayer/StarterPlayerScripts/Client/Old") == nil, "Old client script remained")
	assert(find(out, "StarterPlayer/StarterPlayerScripts/Keep") ~= nil, "Unmapped sibling was removed")
	local deepest = find(out, "StarterPlayer/StarterPlayerScripts/Deep/Inner/Custom/Deepest")
	assert(deepest ~= nil and deepest.Source == "deepest", "Deep mapping was not created")
end)

test("missing in live place", function()
	local live, built = newPlace(), newPlace()
	add(service(live, "Workspace"), "Part", "World")
	script(add(service(built, "ServerScriptService"), "Folder", "Server"), "Main", "new")
	script(add(service(built, "ReplicatedStorage"), "Folder", "Shared"), "Util", "shared")

	local out = runSwap(live, built, standardProject)

	assert(find(out, "ServerScriptService/Server/Main").Source == "new", "Server container was not created")
	assert(find(out, "ReplicatedStorage/Shared/Util") ~= nil, "Shared container was not created")
	assert(find(out, "Workspace/World") ~= nil, "Workspace part did not survive")
end)

test("unmapped services untouched", function()
	local live, built = newPlace(), newPlace()
	add(service(live, "Lighting"), "Sky", "LiveSky")
	add(service(live, "ServerStorage"), "Folder", "Assets")
	add(service(built, "Lighting"), "Sky", "BuiltSky")
	add(service(built, "SoundService"), "Sound", "BuiltSound")
	script(add(service(built, "ServerScriptService"), "Folder", "Server"), "Main", "new")
	add(service(built, "ReplicatedStorage"), "Folder", "Shared")

	local out = runSwap(live, built, standardProject)

	assert(find(out, "Lighting/LiveSky") ~= nil, "Lighting changed")
	assert(find(out, "Lighting/BuiltSky") == nil, "Built Lighting leaked in")
	assert(find(out, "ServerStorage/Assets") ~= nil, "ServerStorage changed")
	assert(find(out, "SoundService/BuiltSound") == nil, "Unmapped built content leaked in")
end)

test("zero mappings is an error", function()
	local project = { name = "game", tree = { ["$className"] = "DataModel", Workspace = { ["$properties"] = {} } } }
	local live, built = newPlace(), newPlace()
	add(service(live, "Workspace"), "Part", "World")
	local result, outPath = execSwap(live, built, project)
	assert(not result.ok, "swap should have failed")
	assert(string.find(result.stderr .. result.stdout, "No $path mappings found in", 1, true), "wrong message")
	assert(not fs.isFile(outPath), "output should not be written")
end)

test("service-level mapping", function()
	local project = {
		name = "game",
		tree = { ["$className"] = "DataModel", ServerScriptService = { ["$path"] = "src/server" } },
	}
	local live, built = newPlace(), newPlace()
	script(service(live, "ServerScriptService"), "Old", "old")
	add(service(live, "Workspace"), "Part", "World")
	script(service(built, "ServerScriptService"), "New", "new")

	local out = runSwap(live, built, project)

	assert(find(out, "ServerScriptService/New") ~= nil, "Service content was not swapped in")
	assert(find(out, "ServerScriptService/Old") == nil, "Old service content remained")
	assert(find(out, "Workspace/World") ~= nil, "Workspace part did not survive")
end)

fs.removeDir(workDir)

if #failures > 0 then
	print("\nFAILED: " .. table.concat(failures, ", "))
	process.exit(1)
end
print("\nAll swap specs passed")
