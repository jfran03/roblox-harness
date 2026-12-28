-- Checks the client module loader used by other specs. Run from the repo root: lune run client.spec
local Client = require("./support/client")
local fs = require("@lune/fs")

local checks = 0
local function check(name: string, condition: boolean)
	checks += 1
	assert(condition, "FAILED: " .. name)
end

local PATH = "src/client/Modules/SpecFixture.luau"
fs.writeFile(
	PATH,
	[[
local Helper = require(script.Parent.Helper)
local Players = game:GetService("Players")
return { Double = Helper.Double(21), Service = Players.Name, Extra = Extra }
]]
)
local ok, result = pcall(function()
	local loaded = Client.Load(
		"SpecFixture",
		{ Helper = {
			Double = function(n: number)
				return n * 2
			end,
		} },
		{ Extra = "given" }
	)
	check("a required module is the stand-in", loaded.Double == 42)
	check("an unknown service is a named stand-in", loaded.Service == "Players")
	check("a global is passed through", loaded.Extra == "given")
	local refused = pcall(Client.Load, "SpecFixture", {})
	check("a missing module is an error", not refused)
end)
fs.removeFile(PATH)
assert(ok, result)

print(`client.spec: {checks} checks passed`)
