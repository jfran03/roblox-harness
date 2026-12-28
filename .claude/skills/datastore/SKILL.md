---
name: datastore
description: "Use when anything reads, changes or saves player data: currency, stats, inventories, unlocks, settings, purchases, or a client request that affects any of them."
---

# Datastore

Player data is as critical as a production database. Server code changes it, and clients can only ask.

| File in `src/server/Modules/` | Purpose |
|---|---|
| `PlayerDataTemplate.luau` | The fields this game saves. Edit this per game |
| `Datastore.luau` | Loads, mirrors and saves profiles. Generic, so games don't edit it |
| `Analytics/` | Records what players do in `Data.Analytics`. Generic, so games don't edit it |
| `ProfileStore/` | Third-party library from MadStudioRoblox/ProfileStore, commit `45c9847`. Don't edit it |

## Adding a field

1. Add it to the `Data` type and the `Data` table in `PlayerDataTemplate.luau`. Existing players get the default the next time they load.
2. If the client needs to read it and it is a number, string or boolean, add its name to `Attributes`.

Everything in `Data` must be a plain value: numbers, strings, booleans, and tables of those. No Instances, Vector3s, functions, mixed tables, or arrays with gaps.

Never rename or change the type of a field in a released game without a plan for existing saves.

## Reading and changing data

| Field | Read and write | How the client sees it |
|---|---|---|
| Listed in `Attributes` | `player:GetAttribute` and `player:SetAttribute` on the server | The attribute, with `GetAttributeChangedSignal` |
| Anything else, including tables | `Datastore:GetProfile(player).Data` | A packet with only the item that changed |

For a field in `Attributes`, never use `profile.Data`. The copy into `profile.Data` can run after the attribute changes, so checking it can let a player spend the same cash twice, and writing to it leaves the attribute out of date.

`GetProfile` returns nil until the data has loaded and after the session ends. The player's `DataLoaded` attribute is true once it is ready. Call `GetProfile` each time you need it instead of storing the profile.

## Quota

Roblox limits datastore calls. Changing an attribute or `profile.Data` only changes memory. ProfileStore saves about every 300 seconds and when the player leaves.

- Never call `DataStoreService` for player data.
- Never call `profile:Save()` in normal gameplay. The exception is a Robux purchase.

## Client requests

Read the `remotes` skill first. Then, for every request that touches player data:

1. **Accept an action, never a value to save.** "Buy item 3", not "my cash is 500".
2. **Give the least access that works.** One packet per action. Never add a packet that takes a field name, a table or another player's ID to change.
3. **Check everything on the server:** type and range, that the player owns what they are using, how often they ask, and that the data is loaded. Prices and rewards come from a server table.
4. **Check and change with no yield in between.** A `task.wait` or any `Async` call lets a second request pass the same check.
5. **Send back only what is needed.** Never send the whole profile, or one player's data to another.

```luau
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Datastore = require(script.Parent.Datastore)
local Packets = require(ReplicatedStorage.Shared.Packets)

local ShopService = {}

local ITEMS = {
	{ Name = "Sword", Price = 50 },
	{ Name = "Shield", Price = 100 },
}
local COOLDOWN = 0.5

local lastRequest: { [Player]: number } = {}

local function buy(player: Player, itemId: number): boolean
	local now = os.clock()
	if now - (lastRequest[player] or 0) < COOLDOWN then
		return false
	end
	lastRequest[player] = now

	local item = ITEMS[itemId]
	local profile = Datastore:GetProfile(player)
	if not item or not profile or profile.Data.Unlocks[item.Name] then
		return false
	end

	local cash = player:GetAttribute("Cash")
	if type(cash) ~= "number" or cash < item.Price then
		return false
	end

	player:SetAttribute("Cash", cash - item.Price)
	profile.Data.Unlocks[item.Name] = true
	return true
end

function ShopService:Start()
	Packets.BuyItem.OnServerInvoke = buy
	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)
end

return ShopService
```

## Robux purchases

In `ProcessReceipt`, save the receipt's `PurchaseId` in the profile in the same step as the reward, so a repeated receipt can't pay out twice. Return `PurchaseGranted` only once that ID is in `profile.LastSavedData`. Otherwise return `NotProcessedYet`, and Roblox tries again later.

## Recording what players do

`Analytics` keeps each player's playtime, last 20 sessions and lifetime totals in `Data.Analytics`. Sessions and playtime need no code. Everything else is one call from the server, at the moment it happens:

| Call | Records |
|---|---|
| `Analytics.Did(player, "Match")` | The last thing they did, so you can see what came before leaving |
| `Analytics.Count(player, "Won")` | How many times |
| `Analytics.Open(player, "Match")`, then `""` | Something in progress |
| `Analytics.Flow(player, "Quest", 50)` | Currency in, or out when negative |
| `Analytics.Item(player, "Sword", "Viewed")` | `Viewed`, `Tried`, `Short` (with how much they lacked) or `Bought` |
| `Analytics.First(player, "Purchase")` | What came before the first time |
| `Analytics.Set(player, "Coins", 50)` | A current value |
| `Analytics.Row(player, "Dice", function() return { ... } end)` | One line of a table, such as a choice and its options. The last 300 are kept |
| `Analytics.Total(player, "Won")` | Reads a lifetime count back |

- Put a game's own calls in one module, so its names live in one place. Set `Analytics.Began` there to record values at the start of a visit.
- Never add `Analytics` to `Attributes`: every client would see it.
- Use a fixed set of names from server tables. A name a client can choose would grow the save without limit.
- A failure is caught and warned about once, so it can't break the game.

Strandum's dashboard in `games-team/dashboard/` reads this through Open Cloud.

## Testing

Studio uses a mock store, so playtests never touch real saves, and data does not carry over between playtests. Check that a request is rejected when the player can't afford it, already owns the item, sends an invalid ID, or repeats it too fast.

## Before release

Ask the user to add the key template `Player_{UserId}` to the `PlayerData` store under Creator Hub > Data Stores Manager > RTBF Deletion. Roblox can then delete a player's data automatically when they request it. This feature is in beta.
