---
name: modules
description: "When a module that is not attached to an instance is needed."
---

# Modules

The general structure of a module is the following:

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SKILL = {}

function SKILL:Start()

end

return SKILL
```

"SKILL" can be renamed to an appropriate name for the module. These methods are the bare minimum needed for the Module to work as expected, more methods can be added as needed.