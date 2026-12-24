--!strict
--- The details of a custom command or a scheduled event: its fields, how it is doing, and what can be done with it.

local Client = script.Parent.Parent.Parent.Parent
local Shared = Client.Parent.Shared
local Automation = require(Client.Stores.Automation)
local Button = require(Client.Components.Button)
local Context = require(script.Parent.Parent.Context)
local Groups = require(Shared.Groups)
local Header = require(script.Parent.Parent.Header)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Parser = require(Shared.Parser)
local Parts = require(script.Parent.Parent.Parts)
local Questions = require(Client.Stores.Questions)
local Reveal = require(Client.Components.Reveal)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local StepList = require(script.Parent.StepList)
local Steps = require(Shared.Automation.Steps)
local Switch = require(Client.Components.Switch)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local TimingFields = require(script.Parent.TimingFields)
local Types = require(Shared.Types)
local Windows = require(Client.Stores.Windows)
local Words = require(script.Parent.Parent.Words)

type Draft = Automation.Draft

local MAX_NAME = { commands = 20, events = 30 }
local MAX_DESCRIPTION = 120

--- A button that knows where it is on the screen and doesn't block what called it.
local function button(
	scope: Scope.Scope,
	order: number,
	label: State.Can<string>,
	variant: Button.Variant,
	action: (from: Vector2) -> (),
	props: New.Properties?
): TextButton
	local root: TextButton
	root = Button(scope, {
		Label = label,
		Variant = variant,
		OnActivated = function()
			task.spawn(action, Measure.center(root))
		end,
		Props = props,
	}) :: TextButton
	root.LayoutOrder = order
	return root
end

local function buttonRow(scope: Scope.Scope, order: number, buttons: { Instance }): Frame
	return New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, { Shape.padding(scope, 1, 0, 0, 0), Shape.row(scope, 2, { Wraps = true }), table.unpack(buttons) })
end

--- The first command among steps that asks before it runs, or nil.
local function findAsking(steps: { string }): string?
	for _, step in steps do
		local command = if Steps.GetWait(step) then nil else Session.FindCommand(Steps.GetName(step))
		if command and command.Dangerous then
			return command.Name
		elseif command and command.AsksForGroups then
			for _, token in Parser.Tokenize(step) do
				if Groups.Find(token.Value) then
					return command.Name
				end
			end
		end
	end
	return nil
end

--- How an event is doing, with what can be done about it.
local function addStatus(
	scope: Scope.Scope,
	context: Context.Context,
	draft: Draft,
	entry: State.State<any>,
	parent: Instance
)
	local id = draft.Id :: string
	local section = Parts.Section(scope, parent, 1, "Right now")
	local isPaused = State.computed(scope, { entry }, function(event)
		return event ~= nil and (event.IsPaused or event.PausedHere ~= nil)
	end)
	Parts.Fact(
		scope,
		section,
		1,
		"Next",
		State.computed(scope, { entry, context.Now }, function(event, now): string
			if not event then
				return ""
			elseif event.IsRunning then
				return "It is running now"
			elseif event.IsPaused then
				return "Paused"
			elseif event.PausedHere then
				return "Paused in this server"
			elseif not event.Next then
				return "Not in this server any more"
			end
			return `In {Words.left(event.Next, now)}, {Words.soon(event.Next)}`
		end)
	)
	Parts.Fact(
		scope,
		section,
		2,
		"Last",
		State.computed(scope, { entry, context.Now }, function(event, now): string
			local last = if event then event.Last else nil
			if not last then
				return "Not yet in this server"
			end
			return `{Words.ago(last.At, now)}: {last.Text}`
		end)
	)
	Parts.Fact(
		scope,
		section,
		3,
		"Rights of",
		State.computed(scope, { entry }, function(event): string
			return if event then event.ByName else ""
		end)
	)
	local why = State.computed(scope, { entry }, function(event): string
		return if event and event.PausedHere and not event.IsPaused then event.PausedHere else ""
	end)
	Reveal(scope, {
		Open = State.computed(scope, { why }, function(text)
			return text ~= ""
		end),
		Build = function(own, content)
			local last: string = why:get()
			Parts.Note(
				own,
				content,
				1,
				"Warning",
				State.computed(own, { why }, function(text): string
					last = if text ~= "" then text :: string else last
					return last
				end)
			)
		end,
		Props = { LayoutOrder = 4, Parent = section },
	})
	buttonRow(scope, 5, {
		button(scope, 1, "Run now", "secondary", function(from)
			local event = entry:get()
			local agreed = not (event and event.Asks)
				or Questions.Ask({
					Title = `Run {event.Name}?`,
					Text = `{event.Asks} is in it, which is hard to undo or affects many players.`,
					ConfirmLabel = "Run now",
					Danger = true,
					From = from,
				})
			if agreed then
				Automation.Do("events", `runevent {id}`, from)
			end
		end),
		button(
			scope,
			2,
			State.computed(scope, { isPaused }, function(paused)
				return if paused then "Let it go on" else "Pause"
			end),
			"secondary",
			function(from)
				Automation.Do(
					"events",
					if isPaused:get() then `resumeevent {id}` else `pauseevent {id}`,
					from
				)
			end
		),
	}).Parent =
		section
