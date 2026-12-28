--!strict
local Record = require(script.Parent.Analytics.Record)

export type Data = {
	Cash: number,
	Wins: number,
	Unlocks: { [string]: boolean },
	Analytics: Record.Log,
}

local Data: Data = {
	Cash = 0,
	Wins = 0,
	Unlocks = {},
	Analytics = Record.Fresh(),
}

local Attributes: { string } = { "Cash", "Wins" }

return {
	Data = Data,
	Attributes = Attributes,
}
