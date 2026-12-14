--thx spellypoo <3

--Shared
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")


local Maid = require(ReplicatedStorage.Shared.Modules.Maid)
local loader = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("loader"))

require(ReplicatedStorage.Shared.Packets) -- preload lol
--require(ReplicatedStorage.Shared.ProfileService)

------------------------------------------------------------------------
--Setup

local function LoadComponent(Item)
    if not Item:IsA("ModuleScript") then
        return
    end

    if Item.Name:sub(1, 1) == "_" then
        -- Skip scripts prefixed with this
        return
    end

    require(Item)
end

local function Recurse(Root, Operator)
    for _, Item in pairs(Root:GetChildren()) do
        Operator(Item)
        Recurse(Item, Operator)
    end
end

game:GetService("CollectionService"):AddTag(game:GetService("Workspace"), "Workspace")

local function inject(component_instance)
    component_instance.Maid = Maid.new()
	--[[component_instance.Courier = courier]]--
end

loader.set_inject_function(inject)

Recurse(script:WaitForChild("Components"), LoadComponent)
Recurse(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Components"), LoadComponent)


function LoadModule(module: ModuleScript)
    task.spawn(function()
        if module:IsA("ModuleScript") then
            local m = require(module)
            if typeof(m) == "table" then
                if m["Start"] ~= nil then
                    m:Start()
                end
            end
        end
    end)
end

for _, module in pairs(script.Modules:GetChildren()) do
    LoadModule(module)
end

script.Modules.ChildAdded:Connect(LoadModule) -- Technically this is unnecessary as server sided things never need to be waited on, but it doesn't hurt either.

local function playerAdded(player : Player)
    task.wait(.1) -- this is to avoid double collectionservice firing
    if not CollectionService:HasTag(player, "Player") then
        CollectionService:AddTag(player, "Player")
    end

    --[[if not CollectionService:HasTag(player, "Health") then
        CollectionService:AddTag(player, "Health")
    end]]--

    local function characterAdded(character) 
        CollectionService:AddTag(character, "Character")

        player.CharacterAppearanceLoaded:Wait()
    end

    if player.Character then
        characterAdded(player.Character)
    end
    
    player.CharacterAdded:Connect(characterAdded)
end

for _,player in pairs(game.Players:GetPlayers()) do
    task.spawn(playerAdded, player)
end

Players.PlayerAdded:Connect(playerAdded)
game.ServerScriptService:AddTag("GameMaster")
