--!strict
--[[
	Asks for the rest of a command and runs it. Who it is about is already known.

		Form(scope, {
			Place = "156 ban",                          -- what was entered is kept under this
			Command = ban,
			Fixed = { [1] = State.value("@Bob") },
			OnDone = close,
			Parent = parent,
		})

	Shows the line that will be sent, because the same line works in the command bar and in chat.
]]

local Client = script.Parent.Parent.Parent
local Shared = Client.Parent.Shared
local Actions = require(script.Parent.Actions)
local Autocomplete = require(Shared.Autocomplete)
local Button = require(Client.Components.Button)
local Choices = require(Client.Components.Choices)
local Describe = require(Shared.Describe)
local Device = require(Client.Core.Device)
local Duration = require(Shared.Duration)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Panel = require(Client.Stores.Panel)
local Parts = require(script.Parent.Parts)
local People = require(Client.Stores.People)
local Reveal = require(Client.Components.Reveal)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local Types = require(Shared.Types)

type Scope = Scope.Scope

export type Options = {
	Place: string,
	Command: Types.CatalogCommand,
	--- Arguments that can't be changed here, by position.
	Fixed: { [number]: State.State<string> },
	--- It worked.
	OnDone: (() -> ())?,
	Parent: Instance,
}

--- Lengths of time offered for durations.
local LENGTHS: { Choices.Item } = {
	{ Id = "10m", Label = "10 min" },
	{ Id = "1h", Label = "1 hour" },
	{ Id = "1d", Label = "1 day" },
	{ Id = "7d", Label = "7 days" },
	{ Id = "30d", Label = "30 days" },
	{ Id = "perm", Label = "Permanent" },
}
local OTHER = "other"
--- What a dangerous command starts with instead of lasting forever, which has to be chosen.
local SAFE_LENGTH = "1d"

--- More values than this are searched instead of all shown.
local MAX_CHOICES = 8

--- Values to choose from for an argument, or nil when anything can be typed.
local function valuesFor(
	arg: Types.ArgSpec,
	catalog: Types.Catalog,
	world: Autocomplete.World
): { Choices.Item }?
	local items: { Choices.Item } = {}
	if arg.Type == "role" then
		for _, role in catalog.Roles do
			if role.Level < catalog.Role.Level then
				table.insert(items, { Id = role.Id, Label = role.Name, Dot = Theme.hex(role.Color) })
			end
		end
	elseif arg.Type == "team" then
		for _, team in world.Teams do
			local color = team.Color
			table.insert(items, {
				Id = team.Name,
				Label = team.Name,
				Dot = if color then Theme.hex(color) else nil,
			})
		end
	elseif arg.Type == "player" or arg.Type == "players" or arg.Type == "user" then
		for _, person in world.People do
			table.insert(items, { Id = `@{person.Name}`, Label = person.DisplayName })
		end
		for _, value in arg.Options or {} do
			table.insert(items, { Id = value, Label = (string.gsub(value, "^%l", string.upper)) })
		end
	else
		local values = arg.Options
			or (if arg.Type == "boolean" then { "on", "off" } else catalog.Lists[arg.Type])
		for _, value in values or {} do
			local label = string.gsub(value, "^%l", string.upper)
			local words = arg.Words and arg.Words[value]
			table.insert(items, { Id = value, Label = if words then `{label}: {words}` else label })
		end
	end
	return if #items > 0 then items else nil
end

local function lengthsFor(arg: Types.ArgSpec): { Choices.Item }
	local items = {}
	for _, item in LENGTHS do
		local seconds = Duration.Parse(item.Id) :: number
		if seconds >= (arg.Min or 0) and seconds <= (arg.Max or math.huge) then
			table.insert(items, item)
		end
	end
	table.insert(items, { Id = OTHER, Label = "Other" })
	return items
end

