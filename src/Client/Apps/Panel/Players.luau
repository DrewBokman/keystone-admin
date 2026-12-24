--!strict
--- Everyone in the server, and what can be done with one of them or with several.

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Avatar = require(Client.Components.Avatar)
local Bulk = require(script.Parent.Bulk)
local Button = require(Client.Components.Button)
local Checkbox = require(Client.Components.Checkbox)
local Context = require(script.Parent.Context)
local Header = require(script.Parent.Header)
local ListPage = require(script.Parent.ListPage)
local ListSearch = require(script.Parent.ListSearch)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Panel = require(Client.Stores.Panel)
local Parts = require(script.Parent.Parts)
local People = require(Client.Stores.People)
local Person = require(script.Parent.Person)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Split = require(script.Parent.Split)
local State = require(Client.Core.State)
local Status = require(script.Parent.Status)
local Theme = require(Client.Theme)
local Toasts = require(Client.Stores.Toasts)
local VirtualList = require(Client.Components.VirtualList)
local Windows = require(Client.Stores.Windows)

type Person = Autocomplete.Person

--- Key of the details while several are picked.
local MANY = "many"
--- How far the rest of a row moves for the checkboxes.
local CHECK_SPACE = 32
local AVATAR = 32

local function idOf(person: Person): number
	return person.UserId
end

--- Whether a player's role is below ours, or it is us. True while the role isn't known.
local function canManage(person: Person): boolean
	if person.UserId == People.World:get().Me.UserId then
		return true
	end
	local role = Parts.FindRole(person.Role)
	return role == nil or role.Level < Session.Catalog:get().Role.Level
end

