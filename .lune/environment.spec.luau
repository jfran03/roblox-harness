local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local PINNED = {
	universeId = 0,
	startPlaceId = 0,
	dev = { universeId = 0, startPlaceId = 0 },
}

local DEV = 777
local LIVE = 555

local checks = 0
local function check(name: string, condition: boolean)
	checks += 1
	assert(condition, "FAILED: " .. name)
end

local function load(name: string, environment: any, source: string?): any
	local text = source or fs.readFile(`src/server/Modules/{name}.luau`)
	return luau.load(text, { debugName = name, environment = environment })()
end

local function node(name: string): any
	return setmetatable({ Name = name }, {
		__index = function(_, key)
			return node(key)
		end,
	})
end

local function running(studio: boolean): any
	return {
		IsStudio = function()
			return studio
		end,
	}
end

local source = fs.readFile("src/server/Modules/Environment.luau")

local function place(gameId: number, studio: boolean, devId: number?): (any, any)
	local text = source
	if devId then
		local swaps
		text, swaps = string.gsub(source, "DEV_GAME_ID = %d+", `DEV_GAME_ID = {devId}`)
		assert(swaps == 1, "FAILED: DEV_GAME_ID is written once")
	end
	local attributes = { DevGame = true :: any }
	local environment = load("Environment", {
		game = {
			GameId = gameId,
			GetService = function()
				return running(studio)
			end,
		},
		workspace = {
			SetAttribute = function(_, name, value)
				attributes[name] = value
			end,
		},
	}, text)
	return environment, attributes
end

local function expect(label: string, gameId: number, studio: boolean, devId: number, isDev: boolean)
	local environment, attributes = place(gameId, studio, devId)
	check(`{label}: IsDev`, environment.IsDev == isDev)
	check(`{label}: Debug`, environment.Debug == (isDev or studio))
	environment:Start()
	check(`{label}: DevGame replaces the saved value`, attributes.DevGame == isDev)
end

expect("dev game", DEV, false, DEV, true)
expect("live game", LIVE, false, DEV, false)
expect("unknown game", 12345, false, DEV, false)
expect("unpublished place before the dev game exists", 0, false, 0, false)
expect("unpublished place", 0, false, DEV, false)
expect("live game before the dev game exists", LIVE, false, 0, false)
expect("Studio on the dev place", DEV, true, DEV, true)
expect("Studio on the live place", LIVE, true, DEV, false)

local roblox = serde.decode("json", fs.readFile("roblox.json"))
local shipped = place(roblox.universeId, false)
check("live universe is the pinned one", roblox.universeId == PINNED.universeId)
check("live place is the pinned one", roblox.startPlaceId == PINNED.startPlaceId)
check("dev universe is the pinned one", roblox.dev.universeId == PINNED.dev.universeId)
check("dev place is the pinned one", roblox.dev.startPlaceId == PINNED.dev.startPlaceId)
check("DEV_GAME_ID matches roblox.json", shipped.DEV_GAME_ID == roblox.dev.universeId)
check("the live game is never the dev game", not shipped.IsDev)
check(
	"live and dev are different games",
	PINNED.dev.universeId == 0
		or (PINNED.dev.universeId ~= PINNED.universeId and PINNED.dev.startPlaceId ~= PINNED.startPlaceId)
)

local function playerStore(isDev: boolean, studio: boolean): string
	local used = ""
	local signal = { Connect = function() end }
	local player = { UserId = 1, SetAttribute = function() end, Kick = function() end }
	local services: any = {
		Players = {
			PlayerAdded = signal,
			PlayerRemoving = signal,
			GetPlayers = function()
				return { player }
			end,
		},
		RunService = running(studio),
	}
	local function store(storeName: string): any
		return {
			StartSessionAsync = function()
				used = storeName
			end,
		}
	end
	local modules: any = {
		Environment = { IsDev = isDev, Debug = isDev or studio },
		PlayerDataTemplate = { Data = {}, Attributes = {} },
		ProfileStore = {
			New = function(storeName)
				local made = store(storeName)
				made.Mock = store(`{storeName}.Mock`)
				return made
			end,
		},
	}
	local Datastore = load("Datastore", {
		game = {
			GetService = function(_, name)
				return services[name] or node(name)
			end,
		},
		script = node("Script"),
		require = function(target)
			return modules[target.Name] or {}
		end,
		task = {
			spawn = function(run, ...)
				run(...)
			end,
		},
	})
	Datastore:Start()
	return used
end

check("live player store", playerStore(false, false) == "PlayerData")
check("dev player store", playerStore(true, false) == "PlayerData_Dev")
check("Studio on live uses the mock", playerStore(false, true) == "PlayerData.Mock")
check("Studio on dev uses the mock", playerStore(true, true) == "PlayerData_Dev.Mock")

print(checks .. " environment checks passed")
