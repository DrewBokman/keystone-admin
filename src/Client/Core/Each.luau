--!strict
--[[
	Keeps something for every item of a list, and lets it animate in and out.

		Each(scope, players, function(player) return player.UserId end, function(entry)
			local row = New(entry.Scope, "TextLabel", { LayoutOrder = entry.Index, Parent = list })
			...
		end)

	Items are told apart by their key, which has to be unique. The build function runs once per
	key. After that only the entry's states change. When an item is gone its entry is destroyed,
	unless the build function returned true: then Present becomes false, and the entry stays until
	Remove is called. Coming back before that makes it present again.
]]

local Scope = require(script.Parent.Scope)
local State = require(script.Parent.State)

export type Entry<T> = {
	--- Ends with the entry.
	Scope: Scope.Scope,
	Item: State.State<T>,
	--- Position in the list, counting those that are leaving: they stay where they were among
	--- the others. Meant for LayoutOrder.
	Index: State.State<number>,
	Present: State.State<boolean>,
	--- Ends an entry that has left. Does nothing while its item is in the list.
	Remove: () -> (),
}

--- Stands for the start of the list, where nothing comes before an entry.
local START = {}

return function<T>(
	scope: Scope.Scope,
	items: State.State<{ T }>,
	key: (item: T) -> any,
	build: (entry: Entry<T>) -> boolean?
)
	local entries: { [any]: { Entry: Entry<T>, Lingers: boolean } } = {}
	--- Keys in the order they were last in, with those that were leaving.
	local order: { any } = {}

	--- Adds the entries that leave to a list of keys, each after the one it came after.
	local function withLeaving(keys: { any }, present: { [any]: boolean }): { any }
		local after: { [any]: { any } } = { [START] = {} }
		local last: any = START
		for _, id in order do
			if present[id] then
				last = id
				after[id] = after[id] or {}
			elseif entries[id] and entries[id].Lingers then
				table.insert(after[last], id)
			end
		end
		local merged = table.clone(after[START])
		for _, id in keys do
			table.insert(merged, id)
			for _, leaving in after[id] or {} do
				table.insert(merged, leaving)
			end
		end
		return merged
	end

	local function create(id: any, item: T, index: number)
		local entryScope = scope:Child()
		local entry: Entry<T>
		entry = {
			Scope = entryScope,
			Item = State.value(item),
			Index = State.value(index),
			Present = State.value(true),
			Remove = function()
				if not entry.Present:get() and entries[id] and entries[id].Entry == entry then
					entries[id] = nil
					entryScope:Destroy()
				end
			end,
		}
		entries[id] = { Entry = entry, Lingers = false }
		entries[id].Lingers = build(entry) == true
	end

	scope:Add(items:observe(function(list)
		local present: { [any]: boolean } = {}
		local keys: { any } = {}
		for _, item in list do
			local id = key(item)
			present[id] = true
			table.insert(keys, id)
		end
		order = withLeaving(keys, present)
		local places: { [any]: number } = {}
		for place, id in order do
			places[id] = place
			if entries[id] and not present[id] then
				entries[id].Entry.Index:set(place)
			end
		end

		for position, item in list do
			local id = keys[position]
			local index = places[id]
			local known = entries[id]
			if known then
				State.batch(function()
					known.Entry.Item:set(item)
					known.Entry.Index:set(index)
					known.Entry.Present:set(true)
				end)
			else
				create(id, item, index)
			end
		end
		for id, known in entries do
			if not present[id] then
				known.Entry.Present:set(false)
				if not known.Lingers then
					known.Entry.Remove()
				end
			end
		end
	end))
end
