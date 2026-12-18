---
name: placeshortcuts
description: "Use when the Studio MCP shows the open place is published (persistedToCloud, with a placeId and universeId): offer shortcut files that open each place in the universe in Roblox Studio."
---

# Place shortcuts

A shortcut opens a published place in Studio. One universe can hold many places, so each place gets its own shortcut, named after the place.

`list_roblox_studios` shows whether the open place is published (`persistedToCloud`, with `placeId` and `universeId`) or a local file. Skip shortcuts for local places, which have no IDs. For a published place, list every place in the universe with the Studio MCP (Edit data model):

```luau
local pages = game:GetService("AssetService"):GetGamePlacesAsync()
local places = {}
while true do
	for _, place in pages:GetCurrentPage() do
		table.insert(places, place.Name .. " = " .. place.PlaceId)
	end
	if pages.IsFinished then
		break
	end
	pages:AdvanceToNextPageAsync()
end
return game.GameId .. "\n" .. table.concat(places, "\n")
```

Compare that list with the shortcuts in the repo root, then:

- If several places have no shortcut, list them and ask once whether to create all of them.
- If one place has no shortcut (a new universe, or a place added since the last check), offer to create that one.

Don't create shortcuts without asking. Tell the user that each shortcut opens the published place in Studio, not a local copy.

Put shortcuts in the repo root and name each one after its place, for example `Lobby.url`. Leave out characters that file names can't hold (`\ / : * ? " < > |`). If two places share a name, add the place ID, for example `Lobby-123456.url`. All places in the universe use the same `universeId`.

Windows: `<PlaceName>.url`

```
[InternetShortcut]
URL=roblox-studio:1+task:EditPlace+placeId:<placeId>+universeId:<universeId>
```

macOS: `<PlaceName>.webloc`, the macOS link file that Finder opens on double-click

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>URL</key>
	<string>roblox-studio:1+task:EditPlace+placeId:&lt;placeId&gt;+universeId:&lt;universeId&gt;</string>
</dict>
</plist>
```

In the `.webloc`, write the real IDs in place of `&lt;placeId&gt;` and `&lt;universeId&gt;`. The `+` signs need no escaping. After creating one on macOS, check that it opens Studio with `open "<PlaceName>.webloc"`.

Create the file type for the user's operating system. A place that already has a shortcut for the other system still needs one for this system.
