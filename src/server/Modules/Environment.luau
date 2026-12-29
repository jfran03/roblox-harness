--!strict
local RunService = game:GetService("RunService")

local DEV_GAME_ID = 0
local isDev = DEV_GAME_ID ~= 0 and game.GameId == DEV_GAME_ID

local Environment = {
	DEV_GAME_ID = DEV_GAME_ID,
	IsDev = isDev,
	Debug = isDev or RunService:IsStudio(),
}

function Environment:Start()
	workspace:SetAttribute("DevGame", Environment.IsDev)
end

return Environment
