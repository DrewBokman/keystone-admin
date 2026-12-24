--!strict
--[[
	Owns things that have to end together: instances, connections, threads, springs and other
	scopes. Destroying a scope ends all of them, newest first.

		local scope = Scope.new()
		scope:Connect(RunService.Heartbeat, update)
		local row = scope:Child()      -- ends with its parent, or earlier
		row:Destroy()
]]

export type Scope = {
	--- Remembers something to end and returns it. Ends it at once if the scope is already
	--- destroyed. Takes a function to call, a thread, or anything with Destroy or Disconnect.
	Add: <T>(self: any, item: T) -> T,
	--- Connects to an event, or anything with a Connect method.
	Connect: (self: any, event: any, handler: (...any) -> ...any) -> any,
	--- Runs a function after some seconds, unless the scope is destroyed first. Returns a
	--- function that cancels it.
	Delay: (self: any, seconds: number, run: () -> ()) -> () -> (),
	--- A scope that is destroyed along with this one, if not earlier.
	Child: (self: any) -> Scope,
	--- Ends everything in it. The scope can be used again.
	Clear: (self: any) -> (),
	--- Ends everything in it, now and in the future.
	Destroy: (self: any) -> (),
	IsDestroyed: (self: any) -> boolean,
}

type Internal = {
	--- When each item was added, to end them in the opposite order.
	Items: { [any]: number },
	Count: number,
	Destroyed: boolean,
	Parent: any,
}

local methods = {}
local metatable = { __index = methods }

local Scope = {}

local function finish(item: any)
	local kind = typeof(item)
	if kind == "function" then
		item()
	elseif kind == "thread" then
		-- A thread that is ending its own scope can't be cancelled, and doesn't need to be.
		if coroutine.status(item) == "suspended" then
			task.cancel(item)
		end
	elseif kind == "RBXScriptConnection" or (kind == "table" and item.Disconnect ~= nil) then
		item:Disconnect()
	else
		item:Destroy()
	end
end

function Scope.new(): Scope
	local scope: Internal = { Items = {}, Count = 0, Destroyed = false, Parent = nil }
	return setmetatable(scope, metatable) :: any
end

function methods.Add(self: Internal, item: any): any
	if self.Destroyed then
		finish(item)
	else
		self.Count += 1
		self.Items[item] = self.Count
	end
	return item
end

function methods.Connect(self: Internal, event: any, handler: (...any) -> ...any): any
	return methods.Add(self, event:Connect(handler))
end

function methods.Delay(self: Internal, seconds: number, run: () -> ()): () -> ()
	local thread: thread
	thread = task.delay(seconds, function()
		self.Items[thread] = nil
		run()
	end)
	methods.Add(self, thread)
	return function()
		if self.Items[thread] then
			self.Items[thread] = nil
			finish(thread)
		end
	end
end

function methods.Child(self: Internal): Scope
	local child = Scope.new();
	(child :: any).Parent = self
	return methods.Add(self, child)
end

function methods.Clear(self: Internal)
	local items = self.Items
	self.Items = {}
	local order: { any } = {}
	for item in items do
		table.insert(order, item)
	end
	table.sort(order, function(a, b)
		return items[a] > items[b]
	end)
	for _, item in order do
		-- Ending one can end another, which was then forgotten.
		if items[item] then
			items[item] = nil
			finish(item)
		end
	end
end

function methods.Destroy(self: Internal)
	if self.Destroyed then
		return
	end
	self.Destroyed = true
	if self.Parent then
		self.Parent.Items[self] = nil
	end
	methods.Clear(self)
end

function methods.IsDestroyed(self: Internal): boolean
	return self.Destroyed
end

return Scope
