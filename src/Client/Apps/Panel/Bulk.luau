--!strict
--- What can be done with everyone who is picked in the list of players.

local Client = script.Parent.Parent.Parent
local Actions = require(script.Parent.Actions)
local ActionGroup = require(script.Parent.ActionGroup)
local Button = require(Client.Components.Button)
local ChipRow = require(Client.Components.ChipRow)
local Context = require(script.Parent.Context)
local Header = require(script.Parent.Header)
local Label = require(Client.Components.Label)
local MoreActions = require(script.Parent.MoreActions)
local Panel = require(Client.Stores.Panel)
local Parts = require(script.Parent.Parts)
local People = require(Client.Stores.People)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local State = require(Client.Core.State)
local Words = require(script.Parent.Words)

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	--- Those who are still here, in the order of the server's list.
	local picked = State.computed(scope, { Panel.Picked, People.World }, function(set, world)
		local list = {}
		for _, person in world.People do
			if set[person.UserId] then
				table.insert(list, person)
			end
		end
		return list
	end)
	local target = State.computed(scope, { picked, People.World }, function(people, world): Actions.Target
		local names, includesMe = {}, false
		for _, person in people do
			table.insert(names, `@{person.Name}`)
			includesMe = includesMe or person.UserId == world.Me.UserId
		end
		return {
			Text = table.concat(names, ","),
			Label = Words.count(#people, "player"),
			Count = #people,
			Here = true,
			IsMe = includesMe,
			-- Others can't be picked.
			CanManage = true,
		}
	end)
	local offer = State.computed(scope, { target, Session.Catalog }, function(whom, catalog)
		return if whom.Count == 0
			then { Quick = {}, Groups = {} } :: Actions.Offer
			else Actions.Offer(catalog.Commands, whom)
	end)

	Header(scope, context, {
		Title = State.computed(scope, { picked }, function(people)
			return if #people == 0 then "Nobody picked" else `{Words.count(#people, "player")} picked`
		end),
		OnBack = function()
			Panel.Reviewing:set(false)
		end,
		Tools = {
			Button(scope, {
				Label = "Clear",
				Variant = "ghost",
				Disabled = State.computed(scope, { picked }, function(people)
					return #people == 0
				end),
				OnActivated = function()
					Panel.Picked:set({})
				end,
			}) :: Instance,
		},
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent)
	local main = Parts.Section(scope, column, 1)
	ChipRow(scope, {
		Items = State.computed(scope, { picked }, function(people)
			local items: { ChipRow.Item } = {}
			for _, person in people do
				table.insert(items, {
					Key = person.UserId,
					Label = person.DisplayName,
					UserId = person.UserId,
				})
			end
			return items
		end),
		Max = 4,
		Props = { LayoutOrder = 1, Parent = main },
	})
	Label(scope, {
		Text = "Pick players in the list to do something with all of them at once.",
		Color = "Secondary",
		Wrapped = true,
		Props = {
			LayoutOrder = 2,
			Visible = State.computed(scope, { picked }, function(people)
				return #people == 0
			end),
			Parent = main,
		},
	})
	local function nothing() end
	ActionGroup(scope, {
		Name = "bulk main",
		Commands = State.computed(scope, { offer }, function(offered: Actions.Offer)
			return offered.Quick
		end),
		Even = true,
		Target = target,
		OnRan = nothing,
		Parent = main,
		Order = 3,
	})
	MoreActions(scope, {
		Name = "bulk",
		Offer = offer,
		Target = target,
		OnRan = nothing,
		Parent = column,
		Order = 2,
	})
end
