--!strict
--- What is known about one player, in this server or not, and what can be done with them.

local Client = script.Parent.Parent.Parent
local Actions = require(script.Parent.Actions)
local AntiCheatSection = require(script.Parent.AntiCheat.Section)
local ActionGroup = require(script.Parent.ActionGroup)
local Avatar = require(Client.Components.Avatar)
local Button = require(Client.Components.Button)
local ChipRow = require(Client.Components.ChipRow)
local Context = require(script.Parent.Context)
local Device = require(Client.Core.Device)
local Each = require(Client.Core.Each)
local Header = require(script.Parent.Header)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local MoreActions = require(script.Parent.MoreActions)
local New = require(Client.Core.New)
local NotesSection = require(script.Parent.NotesSection)
local Panel = require(Client.Stores.Panel)
local Parts = require(script.Parent.Parts)
local People = require(Client.Stores.People)
local Reveal = require(Client.Components.Reveal)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local Skeleton = require(Client.Components.Skeleton)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Types = require(Client.Parent.Shared.Types)
local Words = require(script.Parent.Words)

type Scope = Scope.Scope
type Target = Actions.Target

--- Going through the list with the arrow keys waits this long before asking about someone.
local PAUSE = 0.25
local lastAsked = 0

local function ask(userId: number)
	local params = { UserId = userId }
	local now = os.clock()
	if now - lastAsked < PAUSE then
		Panel.Profile.LoadSoon(params)
	else
		Panel.Profile.Load(params)
	end
	lastAsked = now
end

local function warnings(
	scope: Scope,
	parent: Instance,
	order: number,
	context: Context.Context,
	profile: State.State<any?>,
	target: State.State<Target>,
	onRan: () -> ()
)
	local list = State.computed(scope, { profile }, function(data)
		return if data then data.Warnings else {}
	end)
	local section = Parts.Section(scope, parent, order, "Warnings", {
		Visible = State.computed(scope, { list }, function(items)
			return #items > 0
		end),
	})
	local canRemove = State.computed(scope, { target, Session.Catalog }, function(whom: Target)
		return whom.CanManage and not whom.IsMe and Session.CanUse("unwarn")
	end)
	Each(scope, list, function(warning)
		return `{warning.At} {warning.Reason}`
	end, function(entry)
		local own = entry.Scope
		local first: any = entry.Item:get()
		local remove: TextButton
		remove = Button(own, {
			Label = "Remove",
			Variant = "ghost",
			OnActivated = function()
				local command = Session.FindCommand("unwarn")
				if command then
					local line = Actions.Compose(command, {
						[1] = target:get().Text,
						[2] = tostring(entry.Item:get().Number),
					})
					task.spawn(function()
						if Runner.Run(line, Measure.center(remove)) then
							onRan()
						end
					end)
				end
			end,
			Props = { LayoutOrder = 2, Visible = canRemove },
		}) :: TextButton
		New(own, "Frame", {
			Name = "Warning",
			LayoutOrder = entry.Index,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = section,
		}, {
			Shape.row(own, 3),
			New(own, "Frame", { LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y }, {
				Shape.fill(own),
				Shape.column(own, 0.5),
				Label(own, {
					Text = first.Reason,
					Wrapped = true,
					Props = { LayoutOrder = 1 },
				}) :: Instance,
				Label(own, {
					Text = State.computed(own, { entry.Item, context.Now }, function(warning, now)
						return `By {warning.ByName}, {string.lower(Words.ago(warning.At, now))}`
					end),
					Size = "Small",
					Color = "Secondary",
					Wrapped = true,
					Props = { LayoutOrder = 2 },
				}) :: Instance,
			}),
			remove :: Instance,
		})
		return nil
	end)
end

--- "By Ann, 3 hours ago. Ends in 5 hours. Reason: spam"
local function describePunishment(name: string, record: any, now: number): string
	local parts = { `{name} by {record.ByName or "someone"}, {string.lower(Words.ago(record.At, now))}` }
	table.insert(parts, Words.ending(record.Expires, now))
	if record.Reason and record.Reason ~= "" then
		table.insert(parts, `Reason: {record.Reason}`)
	end
	return table.concat(parts, ". ")
end

