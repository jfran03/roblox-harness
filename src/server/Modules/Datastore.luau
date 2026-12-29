--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Environment = require(script.Parent.Environment)
local Maid = require(ReplicatedStorage.Shared.Modules.Maid)
local PlayerDataTemplate = require(script.Parent.PlayerDataTemplate)
local ProfileStore = require(script.Parent.ProfileStore)

local STORE_NAME = if Environment.IsDev then "PlayerData_Dev" else "PlayerData"
local KEY_PREFIX = "Player_"
local LOADED_ATTRIBUTE = "DataLoaded"

type Session = ProfileStore.Profile<PlayerDataTemplate.Data>

export type Profile = {
	Data: PlayerDataTemplate.Data,
	LastSavedData: PlayerDataTemplate.Data,
	IsActive: (self: any) -> boolean,
	Save: (self: any) -> (),
}

local liveStore = ProfileStore.New(STORE_NAME, PlayerDataTemplate.Data :: any)
local store = if RunService:IsStudio() then liveStore.Mock else liveStore

local profiles: { [Player]: Session } = {}

local Datastore = {}

local function copyAttribute(player: Player, profile: Session, name: string)
	local data = profile.Data :: any
	local value = player:GetAttribute(name)
	if value == value and typeof(value) == typeof(data[name]) then
		data[name] = value
	end
end

local function playerAdded(player: Player)
	player:SetAttribute(LOADED_ATTRIBUTE, false)

	local params = {
		Cancel = function()
			return player.Parent ~= Players
		end,
	}
	local profile = store:StartSessionAsync(KEY_PREFIX .. player.UserId, params :: any)
	if not profile then
		player:Kick("Your data could not be loaded. Please rejoin.")
		return
	end
	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	profile:AddUserId(player.UserId)
	profile:Reconcile()

	local maid = Maid.new()
	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		maid:Destroy()
		player:Kick("Your data session ended. Please rejoin.")
	end)

	for _, name in PlayerDataTemplate.Attributes do
		player:SetAttribute(name, (profile.Data :: any)[name])
		maid:GiveTask(player:GetAttributeChangedSignal(name):Connect(function()
			copyAttribute(player, profile, name)
		end))
	end

	profiles[player] = profile
	player:SetAttribute(LOADED_ATTRIBUTE, true)
end

local function playerRemoving(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	for _, name in PlayerDataTemplate.Attributes do
		copyAttribute(player, profile, name)
	end
	profile:EndSession()
end

function Datastore:GetProfile(player: Player): Profile?
	return profiles[player] :: any
end

function Datastore:Start()
	for _, player in Players:GetPlayers() do
		task.spawn(playerAdded, player)
	end
	Players.PlayerAdded:Connect(playerAdded)
	Players.PlayerRemoving:Connect(playerRemoving)
end

return Datastore
