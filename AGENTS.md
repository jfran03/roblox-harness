
# IDE-to-Roblox coding standard

## General infomration about Roblox Studio to IDE Coding

The connection between a Roblox Studio game and the IDE structure is done through Rojo, a tool that enables Roblox developers to use professional-grade software engineering tools.

### Roblox has a server authority pattern
- Server (unique & distinct), code in this domain can be seen by the clients
- Clients (distinct per player, but not unique), code in this domain can only be seen by the client themselves, a client has to make a request through a "RemoteEvent," or a "RemoteFunction," to the server to communicate any legitimate changes
- ReplicatedStorage, a location where assets can be placed where both the Server and Client need it (namely, RemoteEvents, RemoteFunctions, UI, BaseParts, Models)
- ServerStorage, a location where assets can be placed that the Server ONLY has access to (useful when infomration we don't want clients seeing via exploits)

### server folder | roblox studio location
- /server/ - ServerScriptService.Server
- /client/ - StarterPlayer.StarterPlayerScripts.Client
- /shared/ - ReplicatedStorage.Shared

## Implementation Procedures

### How RemoteEvents and RemoteFunctions are added
DO NOT FOLLOW THE STANDARD PROCEDURE GIVEN BY ROBLOX STUDIO MCP TO CREATE REMOTEEVENTS OR REMOTEFUNCTIONS, THIS STRUCTURE DOES NOT FOLLOW THAT PATTERN

invoke "remotes," skill to learn the proper context behind creating RemoteEvents and RemoteFunctions
