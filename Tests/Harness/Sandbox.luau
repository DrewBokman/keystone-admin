--!nocheck
--[[
	Runs script sources: the global environment of a side, `require`, and compiling.
]]
local luau = require("@lune/luau")

local Context = require("./Context")
local Datatypes = require("./Datatypes")
local Instances = require("./Instances")
local Scheduler = require("./Scheduler")

local throw = Context.throw

local Sandbox = {}

local HARNESS = debug.info(1, "s"):gsub("[^/]+$", "")

--- debug.info as in Roblox, where everything that the harness stands in for is written in C.
local function debugInfo(target, options, ...)
	if type(target) == "number" then
		return debug.info(target + 1, options)
	end
	target = Instances.hookOf(Context.side, target) or target
	if type(target) ~= "function" or not debug.info(target, "s"):find(HARNESS, 1, true) then
		return debug.info(target, options, ...)
	end
	local values = { s = "[C]", l = -1, n = debug.info(target, "n"), f = target }
	local results = {}
	for option in options:gmatch(".") do
		if option == "a" then
			table.insert(results, 0)
			table.insert(results, true)
		else
			table.insert(results, values[option])
		end
	end
	return table.unpack(results)
end

local bytecode = {}

local function compile(source)
	local compiled = bytecode[source.path]
	if not compiled then
		-- KeyCode.Unknown was renamed to None. Roblox still knows the old name, and Lune does not.
		local text = source.text:gsub("KeyCode%.Unknown%f[%W]", "KeyCode.None")
		compiled = luau.compile(text, {
			optimizationLevel = 1,
			debugLevel = 2,
		})
		bytecode[source.path] = compiled
	end
	return compiled
end

local function normalizeError(ok, ...)
	if not ok and typeof((...)) == "error" then
		-- Errors from Lune itself are objects with a stack trace; scripts expect a string.
		return false, tostring((...)):match("^[^\n]*")
	end
	return ok, ...
end

local coroutineLibrary = table.clone(coroutine)
coroutineLibrary.create = function(callback)
	if type(callback) ~= "function" then
		throw(`invalid argument #1 to 'create' (function expected, got {type(callback)})`)
	end
	return Scheduler.createThread(callback)
end
coroutineLibrary.resume = function(thread, ...)
	local results = table.pack(coroutine.resume(thread, ...))
	if not results[1] and Scheduler.failures[thread] then
		return false, Scheduler.failures[thread].value
	end
	return table.unpack(results, 1, results.n)
end
coroutineLibrary.wrap = function(callback)
	local thread = coroutineLibrary.create(callback)
	return function(...)
		local results = table.pack(coroutineLibrary.resume(thread, ...))
		if not results[1] then
			error(results[2], 0)
		end
		return table.unpack(results, 2, results.n)
	end
end
table.freeze(coroutineLibrary)

--- Refuses engine values, which are tables only behind the scenes.
local function tablesOnly(name, builtin)
	return function(value, ...)
		if type(value) == "table" and getmetatable(value) and Datatypes.type(value) ~= "table" then
			throw(`invalid argument #1 to '{name}' (table expected, got {Datatypes.typeof(value)})`)
		end
		return builtin(value, ...)
	end
end
local libraryPairs, libraryIpairs = tablesOnly("pairs", pairs), tablesOnly("ipairs", ipairs)
local libraryNext = tablesOnly("next", next)

--- tostring as in Roblox, where enums do not carry the prefix that Lune gives them.
local function toString(...)
	local text = tostring(...)
	return if typeof((...)) == "Enum" then (text:gsub("^Enum%.", "")) else text
end

local function display(...)
	local values = table.pack(...)
	for index = 1, values.n do
		values[index] = toString(values[index])
	end
	return table.concat(values, " ")
end

