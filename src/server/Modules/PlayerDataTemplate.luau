--!strict
export type Data = {
	Cash: number,
	Wins: number,
	Unlocks: { [string]: boolean },
}

local Data: Data = {
	Cash = 0,
	Wins = 0,
	Unlocks = {},
}

local Attributes: { string } = { "Cash", "Wins" }

return {
	Data = Data,
	Attributes = Attributes,
}
