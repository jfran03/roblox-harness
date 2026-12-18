---
name: components
description: "Use when creating or changing a component: behaviour attached to tagged Roblox instances through CollectionService. Use it for any code that runs on a specific instance, including UI and characters, even when only one exists at a time."
---

# Components

A component is a class. `src/shared/loader.luau` creates one object for each instance that has the component's tag.

Use a component whenever the code runs on a specific instance, even if only one exists at a time. A UI element in `StarterGui` with `ResetOnSpawn` is cloned again on every respawn, so tag it (for example `StarterGui.MainHUD.Top`) and set `Ancestor` to the player's `PlayerGui`. The loader then creates a fresh object for each copy and destroys the old one. Use a module only for systems that aren't tied to an instance.

## Where it goes

| Folder | Runs on |
|---|---|
| `src/server/Components/` | Server |
| `src/client/Components/` | Each client |
| `src/shared/Components/` | Both, as separate objects that don't share state |

The init scripts require every ModuleScript in these folders, including nested ones. Prefix a file name with `_` to skip it.

## Template

Replace `Door` with the component's name, and give `Root` its real class. Inspect the tagged instances with the Studio MCP first, so the code matches the children and attributes they really have.

```luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Shared.Modules.Maid)
local loader = require(ReplicatedStorage.Shared.loader)

local Door = {}
Door.__index = Door
Door.Name = "Door"
Door.Tag = "Door"
Door.Ancestor = workspace

export type Door = typeof(setmetatable({} :: { Root: BasePart, Maid: Maid.Maid, IsOpen: boolean }, Door))

function Door.new(root: BasePart)
	return setmetatable({ Root = root, IsOpen = false }, Door)
end

function Door.Start(self: Door)
	self.Maid:GiveTask(self.Root.Touched:Connect(function()
		self.IsOpen = true
	end))
end

function Door.Destroy(self: Door)
	self.Maid:Destroy()
end

loader.create_component(Door)

return Door
```

## Lifecycle

1. `new(root)` only sets default fields. `self.Maid` does not exist yet, so don't connect events, create instances or yield here.
2. The loader adds `self.Maid`.
3. `Start()` does the real work in its own thread, so it can yield.
4. `Destroy()` runs when the instance loses the tag or is destroyed. It always calls `self.Maid:Destroy()`.

Give the Maid everything `Start()` or a later method creates: connections, instances, other objects with `Destroy`, and functions that undo a change:

```luau
self.Maid:GiveTask(button.Activated:Connect(onActivated))
self.Maid:GiveTask(highlight)
self.Maid:GiveTask(function()
	camera.CameraType = Enum.CameraType.Custom
end)
```

## Rules

- `Name` must be unique among the components on the same side, ignoring case.
- `Ancestor` limits which tagged instances get a component. Use `workspace` for world objects and the player's `PlayerGui` for UI, so templates in `StarterGui` or storage are ignored. It is checked when the tag is seen, not when the instance moves later.
- Adding the component file does nothing until an instance has the tag. Add tags in Studio through the MCP, or from code with `instance:AddTag("Door")`.

## Using another component

```luau
local door = loader.get_component(root, "Door") :: Door.Door?
if door and loader.await_start(door) then
	print(door.IsOpen)
end
```

- `get_component` yields for up to 8 seconds, then returns nil. It errors if no component has that name.
- `await_start` yields until `Start()` finishes. It returns nil after 8 seconds, for example when `Start()` errored.
- `has_component(root, "Door")` returns a boolean without waiting.
