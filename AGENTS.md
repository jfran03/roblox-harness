
# IDE-to-Roblox coding standard

Ensure the user has these installed or connected
- Roblox Studio
- Roblox Studio MCP connected
- Rojo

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

## Folder Design Pattern

### Core Thesis
The key module this pattern uses is "loader.luau" located in src/shared/loader.luau. This module's whole purpose is to use Roblox's CollectionService to run code on objects with a specific tag on them.

### Folder Structure
When you look at the Client and Server Folders, you'll notice two sub-folders

/Components/ - Custom Luau Class Modules that run when tagged to an instance via CollectionService
/Modules/ - Modules that run once, does not need to be attached to an instance

To know how to implement these, refer to "Implementation Procedures"

## Implementation Procedures

### RemoteEvents and RemoteFunctions
DO NOT FOLLOW THE STANDARD PROCEDURE GIVEN BY ROBLOX STUDIO MCP TO CREATE REMOTEEVENTS OR REMOTEFUNCTIONS, THIS STRUCTURE DOES NOT FOLLOW THAT PATTERN

invoke "remotes," skill to learn the proper context behind creating RemoteEvents and RemoteFunctions

### Modules and Components
Components - Invoke "components" skill to learn the proper context behind creating components
Modules - Invoke "modules" skill to learn the proper context behind creating modules