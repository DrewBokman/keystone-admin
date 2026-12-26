--!strict
--[[
	Holds properties at a value on this device, and puts them back in the end.

		local keep = Keep.new(scope)
		keep.Hold(Lighting, "ClockTime", 18)
		keep.Hold(Lighting, "ClockTime", 20)     -- another value
		keep.Release(Lighting, "ClockTime")      -- what it really is, also when that has changed since
		Keep.GetReal(Lighting, "ClockTime")      -- what it is without anybody here
		Keep.SetReal(Lighting, "ClockTime", 12)  -- and what it is to be then

	Whoever holds a property last decides, and when they let go it is as the one before them holds it. So a film that plays
	over the camera that is being flown needs to know nothing about it.

	The experience and commands can still change them meanwhile. What they set is remembered and seen once this lets go,
	so in the end everything is as if this had never been. When a script of the experience insists on a value of its own,
	it gets it: two that change the same thing back and forth would never end.

	What a show does to the light, such as an eclipse, is held beneath all others: Keep.new(scope, true). So somebody who takes a
	photo, or has fullbright on, still decides on their own screen, whichever began first.

	One thing can't be noticed: a change to the very value that a property is held at, such as a screen that the experience
	hides while it is hidden here. Where something else tells what is right in the end, Hold takes a function for that.

	Other effects that change one of these properties and put it back later use GetReal and SetReal, or they would take what
	is held here for what was there before.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)

export type Keep = {
	--- Settle gets what the property was or has been set to since, and returns what it is to be in the end.
	Hold: (instance: Instance, property: string, value: any, settle: ((real: any) -> any)?) -> (),
	Release: (instance: Instance, property: string) -> (),
	--- Lets go of every property of an instance, or of everything.
	Clear: (instance: Instance?) -> (),
}

type Holder = { By: { [any]: any }, Value: any }
type Held = {
	--- What it would be without anybody here.
	Real: any,
	--- What it was set to last, as the instance took it. Some are rounded or limited.
	Value: any,
	--- The last one decides.
	Holders: { Holder },
	Settle: ((real: any) -> any)?,
	Connection: RBXScriptConnection,
	--- How often somebody else changed it in a row, and when that began.
	Times: number,
	Since: number,
}

--- So many changes back within so many seconds are a script that insists.
local INSISTS, WITHIN = 6, 0.01

--- All that is held on this device, by whomever.
local held: { [Instance]: { [string]: Held } } = {}

local function put(instance: Instance, property: string, entry: Held)
	local target = instance :: any
	-- Setting it can tell others at once, so what it is to be is known before.
	entry.Value = entry.Holders[#entry.Holders].Value
	target[property] = entry.Value
	entry.Value = target[property]
end

local Keep = {}

--- What a property would be if nobody held it.
function Keep.GetReal(instance: Instance, property: string): any
	local entry = held[instance] and held[instance][property]
	if entry then
		return entry.Real
	end
	return (instance :: any)[property]
end

--- Changes a property under whoever holds it, so that it is seen once they let go, or at once if nobody does.
function Keep.SetReal(instance: Instance, property: string, value: any)
	local entry = held[instance] and held[instance][property]
	if entry then
		entry.Real = value
	else
		(instance :: any)[property] = value
	end
end

function Keep.new(scope: Scope.Scope, isBeneath: boolean?): Keep
	local me: { [any]: any } = {}

	local function release(instance: Instance, property: string)
		local own = held[instance]
		local entry = own and own[property]
		if not entry then
			return
		end
		local wasLast = entry.Holders[#entry.Holders].By == me
		for index, holder in entry.Holders do
			if holder.By == me then
				table.remove(entry.Holders, index)
				break
			end
		end
		if #entry.Holders > 0 then
			if wasLast then
				put(instance, property, entry)
			end
			return
		end
		own[property] = nil
		if next(own) == nil then
			held[instance] = nil
		end
		entry.Connection:Disconnect()
		local real = entry.Real
		if entry.Settle then
			real = entry.Settle(real)
		end
		(instance :: any)[property] = real
	end
	local function clear(instance: Instance?)
		for one, own in table.clone(held) do
			if not instance or one == instance then
				for property in table.clone(own) do
					release(one, property)
				end
			end
		end
	end
	scope:Add(function()
		clear(nil)
	end)

	return {
		Hold = function(instance, property, value, settle)
			local target = instance :: any
			local own = held[instance]
			local entry = own and own[property]
			if entry then
				entry.Settle = entry.Settle or settle
				for index, holder in entry.Holders do
					if holder.By == me then
						holder.Value = value
						if index == #entry.Holders then
							put(instance, property, entry)
						end
						return
					end
				end
				table.insert(
					entry.Holders,
					if isBeneath then 1 else #entry.Holders + 1,
					{ By = me, Value = value }
				)
				put(instance, property, entry)
				return
			end
			local new = {
				Real = target[property],
				Value = value,
				Holders = { { By = me, Value = value } },
				Settle = settle,
				Times = 0,
				Since = 0,
			} :: Held
			held[instance] = own or {}
			held[instance][property] = new
			put(instance, property, new)
			new.Connection = instance:GetPropertyChangedSignal(property):Connect(function()
				local now = held[instance]
				if not now or now[property] ~= new or target[property] == new.Value then
					return
				end
				new.Real = target[property]
				if os.clock() - new.Since > WITHIN then
					new.Times, new.Since = 0, os.clock()
				end
				new.Times += 1
				if new.Times <= INSISTS then
					put(instance, property, new)
				end
			end)
		end,
		Release = release,
		Clear = clear,
	}
end

return Keep
