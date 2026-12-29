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

GitHub publishes the game, never Studio and never Rojo on its own. A run of `.github/workflows/publish.yml` builds the scripts, downloads the latest **saved** version of a map, swaps in the instances mapped by `default.project.json` (`lune run swap`), and publishes the result. Save the map (`save_place`) before the merge that ships it. The download is the saved version, not the published one (checked 2026-12-21).

| Merged pull request | Publishes to | Map it uses |
|---|---|---|
| into `dev/<name>` | the dev game | dev |
| `dev/<name>` into `main` | the live game | dev |
| anything else into `main` | the live game | live |

Without a dev game there is only the live map, so every merge into `main` uses it. See "Without a dev game".

Merging is the approval, so agents never merge. A push that didn't come from a merged pull request publishes nothing, and neither does a change to `graphics/` alone, which starts no run at all. When something can't be checked, the run publishes nothing and says why in its first error or notice.

Until `roblox.json` and the key are filled in, every run skips with a notice and ends green. See "Setting up a new game".

### The two states

`state` in `roblox.json` is `INDEV` or `LIVE`. New games start as `INDEV`. A missing state counts as `LIVE`. Only the user decides to change it, and it changes through a pull request. See "Going LIVE".

- **INDEV:** no players to protect. Any branch may go into `main`, and the items on sale aren't checked before a publish.
- **LIVE:** only `dev/`, `fix/` and `revert-` branches of this repo may go into `main`. Before each live publish, the run checks the items on sale (see "Items on sale"). Nothing else depends on the state.

The **Branch check** on a pull request into `main` fails when its branch isn't one of those. It warns and doesn't block: merging anyway publishes to players. Point the pull request at the open `dev/` branch, or rename the branch to `fix/` if it really is urgent. The check uses the rules and state already in `main`, not the pull request's own.

### Without a dev game

A dev game is optional. While both `dev` ids are `0`, or `dev` is missing, there is only the live map. Every pull request merged into `main` publishes to the live game with that map, and **Run workflow** on `main` does the same, unless you choose the `dev` map, which stops.

- **INDEV:** work on any branch, save the live place, and merge the pull request into `main`.
- **LIVE:** collect an update on `dev/<name>`, as in "A normal feature". A merge into that branch publishes nothing: its run ends green with a "Not published" notice until the game has dev ids. Try the work in Studio instead. Merging `dev/<name>` into `main` ships the update, and a notice says that it used the live map. Urgent fixes use `fix/<name>` as usual.

Anything saved in the live place ships with the next publish, even an urgent fix. Save an update's map changes just before its release.

If only some of the `dev` ids are filled in, releases stop until the rest are.

The rest of this section, up to "When a run fails", is written for a game with a dev game. Without one, use the live place wherever it says the dev game's place, and skip the steps that try or repeat something in the dev game.

### A normal feature

1. Branch from the open `dev/<name>` branch. If there is none, start the update. First check that the dev map holds everything in the live map. Then create the branch from `main`, push it with one empty commit (`git commit --allow-empty`, because GitHub needs a commit to compare), and open its draft pull request into `main` at once. Every later merge rewrites that pull request's list of merged work.
2. Make map changes in the dev game's place and save it.
3. Open the feature's pull request into `dev/<name>`. Once the user merges it, the dev game updates.
4. Try the feature in the dev game.

Keep one `dev/` branch open at a time. They all publish to the same dev game.

A change that isn't urgent but goes straight into a LIVE `main` uses a `change/<name>` branch, so that the failing check makes it a decision.

### A release

1. Check that the dev map is saved, holds everything in the live map, and has nothing in it that must not ship. The release replaces the live map with it.
2. The user marks the `dev/<name>` pull request ready and merges it with a merge commit.
3. Read the run's summary. It names the game, the map and the new revision.
4. Check that no pull request is still open into the merged branch, then delete it.

GitHub starts no run when a merge changes no files or only `graphics/`, so a release that only changes the map may not start one. If no run appears, use **Run workflow** on `main` with the `dev` map.

### An urgent fix

1. Branch `fix/<name>` from `main` and open a pull request into `main`. If the map changes too, change and save the live place.
2. Once it is merged, the live game gets the fix with the live map. Unreleased work stays in dev.
3. Bring `main` into the open `dev/` branch through a pull request, and repeat any live map change in the dev place. Otherwise the next release loses it.

If the last release's publish was never confirmed, the fix stops too, because it could ship on the wrong map. Check the live place's version history in Roblox, then use **Run workflow** on `main`. Choose the `live` map if the release went out or was undone. Otherwise choose `dev`, which ships the release and the fix together.

