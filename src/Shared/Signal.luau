--!strict
--- A minimal event for communication between modules on the same side.

export type Connection = { Disconnect: (self: Connection) -> () }

export type Signal<T...> = {
	Connect: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
}

local Signal = {}

--- Creates a signal. Handlers run in their own thread, in no particular order.
function Signal.new<T...>(): Signal<T...>
	local handlers: { [Connection]: (T...) -> () } = {}
	local signal = {}

	function signal.Connect(_self: any, handler: (T...) -> ()): Connection
		local connection = {} :: any
		function connection.Disconnect(_: any)
			handlers[connection] = nil
		end
		handlers[connection] = handler
		return connection
	end

	function signal.Fire(_self: any, ...: T...)
		for _, handler in table.clone(handlers) do
			task.spawn(handler, ...)
		end
	end

	return signal :: any
end

return Signal