end

--- Lets commands run without asking, where one of the steps would ask.
local function addUnasked(scope: Scope.Scope, draft: Draft, parent: Instance)
	local asking = State.computed(scope, { draft.Steps, Session.Catalog }, function(): string?
		return findAsking(Automation.GetSteps(draft))
	end)
	Reveal(scope, {
		Open = State.computed(scope, { asking }, function(name)
			return name ~= nil
		end),
		Build = function(own, content)
			local last = asking:get()
			New(own, "Frame", {
				Name = "Unasked",
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				BackgroundColor3 = Theme.color("Raised"),
				BackgroundTransparency = 0,
				Parent = content,
			}, {
				Shape.corner(own, "Control"),
				Shape.padding(own, 2, 3),
				Shape.row(own, 3),
				New(
					own,
					"Frame",
					{ Name = "Words", LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y },
					{
						Shape.fill(own),
						Shape.column(own, 0.5),
						Label(own, {
							Text = "Run it without asking",
							Font = "Medium",
							Wrapped = true,
							Props = { LayoutOrder = 1 },
						}) :: Instance,
						Label(own, {
							Text = State.computed(own, { asking }, function(name)
								last = name or last
								return `{last} asks before it runs, and nobody is there to answer.`
							end),
							Size = "Small",
							Color = "Secondary",
							Wrapped = true,
							Props = { LayoutOrder = 2 },
						}) :: Instance,
					}
				),
				Switch(own, {
					On = draft.Unasked,
					Label = "Run it without asking",
					OnChanged = function(on)
						draft.Unasked:set(on)
					end,
					Props = { LayoutOrder = 2 },
				}) :: Instance,
			})
		end,
		Props = { LayoutOrder = 2, Parent = parent },
	})
end