return function(scope: Scope, options: Options): Frame
	local command = options.Command
	local kept = Panel.Form:get()
	local entered = if kept and kept.Place == options.Place then kept.Values else {}

	--- Whether an argument would last forever when it is left out, in a command that is hard to undo.
	local function needsLength(arg: Types.ArgSpec): boolean
		return arg.Type == "duration"
			and command.Dangerous
			and arg.Default ~= nil
			and Duration.Parse(arg.Default) == Duration.PERMANENT
	end

	--- What was typed or chosen for each argument that is asked for.
	local values: { [number]: State.State<string> } = {}
	local all: { State.State<string> } = {}
	for index, arg in command.Args do
		local value = options.Fixed[index]
		if not value then
			local own = State.value(entered[index] or if needsLength(arg) then SAFE_LENGTH else "")
			scope:Add(own:onChange(function(text)
				local form = Panel.Form:get()
				if form and form.Place == options.Place then
					local copy = table.clone(form.Values)
					copy[index] = text
					Panel.Form:set({ Place = form.Place, Values = copy })
				end
			end))
			values[index] = own
			value = own
		end
		table.insert(all, value)
	end

	local line = State.computed(scope, all, function(...)
		return Actions.Compose(command, { ... })
	end)
	local lacksLength = State.computed(scope, all, function(...: string)
		for index, text in { ... } do
			if text == "" and needsLength(command.Args[index]) then
				return true
			end
		end
		return false
	end)
	--- Why it can't be sent yet, or "".
	local problem = State.computed(
		scope,
		{ line, lacksLength, Session.Catalog, People.World },
		function(text, isLacking, catalog, world): string
			if isLacking then
				return "Enter how long it lasts."
			elseif #text > catalog.Interface.MaxInputLength then
				return "This is too long to send at once. Shorten it or select fewer players."
			end
			local completion = Autocomplete.Complete({
				Text = text,
				Cursor = -1,
				Catalog = catalog,
				World = world,
			})
			return completion.Problem or ""
		end
	)

	local busy = State.value(false)
	local shake = Motion.spring(scope, 0, Motion.Shake)
	local function submit(from: Vector2?)
		if busy:get() then
			return
		elseif problem:get() ~= "" then
			shake:Push(Motion.SHAKE_SPEED)
			return
		end
		busy:set(true)
		task.spawn(function()
			local results = Runner.Run(line:get(), from)
			if scope:IsDestroyed() then
				return
			end
			busy:set(false)
			local worked = results ~= nil
			for _, result in results or {} do
				worked = worked and result.Ok
			end
			if worked and options.OnDone then
				options.OnDone()
			elseif results and not worked then
				shake:Push(Motion.SHAKE_SPEED)
			end
		end)
	end

	local root: Frame = New(scope, "Frame", {
		Name = "Form",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		Position = State.computed(scope, { shake.Value }, function(pixels)
			return UDim2.fromOffset(pixels, 0)
		end),
		Parent = options.Parent,
	}, {
		Shape.corner(scope, "Control"),
		Shape.padding(scope, 3, 3),
		Shape.column(scope, 3),
		Label(scope, {
			Text = command.Description,
			Wrapped = true,
			Color = "Secondary",
			Props = { Name = "Description", LayoutOrder = 0 },
		}) :: Instance,
	})

	--- The first field that takes text, which gets the focus when there is a keyboard.
	local first: TextBox? = nil

	local function typed(parent: Instance, order: number, arg: Types.ArgSpec, value: State.State<string>)
		local hint = Describe.Argument(arg)
		local field = TextField(scope, {
			Text = value,
			Placeholder = string.gsub(hint, "%.$", ""),
			MaxLength = arg.MaxLength,
			OnSubmit = function()
				submit()
			end,
			Props = { LayoutOrder = order, Parent = parent },
		})
		first = first or field.Box
	end

	for index, arg in command.Args do
		local value = values[index]
		if not value then
			continue
		end
		local canSkip = (arg.Optional or arg.Default ~= nil) and not needsLength(arg)
		local part: Frame = New(scope, "Frame", {
			Name = arg.Name,
			LayoutOrder = index,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = root,
		}, {
			Shape.column(scope, 1.5),
			Label(scope, {
				Text = (string.gsub(arg.Name, "^%l", string.upper))
					.. (if canSkip then " (optional)" else ""),
				Size = "Small",
				Font = "Medium",
				Props = { Name = "Heading", LayoutOrder = 0 },
			}) :: Instance,
		})
		--- What is used, which is the default until something is chosen.
		local chosen = State.computed(scope, { value }, function(text)
			return if text == "" then arg.Default or "" else text
		end)
		local function choose(id: string)
			value:set(if canSkip and id == value:get() then "" else id)
		end

		if arg.Type == "duration" then
			local lengths = lengthsFor(arg)
			local function isOffered(text: string): boolean
				for _, item in lengths do
					if item.Id == text then
						return true
					end
				end
				return text == ""
			end
			local isOther =
				State.value(not isOffered(value:get()) or (value:get() == "" and needsLength(arg)))
			Choices(scope, {
				Items = lengths,
				Selected = State.computed(scope, { isOther, chosen }, function(other, id)
					return if other then OTHER else id
				end),
				OnSelected = function(id)
					isOther:set(id == OTHER)
					if id == OTHER then
						value:set("")
					else
						choose(id)
					end
				end,
				Props = { LayoutOrder = 1, Parent = part },
			})
			Reveal(scope, {
				Open = isOther,
				Build = function(own, parent)
					local field = TextField(own, {
						Text = value,
						Placeholder = "Such as 45m, 12h or 3d",
						OnSubmit = function()
							submit()
						end,
						Props = { Parent = parent },
					})
					if Device.Input:get() == "mouse" then
						own:Delay(0, function()
							field.Box:CaptureFocus()
						end)
					end
				end,
				Props = { LayoutOrder = 2, Parent = part },
			})
			continue
		end

		local items = State.computed(
			scope,
			{ Session.Catalog, People.World },
			function(catalog, world): { Choices.Item }
				return valuesFor(arg, catalog, world) or {}
			end
		)
		if #items:get() > MAX_CHOICES then
			typed(part, 1, arg, value)
			Choices(scope, {
				Items = State.computed(
					scope,
					{ items, value },
					function(offered: { Choices.Item }, text): { Choices.Item }
						local found = {} :: { Choices.Item }
						for _, item in offered do
							if #found < MAX_CHOICES and Parts.Matches(`{item.Id} {item.Label}`, text) then
								table.insert(found, item)
							end
						end
						return found
					end
				),
				Selected = chosen,
				OnSelected = choose,
				Props = { LayoutOrder = 2, Parent = part },
			})
		elseif #items:get() > 0 then
			Choices(scope, {
				Items = items,
				Selected = chosen,
				OnSelected = choose,
				Props = { LayoutOrder = 1, Parent = part },
			})
		else
			typed(part, 1, arg, value)
		end
	end

	Label(scope, {
		Text = State.computed(scope, { line, Session.Catalog }, function(text, catalog)
			return catalog.Interface.Prefix .. text
		end),
		Font = "Mono",
		Size = "Small",
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "Preview", LayoutOrder = 100 },
	}).Parent =
		root

	local send: TextButton
	send = Button(scope, {
		Label = State.computed(scope, { busy }, function(isBusy)
			return if isBusy then "Sending" else Actions.Verb(command)
		end),
		Variant = if command.Dangerous then "danger" else "primary",
		Disabled = State.computed(scope, { problem, busy }, function(text, isBusy)
			return text ~= "" or isBusy
		end),
		OnActivated = function()
			submit(Measure.center(send))
		end,
		Props = { Name = "Send", LayoutOrder = 1 },
	}) :: TextButton
	New(scope, "Frame", {
		Name = "End",
		LayoutOrder = 101,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = root,
	}, {
		Shape.row(scope, 3),
		send :: Instance,
		New(scope, "Frame", { Name = "Why", LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Label(scope, {
				Text = problem,
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { Name = "Problem" },
			}) :: Instance,
		}),
	})

	if first and Device.Input:get() == "mouse" then
		local box: TextBox = first
		scope:Delay(0, function()
			box:CaptureFocus()
		end)
	end
	return root
end