return function(scope: Scope, context: Context.Context, userId: number, parent: Frame)
	local canAsk = State.computed(scope, { Session.Catalog }, function(catalog)
		return catalog.Queries.profile == true
	end)
	--- The last answer, if it is about this person.
	local profile = State.computed(scope, { Panel.Profile.Data }, function(data)
		return if data and data.UserId == userId then data else nil
	end)
	local function reload()
		if canAsk:get() then
			Panel.Profile.Load({ UserId = userId })
		end
	end
	local wanted = State.computed(scope, { canAsk, context.Open }, function(allowed, isOpen)
		return allowed and isOpen
	end)
	scope:Add(wanted:observe(function(isWanted)
		if isWanted then
			ask(userId)
		end
	end))

	--- They may leave, and what was last known is still shown then.
	local seen = People.Find(userId)
	local person = State.computed(scope, { People.World }, function()
		seen = People.Find(userId) or seen
		return seen
	end)
	local isHere = State.computed(scope, { People.World }, function()
		return People.Find(userId) ~= nil
	end)
	local name = State.computed(scope, { person, profile }, function(known, data)
		return if known
			then known.DisplayName
			elseif data and data.DisplayName then data.DisplayName
			else `User {userId}`
	end)
	local username = State.computed(scope, { person, profile }, function(known, data): string?
		return if known then known.Name elseif data then data.Name else nil
	end)
	local role = State.computed(
		scope,
		{ person, profile, Session.Catalog },
		function(known, data): Types.CatalogRole?
			return if data then data.Role else Parts.FindRole(if known then known.Role else nil)
		end
	)
	--- Whether enough is known to tell what can be done with them.
	local isReady = State.computed(
		scope,
		{ canAsk, profile, Panel.Profile.Problem, role },
		function(allowed, data, problem, known)
			return not allowed or data ~= nil or problem ~= nil or known ~= nil
		end
	)
	local target = State.computed(
		scope,
		{ person, isHere, name, role, profile, Session.Catalog, Panel.Profile.Problem },
		function(known, here, label, itsRole, data, catalog, problem): Target
			-- Most people have none of these, so that is assumed until the answer is here. When
			-- there won't be one it stays open.
			local rest: boolean? = if canAsk:get() and not problem then false else nil
			local isMe = userId == People.World:get().Me.UserId
			local canManage = isMe or not itsRole or itsRole.Level < catalog.Role.Level
			if data and not isMe then
				canManage = data.CanManage
			end
			return {
				Text = if known and here then `@{known.Name}` else tostring(userId),
				Label = label,
				Count = 1,
				Here = here,
				IsMe = isMe,
				CanManage = canManage,
				Muted = if data then data.Mute ~= nil else rest,
				Jailed = if data then data.Jailed == true else rest,
				Banned = if data then data.Ban ~= nil else rest,
				Warned = if data then #data.Warnings > 0 else rest,
			}
		end
	)
	local offer = State.computed(scope, { target, Session.Catalog }, function(whom, catalog)
		return Actions.Offer(catalog.Commands, whom)
	end)

	Header(scope, context, {
		Title = name,
		Subtitle = State.computed(scope, { username, isHere }, function(known, here)
			local handle = if known then `@{known}` else "Unknown username"
			return if here then handle else `{handle} · Not in this server`
		end),
		Lead = Avatar(scope, { UserId = userId, Name = name, Side = 40 }),
		OnBack = function()
			Panel.ShowPerson(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent)
	local main = Parts.Section(scope, column, 1)

	ChipRow(scope, {
		Items = State.computed(scope, { role, person, target }, function(itsRole, known, whom: Target)
			local items: { ChipRow.Item } = {}
			if itsRole then
				table.insert(items, { Key = "role", Label = itsRole.Name, Dot = Parts.RoleColor(itsRole) })
			end
			if known and known.Team and whom.Here then
				table.insert(items, { Key = "team", Label = known.Team })
			end
			for _, state in { "Muted", "Jailed", "Banned" } do
				if (whom :: any)[state] then
					table.insert(items, { Key = state, Label = state, Dot = Theme.color("Danger"):get() })
				end
			end
			return items
		end),
		Props = { LayoutOrder = 1, Parent = main },
	})

	-- Fills in for the buttons until it is known which there are.
	New(scope, "Frame", {
		Name = "Loading",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = State.computed(scope, { isReady }, function(ready)
			return not ready
		end),
		Parent = main,
	}, {
		Shape.row(scope, 1.5),
		Skeleton(scope, { Props = { Size = UDim2.fromOffset(72, 32) } }) :: Instance,
		Skeleton(scope, { Props = { Size = UDim2.fromOffset(60, 32) } }) :: Instance,
		Skeleton(scope, { Props = { Size = UDim2.fromOffset(84, 32) } }) :: Instance,
	})
	ActionGroup(scope, {
		Name = `{userId} main`,
		Commands = State.computed(
			scope,
			{ offer, isReady },
			function(offered: Actions.Offer, ready): { Types.CatalogCommand }
				return if ready then offered.Quick else {}
			end
		),
		Even = true,
		Target = target,
		OnRan = reload,
		Parent = main,
		Order = 3,
	})
	Reveal(scope, {
		Open = State.computed(scope, { target, isReady }, function(whom: Target, ready)
			return ready and not whom.CanManage
		end),
		Build = function(own, content)
			Parts.Note(
				own,
				content,
				1,
				"Info",
				State.computed(own, { role, name, Session.Catalog }, function(itsRole, label, catalog)
					local why = if itsRole
						then `{label} is {itsRole.Name}, which is not below your role ({catalog.Role.Name}).`
						else `{label}'s role isn't below yours.`
					return `{why} You can't moderate or change them.`
				end)
			)
		end,
		Props = { LayoutOrder = 4, Parent = main },
	})
	Reveal(scope, {
		Open = State.computed(scope, { Panel.Profile.Problem, canAsk }, function(problem, allowed)
			return allowed and problem ~= nil
		end),
		Build = function(own, content)
			Shape.column(own, 2).Parent = content
			Parts.Note(
				own,
				content,
				1,
				"Warning",
				State.computed(own, { Panel.Profile.Problem }, function(problem)
					return `Couldn't load what is known about them. {problem or ""}`
				end)
			)
			Button(own, {
				Label = "Try again",
				OnActivated = reload,
				Props = { LayoutOrder = 2, Parent = content },
			})
		end,
		Props = { LayoutOrder = 5, Parent = main },
	})
	for index, field in { "Ban", "Mute" } do
		local record = State.computed(scope, { profile }, function(data)
			return if data then data[field] else nil
		end)
		Reveal(scope, {
			Open = State.computed(scope, { record }, function(current)
				return current ~= nil
			end),
			Build = function(own, content)
				-- Stays readable while it closes.
				local last = record:get()
				Parts.Note(
					own,
					content,
					1,
					if field == "Ban" then "Ban" else "Info",
					State.computed(own, { record, context.Now }, function(current, now)
						last = current or last
						return describePunishment(if field == "Ban" then "Banned" else "Muted", last, now)
					end)
				)
			end,
			Props = { LayoutOrder = 5 + index, Parent = main },
		})
	end

	warnings(scope, column, 2, context, profile, target, reload)
	NotesSection(scope, context, userId, column, 3)
	AntiCheatSection(scope, context, userId, column, 4)
	MoreActions(scope, {
		Name = tostring(userId),
		Offer = offer,
		Target = target,
		OnRan = reload,
		Parent = column,
		Order = 5,
	})

	local facts = Parts.Section(scope, column, 6, "About")
	local isKnown = State.computed(scope, { profile }, function(data)
		return data ~= nil
	end)
	Parts.Fact(
		scope,
		facts,
		1,
		"Joined",
		State.computed(scope, { profile, context.Now }, function(data, now)
			return if data and data.JoinedAt then Words.ago(data.JoinedAt, now) else ""
		end),
		{
			Visible = State.computed(scope, { profile }, function(data)
				return data ~= nil and data.JoinedAt ~= nil
			end),
		}
	)
	Parts.Fact(
		scope,
		facts,
		2,
		"Account age",
		State.computed(scope, { profile }, function(data)
			return if data and data.AccountAge then Words.count(data.AccountAge, "day") else ""
		end),
		{
			Visible = State.computed(scope, { profile }, function(data)
				return data ~= nil and data.AccountAge ~= nil
			end),
		}
	)
	Parts.Fact(
		scope,
		facts,
		3,
		"Role",
		State.computed(scope, { profile, context.Now }, function(data, now)
			if not data then
				return ""
			end
			local suffix = if data.RoleExpires then `. {Words.ending(data.RoleExpires, now)}` else ""
			return data.Role.Name .. suffix
		end),
		{ Visible = isKnown }
	)
	Parts.Fact(scope, facts, 4, "User ID", tostring(userId), {
		-- Selecting text needs a mouse or a finger that can hold.
		Copy = Device.Input:get() ~= "gamepad",
	})
	New(scope, "Frame", {
		Name = "End",
		LayoutOrder = 9,
		Size = UDim2.new(1, 0, 0, 1),
		Parent = column,
	})
end