return function(scope: Scope.Scope, context: Context.Context, draft: Draft, parent: Frame)
	local kind = draft.Kind
	local isEvent = kind == "events"
	local query = Automation.GetQuery(kind)
	local entry = State.computed(scope, { query.Data }, function(): any?
		return Automation.Find(kind, draft.Id)
	end)
	--- The catalog with only what can be a step.
	local usable = State.computed(
		scope,
		{ Session.Catalog, query.Data },
		function(catalog, data): Types.Catalog
			if not data or not data.Usable then
				return catalog
			end
			local allowed: { [string]: boolean } = {}
			for _, name in data.Usable do
				allowed[name] = true
			end
			local some = table.clone(catalog)
			some.Commands = {}
			for _, command in catalog.Commands do
				if allowed[command.Name] then
					table.insert(some.Commands, command)
				end
			end
			return some
		end
	)
	local isDirty = State.computed(
		scope,
		{ draft.Name, draft.Description, draft.Steps, draft.Timing, draft.Unasked, draft.Original },
		function()
			return Automation.IsDirty(draft)
		end
	)
	local busy = State.value(false)

	-- What stopped working can be saved as it is, which makes it that of whoever does.
	local isStuck = State.computed(scope, { entry }, function(saved)
		return saved ~= nil and (saved.PausedHere ~= nil or saved.Off ~= nil)
	end)
	local save: TextButton
	save = Button(scope, {
		Label = State.computed(scope, { isDirty, busy, isStuck }, function(dirty, isBusy, stuck)
			return if isBusy
				then "Saving"
				elseif dirty or not draft.Id then "Save"
				elseif stuck then "Save again"
				else "Saved"
		end),
		Variant = "primary",
		Disabled = State.computed(scope, { isDirty, busy, isStuck }, function(dirty, isBusy, stuck)
			return isBusy or not (dirty or stuck)
		end),
		OnActivated = function()
			busy:set(true)
			task.spawn(function()
				Automation.Save(kind, Measure.center(save))
				busy:set(false)
			end)
		end,
	}) :: TextButton
	Header(scope, context, {
		Title = State.computed(scope, { draft.Name }, function(name)
			return if name ~= "" then name elseif isEvent then "New event" else "New command"
		end),
		Font = State.computed(
			scope,
			{ draft.Name, Theme.font("SemiBold"), Theme.font("MonoMedium") },
			function(name, plain, mono): Font
				return if isEvent or name == "" then plain else mono
			end
		),
		Subtitle = State.computed(scope, { entry, context.Now }, function(saved, now)
			return if saved
				then `By {saved.ByName}, {string.lower(Words.ago(saved.At, now))}`
				else "Not saved yet"
		end),
		Tools = { save },
		OnBack = function()
			task.spawn(Automation.Close, kind, nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)

	-- What the server said about the whole. What it said about one step is shown there.
	local failure = State.computed(scope, { draft.Failure, entry }, function(said, saved): string
		if said and not said.Step then
			return said.Text
		end
		return if saved and saved.Off then `Nobody can use this here. {saved.Off}` else ""
	end)
	local failed: Frame = New(scope, "Frame", {
		Name = "Failure",
		LayoutOrder = 0,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = State.computed(scope, { failure }, function(text)
			return text ~= ""
		end),
		Parent = column,
	}, { Shape.padding(scope, 0, 4) })
	Parts.Note(scope, failed, 1, "Warning", failure)
	scope:Add(draft.Failure:onChange(function(said)
		if said and not said.Step then
			column.CanvasPosition = Vector2.zero
		end
	end))

	if isEvent and draft.Id then
		addStatus(scope, context, draft, entry, column)
	end

	local naming = Parts.Section(scope, column, 2, "Name")
	TextField(scope, {
		Text = draft.Name,
		Placeholder = if isEvent then "Such as Evening fireworks" else "One word, such as bossfight",
		MaxLength = MAX_NAME[kind],
		Props = { LayoutOrder = 1, Parent = naming },
	})
	if isEvent then
		local timing = Parts.Section(scope, column, 3, "When")
		TimingFields(scope, draft, { LayoutOrder = 1, Parent = timing })
	else
		TextField(scope, {
			Text = draft.Description,
			Placeholder = "What it does, if you like",
			MaxLength = MAX_DESCRIPTION,
			Props = { LayoutOrder = 2, Parent = naming },
		})
	end

	local doing = Parts.Section(scope, column, 4, "What it does, step by step")
	StepList(scope, { Draft = draft, Catalog = usable, Props = { LayoutOrder = 1, Parent = doing } })
	if isEvent then
		addUnasked(scope, draft, doing)
	else
		local using = Parts.Section(scope, column, 5, "How to use it")
		Parts.CopyBox(
			scope,
			using,
			1,
			State.computed(scope, { draft.Name, draft.Steps, Session.Catalog }, function(name, _, catalog)
				local shown = if string.find(name, "%S") then string.lower(name) else "name"
				local args = Steps.GetArgs(Automation.GetSteps(draft), Session.FindArgs)
				return catalog.Interface.Prefix .. Parser.Usage(shown, args)
			end),
			"Mono"
		)
		Label(scope, {
			Text = "Write {player} or {text} in a step to ask for it each time. Everyone needs the right to use all"
				.. " of the steps, or nothing runs.",
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { LayoutOrder = 2, Parent = using },
		})
	end

	-- Leaves some room below the last buttons.
	New(scope, "Frame", { Name = "End", LayoutOrder = 9, Size = UDim2.fromOffset(0, 1), Parent = column })
	if draft.Id then
		local id = draft.Id
		local more = Parts.Section(scope, column, 6)
		buttonRow(scope, 1, {
			button(scope, 1, "Run it", "secondary", function(from)
				if #Steps.GetPlaceholders(Automation.GetSteps(draft)) > 0 then
					Windows.OpenBar(`{id} `, from)
				else
					Runner.Run(id, from)
				end
			end, { Visible = not isEvent }),
			button(scope, 2, "Make a copy", "secondary", function(from)
				local saved = entry:get()
				if saved then
					Automation.New(kind, from, saved)
				end
			end),
			button(scope, 3, "Delete", "ghost", function(from)
				Automation.Delete(kind, id, from)
			end),
		}).Parent =
			more
	end
end
