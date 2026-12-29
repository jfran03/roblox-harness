-- Tests the player analytics recorder, with a stand-in for Roblox.
-- Run from the repo root: lune run analytics.spec
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Record = require("../src/server/Modules/Analytics/Record")

local checks = 0
local function check(name: string, condition: boolean)
	checks += 1
	assert(condition, "FAILED: " .. name)
end

local function signal(): any
	local handlers = {}
	return {
		Connect = function(_, handler)
			table.insert(handlers, handler)
		end,
		Fire = function(_, ...)
			for _, handler in handlers do
				handler(...)
			end
		end,
	}
end

local function node(name: string): any
	return setmetatable({ Name = name }, {
		__index = function(_, key)
			return node(key)
		end,
	})
end

local now = 1_000_000
local deferred, warnings, profiles, loops = {}, {}, {}, {}
local Players = {
	PlayerAdded = signal(),
	PlayerRemoving = signal(),
	GetPlayers = function()
		return {}
	end,
}
local modules = {
	Record = Record,
	Datastore = {
		GetProfile = function(_, player)
			return profiles[player]
		end,
	},
}
local environment: any = {
	game = {
		GetService = function()
			return Players
		end,
	},
	script = node("Script"),
	require = function(target)
		return modules[target.Name]
	end,
	warn = function(message)
		table.insert(warnings, message)
	end,
	os = {
		time = function()
			return now
		end,
	},
	task = {
		spawn = function(run, ...)
			run(...)
		end,
		defer = function(run)
			table.insert(deferred, run)
		end,
		wait = function()
			table.insert(loops, coroutine.running())
			coroutine.yield()
		end,
	},
}
local source = fs.readFile("src/server/Modules/Analytics/init.luau")
local Analytics = luau.load(source, { debugName = "Analytics", environment = environment })()
Analytics.Began = function(player)
	Analytics.Set(player, "Coins", 7)
end
coroutine.wrap(function()
	Analytics:Start()
end)()

local function join(log: any): any
	local player: any = {
		GetAttribute = function()
			return true
		end,
		GetAttributeChangedSignal = signal,
	}
	profiles[player] = { Data = { Analytics = log } }
	Players.PlayerAdded:Fire(player)
	return player
end
local function leave(player: any)
	Players.PlayerRemoving:Fire(player)
	for _, run in deferred do
		run()
	end
	table.clear(deferred)
end

local log: any = Record.Fresh()
local ana = join(log)
local session = log.Sessions[1]
check("a visit starts", log.Visits == 1 and session.Last == "Joined" and session.State.Coins == 7)

now += 30
Analytics.Did(ana, "Quest")
Analytics.Count(ana, "Won")
Analytics.Count(ana, "Won")
Analytics.Flow(ana, "Quest", 50)
Analytics.Flow(ana, "Sword", -20)
Analytics.Item(ana, "Sword", "Short", 30)
Analytics.First(ana, "Purchase")
Analytics.Count(ana, "Won")
Analytics.First(ana, "Purchase")
check("what they did last", session.Last == "Quest")
check("counts", log.Totals.Won == 3 and session.Counts.Won == 3)
check("currency", log.In.Quest == 50 and log.Out.Sword == 20)
check("items", log.Items.Sword.Short == 1 and log.Items.Sword.Gap == 30)
check("the first time is kept", log.Firsts.Purchase.Totals.Won == 2 and log.Firsts.Purchase.Seconds == 30)
for index = 1, Record.KeptRows + 5 do
	Analytics.Row(ana, "Choice", function()
		return { Picked = index }
	end)
end
local rows = log.Rows.Choice
check("only recent rows are kept", #rows == Record.KeptRows and rows[1].No == 6 and rows[1].Picked == 6)
check("a total can be read", Analytics.Total(ana, "Won") == 3 and Analytics.Total(ana, "Lost") == 0)
Analytics.Count(ana, "Bad", 0 / 0)
check("a bad number is not saved", log.Totals.Bad == nil)

now += 12
leave(ana)
Analytics.Count(ana, "Won")
check("time runs to the end, then recording stops", session.Seconds == 42 and log.Totals.Won == 3)
for _ = 1, 30 do
	leave(join(log))
end
check("only recent sessions are kept", #log.Sessions == Record.Kept and log.Visits == 31)

join("broken")
join("broken")
check("failures are caught and warned about once", #warnings == 1)

print(`{checks} analytics checks passed`)
