--- Functions of Roblox and Luau that somebody would put something of their own in front of, always in the same order.
--- The first ones are methods.
local METHOD_COUNT = 5
local covered: { any } = {
	container.IsA,
	container.GetAttribute,
	container.FindFirstChild,
	channel.FireServer,
	(game :: any).GetService,
	debug.info,
	pcall,
	getmetatable,
	typeof,
	task.spawn,
	string.format,
	buffer.readu32,
}

--- Adds up a bit for each function that isn't as it should be.
local function count(list: { any }, isFine: (callback: any) -> boolean): (number, boolean)
	local result = 0
	for index, callback in list do
		if not isFine(callback) then
			result += 2 ^ (index - 1)
		end
	end
	return result, result ~= 0
end

local methods = table.move(covered, 1, METHOD_COUNT, 1, {})

--- Whether something is written in C, as all of Roblox and Luau is. What a script puts in front of it usually isn't.
local function isNative(callback: any): boolean
	local source, line = info(callback, "sl")
	return source == "[C]" and line == -1
end
checks[1] = {
	Method = METHODS.Shape,
	Run = function()
		return count(covered, isNative)
	end,
	Plant = function()
		return not isNative(function(...)
			return pcall(...)
		end)
	end,
}

--- Whether a method takes something that isn't an instance without looking at what is in it. One that decides what to do
--- by the name of what it is called on has to look.
local function isBlind(callback: any): boolean
	local isTouched = false
	local bait = newproxy(true)
	local metatable: any = getmetatable(bait)
	for _, name in { "__index", "__newindex", "__namecall", "__call", "__len", "__tostring" } do
		metatable[name] = function()
			isTouched = true
			return nil
		end
	end
	pcall(callback, bait, "Size")
	return not isTouched
end
checks[2] = {
	Method = METHODS.Trap,
	Run = function()
		return count(methods, isBlind)
	end,
	Plant = function()
		return not isBlind(function(self: any, ...: any)
			return if self.Name == "Entry" then nil else container.IsA(self, ...)
		end)
	end,
}

--- One number for what all functions look like. It is the same in every Luau state of a device.
checks[6] = {
	Run = function(parameter: number): number
		local result = parameter
		for _, callback in covered do
			local source, line, arity, isVariadic = info(callback, "sla")
			local shape = #source + line + arity * 4 + (if isVariadic then 64 else 0)
			result = bit32.bxor(bit32.lrotate(result, 5), shape)
		end
		return result
	end,
}
