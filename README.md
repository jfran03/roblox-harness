# AI-Native Roblox Harness

This is the folder structure I use when making Roblox games, the biggest change is that I'm incorporating AI-native properties (MCP, skills, md files) so I can have some LLM code isntead of me :>

The initial state is still mostly Rojo, but I want to definitely change that. My intention is to structure my games such that it utilizes a monolith structure so I don't repeat and boilerplate code + maybe the modules in ReplicatedStorage, but the devils in the details.

`roblox.json` holds the game's state (`INDEV` or `LIVE`), the Roblox IDs of its live and dev games, and when servers restart after a publish. Fill in the live IDs before the first publish; see "Publishing" in `AGENTS.md`.