### Undoing a release

1. In Roblox, restore the live place's earlier version from its version history. Do this first, because the revert publishes the live map as last saved.
2. Revert the pull request on GitHub and merge the `revert-` branch. The live game gets the old code on the restored map.
3. The dev map still holds the undone map. Restore the dev place's earlier version too and save it, or the next release ships the undone map. Its version history keeps the newer one.
4. Bring `main` into the `dev/` branch. To ship that release again, revert the revert there: merging the same branch again brings nothing back. Restore the release's map changes in the dev map first.

### When a run fails

The last error says which of these happened.

| It says | Do this |
|---|---|
| Not published | Do what the first error says. If it names no other way, rerun the failed run |
| The game WAS published, but its servers were not restarted | **Run workflow** with `restart only` |
| It is unknown whether the game was published | Look at the place's version history in Roblox. If the new version is there, **Run workflow** with `restart only`, unless that game's `restartMinutes` is `0`: then nothing more is needed, and `restart only` would fail. If not, publish again |

- **Rerun** uses the same commit and picks the map again by the same rules. It is refused once the branch has moved on. Never rerun a release that already published: it ships the dev map as it is saved now, with any unfinished work. To restart its servers, use `restart only`.
- **Run workflow** works on `main` and `dev/` branches. `action` is `publish` or `restart only`. On `main` in a game with a dev game, check the live place's version history in Roblox, then choose the `map`: `live` if every release in `main` went out or was undone, otherwise `dev`.
- **Never run the workflow on an old branch.** It uses that branch's own `publish.yml`, and an old one can publish the branch to the live game. Delete merged branches.
- In a game with a dev game, a `fix/` or other non-`dev/` merge into `main` also stops when a commit since the last publish belongs to no merged pull request, such as a direct push or part of a rebase merge. Rerun it once. If it stops again, use **Run workflow** and choose the map as above. Once that publishes, later runs work again. A `dev/` release still ships, with the dev map.
- An older commit is refused once a newer one has been sent to Roblox.
- Runs on a branch take turns. If a third merge arrives while one run is going and another waits, it replaces the waiting one. The newest run ships all the code. If it stops because a release's publish was never confirmed, use **Run workflow** and choose the map as above.
- A green run may have skipped. A push that published nothing has a "Not published" notice, for example when a key is missing. `restart only` fails instead.
- Don't publish from Studio instead. It ships whatever scripts that Studio holds, reviewed or not, and later runs don't know about it.

### Restarts

After a publish, servers on an older version close after the minutes that `restartMinutes` in `roblox.json` gives for that game: `0` means never, otherwise 1 to 240. Dev starts at `1`. Live starts at `0`, so its servers update as they empty.

The template has no code that protects what players are doing when a server closes. Write and publish that first. Servers that are already running don't have it.

To turn live restarts on:

1. Check that no live server still runs code from before that protection, because the publish in step 3 restarts servers itself. In Roblox's Creator Dashboard, open the live experience, then **Server Management**, then the place. Every server's **Place Version** must be at least the version made by the first live publish that has the protection, which the place's version history shows. If one is older, wait and look again.
2. On a `change/<name>` branch from `main`, set `restartMinutes.live` in `roblox.json` to `15`. The key needs `universe:write`.
3. Open its pull request into `main`. In a LIVE game the Branch check is expected to fail there. Look at the servers again just before the user merges it.

### Items on sale

The check is for a game that sells things. List them in `src/shared/Modules/Products.luau`, as plain data that requires nothing:

```luau
return {
	Packs = { { Name = "Example pack", ProductId = 0 } },
	Passes = { { Name = "Example pass", PassId = 0 } },
}
```

While the game is `LIVE`, a live publish stops if a listed developer product or game pass is missing from the live game or off sale. Without the file, the check skips with a notice. A file that is there but can't be read stops the run, and so does a `Products` folder.

### Telling dev from live

`src/server/Modules/Environment.luau` compares the running game's id with its `DEV_GAME_ID`. `Environment.IsDev` is true only in the dev game, so an unknown game counts as live, and so does every game while `DEV_GAME_ID` is `0`. `Environment.Debug` is also true in Studio. Clients read the `DevGame` attribute of `workspace`.

The dev game saves player data in `PlayerData_Dev`, so it never touches live data. A game adds the rest itself: put `Environment.IsDev` in the name of any other data store, and gate test commands and free test purchases on the server, never on something a client sends.

### Key

Each game has one Open Cloud key, made under your account, with an expiry. It covers that game's live and dev experiences and no other game. `.env.example` has the steps. The value goes in the GitHub repo secret `ROBLOX_OPEN_CLOUD_API_KEY` and nowhere else.

