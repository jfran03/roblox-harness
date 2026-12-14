local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Player = Players.LocalPlayer

local Maid = require(ReplicatedStorage.Shared.Modules.Maid)
local loader = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("loader"))

local modules = {}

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

local function LoadModule(module: ModuleScript)
    if module:IsA("ModuleScript") then
        local m = require(module)
        modules[module.Name] = m
        if typeof(m) == "table" then
            if m["Start"] ~= nil and typeof(m["Start"]) == "function" then
                task.spawn(function()
                    m:Start()
                end)
            end
        end
    end
end

local function Recurse(Root, Operator)
    for _, Item in pairs(Root:GetChildren()) do
        Operator(Item)
        Recurse(Item, Operator)
    end
end

if not game:IsLoaded() then
    game.Loaded:Wait()
end

CollectionService:AddTag(game:GetService("Workspace"), "Workspace")

local function inject(component_instance)
	component_instance.Maid = Maid.new() -- create a cleaner and throw it into the component_instance
    --component_instance.Courier = courier
end

loader.set_inject_function(inject)

--[[repeat
    task.wait()
until Player:GetAttribute("DataLoaded") == true]]--

Recurse(script:WaitForChild("Components"), LoadComponent)
Recurse(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Components"), LoadComponent)

for _, module in pairs(script.Modules:GetChildren()) do
    LoadModule(module)
end

script.Modules.ChildAdded:Connect(LoadModule)

local tagsToAddToCharacter={
}

local function characterAdded(character)
    for _, tag in pairs(tagsToAddToCharacter) do
        if not CollectionService:HasTag(character, tag) then
            CollectionService:AddTag(character, tag)
        end
    end
end

if Player.Character then
    characterAdded(Player.Character)
end

Player.CharacterAdded:Connect(characterAdded)

--[[for attribute, value in pairs(modules["DefaultLocalPlayerAttributes"]) do
    Player:SetAttribute(attribute, value)
end]]--

--[[local PlayerLoaded = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PlayerLoaded") :: RemoteEvent
PlayerLoaded:FireServer()]]--