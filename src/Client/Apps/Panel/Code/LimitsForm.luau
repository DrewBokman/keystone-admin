--!strict
--[[
	Chooses limits: a preset, and each of them on its own for who wants to. Every one says what it does.

		LimitsForm(scope, {
			Limits = limits,          -- a state with CodeLimits.Limits
			Maximum = maximum,        -- a state with what Config allows, 0 for anything
			OnChanged = function(limits) ... end,
			Parent = section,
			Order = 2,
		})
]]

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Choices = require(Client.Components.Choices)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)

type Limits = CodeLimits.Limits
type Field = CodeLimits.Field

export type Options = {
	Limits: State.State<Limits>,
	Maximum: State.State<Limits>,
	OnChanged: (limits: Limits) -> (),
	Parent: Instance,
	Order: number,
}

--- Of a field for a number.
local FIELD_WIDTH = 112

local function write(value: number): string
	return if value == 0 then "" else CodeLimits.Number(value)
end

local function fieldRow(scope: Scope.Scope, options: Options, field: Field, order: number, parent: Instance)
	local current = State.computed(scope, { options.Limits }, function(limits: any): number
		return limits[field.Id]
	end)
	local text = State.value(write(current:get()))
	local problem = State.value("")
	--- Reads what was typed. Nil when it can't be used.
	local function read(typed: string): number?
		local entered = string.lower(string.match(typed, "^%s*(.-)%s*$") :: string)
		if entered == "" and field.Always then
			problem:set("This one always needs a number.")
			return nil
		end
		local parsed, reason =
			CodeLimits.Parse(`{field.Key}={if entered == "" then "none" else entered}`, options.Limits:get())
		if not parsed then
			-- What the command calls it isn't what the label here says.
			problem:set((string.gsub(reason :: string, `^{field.Key} `, "It ")))
			return nil
		end
		local most = (options.Maximum:get() :: any)[field.Id]
		local value = (parsed :: any)[field.Id]
		if most > 0 and (value == 0 or value > most) then
			problem:set(`Config.luau allows at most {CodeLimits.Number(most)} here.`)
			return nil
		end
		problem:set("")
		return value
	end
	scope:Add(text:onChange(function(typed)
		local value = read(typed)
		if value and value ~= current:get() then
			local limits: any = table.clone(options.Limits:get())
			limits[field.Id] = value
			options.OnChanged(limits)
		end
	end))
	scope:Add(current:onChange(function(value)
		-- Not while it is what someone is typing, such as "5." on the way to "5.5".
		if read(text:get()) ~= value then
			text:set(write(value))
			problem:set("")
		end
	end))

	New(scope, "Frame", {
		Name = field.Id,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Shape.row(scope, 3, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		New(scope, "Frame", { Name = "Words", LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Shape.column(scope, 0.5),
			Label(scope, {
				Text = `{field.Label} ({field.Unit})`,
				Font = "Medium",
				Wrapped = true,
				Props = { Name = "Title", LayoutOrder = 1 },
			}) :: Instance,
			Label(scope, {
				Text = field.Explain,
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { Name = "Explain", LayoutOrder = 2 },
			}) :: Instance,
			Label(scope, {
				Text = problem,
				Size = "Small",
				Color = "Danger",
				Wrapped = true,
				Props = {
					Name = "Problem",
					LayoutOrder = 3,
					Visible = State.computed(scope, { problem }, function(is)
						return is ~= ""
					end),
				},
			}) :: Instance,
		}),
		TextField(scope, {
			Text = text,
			Placeholder = if field.Always then "Number" else "No limit",
			MaxLength = 16,
			Props = {
				LayoutOrder = 2,
				Size = State.computed(scope, { Theme.Control }, function(height)
					return UDim2.fromOffset(FIELD_WIDTH, height)
				end),
			},
		}).Root,
	})
end

return function(scope: Scope.Scope, options: Options): Frame
	local preset = State.computed(scope, { options.Limits, options.Maximum }, CodeLimits.PresetOf)
	--- Open from the start for limits that no preset has.
	local isOpen = State.value(preset:get() == nil)
	local items: { Choices.Item } = {}
	for _, entry in CodeLimits.Presets do
		table.insert(items, { Id = entry.Id, Label = entry.Label })
	end

	local root: Frame = New(scope, "Frame", {
		Name = "Limits",
		LayoutOrder = options.Order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = options.Parent,
	}, {
		Shape.column(scope, 2),
		Choices(scope, {
			Items = items,
			Selected = State.computed(scope, { preset }, function(found: CodeLimits.Preset?)
				return if found then found.Id else ""
			end),
			OnSelected = function(id)
				local found = CodeLimits.FindPreset(id) :: CodeLimits.Preset
				options.OnChanged(CodeLimits.Clamp(found.Limits, options.Maximum:get()))
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { preset }, function(found: CodeLimits.Preset?)
				return if found then found.Explain else "Your own mix of limits."
			end),
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "Explain", LayoutOrder = 2 },
		}) :: Instance,
		Button(scope, {
			Label = State.computed(scope, { isOpen }, function(open)
				return if open then "Hide the numbers" else "Show the numbers"
			end),
			OnActivated = function()
				isOpen:set(not isOpen:get())
			end,
			Props = { Name = "Numbers", LayoutOrder = 3 },
		}) :: Instance,
	})
	Reveal(scope, {
		Open = isOpen,
		Build = function(own, parent)
			Shape.column(own, 4).Parent = parent
			-- Room for the outlines of the fields, which would be cut off.
			Shape.padding(own, 0.5, 0.25).Parent = parent
			for index, field in CodeLimits.Fields do
				fieldRow(own, options, field, index, parent)
			end
		end,
		Props = { LayoutOrder = 4, Parent = root },
	})
	return root
end
