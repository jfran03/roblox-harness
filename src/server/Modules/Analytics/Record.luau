--!strict
export type Value = string | number | boolean
export type Mark = "Viewed" | "Tried" | "Short" | "Bought"

export type Row = { [string]: Value }

export type Item = {
	Viewed: number,
	Tried: number,
	Short: number,
	Bought: number,
	Gap: number,
	At: number,
}

export type Session = {
	Visit: number,
	Start: number,
	Seconds: number,
	Last: string,
	Open: string,
	Counts: { [string]: number },
	In: { [string]: number },
	Out: { [string]: number },
	Items: { [string]: Item },
	State: { [string]: Value },
}

export type First = {
	At: number,
	Visit: number,
	Seconds: number,
	Item: string,
	Totals: { [string]: number },
}

export type Log = {
	Version: number,
	Visits: number,
	FirstSeen: number,
	Seconds: number,
	LastItem: string,
	Totals: { [string]: number },
	In: { [string]: number },
	Out: { [string]: number },
	Items: { [string]: Item },
	Firsts: { [string]: First },
	State: { [string]: Value },
	Sessions: { Session },
	Rows: { [string]: { Row } },
}

local Record = {
	Version = 1,
	Kept = 20,
	KeptRows = 300,
}

local function add(counts: { [string]: number }, name: string, amount: number)
	counts[name] = (counts[name] or 0) + amount
end

local function whole(amount: number): number
	assert(amount == amount and math.abs(amount) < math.huge, "not a finite number")
	return math.round(amount)
end

local function itemOf(items: { [string]: Item }, key: string): Item
	local item = items[key]
	if not item then
		item = { Viewed = 0, Tried = 0, Short = 0, Bought = 0, Gap = 0, At = 0 }
		items[key] = item
	end
	return item
end

function Record.Fresh(): Log
	return {
		Version = Record.Version,
		Visits = 0,
		FirstSeen = 0,
		Seconds = 0,
		LastItem = "",
		Totals = {},
		In = {},
		Out = {},
		Items = {},
		Firsts = {},
		State = {},
		Sessions = {},
		Rows = {},
	}
end

function Record.Begin(log: Log, now: number): Session
	log.Visits += 1
	if log.FirstSeen == 0 then
		log.FirstSeen = now
	end
	local session: Session = {
		Visit = log.Visits,
		Start = now,
		Seconds = 0,
		Last = "Joined",
		Open = "",
		Counts = {},
		In = {},
		Out = {},
		Items = {},
		State = table.clone(log.State),
	}
	table.insert(log.Sessions, session)
	while #log.Sessions > Record.Kept do
		table.remove(log.Sessions, 1)
	end
	return session
end

function Record.Touch(log: Log, session: Session, now: number)
	local seconds = math.max(session.Seconds, whole(now - session.Start))
	log.Seconds += seconds - session.Seconds
	session.Seconds = seconds
end

function Record.Did(session: Session, activity: string)
	session.Last = activity
end

function Record.Count(log: Log, session: Session, name: string, amount: number?)
	local counted = whole(amount or 1)
	add(log.Totals, name, counted)
	add(session.Counts, name, counted)
end

function Record.Flow(log: Log, session: Session, source: string, change: number)
	local moved = whole(change)
	if moved > 0 then
		add(log.In, source, moved)
		add(session.In, source, moved)
	elseif moved < 0 then
		add(log.Out, source, -moved)
		add(session.Out, source, -moved)
	end
end

function Record.Item(log: Log, session: Session, key: string, mark: Mark, now: number, gap: number?)
	for _, items in { log.Items, session.Items } do
		local item = itemOf(items, key)
		local marks = item :: any
		marks[mark] += 1
		item.At = now
		if gap then
			item.Gap = whole(gap)
		end
	end
	log.LastItem = key
end

function Record.Set(log: Log, session: Session, name: string, value: Value)
	log.State[name] = value
	session.State[name] = value
end

function Record.Row(log: Log, session: Session, name: string, row: Row, now: number)
	local rows = log.Rows[name] or {}
	log.Rows[name] = rows
	local last = rows[#rows]
	row.No = if last then (last.No :: number) + 1 else 1
	row.At = now
	row.Visit = session.Visit
	table.insert(rows, row)
	while #rows > Record.KeptRows do
		table.remove(rows, 1)
	end
end

function Record.First(log: Log, session: Session, name: string, now: number)
	if not log.Firsts[name] then
		log.Firsts[name] = {
			At = now,
			Visit = session.Visit,
			Seconds = log.Seconds,
			Item = log.LastItem,
			Totals = table.clone(log.Totals),
		}
	end
end

return Record
