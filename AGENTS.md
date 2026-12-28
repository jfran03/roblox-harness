# IDE-to-Roblox coding standard

All code lives in this repo and syncs into Roblox Studio through Rojo. The Studio MCP is for objects and playtesting.

## Setup

The user needs:
- Roblox Studio, with the Roblox Studio MCP connected
- Aftman. Run `aftman install` to get Rojo and the check tools. If it fails because a file is in use, stop `rojo serve` first
- `rojo serve` running, with the Rojo plugin connected in Studio

## Client and server

- **Server**: one per game instance. Clients never receive code in `ServerScriptService` or `ServerStorage`, so secrets and game rules belong there.
- **Client**: one per player. Every player receives all client and shared code, and exploiters can read and change it. Treat everything a client sends as untrusted.
- A client asks the server for changes through packets (see "Remotes"). The server decides whether they happen.

| Folder | Location in Studio | Visible to clients |
|---|---|---|
| `src/server/` | `ServerScriptService.Server` | No |
| `src/client/` | `StarterPlayer.StarterPlayerScripts.Client` | Yes |
| `src/shared/` | `ReplicatedStorage.Shared` | Yes |

At runtime the client code runs from a copy in `Players.LocalPlayer.PlayerScripts.Client`. Client code must require its siblings through `script` (for example `script.Parent.Parent.Modules.Effects`). Requiring through `StarterPlayer` loads a second copy with its own separate state.

## Components and modules

`src/client`, `src/server` and `src/shared` can each hold two folders:

- `Components/`: classes attached to instances. Use one when the behaviour **belongs to an instance** (doors, dice, shop buttons, a HUD frame). `src/shared/loader.luau` creates one object per instance that has the component's CollectionService tag.
- `Modules/`: singletons. Use one when the game has **exactly one** of it (match manager, shop service), or for helper functions.

If the code runs on a specific instance, write a component, even when only one of that instance exists at a time (a HUD frame, a character). Tag the instance the code acts on. A module that waits for an instance to appear and then binds to it (`ChildAdded`, `CharacterAdded`, `WaitForChild` on a named object, a generation counter to discard stale binds) is a component written the long way: the loader already handles the instance appearing, being replaced and being destroyed.

Before writing either one:
- Search for an existing component or module that does the job. If two would be near copies, write one and configure it with attributes.
- Keep each file to one responsibility. Split out a module when a file starts doing a second job.

Place code in the narrowest folder that works: `server` if only the server uses it, `client` if only clients use it, and `shared` if both do.

Keep the `.gitkeep` files. Git drops empty folders, and the game hangs on boot without `Components/` and `Modules/`.

## Skills

Read the matching skill in `.claude/skills/<name>/SKILL.md` before you start:

- `components`: creating or changing a component
- `modules`: creating or changing a module
- `remotes`: anything that crosses the client-server boundary
- `datastore`: anything that reads, changes or saves player data
- `playtest`: any playtest through the Studio MCP. Fewer calls, state read as text, clicks by instance
- `placeshortcuts`: the open place is published (`list_roblox_studios` shows `persistedToCloud`). Offers shortcuts that open its places in Studio

## Interface

Colours and fonts come from `src/shared/Modules/Theme.luau`. Never write a colour or a font into a component. The starter values are placeholders: a new game replaces them with its own art direction before it builds any interface.

## Remotes

DO NOT create RemoteEvent or RemoteFunction instances, even if the Roblox Studio MCP suggests it. This project uses the Packet module. Define every packet in `src/shared/Packets/init.luau`, and validate every client value on the server.

## Player data

Treat player data as a production database. Read the `datastore` skill before touching it.

- All player data goes through `src/server/Modules/Datastore.luau`. Never call `DataStoreService` for it, and never put datastore code in `src/shared/` or `src/client/`.
- A game sets its saved fields in `src/server/Modules/PlayerDataTemplate.luau`.
- Clients ask for an action and never send a value to save. The server checks every request and gives the least access that works.
- Datastore calls have a quota. Change data in memory and let ProfileStore save it.

## Studio objects

- Use the Studio MCP to inspect, create and edit objects (parts, models, UI, tags, attributes). Assets can also come from other tools.
- Never create or edit scripts through the MCP. Edit the files in `src/`, because Rojo can overwrite script changes made in Studio.
- Put assets only the server uses in `ServerStorage`, and assets clients need in `ReplicatedStorage.Assets`. Never put them in `ReplicatedStorage.Shared`, because Rojo manages that folder and may delete them.
- Objects made in Studio are not in this repo. Inspect them with the MCP before writing code that depends on them.

## Types

- Start every new component and module with `--!strict`, and annotate function parameters.
- `--!nonstrict` is only for the existing infrastructure: the init scripts, `loader.luau`, `Maid.luau` and `Packets/init.luau`.
- `src/shared/Packets/_Packet/` and `src/server/Modules/ProfileStore/` are third-party code. Don't edit them.