--- Everyone who matches a search. We come first, then those with the highest role.
local function find(people: { Person }, me: Person, search: string): { Person }
	local levels: { [Person]: number } = {}
	local found: { Person } = {}
	for _, person in people do
		local role = Parts.FindRole(person.Role)
		local text =
			`{person.DisplayName} @{person.Name} {person.Team or ""} {if role then role.Name else ""} {person.UserId}`
		if Parts.Matches(text, search) then
			local level = if role then role.Level else 0
			levels[person] = if person.UserId == me.UserId then math.huge else level
			table.insert(found, person)
		end
	end
	table.sort(found, function(a, b)
		if levels[a] ~= levels[b] then
			return levels[a] > levels[b]
		elseif a.DisplayName ~= b.DisplayName then
			return string.lower(a.DisplayName) < string.lower(b.DisplayName)
		end
		return a.UserId < b.UserId
	end)
	return found
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local search = Panel.Search.players
	local picking = Panel.Picking
	local found = State.computed(scope, { People.World, search, Session.Catalog }, function(world, text)
		return find(world.People, world.Me, text)
	end)

	local list = Split(scope, context, {
		Key = State.computed(
			scope,
			{ Panel.Person, picking, Panel.Picked, Panel.Reviewing, context.Narrow },
			function(userId, isPicking, picked, reviewing, isNarrow): any?
				-- With one column the list has to stay in view until someone is picked.
				if isPicking and not isNarrow then
					return MANY
				elseif isPicking then
					return if next(picked) and reviewing then MANY else nil
				end
				return userId
			end
		),
		Build = function(own, key, content)
			if key == MANY then
				Bulk(own, context, content)
			else
				Person(own, context, key, content)
			end
		end,
		Placeholder = {
			Icon = "Person",
			Title = "Select a player",
			Text = "See what is known about them and what you can do.",
		},
		Direction = function(from, to)
			if from == MANY or to == MANY then
				return 1
			end
			for _, person in found:get() do
				if person.UserId == from then
					return 1
				elseif person.UserId == to then
					return -1
				end
			end
			return 1
		end,
		OnBack = function()
			if picking:get() then
				Panel.Reviewing:set(false)
			else
				Panel.ShowPerson(nil)
			end
		end,
		Parent = parent,
	})

	Header(scope, context, {
		Title = "Players",
		Count = State.computed(scope, { People.World }, function(world)
			return tostring(#world.People)
		end),
		UnderClose = context.Narrow,
		Tools = {
			Button(scope, {
				Label = State.computed(scope, { picking }, function(isPicking)
					return if isPicking then "Done" else "Pick"
				end),
				Variant = "ghost",
				OnActivated = function()
					State.batch(function()
						Panel.Form:set(nil)
						Panel.Picked:set({})
						Panel.Reviewing:set(false)
						picking:set(not picking:get())
					end)
				end,
				Props = { Name = "Pick" },
			}) :: Instance,
		},
		Props = { Parent = list },
	})

	local function move(step: number)
		if context.Narrow:get() or picking:get() then
			return
		end
		local person = ListPage.Neighbour(found:get(), Panel.Person:get(), idOf, step)
		if person then
			Panel.ShowPerson(person.UserId)
		end
	end

	--- What is being looked up on Roblox, or "".
	local lookingFor = State.value("")
	local function lookUp()
		local text = string.match(search:get(), "^%s*@?(.-)%s*$") :: string
		local userId = tonumber(text)
		if userId and userId > 0 and userId % 1 == 0 then
			Panel.ShowPerson(userId)
			return
		end
		lookingFor:set(text)
		task.spawn(function()
			local answer = People.LookUp(text)
			lookingFor:set("")
			if answer then
				Panel.ShowPerson(answer)
			else
				Toasts.Show({
					Kind = "error",
					Text = `Couldn't find a Roblox user called {text}. Check the username.`,
				})
			end
		end)
	end

	local isPickingWithRoom = State.computed(scope, { picking, context.Narrow }, function(isPicking, isNarrow)
		return isPicking and isNarrow
	end)
	local area = ListPage.Area(scope, context, list, { Footer = isPickingWithRoom })
	ListSearch(scope, context, {
		Text = search,
		Placeholder = "Search players",
		OnMove = move,
		OnSubmit = function()
			local people = found:get()
			if #people == 0 and search:get() ~= "" and Session.Catalog:get().Queries.profile then
				lookUp()
			elseif not picking:get() and people[1] then
				-- What the arrow keys went to stays if it is still listed.
				if not ListPage.IndexOf(people, Panel.Person:get(), idOf) then
					Panel.ShowPerson(people[1].UserId)
				end
			end
		end,
		Props = ListPage.Field(scope, context, list),
	})

	local shift = Motion.follow(
		scope,
		State.computed(scope, { picking }, function(isPicking)
			return if isPicking then CHECK_SPACE else 0
		end),
		Motion.Glide
	)
	local function toggle(person: Person)
		if canManage(person) then
			Panel.Toggle(Panel.Picked, person.UserId)
			return
		end
		local role = Parts.FindRole(person.Role)
		Toasts.Show({
			Kind = "info",
			Text = `{person.DisplayName} is {if role then role.Name else "not below you"}, so you can't do anything with them.`,
		})
	end

	local rows = VirtualList(scope, {
		Items = found,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = idOf,
		Selected = State.computed(
			scope,
			{ found, Panel.Person, picking },
			function(people, userId, isPicking)
				return if isPicking then nil else ListPage.IndexOf(people, userId, idOf)
			end
		),
		CreateRow = function(own, row)
			local item = row.Item
			local role = State.computed(own, { item, Session.Catalog }, function(person: Person)
				return Parts.FindRole(person.Role)
			end)
			Checkbox(own, {
				Checked = State.computed(own, { item, Panel.Picked }, function(person: Person, picked)
					return picked[person.UserId] == true
				end),
				Disabled = State.computed(own, { item, role }, function(person: Person)
					return not canManage(person)
				end),
				Props = {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = State.computed(own, { shift }, function(pixels)
						return UDim2.new(0, pixels - CHECK_SPACE + 10, 0.5, 0)
					end),
					Visible = State.computed(own, { shift }, function(pixels)
						return pixels > 0.5
					end),
					Parent = row.Button,
				},
			})
			Avatar(own, {
				UserId = State.computed(own, { item }, function(person: Person)
					return person.UserId
				end),
				Name = State.computed(own, { item }, function(person: Person)
					return person.DisplayName
				end),
				Side = AVATAR,
				Props = {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = State.computed(own, { shift }, function(pixels)
						return UDim2.new(0, 10 + pixels, 0.5, 0)
					end),
					Parent = row.Button,
				},
			})
			Parts.Lines(own, {
				Title = State.computed(own, { item, People.World }, function(person: Person, world)
					local isMe = person.UserId == world.Me.UserId
					return if isMe then `{person.DisplayName} (you)` else person.DisplayName
				end),
				Detail = State.computed(own, { item }, function(person: Person)
					return if person.Team then `@{person.Name} · {person.Team}` else `@{person.Name}`
				end),
				-- Everyone has the lowest role, so it says nothing.
				Below = State.computed(own, { role }, function(known)
					return if known and known.Level > 0 then known.Name else ""
				end),
				Dot = State.computed(own, { role }, function(known)
					return if known and known.Level > 0 then Parts.RoleColor(known) else nil
				end),
				Left = State.computed(own, { shift }, function(pixels)
					return AVATAR + 20 + pixels
				end),
				Parent = row.Button,
			})
		end,
		OnActivated = function(person: Person)
			local control = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
				or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
			if picking:get() then
				toggle(person)
			elseif control then
				-- Starts with whoever was already selected.
				local earlier = Panel.Person:get()
				State.batch(function()
					picking:set(true)
					Panel.Picked:set({})
				end)
				for _, other in People.World:get().People do
					if other.UserId == earlier and earlier ~= person.UserId and canManage(other) then
						toggle(other)
					end
				end
				toggle(person)
			else
				Panel.ShowPerson(person.UserId)
			end
		end,
		Props = { Parent = area },
	})
	rows.Cascade()

	-- With one column, picking ends in a button that goes on to the actions.
	local pickHeight = State.computed(scope, { Theme.Control }, function(height): number
		return height + 16
	end)
	scope:Add(State.computed(scope, { isPickingWithRoom, pickHeight }, function(isPicking, height): number
		return if isPicking then height else 0
	end):observe(function(taken)
		Windows.PanelButtons:set(taken)
	end))
	scope:Add(function()
		Windows.PanelButtons:set(0)
	end)
	New(scope, "Frame", {
		Name = "PickBar",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = State.computed(scope, { pickHeight }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Visible = isPickingWithRoom,
		Parent = list,
	}, {
		Button(scope, {
			Label = State.computed(scope, { Panel.Picked }, function(picked)
				local count = 0
				for _ in picked do
					count += 1
				end
				return if count == 0 then "Pick players" else `Choose an action for {count}`
			end),
			Variant = "primary",
			Disabled = State.computed(scope, { Panel.Picked }, function(picked)
				return next(picked) == nil
			end),
			OnActivated = function()
				Panel.Reviewing:set(true)
			end,
			Props = {
				Name = "Review",
				Position = UDim2.fromOffset(12, 8),
				Size = UDim2.new(1, -24, 1, -16),
			},
		}) :: Instance,
	})

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ found, search, lookingFor, Session.Catalog },
			function(people, text, looking, catalog): Status.Info?
				if #people > 0 then
					return nil
				end
				local canLookUp = catalog.Queries.profile == true
				return {
					Icon = "Search",
					Title = `Nobody here matches "{text}"`,
					Text = if canLookUp
						then "They may have left. You can look them up by their exact username or user ID."
						else "Try part of a name, a team or a role.",
					Action = if canLookUp
						then {
							Label = if looking ~= "" then "Looking them up" else "Look them up",
							OnActivated = lookUp,
						}
						else nil,
				}
			end
		),
		Parent = area,
	})
end
