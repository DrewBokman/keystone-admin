--!strict
--[[
	Values that tell others when they change.

		local count = State.value(1)
		local label = State.computed(scope, { count }, function(n)
			return `{n} players`
		end)
		scope:Add(label:observe(print))    -- prints now, and after every change
		count:set(2)

	Replace tables instead of changing them, or nobody is told.

	When something is set, everything computed from it is brought up to date first, each once,
	and only then are observers told. They never see half of a change.
]]

export type State<T> = {
	get: (self: any) -> T,
	--- Does nothing if the value is the same.
	set: (self: any, value: T) -> (),
	--- Calls back after every change. Returns a function that stops it.
	onChange: (self: any, callback: (value: T) -> ()) -> () -> (),
	--- Like onChange, but also calls back right away.
	observe: (self: any, callback: (value: T) -> ()) -> () -> (),
}

--- What options that can change over time accept.
export type Can<T> = T | State<T>

type Scope = { Add: (self: any, item: any) -> any }

type Observer = {
	Callback: (value: any) -> (),
	--- The value it was last told.
	Seen: any,
	Active: boolean,
}

type Node = {
	Value: any,
	Observers: { Observer },
	--- How many loops are going through Observers, which mustn't be shortened meanwhile.
	Reading: number,
	Stopped: number,
	--- States computed from this one.
	Dependents: { [Node]: boolean },
	--- Steps from a plain value. Lower ones are computed first.
	Level: number,
	Compute: (() -> any)?,
	--- It changed during a batch, and its observers will be told at the end.
	Waiting: boolean,
}

local methods = {}
local metatable = { __index = methods }

local State = {}

--- Above 0 while State.batch runs.
local batches = 0
--- Changed during a batch, in order.
local waiting: { Node } = {}

local function create(value: any): Node
	return setmetatable({
		Value = value,
		Observers = {},
		Reading = 0,
		Stopped = 0,
		Dependents = {},
		Level = 0,
		Compute = nil,
		Waiting = false,
	}, metatable) :: any
end

--- Recomputes whatever depends on a node, level by level. Returns the ones that changed.
local function settle(source: Node): { Node }
	local changed = { source }
	if next(source.Dependents) == nil then
		return changed
	end
	local levels: { [number]: { [Node]: boolean } } = {}
	local deepest = 0
	local function mark(node: Node)
		for dependent in node.Dependents do
			local level = dependent.Level
			levels[level] = levels[level] or {}
			levels[level][dependent] = true
			deepest = math.max(deepest, level)
		end
	end
	mark(source)
	local level = 1
	while level <= deepest do
		for node in levels[level] or {} do
			local value = (node.Compute :: () -> any)()
			if value ~= node.Value then
				node.Value = value
				table.insert(changed, node)
				mark(node)
			end
		end
		level += 1
	end
	return changed
end

--- Forgets observers that stopped, once there are enough of them to be worth it.
local function tidy(node: Node)
	if node.Reading > 0 or node.Stopped < 8 or node.Stopped * 2 < #node.Observers then
		return
	end
	local kept = {}
	for _, observer in node.Observers do
		if observer.Active then
			table.insert(kept, observer)
		end
	end
	node.Observers, node.Stopped = kept, 0
end

local function notify(node: Node)
	node.Reading += 1
	local observers = node.Observers
	for index = 1, #observers do
		local observer = observers[index]
		local value = node.Value
		-- An earlier observer may have set another value, which has then been told already.
		if observer.Active and observer.Seen ~= value then
			observer.Seen = value
			local ok, problem = pcall(observer.Callback, value)
			if not ok then
				task.spawn(error, problem, 0)
			end
		end
	end
	node.Reading -= 1
	tidy(node)
end

function State.value<T>(initial: T): State<T>
	return create(initial) :: any
end

--- A state worked out from others. It follows them until the scope is destroyed. Compute gets
--- their values in order and must not have side effects.
function State.computed<T>(scope: Scope, dependencies: { any }, compute: (...any) -> T): State<T>
	local count = #dependencies
	local function run(): any
		local values = table.create(count)
		for index = 1, count do
			values[index] = dependencies[index].Value
		end
		return compute(table.unpack(values, 1, count))
	end
	local node = create(run())
	node.Compute = run
	for _, dependency in dependencies do
		node.Level = math.max(node.Level, dependency.Level + 1)
		dependency.Dependents[node] = true
	end
	scope:Add(function()
		for _, dependency in dependencies do
			dependency.Dependents[node] = nil
		end
	end)
	return node :: any
end

function State.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == metatable
end

--- The value of a state, or the value itself.
function State.read<T>(value: Can<T>): T
	return if State.is(value) then (value :: any).Value else value :: any
end

--- The state itself, or one that always holds the given value.
function State.from<T>(value: Can<T>): State<T>
	return if State.is(value) then value :: any else State.value(value) :: any
end

--- Sets many states and tells observers once at the end. The function must not yield.
function State.batch(run: () -> ())
	batches += 1
	local ok, problem = pcall(run)
	batches -= 1
	if batches == 0 then
		local nodes = waiting
		waiting = {}
		for _, node in nodes do
			node.Waiting = false
			notify(node)
		end
	end
	if not ok then
		error(problem, 0)
	end
end

function methods.get(self: Node): any
	return self.Value
end

function methods.set(self: Node, value: any)
	if self.Value == value then
		return
	end
	self.Value = value
	for _, node in settle(self) do
		if batches == 0 then
			notify(node)
		elseif not node.Waiting then
			node.Waiting = true
			table.insert(waiting, node)
		end
	end
end

function methods.onChange(self: Node, callback: (value: any) -> ()): () -> ()
	local observer: Observer = { Callback = callback, Seen = self.Value, Active = true }
	table.insert(self.Observers, observer)
	return function()
		if observer.Active then
			observer.Active = false
			self.Stopped += 1
			tidy(self)
		end
	end
end

function methods.observe(self: Node, callback: (value: any) -> ()): () -> ()
	local stop = methods.onChange(self, callback)
	callback(self.Value)
	return stop
end

return State
