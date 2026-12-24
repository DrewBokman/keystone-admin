--!strict
--- Whose devices code should run on: names as in a command, or picked from those who are here.

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent.Parent
local Choices = require(Client.Components.Choices)
local Code = require(Client.Stores.Code)
local People = require(Client.Stores.People)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)

--- More than this many are faster typed than found.
local MAX_NAMES = 12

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
	local items = State.computed(scope, { People.World, Code.Players }, function(world, text)
		local typed = split(text)
		local result = {}
		for _, person in world.People do
			if person.UserId ~= (Players.LocalPlayer :: Player).UserId and #result < MAX_NAMES then
				local isIn = table.find(typed, `@{person.Name}`) ~= nil
				table.insert(result, {
					Id = `@{person.Name}`,
					Label = if isIn then `{person.Name}, added` else person.Name,
				})
			end
		end
		return result
	end)
	Choices(scope, {
		Items = items,
		-- Several can be added, so none is the chosen one.
		Selected = State.value(""),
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
		Props = { LayoutOrder = 2, Parent = parent },
	})
end
