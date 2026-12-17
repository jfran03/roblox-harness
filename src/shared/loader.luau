--!nonstrict
local CollectionService = game:GetService("CollectionService")

-- fake constants
local TIMEOUT = 8
local DEBUG_PRINT = false
local DEBUG_WARN = true
local INJECT_FUNCTION = function(_component_instance) end

-- Every component has its own fields, so the loader treats instances as `any`.
-- Annotate the result where you use it: `local door = loader.get_component(root, "Door") :: Door.Door?`
export type ComponentInstance = any

export type ComponentClass = {
	Name: string, -- The name of the component (must be unique, lookups ignore case)
	Tag: string, -- The tag that collection service should bind to
	Ancestor: Instance?, -- Only instances under this get a component (defaults to game)

	new: (root: any) -> ComponentInstance, -- constructor, ran synchronously, self.Maid does not exist yet
	Start: ((self: any) -> ())?, -- ran in its own thread after .new, self.Maid exists
	Destroy: (self: any) -> (), -- ran when the instance loses the tag or is destroyed

	__Instances: { [Instance]: ComponentInstance }?, -- filled in by the loader
}

local component_name_to_class_module: { [string]: ComponentClass } = {}

local function instances_of(class: ComponentClass): { [Instance]: ComponentInstance }
	local instances = class.__Instances
	assert(instances, "Component " .. class.Name .. " was not registered with create_component")
	return instances
end

local function wait_for_class(component_name: string)
	local class = component_name_to_class_module[component_name:lower()]

	local start = os.clock()
	while class == nil do
		class = component_name_to_class_module[component_name:lower()]

		if os.clock() - start > TIMEOUT then
			error(
				"POTENTIAL INFINITE TIMEOUT FOR COMPONENT "
					.. component_name
					.. "! Did you pass the wrong component name?"
			)
		end
		task.wait()
	end

	return class
end

local function _get_component(instance: Instance, component_name: string)
	if instance == nil then
		error("instance is nil")
	end
	local class = component_name_to_class_module[component_name:lower()]
	if class == nil then
		if DEBUG_PRINT then
			print("waiting for class " .. component_name)
		end
		class = wait_for_class(component_name)
		if DEBUG_PRINT then
			print("got " .. component_name)
		end
	end
	assert(class, "No component class named " .. component_name)

	local component_instance = instances_of(class)[instance]
	-- assert(component_instance, "No component instance for instance "..instance.Name.." on class "..component_name)

	return component_instance
end

local function has_component(instance: Instance, component_name: string)
	if instance == nil then
		error("instance is nil")
	end
	local class = component_name_to_class_module[component_name:lower()]
	if class == nil then
		return false
	end

	local component_instance = instances_of(class)[instance]

	return component_instance ~= nil
end

local function await_component(instance: Instance, component_name: string)
	local component_instance = _get_component(instance, component_name)

	if component_instance == nil then
		local start = os.clock()

		while component_instance == nil do
			component_instance = _get_component(instance, component_name)
			if os.clock() > (start + TIMEOUT) then
				if DEBUG_WARN then
					warn(
						"POTENTIAL INFINITE TIMEOUT ON INSTANCE "
							.. instance.Name
							.. " FOR COMPONENT "
							.. component_name
					)
				end
				return nil
			end
			task.wait()
		end

		return component_instance
	else
		return component_instance
	end
end

-- Returns nil if Start has not finished within TIMEOUT (it errored, or is still yielding).
local function await_start(component_instance: ComponentInstance): ComponentInstance?
	local start = os.clock()
	while component_instance.__Initialized ~= true do
		if os.clock() - start > TIMEOUT then
			if DEBUG_WARN then
				warn(
					"COMPONENT " .. component_instance.Name .. " DID NOT FINISH START WITHIN " .. TIMEOUT .. " SECONDS"
				)
			end
			return nil
		end
		task.wait()
	end

	return component_instance
end

local function create(instance: Instance, component: ComponentClass)
	-- The same instance can arrive from both GetTagged and the added signal
	local instances = instances_of(component)
	if instances[instance] ~= nil then
		return
	end

	if DEBUG_PRINT then
		print("Registering " .. component.Name .. " on " .. instance.Name)
	end
	local component_instance = component.new(instance) -- .new is ran synchronously
	instances[instance] = component_instance

	INJECT_FUNCTION(component_instance)

	if DEBUG_PRINT then
		print("starting " .. component_instance.Name .. " on " .. instance.Name)
	end
	task.spawn(function()
		component_instance.__Initialized = false
		component_instance:Start()
		component_instance.__Initialized = true
	end)
end

local function destroy(instance: Instance, component: ComponentClass) -- destruction method wrapper
	local component_instance = _get_component(instance, component.Name)
	if component_instance then
		component_instance:Destroy()
		instances_of(component)[instance] = nil
	end
end

-- Takes `any` because strict mode rejects a correctly typed class here; the asserts check the shape instead
local function create_component(class: any)
	local component: ComponentClass = class
	assert(component.Tag ~= nil, "Missing Tag property")
	assert(component.Name ~= nil, "Missing Name property on component with tag " .. component.Tag)
	assert(component.new ~= nil, "Missing constructor on " .. component.Name)
	assert(component.Destroy ~= nil, "Missing destructor function on " .. component.Name)
	if component.Start == nil then
		component.Start = function() end
	end
	if DEBUG_PRINT then
		print("called create_component with " .. component.Name .. " and tag " .. component.Tag)
	end

	debug.setmemorycategory("create_component")

	local ancestor = component.Ancestor
	if ancestor == nil then
		ancestor = game
	end

	component_name_to_class_module[component.Name:lower()] = component
	component.__Instances = {}

	CollectionService:GetInstanceAddedSignal(component.Tag):Connect(function(instance)
		if DEBUG_PRINT then
			print("instance added " .. component.Tag, instance)
		end
		if ancestor:IsAncestorOf(instance) then
			create(instance, component)
		else
			if DEBUG_WARN then
				warn(
					string.format(
						"Instance %s is not under the passed ancestor %s by component %s",
						instance.Name,
						ancestor.Name,
						component.Name
					)
				)
			end
		end
	end)

	CollectionService:GetInstanceRemovedSignal(component.Tag):Connect(function(instance)
		destroy(instance, component)
	end)

	-- Scan after connecting so nothing tagged in between is missed; create() ignores duplicates
	for _, thing in ipairs(CollectionService:GetTagged(component.Tag)) do
		if DEBUG_PRINT then
			print("getTagged " .. component.Tag, thing)
		end
		if ancestor:IsAncestorOf(thing) then
			create(thing, component)
		end
	end

	debug.resetmemorycategory()
end

local function set_debug(print_: boolean, warn_: boolean)
	DEBUG_PRINT = print_
	DEBUG_WARN = warn_
end

local function set_timeout(timeout: number)
	TIMEOUT = timeout
end

local function set_inject_function(inject_function: (ComponentInstance) -> ())
	INJECT_FUNCTION = inject_function
end

return {
	create_component = create_component,
	await_component = await_component,
	get_component = await_component,
	debug = set_debug,
	await_start = await_start,
	set_timeout = set_timeout,
	has_component = has_component,
	set_inject_function = set_inject_function,
}
