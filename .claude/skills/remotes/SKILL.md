---
name: remotes
description: "Use when the client and server need to communicate: sending events or requests, defining packets, or when a RemoteEvent or RemoteFunction would normally be created."
---

# Remotes

We don't create RemoteEvent or RemoteFunction instances. We use the Packet module in `src/shared/Packets/_Packet/`, which is third-party code: don't edit it.

| Need | Packet |
|---|---|
| One-way message (RemoteEvent) | `Packet("Name", ...)` |
| Request with a reply (RemoteFunction) | `Packet("Name", ...):Response(...)` |

If you are unsure which one fits, ask.

## Hard rules

1. Define every packet in `src/shared/Packets/init.luau`. Never call `Packet()` anywhere else.
2. The server checks every value a client sends: type and range, ownership, game state, and how often it is sent.
3. Never accept `Packet.Any` from a client.
4. Never relay client data to other players unchecked. The server decides what to send, and to whom.
5. Send only the data the receiver needs. A client asks for an action ("buy item 3"), and never reports a result ("I now have 500 coins").

## Example

Define, in `src/shared/Packets/init.luau`:

```luau
return {
	BuyItem = Packet("BuyItem", Packet.NumberU8):Response(Packet.Boolean8),
	ItemBought = Packet("ItemBought", Packet.Instance, Packet.NumberU8),
}
```

Server, in `src/server/Modules/ShopService.luau`:

```luau
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Packets = require(ReplicatedStorage.Shared.Packets)

local ShopService = {}

local PRICES = { 50, 100, 250 }
local COOLDOWN = 0.5

local lastRequest: { [Player]: number } = {}

local function canBuy(player: Player, itemId: number): boolean
	local now = os.clock()
	if now - (lastRequest[player] or 0) < COOLDOWN then
		return false
	end
	lastRequest[player] = now

	local price = PRICES[itemId]
	local cash = player:GetAttribute("Cash")
	return price ~= nil and type(cash) == "number" and cash >= price
end

function ShopService:Start()
	Packets.BuyItem.OnServerInvoke = function(player: Player, itemId: number)
		if not canBuy(player, itemId) then
			return false
		end
		player:SetAttribute("Cash", player:GetAttribute("Cash") :: number - PRICES[itemId])
		Packets.ItemBought:Fire(player, itemId)
		return true
	end

	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)
end

return ShopService
```

`ItemBought:Fire` on the server tells every client.

Client, where `BuyItem:Fire` yields until the server replies:

```luau
local bought = Packets.BuyItem:Fire(2)

Packets.ItemBought.OnClientEvent:Connect(function(buyer, itemId)
	print(buyer, itemId)
end)
```

## API

| Call | From | Effect |
|---|---|---|
| `packet:Fire(...)` | Client | Sends to the server |
| `packet:Fire(...)` | Server | Sends to **every** client. Only for packets without a `Response` |
| `packet:FireClient(player, ...)` | Server | Sends to one client |
| `packet.OnServerEvent:Connect(fn)` | Server | `fn(player, ...)` |
| `packet.OnClientEvent:Connect(fn)` | Client | `fn(...)` |
| `packet.OnServerInvoke = fn` | Server | `fn(player, ...)` returns the reply |

A request with no reply after 10 seconds returns nil, so treat nil as a failure.

## Choosing types

All types are in `src/shared/Packets/_Packet/Types/init.luau`. Use the smallest one that fits:

- `NumberU8` holds 0 to 255, `NumberU16` holds 0 to 65535, and `NumberS8` and `NumberS16` allow negatives. Values outside the range arrive as a different number.
- Float types (`NumberF16` to `NumberF64`) can carry NaN, which passes checks like `x > max`. Reject it with `x ~= x`.
- `Packet.Instance` arrives as nil if the receiver can't see the instance. Check for nil, the class, and that the player is allowed to use it.
- Arrays are `{ Packet.NumberU8 }`. Check their length on the server.
- Structs are `{ Size = Packet.Vector3S16, Ball = Packet.Instance }`.
- Optional values need `Packet.Any`, so only use them from server to client: `Packet("Notice", Packet.Any :: string?)`.
