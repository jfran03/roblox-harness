---
name: remotes
description: "When asynchronous communication is needed across the client-server boundary."
---

# Remotes

## Two common types of remotes
- RemoteEvents - one-way communication across the client-server boundary.
- RemoteFunctions - two-way communication across the client-server boundary.
- We do not create these instances, we use a custom Packet Module to do this.

## Custom Packet Module
- The Packet module located in src/shared/Packets/_Packet/init.luau
- If src/shared/Packets/init.luau exists, that is where the "Packet()" is defined.

## Design Principle

Make sure you know when you are using RemoteEvents or RemoteFunctions, if you are unsure, ask. It is **Very** important that you design the remotes with least privileage in mind, meaning that you should only send the data that is needed for the client to perform their task. If you are unsure, ask.

# Few Shot Examples

## RemoteEvent Example
```luau
-- Server
local Packet = require(game.ReplicatedStorage.Packet)

local packet = Packet("PacketName", Packet.NumberS8, Packet.Vector3F32, Packet.Instance)

local player = game.Players.PlayerAdded:Wait()

packet.OnServerEvent:Connect(function(player, ...)
    print(player, ...)
end)

packet:FireClient(player, -12, Vector3.zero, workspace.SpawnLocation)
```

```luau
-- Client
local Packet = require(game.ReplicatedStorage.Packet)

local packet = Packet("PacketName", Packet.NumberS8, Packet.Vector3F32, Packet.Instance)

packet.OnClientEvent:Connect(function(...)
    print(...)
end)
```

## RemoteFunction Example

```luau
-- Server
local Packet = require(game.ReplicatedStorage.Packet)

local packet = Packet("PacketName", Packet.NumberF16, Packet.String):Response(Packet.Boolean8)

packet.OnServerInvoke = function(player, number, string)
    print("OnServerInvoke", player, number, string) -- 2.2, "Text"
    return true
end
```

```luau
-- Client
local Packet = require(game.ReplicatedStorage.Packet)

local packet = Packet("PacketName", Packet.NumberF16, Packet.String):Response(Packet.Boolean8)

local response = packet:Fire(2.2, "Text")

print("Server Response:",  response) -- true
```

## Miscellaneous Examples

```luau
-- Optional Example
local packet1 = Packet("OptionalString", Packet.Any :: string?)
local packet2 = Packet("OptionalNumber", Packet.Any :: number?)
```

```luau
-- Array Example
local packet = Packet("Array", {Packet.NumberU8})
packet:Fire({1, 6, 11, 3})
```