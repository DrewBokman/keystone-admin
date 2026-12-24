--!strict
--- Whose devices code should run on: names as in a command, or picked from those who are here.

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent.Parent
local Choices = require(Client.Components.Choices)
local Code = require(Client.Stores.Code)
local Measure = require(Client.Core.Measure)
local People = require(Client.Stores.People)
local Scope = require(Client.Core.Scope)
local Scroller = require(Client.Components.Scroller)
local Shape = require(Client.Components.Shape)
local New = require(Client.Core.New)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)

--- More than this many are faster typed than found.
local MAX_NAMES = 12

--- Heights of a control that they take at most.
local MOST_ROWS = 2.6

--- What is typed, one by one.
local function split(text: string): { string }
	local result = {}
	for _, part in string.split(text, ",") do
		local trimmed = string.match(part, "^%s*(.-)%s*$") :: string
		if trimmed ~= "" then
			table.insert(result, trimmed)
		end
	end
	return result
end

return function(scope: Scope.Scope, parent: Frame)
	Shape.column(scope, 2).Parent = parent
	Shape.padding(scope, 2, 0.25, 0.5).Parent = parent
	TextField(scope, {
		Text = Code.Players,
		Placeholder = "Names, or a group such as others",
		Icon = "People",
		MaxLength = 200,
		Props = { LayoutOrder = 1, Parent = parent },
	})
	local items = State.computed(scope, { People.World }, function(world)
		local result = {}
		for _, person in world.People do
			if person.UserId ~= (Players.LocalPlayer :: Player).UserId and #result < MAX_NAMES then
				table.insert(result, { Id = `@{person.Name}`, Label = person.Name })
			end
		end
		return result
	end)
	-- With many people it is scrolled, so that there is room for the code.
	local size = State.value(0)
	local scroller = Scroller(scope, {
		Props = {
			LayoutOrder = 2,
			Size = State.computed(scope, { size, Theme.Control }, function(height, control)
				return UDim2.new(1, 0, 0, math.min(height, control * MOST_ROWS))
			end),
			Parent = parent,
		},
	})
	local pills: Frame = New(scope, "Frame", {
		Name = "People",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = scroller,
	}, { Shape.padding(scope, 0.5, 0.25) })
	scope:Connect(pills:GetPropertyChangedSignal("AbsoluteSize"), function()
		size:set(Measure.size(pills).Y)
	end)
	size:set(Measure.size(pills).Y)
	Choices(scope, {
		Items = items,
		Several = State.computed(scope, { Code.Players }, split),
		OnSelected = function(id)
			local typed = split(Code.Players:get())
			local index = table.find(typed, id)
			if index then
				table.remove(typed, index)
			else
				table.insert(typed, id)
			end
			Code.Players:set(table.concat(typed, ","))
		end,
		Props = { Parent = pills },
	})
end
