--!strict
--- One check: what it looks for, where it stands and why, and how far it may go.

local Client = script.Parent.Parent.Parent.Parent
local AntiCheat = require(Client.Stores.AntiCheat)
local Button = require(Client.Components.Button)
local Checks = require(script.Parent.Checks)
local Choices = require(Client.Components.Choices)
local Context = require(script.Parent.Parent.Context)
local EmptyState = require(Client.Components.EmptyState)
local Header = require(script.Parent.Parent.Header)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local Meter = require(Client.Components.Meter)
local Modes = require(script.Parent.Modes)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Parts = require(script.Parent.Parent.Parts)
local Pieces = require(script.Parent.Pieces)
local Question = require(script.Parent.Question)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Views = require(Client.Parent.Shared.AntiCheatTypes)
local Words = require(script.Parent.Parent.Words)

type Check = Views.Check

local function find(overview: Views.Overview?, id: string): Check?
	for _, check in if overview then overview.Checks else {} do
		if check.Id == id then
			return check
		end
	end
	return nil
end

--- Everything about a check that is known.
local function fill(scope: Scope.Scope, context: Context.Context, parent: Frame, check: State.State<Check>)
	local function read(get: (check: Check) -> any): any
		return State.computed(scope, { check }, get)
	end
	local id = check:get().Id
	local column = Parts.Column(scope, context, parent, 5)
	local canConfigure = Pieces.CanUse(scope, "acmode")

	local main = Parts.Section(scope, column, 1)
	Pieces.Text(
		scope,
		main,
		1,
		read(function(current)
			return `Finds somebody who {string.gsub(current.About, "^%u", string.lower)}.`
		end)
	)
	local state = Pieces.Card(scope, main, 2, { Name = "State" })
	New(scope, "Frame", {
		Name = "Line",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = state,
	}, {
		Shape.row(scope, 2),
		New(scope, "Frame", {
			Name = "Dot",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(10, 10),
			BackgroundColor3 = Motion.follow(scope, Checks.ToneColor(scope, check), Motion.Fade),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }),
		Label(scope, {
			Text = read(function(current)
				return current.State
			end),
			Font = "SemiBold",
			Props = { Name = "State", LayoutOrder = 2 },
		}) :: Instance,
	})
	Meter(scope, {
		Content = State.computed(scope, { check, Theme.color("Accent") }, Checks.Progress),
		Props = {
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 6),
			Visible = read(function(current)
				return current.Progress ~= nil
			end),
			Parent = state,
		},
	})
	Pieces.Text(
		scope,
		state,
		3,
		read(function(current)
			return current.Detail or ""
		end),
		"Secondary",
		{
			Visible = read(function(current)
				return current.Detail ~= nil
			end),
		}
	)
	Pieces.Text(
		scope,
		state,
		4,
		read(function(current)
			return if current.Incidents == 0
				then "Nothing found in the last 24 hours."
				else `{Words.count(current.Incidents, "incident")} in the last 24 hours.`
		end),
		"Secondary"
	)
	local function run(mode: string): (from: Vector2) -> ()
		return function(from)
			Pieces.Run(`acmode {id} {mode}`, from)
		end
	end
	local function button(
		label: State.Can<string>,
		mode: string,
		order: number,
		visible: State.State<boolean>
	): Instance
		local root: TextButton
		root = Button(scope, {
			Label = label,
			OnActivated = function()
				run(mode)(Measure.center(root))
			end,
			Props = { Name = mode, LayoutOrder = order, Visible = visible },
		}) :: TextButton
		return root :: Instance
	end
	local canAct = read(function(current)
		return current.Tone == "busy" or current.IsSuspended
	end)
	local isChanged = read(function(current)
		return current.IsChanged
	end)
	Pieces.Buttons(scope, state, 5, {
		button(
			read(function(current)
				return if current.IsSuspended then "Let it act again" else "Let it act now"
			end),
			"on",
			1,
			canAct
		),
		button("Back to the default", "default", 2, isChanged),
	}, {
		Visible = State.computed(scope, { canConfigure, canAct, isChanged }, function(can, first, second)
			return can and (first or second)
		end),
	})

	Pieces.Text(
		scope,
		state,
		6,
		read(function(current)
			local about = Modes.Describe(current.Mode).About
			return if current.IsSuspended
				then `Only let it act again if they were all cheating. {about}`
				else `It then stops learning what is normal in your game. {about}`
		end),
		"Secondary",
		{
			Name = "Follows",
			Visible = State.computed(scope, { canConfigure, canAct }, function(can, act)
				return can and act
			end),
		}
	)

	Reveal(scope, {
		Open = read(function(current)
			return current.Question ~= nil
		end),
		Build = function(own, content)
			Question(own, content, 1, check)
		end,
		Props = { LayoutOrder = 3, Parent = main },
	})

	local far = Parts.Section(scope, column, 2, "How far it may go")
	-- Those who can't change it read what it is, without anything that looks like a button.
	Label(scope, {
		Text = read(function(current)
			return Modes.Describe(current.Mode).Label
		end),
		Font = "SemiBold",
		Props = {
			Name = "Mode",
			LayoutOrder = 1,
			Visible = State.computed(scope, { canConfigure }, function(can)
				return not can
			end),
			Parent = far,
		},
	})
	local mode = read(function(current)
		return current.Mode
	end)
	Choices(scope, {
		Items = read(function(current): { Choices.Item }
			local items: { Choices.Item } = {}
			for _, name in current.Modes do
				table.insert(items, { Id = name, Label = Modes.Describe(name).Label })
			end
			return items
		end),
		Selected = mode,
		OnSelected = function(name, from)
			if canConfigure:get() and name ~= mode:get() then
				run(name)(from)
			end
		end,
		Props = { LayoutOrder = 1, Visible = canConfigure, Parent = far },
	})
	Pieces.Text(
		scope,
		far,
		2,
		read(function(current)
			local about = Modes.Describe(current.Mode).About
			return if current.Mode == current.DefaultMode
				then about
				else `{about} The default is "{Modes.Describe(current.DefaultMode).Label}".`
		end),
		"Secondary"
	)
	New(scope, "Frame", { Name = "End", LayoutOrder = 9, Size = UDim2.new(1, 0, 0, 1), Parent = column })
end

return function(scope: Scope.Scope, context: Context.Context, id: string, parent: Frame)
	local overview = AntiCheat.Overview.Data
	--- What was last known, so that nothing goes blank while the overview is on its way.
	local last = find(overview:get(), id)
	local check = State.computed(scope, { overview }, function(data: Views.Overview?): Check?
		last = find(data, id) or last
		return last
	end)
	Header(scope, context, {
		Title = State.computed(scope, { check }, function(current: Check?)
			return if current then current.Name else id
		end),
		Subtitle = State.computed(
			scope,
			{ overview, check },
			function(data: Views.Overview?, current: Check?): string
				for _, family in if data and current then data.Families else {} do
					if current and family.Id == current.Family then
						return family.Name
					end
				end
				return ""
			end
		),
		OnBack = function()
			AntiCheat.Show(nil)
		end,
		Props = { Parent = parent },
	})
	local isKnown = State.computed(scope, { check }, function(current)
		return current ~= nil
	end)
	local contents = scope:Child()
	scope:Add(isKnown:observe(function(known)
		contents:Clear()
		if known then
			fill(contents, context, parent, check :: State.State<any>)
		else
			EmptyState(contents, { Loading = true, Title = "Loading the check", Props = { Parent = parent } })
		end
	end))
end
