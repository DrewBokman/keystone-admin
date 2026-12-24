--!strict
--- Where the search field and the rows of a list go, below its header. The same on every page.

local Client = script.Parent.Parent.Parent
local Context = require(script.Parent.Context)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

local ListPage = {}

--- Properties for one of the fields between the header and the rows, counted from 0.
function ListPage.Field(
	scope: Scope.Scope,
	context: Context.Context,
	parent: Instance,
	index: number?
): New.Properties
	local place = index or 0
	return {
		Position = State.computed(scope, { Theme.Control, context.Top }, function(height, top)
			return UDim2.fromOffset(12, top + place * (height + 8))
		end),
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, -24, 0, height)
		end),
		Parent = parent,
	}
end

--- The space that is left for the rows below a number of fields, one unless given. A footer takes
--- that many rows of controls at the bottom while the state is true.
function ListPage.Area(
	scope: Scope.Scope,
	context: Context.Context,
	parent: Instance,
	options: { Fields: number?, Footer: State.State<boolean>? }?
): Frame
	local fields = if options and options.Fields then options.Fields else 1
	local footer = if options and options.Footer then options.Footer else State.value(false)
	return New(scope, "Frame", {
		Name = "Area",
		Position = State.computed(scope, { Theme.Control, context.Top }, function(height, top)
			return UDim2.fromOffset(0, top + fields * (height + 8))
		end),
		Size = State.computed(scope, { Theme.Control, footer, context.Top }, function(height, hasFooter, top)
			local taken = fields * (height + 8) + (if hasFooter then height + 16 else 0)
			return UDim2.new(1, 0, 1, -top - taken)
		end),
		Parent = parent,
	})
end

--- Index of the item with a key in a list, or nil.
function ListPage.IndexOf<T>(items: { T }, key: any, keyOf: (item: T) -> any): number?
	if key ~= nil then
		for index, item in items do
			if keyOf(item) == key then
				return index
			end
		end
	end
	return nil
end

--- The item that is some steps away from the one with a key, within the list. The first one when
--- there is none with it.
function ListPage.Neighbour<T>(items: { T }, key: any, keyOf: (item: T) -> any, step: number): T?
	local index = ListPage.IndexOf(items, key, keyOf)
	return items[if index then math.clamp(index + step, 1, #items) else 1]
end

return ListPage