| Scope | Used to | Needed |
|---|---|---|
| `asset:write` | publish | always |
| `legacy-asset:manage` | download the saved map | always |
| `universe:write` | restart servers | when `restartMinutes` isn't `0` for a game you publish (dev starts at `1`), and for `restart only` |
| `game-pass:read`, `developer-product:read` | check the items on sale | when the game is `LIVE` and has `Products.luau` |

The key can publish to both games, so only the branch and the ids in `roblox.json` decide which one a run touches. Check those ids whenever a pull request changes them. If the key doesn't cover an experience, Roblox refuses the map download or the publish, and the run says that nothing was published and that the key may not cover it.

### Setting up a new game

1. Fill in `universeId`, `startPlaceId`, `ownerType` (`Group` or `User`) and `ownerId` in `roblox.json`. Leave `state` as `INDEV`.
2. Put the same universe and place ids in `PINNED` at the top of `.lune/environment.spec.luau`. From then on, `lune run check` fails if someone changes or swaps an id in `roblox.json` alone.
3. The user makes the key and the secret, as `.env.example` says.
4. Merge this through a pull request. The run's summary should name the live game.

### Setting up a dev game

1. The user creates a second, private experience under the same owner.
2. Save a copy of the live place into it, so that the dev map holds everything in the live map. Check this again before the first `dev/` release.
3. Put its ids in three places: `dev` in `roblox.json` (`universeId`, `startPlaceId`), `PINNED.dev` in `.lune/environment.spec.luau`, and `DEV_GAME_ID` in `src/server/Modules/Environment.luau` (the universe id). `lune run check` fails until they agree.
4. The user adds the dev experience to the game's existing key in Roblox's Creator Dashboard, with the same scopes and `universe:write`. The GitHub secret stays as it is.
5. Merge the ids into `main` first, on a `change/<name>` branch and never a `dev/` branch, so that every later branch has them. A `dev/` branch would ship the dev map with that merge. In a LIVE game the Branch check is expected to fail on this pull request. Then create a `dev/<name>` branch and merge a small pull request into it. The run's summary should name the dev game.

If the pull request that adds the ids stops, `main` holds a commit whose publish isn't known: a direct push, or an earlier `dev/` merge whose run failed or was skipped. That didn't matter while there was one map. Use **Run workflow** on `main` with the `live` map, even if the error also offers `dev`: nothing in `main` was made in the dev map yet, and the dev map may lack newer work saved in the live place. Later runs work again once that publishes.

An open `dev/` branch from before the ids needs them too. Bring `main` into it, and make sure that the dev map holds its map changes, because its release now ships the dev map.

### Going LIVE

The user decides when. Do these in order:

1. If the game has `src/shared/Modules/Products.luau`, the user adds `game-pass:read` and `developer-product:read` to the key. Every listed item must exist in the live game and be on sale. The merge in step 3 is already checked, so without these it stops and publishes nothing.
2. Ask the user whether to set up a dev game first. Without one, see "Without a dev game".
3. Set `state` to `LIVE` in `roblox.json` through a pull request into `main`. The Branch check still uses the old state, so any branch passes. Once the user merges it, it publishes like any other merge.
4. From then on, work goes through `dev/`, `fix/` and `revert-` branches. Move open pull requests that point at `main` onto the open `dev/` branch.

### Pulling this into an existing game

For a game made from an earlier version of this template. Do it on a branch, in one pull request.

1. If `roblox.json` conflicts, keep the game's own `universeId`, `startPlaceId`, `ownerType` and `ownerId`. Never take the template's zeros.
2. Add the new fields to `roblox.json`:
   - `state`: ask the user. A missing state counts as `LIVE`: only `dev/`, `fix/` and `revert-` branches may then go into `main` without a failing check, and the items on sale are checked before each live publish. For `LIVE`, do step 1 of "Going LIVE" before the merge.
   - `dev`: leave both ids at `0` until there is a dev game. A missing `dev` means the same.
   - `restartMinutes`: leave `live` at `0`. A missing value also means `0`. See "Restarts" before you change it.
3. Put the game's own ids in `PINNED` at the top of `.lune/environment.spec.luau`. `lune run check` fails until they match `roblox.json`.
4. Run `lune run check`. The first Branch check passes with a notice, because `main` has no rules yet. The merge publishes to the live game with the live map.

## Conflicting advice

- This file and the project skills win on structure: the loader, packets, Maid, and where files go.
- Roblox's documentation and the Studio MCP win on which engine APIs are current.
- If this file doesn't cover something, use the Studio MCP's standards and tell the user you are doing so.
