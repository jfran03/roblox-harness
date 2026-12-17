---
name: components
description: "When a class that is attached to an instance is needed."
---

# Components

The general structure of a component is the following:

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local loader = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("loader"))

local CLASS = {}
CLASS.__index = CLASS
CLASS.Name = "CLASS"
CLASS.Tag = "CLASS"
CLASS.Ancestor = game --change this

function CLASS.new(root : any)
    return setmetatable({
      Root = root
    }, CLASS)
end

function CLASS:Start()

end

function CLASS:Destroy()

end

loader.create_component(CLASS)

return CLASS
```

"CLASS" can be renamed to an appropriate name for the component. These methods are the bare minimum needed for the Component to work as expected, more methods can be added as needed. The "loader" module will handle the creation of the component when an instance with the appropriate tag is added to the game.