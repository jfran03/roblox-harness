--!strict
local Players = game:GetService("Players")

local Datastore = require(script.Parent.Datastore)
local Record = require(script.Record)

local TICK = 15

type Open = { Log: Record.Log, Session: Record.Session }

local open: { [Player]: Open } = {}
local warned = false

local Analytics = {
	Began = nil :: ((player: Player) -> ())?,
}

local function guard(run: () -> ())
	local ok, problem = pcall(run)
	if not ok and not warned then
		warned = true
		warn(`Analytics stopped recording something: {problem}`)
	end
end

local function write(player: Player, run: (log: Record.Log, session: Record.Session, now: number) -> ())
	guard(function()
		local current = open[player]
		if current then
			local now = os.time()
			Record.Touch(current.Log, current.Session, now)
			run(current.Log, current.Session, now)
		end
	end)
end

local function begin(player: Player)
	guard(function()
		if open[player] or player:GetAttribute("DataLoaded") ~= true then
			return
		end
		local profile = Datastore:GetProfile(player)
		if profile then
			local log = (profile.Data :: any).Analytics :: Record.Log
			open[player] = { Log = log, Session = Record.Begin(log, os.time()) }
			if Analytics.Began then
				Analytics.Began(player)
			end
		end
	end)
end

local function watch(player: Player)
	player:GetAttributeChangedSignal("DataLoaded"):Connect(function()
		begin(player)
	end)
	begin(player)
end

function Analytics.Did(player: Player, activity: string)
	write(player, function(_, session)
		Record.Did(session, activity)
	end)
end

function Analytics.Count(player: Player, name: string, amount: number?)
	write(player, function(log, session)
		Record.Count(log, session, name, amount)
	end)
end

function Analytics.Flow(player: Player, source: string, change: number)
	write(player, function(log, session)
		Record.Flow(log, session, source, change)
	end)
end

function Analytics.Item(player: Player, key: string, mark: Record.Mark, gap: number?)
	write(player, function(log, session, now)
		Record.Item(log, session, key, mark, now, gap)
	end)
end

function Analytics.First(player: Player, name: string)
	write(player, function(log, session, now)
		Record.First(log, session, name, now)
	end)
end

function Analytics.Set(player: Player, name: string, value: Record.Value)
	write(player, function(log, session)
		Record.Set(log, session, name, value)
	end)
end

function Analytics.Get(player: Player, name: string): Record.Value?
	local current = open[player]
	return if current then current.Log.State[name] else nil
end

function Analytics.Total(player: Player, name: string): number
	local current = open[player]
	return if current then current.Log.Totals[name] or 0 else 0
end

function Analytics.Row(player: Player, name: string, make: () -> Record.Row)
	write(player, function(log, session, now)
		Record.Row(log, session, name, make(), now)
	end)
end

function Analytics.Open(player: Player, activity: string)
	write(player, function(_, session)
		session.Open = activity
	end)
end

function Analytics:Start()
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player: Player)
		write(player, function() end)
		task.defer(function()
			open[player] = nil
		end)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(watch, player)
	end
	while true do
		task.wait(TICK)
		for _, player in Players:GetPlayers() do
			write(player, function() end)
		end
	end
end

return Analytics
