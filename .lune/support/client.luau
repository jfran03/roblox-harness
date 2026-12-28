-- Loads a real client module in Lune, with stand-ins for the modules and services it needs.
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local function node(name: string): any
	return setmetatable({ Name = name }, {
		__index = function(_, key)
			return node(key)
		end,
	})
end

local Client = {}

function Client.Load(path: string, modules: { [string]: any }, globals: { [string]: any }?): any
	local services = if globals then globals.Services or {} else {}
	local environment: any = {
		script = node("Script"),
		game = {
			GetService = function(_, name)
				return services[name] or node(name)
			end,
		},
		require = function(target)
			local found = modules[target.Name]
			assert(found ~= nil, `{path} needs {target.Name}`)
			return found
		end,
	}
	for name, value in globals or {} do
		if name ~= "Services" then
			environment[name] = value
		end
	end
	return luau.load(fs.readFile(`src/client/Modules/{path}.luau`), { debugName = path, environment = environment })()
end

return Client
