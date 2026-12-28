---
name: playtest
description: "Use when playtesting through the Studio MCP: checking a change in a running game, reading interface state, clicking, capturing the screen or reading the console."
---

# Playtest

A playtest costs a tool call for every step, and every call re-sends the conversation. Do each check in as few calls as it needs, and read state as text before you reach for a picture.

## Order of a playtest

1. Start play once. Don't stop and restart between checks unless the code changed.
2. For each thing you check: act, wait for the result and read the state, all in **one** `execute_luau` call.
3. Capture the screen only for what text can't show: colour, art, layout, motion.
4. Read the console once, at the end, and stop play.

## Wait for a result, don't poll with calls

Never check, sleep and check again across several calls. Put the wait inside the call:

```luau
local function waitFor(check, seconds)
	local limit = os.clock() + (seconds or 10)
	repeat
		local found = check()
		if found then
			return found
		end
		task.wait(0.1)
	until os.clock() > limit
	return nil
end
```

`waitFor` returns what `check` returned, or `nil` when the time runs out. A `nil` is a failed check: report it, don't retry with a longer wait until you know why.

## Read the interface as text

Use this instead of a screenshot to learn what is on screen, where it is and what it says:

```luau
local function describe(root, limit)
	local lines = {}
	for _, item in root:GetDescendants() do
		if #lines >= (limit or 40) then
			table.insert(lines, "... more")
			break
		end
		if item:IsA("GuiButton") or (item:IsA("TextLabel") and item.Text ~= "") then
			local p, s = item.AbsolutePosition, item.AbsoluteSize
			local text = if item:IsA("TextLabel") or item:IsA("TextButton") then item.Text else ""
			table.insert(lines, string.format("%s %s at %d,%d size %dx%d visible=%s %s",
				item.ClassName, item:GetFullName(), p.X, p.Y, s.X, s.Y, tostring(item.Visible), text))
		end
	end
	return table.concat(lines, "\n")
end
```

Pass the narrowest root that holds what you're checking, such as one window and not the whole `PlayerGui`. Run it on the `Client` datamodel: a player's interface exists only there.

## One call per check

Put the action, the wait and the read together and return one string:

```luau
local player = game:GetService("Players").LocalPlayer
local shop = waitFor(function()
	local gui = player.PlayerGui:FindFirstChild("Shop")
	return gui and gui.Enabled and gui
end, 5)
return if shop then describe(shop, 30) else "FAILED: the shop did not open in 5 s"
```

## Clicking

Click by instance with `user_mouse_input` and `instance_path` (for example `LocalPlayer.PlayerGui.Shop.Window.Buy`). Don't read a position from a screenshot and click coordinates: the path survives a layout change and needs no picture.

## Capturing

- One capture per state you need to judge, taken at the moment that matters. Don't capture to confirm that a click worked: read the state.
- Set the camera in the same call that sets up the state, so the capture needs no second attempt.
- Use `video_capture` only for motion a still can't show.

## Which datamodel

| Checking | Datamodel |
|---|---|
| What the player sees, `PlayerGui`, the camera | `Client` |
| Game rules, saved data, what the server decided | `Server` |
| Objects in the place as saved | `Edit` |

Never change scripts through `execute_luau`. Edit the files in `src/` and let Rojo sync them.
