---
name: modules
description: "Use when creating or changing a module: a singleton system such as a manager or service, or helper functions, not attached to an instance."
---

# Modules

A module is a singleton: one per server, or one per client. If many instances need the behaviour, use a component instead.

## Where it goes

| Folder | Loaded by | `Start()` called automatically |
|---|---|---|
| `src/server/Modules/` | Server init script | Yes |
| `src/client/Modules/` | Client init script | Yes |
| `src/shared/Modules/` | Whoever requires it | No |

Only files directly inside `Modules/` are loaded. To split up a large module, turn it into a folder with an `init.luau` and require the children from there.

## Template

Replace `ScoreService` with the module's name.

```luau
--!strict
local Players = game:GetService("Players")

local ScoreService = {}

local scores: { [Player]: number } = {}

function ScoreService.Add(player: Player, amount: number)
	scores[player] = (scores[player] or 0) + amount
end

function ScoreService.Get(player: Player): number
	return scores[player] or 0
end

function ScoreService:Start()
	Players.PlayerRemoving:Connect(function(player)
		scores[player] = nil
	end)
end

return ScoreService
```

Leave out `Start()` if the module only has helper functions.

## Rules

- Set up state at the top of the file, not in `Start()`. Components load before modules, so another script can call your functions before `Start()` runs.
- `Start()` runs in its own thread, so it can yield. Don't rely on the order in which modules start.
- Clear per-player state on `Players.PlayerRemoving`.
- Modules don't get a `self.Maid`. Connections that last the whole game don't need one. For anything shorter, such as a match or a round, create one with `Maid.new()` from `ReplicatedStorage.Shared.Modules.Maid` and destroy it when that thing ends.
- If two modules need each other, require one of them inside the function that uses it. Roblox errors on circular requires.
