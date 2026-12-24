--!strict
--- What the anti-cheat found about somebody, on their page among the players. Not there when that is nothing.

local Client = script.Parent.Parent.Parent.Parent
local AntiCheat = require(Client.Stores.AntiCheat)
local Button = require(Client.Components.Button)
local Context = require(script.Parent.Parent.Context)
local Counter = require(Client.Components.Counter)
local Label = require(Client.Components.Label)
local Legend = require(Client.Components.Legend)
local Meter = require(Client.Components.Meter)
local New = require(Client.Core.New)
local Parts = require(script.Parent.Parent.Parts)
local Pieces = require(script.Parent.Pieces)
local Points = require(script.Parent.Points)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Views = require(Client.Parent.Shared.AntiCheatTypes)
local Words = require(script.Parent.Parent.Words)

type Details = Views.Details

return function(scope: Scope.Scope, context: Context.Context, userId: number, parent: Instance, order: number)
	local isWanted = State.computed(scope, { context.Open, Session.Catalog }, function(isOpen, catalog)
		return isOpen and catalog.Queries.acperson == true
	end)
	local following = scope:Child()
	scope:Add(isWanted:observe(function(wanted)
		following:Clear()
		if wanted then
			following:Add(AntiCheat.Follow("Details", userId))
		end
	end))

	local empty: Details = {
		IsOn = true,
		UserId = userId,
		Families = {},
		HistoryStep = 20,
		Timeline = {},
		Frozen = 0,
		Allowed = {},
	}
	local details = State.computed(scope, { AntiCheat.Details.Data }, function(data: Details?): Details
		return if data and data.Person and data.Person.UserId == userId then data else empty
	end)
	local section = Parts.Section(scope, parent, order, "Anti-cheat", {
		Visible = State.computed(scope, { details }, function(data: Details)
			return #data.Timeline > 0
		end),
	})
	local card = Pieces.Card(scope, section, 1)
	local function read(get: (person: Views.Person) -> string): State.State<string>
		return State.computed(scope, { details }, function(data: Details)
			return if data.Person then get(data.Person) else ""
		end)
	end
	local latest = Label(scope, {
		Text = read(function(person)
			return person.Latest or ""
		end),
		Props = { Name = "Latest", LayoutOrder = 1 },
	})
	Shape.fill(scope).Parent = latest
	New(scope, "Frame", {
		Name = "Line",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = card,
	}, {
		Shape.row(scope, 2),
		latest,
		Counter(scope, {
			Text = read(function(person)
				return tostring(person.Total)
			end),
			Font = "SemiBold",
			Props = { Name = "Total", LayoutOrder = 2 },
		}) :: Instance,
	})
	Meter(scope, {
		Content = State.computed(
			scope,
			{ details, Points.Colors },
			function(data: Details, colors): Meter.Content
				if not data.Person then
					return { Max = 1, Parts = {} }
				end
				return Points.Content(
					data.Person,
					data.Families,
					colors,
					if data.ToNotice then data.ToNotice.Needed else nil,
					if data.ToRemoval then data.ToRemoval.Needed else nil
				)
			end
		),
		Props = { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 6), Parent = card },
	})
	Legend(scope, {
		Items = State.computed(
			scope,
			{ details, Points.Colors },
			function(data: Details, colors): { Legend.Item }
				return if data.Person then Points.Used({ data.Person }, data.Families, colors) else {}
			end
		),
		Props = { LayoutOrder = 3, Parent = card },
	})
	Pieces.Text(
		scope,
		card,
		4,
		State.computed(scope, { details, context.Now }, function(data: Details, now)
			local person = data.Person
			return if person and person.LatestAt
				then `{Words.count(person.Seen, "incident")} in 10 minutes, the last one {string.lower(
					Words.ago(person.LatestAt, now)
				)}`
				else ""
		end),
		"Secondary"
	)
	Button(scope, {
		Label = "See what was found",
		OnActivated = function()
			AntiCheat.Open(userId)
		end,
		Props = { Name = "Why", LayoutOrder = 5, Parent = card },
	})
end