--- Builds the globals that do not depend on the script.
local function baseGlobals(world, side)
	local scheduler = world.scheduler
	local function sideNow()
		return side or Context.side
	end

	local function clock()
		return scheduler.now
	end
	local function unix()
		return world.epoch + scheduler.now
	end

	local task = table.freeze({
		spawn = function(callback, ...)
			return scheduler:spawn(sideNow(), callback, ...)
		end,
		defer = function(callback, ...)
			return scheduler:defer(sideNow(), callback, nil, nil, ...)
		end,
		delay = function(seconds, callback, ...)
			if type(seconds) ~= "number" then
				throw(`invalid argument #1 to 'delay' (number expected, got {Datatypes.typeof(seconds)})`)
			end
			return scheduler:delay(sideNow(), seconds, callback, ...)
		end,
		wait = function(seconds)
			if seconds ~= nil and type(seconds) ~= "number" then
				throw(`invalid argument #1 to 'wait' (number expected, got {Datatypes.typeof(seconds)})`)
			end
			return scheduler:wait(seconds)
		end,
		cancel = function(thread)
			return scheduler:cancel(thread)
		end,
		synchronize = function() end,
		desynchronize = function() end,
	})

	local globals = {
		assert = assert,
		error = error,
		getmetatable = Datatypes.getmetatable,
		ipairs = libraryIpairs,
		next = libraryNext,
		pairs = libraryPairs,
		rawequal = rawequal,
		rawget = rawget,
		rawlen = rawlen,
		rawset = rawset,
		select = select,
		setmetatable = setmetatable,
		tonumber = tonumber,
		tostring = toString,
		unpack = table.unpack,
		newproxy = newproxy,
		typeof = Datatypes.typeof,
		type = Datatypes.type,
		pcall = function(callback, ...)
			return normalizeError(pcall(callback, ...))
		end,
		xpcall = function(callback, handler, ...)
			return xpcall(callback, function(problem)
				local _, value = normalizeError(false, problem)
				return handler(value)
			end, ...)
		end,
		gcinfo = gcinfo,
		collectgarbage = function(option)
			if option ~= "count" then
				throw("collectgarbage must be called with 'count'; use gcinfo() instead")
			end
			return gcinfo()
		end,
		loadstring = function()
			throw("loadstring() is not available")
		end,
		-- Levels of the stack give the globals of the side, without `script`.
		getfenv = function(target)
			return if type(target) == "function" then getfenv(target) else Sandbox.globals(world, sideNow())
		end,
		setfenv = function(target, environment)
			if type(target) ~= "function" then
				throw("Harness: setfenv is only implemented for functions")
			end
			return setfenv(target, environment)
		end,
		print = function(...)
			world:record("print", display(...), sideNow())
		end,
		warn = function(...)
			world:report("warn", display(...), Context.traceback(), sideNow())
		end,

		bit32 = bit32,
		buffer = buffer,
		coroutine = coroutineLibrary,
		math = math,
		string = string,
		table = table,
		utf8 = utf8,
		vector = vector,
		debug = table.freeze({
			traceback = function(first, second, third)
				if type(first) == "thread" then
					return debug.traceback(first, second, third)
				end
				return (if first then `{first}\n` else "") .. Context.traceback()
			end,
			info = debugInfo,
			profilebegin = function() end,
			profileend = function() end,
			setmemorycategory = function()
				return ""
			end,
			resetmemorycategory = function() end,
			getmemorycategory = function()
				return ""
			end,
		}),
		os = table.freeze({
			clock = clock,
			time = function(date)
				return if date then os.time(date) else math.floor(unix())
			end,
			date = function(format, time)
				-- Local time is UTC here.
				format = format or "%c"
				return os.date(
					if format:sub(1, 1) == "!" then format else "!" .. format,
					time or math.floor(unix())
				)
			end,
			difftime = function(a, b)
				return a - (b or 0)
			end,
		}),
		task = task,

		time = clock,
		elapsedTime = clock,
		tick = unix,
		wait = function(seconds)
			return scheduler:wait(math.max(seconds or 0, 1 / 30)), scheduler.now
		end,
		spawn = function(callback)
			scheduler:delay(sideNow(), 0, callback)
		end,
		delay = function(seconds, callback)
			scheduler:delay(sideNow(), seconds, callback)
		end,
		version = function()
			return "0.700.0.7000000"
		end,
		settings = function()
			throw("The current thread cannot access 'settings' (lacking capability Plugin)")
		end,
		UserSettings = function()
			return world:service("UserSettings", true)
		end,

		game = world.game,
		workspace = world:service("Workspace"),
		shared = {},
		_G = {},
		_VERSION = "Luau",

		Instance = table.freeze({
			new = function(className, parent)
				return Instances.new(world, className, sideNow(), parent).proxy
			end,
			fromExisting = function(instance)
				local record = Instances.record(instance)
				if not record then
					throw("invalid argument #1 to 'fromExisting' (Instance expected)")
				end
				local copy = Instances.clone(record, sideNow())
				for _, child in table.clone(copy.children) do
					Instances.destroy(child)
				end
				return copy.proxy
			end,
		}),
		DateTime = table.freeze(Datatypes.newDateTime(unix)),
		SharedTable = setmetatable({}, {
			__index = function()
				Instances.unsupported(world, "SharedTable")
			end,
		}),
		Secret = nil,
	}
	globals.game = world.game
	for _, name in
		{
			"Axes",
			"BrickColor",
			"CFrame",
			"Color3",
			"ColorSequence",
			"ColorSequenceKeypoint",
			"Content",
			"Faces",
			"FloatCurveKey",
			"Font",
			"NumberRange",
			"NumberSequence",
			"NumberSequenceKeypoint",
			"OverlapParams",
			"Path2DControlPoint",
			"PathWaypoint",
			"PhysicalProperties",
			"Random",
			"Ray",
			"RaycastParams",
			"Rect",
			"Region3",
			"SecurityCapabilities",
			"TweenInfo",
			"UDim",
			"UDim2",
			"Vector2",
			"Vector2int16",
			"Vector3",
			"Vector3int16",
		}
	do
		globals[name] = Datatypes[name]
	end
	globals.Enum = Datatypes.ScriptEnum
	return globals