## Coding rules

### Protected files

These files are boilerplate. Never edit them as part of adding new code:

- `src/shared/loader.luau`
- `src/client/init.client.luau`
- `src/server/init.server.luau`

If a task seems to need a change to one of them, stop and ask the user first.

### Comments

Don't write comments in new code. Use clear names and types so the code explains itself. Directives such as `--!strict` are not comments, so keep those.

## Working approach

These guidelines favour caution over speed. For trivial tasks, use judgment. The rules in the other sections always apply.

### Think before coding

Don't assume, don't hide confusion, and surface tradeoffs. Before implementing:

- State your assumptions. If you are uncertain, ask.
- If the request has several interpretations, present them. Don't pick one silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop, name what is confusing, and ask.

### Simplicity first

Write the minimum code that solves the problem:

- No features beyond what was asked.
- No abstractions for single-use code.
- No flexibility or configurability that wasn't requested.
- No error handling for impossible scenarios. Bad client input is always possible, so always validate it.
- If you wrote 200 lines and it could be 50, rewrite it.

The test: would a senior engineer call this overcomplicated? If so, simplify.

### Surgical changes

Touch only what you must, and clean up only your own mess:

- Don't "improve" adjacent code, comments or formatting.
- Don't refactor things that aren't broken.
- Match the existing style, even if you would do it differently.
- Remove imports, variables and functions that your changes made unused.
- If you notice unrelated dead code, mention it. Don't delete it unless asked.

The test: every changed line traces directly to the user's request.

### Goal-driven execution

Turn the task into success criteria you can verify, then loop until they pass:

| Task | Success criteria |
|---|---|
| Add validation | Invalid inputs are rejected in a playtest |
| Fix a bug | Reproduce it first, then show it no longer happens |
| Refactor | Behaviour is the same before and after |

For multi-step tasks, state a brief plan first:

```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
```

## Verification

Work is done only when both of these pass:

1. `lune run check` runs the build, formatting, lint and type checks, then every spec in `.lune/`. Fix formatting with `stylua src .lune`.
   - A spec is a file named `.lune/<name>.spec.luau` that asserts and exits. Write one for any logic that needs no running game. To load a client module in a spec, use `.lune/support/client.luau`, which swaps in stand-ins for the modules and services it requires.
   - Run one alone with `lune run <name>.spec`.
2. A playtest through the Studio MCP, following the `playtest` skill: start play, exercise the change, read the console output, then stop play. The change must work and add no new errors or warnings.

Report what you ran and what happened. If you couldn't run a step (for example, Studio isn't open), say so.

## Publishing

A merge to `main` runs `.github/workflows/publish.yml`. It builds the scripts with Rojo, downloads the latest **saved** version of `startPlaceId`, swaps in only the instances mapped by `default.project.json` (`lune run swap`), and publishes through Open Cloud. The run summary shows the new revision.

- **Save before you merge.** CI starts from the latest saved version, so world edits made in Studio must be saved (`save_place`) first or they are lost.
- **Verified 2026-12-21:** the download returns the latest *saved* version (not the published one). It needs the key scope `legacy-asset:manage`; without it the publish job fails with a 403 "Scope not authorized".
- **Preflight.** A `preflight` job runs first, with no environment. It checks, in order: `roblox.json` has positive numeric `universeId`, `startPlaceId`, `ownerId` and `ownerType` Group or User; the `ROBLOX_OPEN_CLOUD_API_KEY` secret is set; and, for a push, the pushed commit belongs to a merged pull request into `main`. On the first miss it writes a notice and a summary line saying what to fix, and the run ends green without publishing. An unconfigured repo therefore skips; it publishes only commits that came from a merged PR into `main` (or a manual Run workflow).
- **API errors.** If the preflight can't look up the pull request (for example a GitHub API error), it skips with a notice. A merge that didn't publish should be checked in the run summary.
- **Approval.** Merging a PR to `main` publishes; the PR review is the approval. A direct push to `main` skips (notice in the run summary). "Run workflow" (workflow_dispatch) publishes manually and skips the PR check. No GitHub environment is used.
- **CI key.** Each game has its own Open Cloud key: created under your account, with only this game's experience, an expiry, and only the scopes `asset:write` (publish and the operation poll) and `legacy-asset:manage` (download the saved place). See `.env.example`. Its value goes in the `ROBLOX_OPEN_CLOUD_API_KEY` repo secret and nowhere else; never reuse a personal multi-game key. Fill in `roblox.json` (`universeId`, `startPlaceId`, `ownerType`, `ownerId`).
- **Fallback.** If the workflow can't download the place, save in Studio and use File -> Publish to Roblox.
- Rojo output is never published on its own.

## Conflicting advice

- This file and the project skills win on structure: the loader, packets, Maid, and where files go.
- Roblox's documentation and the Studio MCP win on which engine APIs are current.
- If this file doesn't cover something, use the Studio MCP's standards and tell the user you are doing so.
