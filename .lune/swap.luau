-- Copies every Rojo-mapped instance from a built place into a live place.
-- Usage: lune run swap <live.rbxl> <built.rbxl> <project.json> <out.rbxl>
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local liveFile, builtFile, projectFile, outFile = table.unpack(process.args)
if not (liveFile and builtFile and projectFile and outFile) then
	print("Usage: lune run swap <live.rbxl> <built.rbxl> <project.json> <out.rbxl>")
	process.exit(1)
end

local function collectMappedPaths(node: { [string]: any }, path: { string }, found: { { string } })
	if #path > 0 and node["$path"] ~= nil then
		table.insert(found, table.clone(path))
	end
	for name, child in node do
		if string.sub(name, 1, 1) ~= "$" and type(child) == "table" then
			table.insert(path, name)
			collectMappedPaths(child, path, found)
			table.remove(path)
		end
	end
end

local function child(parent: any, name: string): any?
	if parent.ClassName == "DataModel" then
		local ok, service = pcall(function()
			return parent:GetService(name)
		end)
		if ok and service ~= nil then
			return service
		end
	end
	return parent:FindFirstChild(name)
end

local live = roblox.deserializePlace(fs.readFile(liveFile))
local built = roblox.deserializePlace(fs.readFile(builtFile))
local project = serde.decode("json", fs.readFile(projectFile))

local mapped = {}
collectMappedPaths(project.tree, {}, mapped)
if #mapped == 0 then
	error("No $path mappings found in " .. projectFile)
end

for _, path in mapped do
	local builtNode = built
	for _, name in path do
		builtNode = builtNode and child(builtNode, name)
	end
	if builtNode == nil then
		error("Built place has nothing at " .. table.concat(path, "."))
	end

	local liveParent = live
	local builtParent = built
	for index = 1, #path - 1 do
		local name = path[index]
		builtParent = child(builtParent, name)
		local next = child(liveParent, name)
		if next == nil then
			next = roblox.Instance.new(builtParent.ClassName)
			next.Name = name
			next.Parent = liveParent
		end
		liveParent = next
	end

	local last = path[#path]
	local existing = child(liveParent, last)
	if existing ~= nil then
		existing:Destroy()
	end
	local replacement = builtNode:Clone()
	replacement.Parent = liveParent
	print("Swapped " .. table.concat(path, "."))
end

fs.writeFile(outFile, roblox.serializePlace(live))
print("Wrote " .. outFile)