end

--- The globals of a side, shared by its scripts apart from `script` and `require`.
function Sandbox.globals(world, side)
	if not side.globals then
		side.globals = baseGlobals(world, side)
		side.globals.require = function(target)
			return Sandbox.require(side, target)
		end
	end
	return side.globals
end

--- What one VM of a side has for itself: its module cache, `shared` and `_G`.
local function vmOf(side, vm)
	local state = side.modules[vm]
	if not state then
		local globals = Sandbox.globals(side.world, side)
		state = {
			cache = {},
			shared = if vm == "main" then globals.shared else {},
			_G = if vm == "main" then globals._G else {},
		}
		side.modules[vm] = state
	end
	return state
end

local function load(side, record, vm)
	local environment = table.clone(Sandbox.globals(record.world, side))
	local own = vmOf(side, vm)
	environment.shared, environment._G = own.shared, own._G
	environment.script = record.proxy
	environment.require = function(target)
		return Sandbox.require(side, target, record, vm)
	end
	side.scripts[Instances.fullName(record)] = record
	return luau.load(compile(record.source), {
		debugName = "=" .. Instances.fullName(record),
		environment = environment,
		injectGlobals = false,
		codegenEnabled = false,
	})
end

--- Compiles source text that belongs to no script instance.
function Sandbox.load(world, side, text)
	text = text:gsub("KeyCode%.Unknown%f[%W]", "KeyCode.None")
	return luau.load(luau.compile(text, { optimizationLevel = 1, debugLevel = 2 }), {
		debugName = "=execute",
		environment = Sandbox.globals(world, side),
		injectGlobals = false,
		codegenEnabled = false,
	})
end

--- What a module called .config says about aliases, by its record.
local configs = setmetatable({}, { __mode = "k" })

local function readAliases(record)
	if not configs[record] then
		if not record.source then
			throw(`Harness: {Instances.fullName(record)} has no source`)
		end
		local config = luau.load(record.source.text, { debugName = "=.config", environment = {} })()
		local aliases = {}
		for name, value in config.luau and config.luau.aliases or {} do
			local lower = name:lower()
			if lower == "self" or lower == "std" or lower:find("^rbx%-") or lower:find("^roblox%-") then
				throw(`.config: the alias "{name}" is reserved`)
			elseif value:sub(1, 2) ~= "./" and value:sub(1, 3) ~= "../" then
				throw(`Harness: the alias "{name}" leads to "{value}", which isn't known to work`)
			end
			aliases[lower] = value
		end
		configs[record] = aliases
	end
	return configs[record]
end

--- Where the alias of a path leads from: the instance that .config is in, and the path from there. Only the nearest
--- .config on the way up from the script counts, and there has to be one: nothing is waited for, as in Roblox.
local function resolveAlias(side, path, from)
	local alias = path:match("^@([^/]*)")
	local current = from.parent
	while current do
		local config = Context.with(side, Instances.childNamed, current, ".config")
		if config and config.class.name == "ModuleScript" then
			local value = readAliases(config)[alias:lower()]
			if not value then
				break
			end
			return current, value .. path:sub(#alias + 2)
		end
		current = current.parent
	end
	return throw(`error requiring module "{path}": @{alias} is not a valid alias`)
end

--- Finds a module by a string path such as "./Sibling", "../Shared/Types", "@self/Child" or "@Client/Theme".
local function resolvePath(side, path, from)
	local current
	local rest = path:gsub("^@%w+", "")
	if path:match("^@self%f[/\0]") then
		current = from
	elseif path:match("^@game%f[/\0]") then
		current = Instances.record(from.world.game)
	elseif path:sub(1, 1) == "@" then
		current, rest = resolveAlias(side, path, from)
	elseif path:sub(1, 2) == "./" or path:sub(1, 3) == "../" then
		current = from.parent
	else
		throw(`require path must start with a valid prefix: ./, ../, or @`)
	end
	for _, part in rest:split("/") do
		if part == "" or part == "." then
			continue
		elseif part == ".." then
			current = current.parent
		else
			current = Context.with(side, Instances.childNamed, current, part)
		end
		if not current then
			throw(`could not resolve require path "{path}"`)
		end
	end
	return current
end

--- require(), with one module cache per VM: a module that is used inside and outside of an Actor runs twice.
function Sandbox.require(side, target, from, vm)
	local record
	if type(target) == "string" and from then
		record = resolvePath(side, target, from)
	elseif type(target) == "number" then
		throw(`Harness: require({target}) by asset id not implemented`)
	else
		record = Instances.record(target)
	end
	if not record or record.class.name ~= "ModuleScript" then
		throw("Attempted to call require with invalid argument(s).")
	end

	local world = record.world
	vm = vm or "main"
	local cache = vmOf(side, vm).cache
	local entry = cache[record]
	if not entry then
		if not record.source then
			throw(`Harness: {Instances.fullName(record)} has no source to require`)
		end
		entry = { state = "running", thread = coroutine.running() }
		cache[record] = entry
		local trace = ""
		local ok, results = xpcall(function()
			return table.pack(load(side, record, vm)())
		end, function(problem)
			trace = Context.traceback()
			return problem
		end)
		if not ok then
			entry.state = "failed"
			world:report("error", tostring(results), trace, side)
		elseif results.n ~= 1 or results[1] == nil then
			entry.state = "failed"
			world:report(
				"error",
				`{Instances.fullName(record)}: Module code did not return exactly one value`,
				"",
				side
			)
		else
			entry.state = "done"
			entry.value = results[1]
			if world.configure and record.source.isConfig then
				entry.value = world.configure(entry.value) or entry.value
			end
		end
	elseif entry.state == "running" then
		-- Either a cycle, or another thread is waiting for the module to finish yielding.
		if entry.thread == coroutine.running() then
			throw(`Requested module was required recursively: {Instances.fullName(record)}`)
		end
		world.scheduler:waitUntil("require", function()
			return entry.state ~= "running"
		end)
	end
	if entry.state == "failed" then
		throw("Requested module experienced an error while loading")
	end
	return entry.value
end

--- Starts a Script or LocalScript in its own thread.
function Sandbox.run(side, record)
	local previous = Context.script
	Context.script = record
	record.world.scheduler:spawn(side, function()
		load(side, record, Instances.actorOf(record) or "main")()
	end)
	Context.script = previous
end

return Sandbox
