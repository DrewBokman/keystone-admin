--!strict
--[[
	Chooses limits: a preset, and below it each of them on its own, typed or from a list of common values.
	Every one says what it does.

		LimitsForm(scope, {
			Limits = limits,          -- a state with CodeLimits.Limits
			Maximum = maximum,        -- a state with what Config allows, 0 for anything
			OnChanged = function(limits) ... end,
			Wrong = isWrong,          -- a state that is true while a field has something that can't be used
			Parent = section,
			Order = 2,
		})

	Limits keeps the last number that could be used while a field has something else in it, so disable what
	sends it somewhere while Wrong is true. The form says which field it is.
]]

local Client = script.Parent.Parent.Parent.Parent
local Choices = require(Client.Components.Choices)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local ComboField = require(Client.Components.ComboField)
local Label = require(Client.Components.Label)
local Menu = require(Client.Components.Menu)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Limits = CodeLimits.Limits
type Field = CodeLimits.Field

export type Options = {
	Limits: State.State<Limits>,
	Maximum: State.State<Limits>,
	--- Has to set Limits before it returns.
	OnChanged: (limits: Limits) -> (),
	Wrong: State.State<boolean>?,
	--- Only shows them, for people who may not change them.
	ReadOnly: boolean?,
	Parent: Instance,
	Order: number,
}

--- What the fields share with the form.
type Form = {
	Limits: State.State<Limits>,
	Maximum: State.State<Limits>,
	--- For what was typed or chosen in a field.
	Change: (limits: Limits) -> (),
	--- Changes when the fields have to show the limits again, whatever is in them.
	Resets: State.State<number>,
	--- The IDs of the fields with something that can't be used.
	Problems: State.State<{ [string]: boolean }>,
}

--- Of a field for a number.
local FIELD_WIDTH = 176

--- What the field says for a value. Empty, so that the placeholder shows, when there is no limit.
local function write(field: Field, value: number): string
	return if value == 0 then "" else CodeLimits.Words(field, value)
end

local function pick(scope: Scope.Scope, limits: State.State<Limits>, field: Field): State.State<number>
	return State.computed(scope, { limits }, function(all: any): number
		return all[field.Id]
	end)
end

--- The field for a limit, and what is wrong with what is in it, or "".
local function createField(scope: Scope.Scope, form: Form, field: Field): (GuiObject, State.State<string>)
	local current, maximum = pick(scope, form.Limits, field), pick(scope, form.Maximum, field)
	local text = State.value(write(field, current:get()))
	local problem = State.value("")
	--- Reads what was typed. Nil when it can't be used.
	local function read(typed: string): number?
		local value, reason = CodeLimits.ReadTyped(typed, field)
		if not value then
			problem:set(reason :: string)
			return nil
		end
		local most = maximum:get()
		if most > 0 and (value == 0 or value > most) then
			problem:set(`Config.luau allows at most {CodeLimits.Words(field, most)} here.`)
			return nil
		end
		problem:set("")
		return value
	end
	scope:Add(text:onChange(function(typed)
		local value = read(typed)
		if value and value ~= current:get() then
			local limits: any = table.clone(form.Limits:get())
			limits[field.Id] = value
			form.Change(limits)
		end
	end))
	scope:Add(form.Resets:onChange(function()
		text:set(write(field, current:get()))
	end))
	local isWrong = State.computed(scope, { problem }, function(is)
		return is ~= ""
	end)
	scope:Add(isWrong:onChange(function(is)
		local problems = table.clone(form.Problems:get())
		problems[field.Id] = is or nil
		form.Problems:set(problems)
	end))
	local root = ComboField(scope, {
		Text = text,
		Placeholder = if field.Always then "Number" else "No limit",
		MaxLength = 32,
		Invalid = isWrong,
		Items = State.computed(scope, { maximum }, function(most): { Menu.Item }
			local items: { Menu.Item } = {}
			for _, value in CodeLimits.Offer(field, most) do
				table.insert(items, { Id = tostring(value), Label = CodeLimits.Words(field, value) })
			end
			return items
		end),
		Selected = State.computed(scope, { current }, tostring),
		OnSelected = function(id)
			-- Also when it is the current one, because the text may be something else.
			text:set(write(field, tonumber(id) :: number))
		end,
		Note = State.computed(scope, { maximum }, function(most)
			local _, isCut = CodeLimits.Offer(field, most)
			return if isCut then "Config.luau doesn't allow more." else ""
		end),
		OnLeft = function()
			-- Shows how it was understood.
			if read(text:get()) == current:get() then
				text:set(write(field, current:get()))
			end
		end,
		Props = {
			LayoutOrder = 2,
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.fromOffset(FIELD_WIDTH, height)
			end),
		},
	}).Root
	return root, problem
end

--- A limit with what it does. Without a form it only says what it is.
local function createRow(
	scope: Scope.Scope,
	limits: State.State<Limits>,
	form: Form?,
	field: Field,
	order: number
): Frame
	local value: Instance
	local problem = State.value("")
	if form then
		value, problem = createField(scope, form, field)
	else
		value = Label(scope, {
			Text = State.computed(scope, { pick(scope, limits, field) }, function(is)
				return CodeLimits.Words(field, is)
			end),
			Props = { Name = "Value", LayoutOrder = 2 },
		})
	end
	return New(scope, "Frame", {
		Name = field.Id,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.column(scope, 1),
		New(scope, "Frame", {
			Name = "Head",
			LayoutOrder = 1,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, {
			Shape.row(scope, 3),
			New(scope, "Frame", { Name = "Words", LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y }, {
				Shape.fill(scope),
				Label(scope, {
					Text = field.Label,
					Font = "Medium",
					Wrapped = true,
					Props = { Name = "Title" },
				}) :: Instance,
			}),
			value,
		}),
		Label(scope, {
			Text = problem,
			Size = "Small",
			Color = "Danger",
			Wrapped = true,
			Props = {
				Name = "Problem",
				LayoutOrder = 2,
				Visible = State.computed(scope, { problem }, function(is)
					return is ~= ""
				end),
			},
		}) :: Instance,
		Label(scope, {
			Text = field.Explain,
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "Explain", LayoutOrder = 3 },
		}) :: Instance,
	})
end

--- Connects the fields with the limits, and says below them which ones can't be used.
local function createForm(scope: Scope.Scope, options: Options, parent: Instance): Form
	local resets = State.value(0)
	local problems = State.value({} :: { [string]: boolean })
	local isTyping = false
	local seen = CodeLimits.Format(options.Limits:get())
	scope:Add(options.Limits:onChange(function(limits)
		-- The same ones can arrive again at any time, which mustn't take away what someone is typing.
		local is = CodeLimits.Format(limits)
		if is ~= seen and not isTyping then
			resets:set(resets:get() + 1)
		end
		seen = is
	end))
	local list = State.computed(scope, { problems }, function(wrong)
		local labels = {}
		for _, field in CodeLimits.Fields do
			if wrong[field.Id] then
				table.insert(labels, field.Label)
			end
		end
		return table.concat(labels, ", ")
	end)
	local isWrong = State.computed(scope, { list }, function(labels)
		return labels ~= ""
	end)
	if options.Wrong then
		local wrong = options.Wrong
		scope:Add(isWrong:observe(function(is)
			wrong:set(is)
		end))
	end
	Label(scope, {
		Text = State.computed(scope, { list }, function(labels)
			return `Can't be used yet: {labels}`
		end),
		Size = "Small",
		Color = "Danger",
		Wrapped = true,
		Props = { Name = "Wrong", LayoutOrder = 5, Visible = isWrong, Parent = parent },
	})
	return {
		Limits = options.Limits,
		Maximum = options.Maximum,
		Change = function(limits)
			isTyping = true
			options.OnChanged(limits)
			isTyping = false
		end,
		Resets = resets,
		Problems = problems,
	}
end

return function(scope: Scope.Scope, options: Options): Frame
	local preset = State.computed(scope, { options.Limits, options.Maximum }, CodeLimits.PresetOf)
	local root: Frame = New(scope, "Frame", {
		Name = "Limits",
		LayoutOrder = options.Order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = options.Parent,
	}, {
		Shape.column(scope, 2),
		Label(scope, {
			Text = State.computed(scope, { preset }, function(found: CodeLimits.Preset?)
				return if found then found.Explain else "Your own mix of limits."
			end),
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "Explain", LayoutOrder = 2 },
		}) :: Instance,
	})
	local form: Form? = nil
	if options.ReadOnly then
		Label(scope, {
			Text = State.computed(scope, { preset }, function(found: CodeLimits.Preset?)
				return if found then found.Label else "Mixed"
			end),
			Font = "Medium",
			Props = { Name = "Preset", LayoutOrder = 1, Parent = root },
		})
	else
		local made = createForm(scope, options, root)
		form = made
		local items: { Choices.Item } = {}
		for _, entry in CodeLimits.Presets do
			table.insert(items, { Id = entry.Id, Label = entry.Label })
		end
		Choices(scope, {
			Items = items,
			Selected = State.computed(scope, { preset }, function(found: CodeLimits.Preset?)
				return if found then found.Id else ""
			end),
			OnSelected = function(id)
				local found = CodeLimits.FindPreset(id) :: CodeLimits.Preset
				options.OnChanged(CodeLimits.Clamp(found.Limits, options.Maximum:get()))
				-- Also the ones that were chosen already, over something that can't be used.
				made.Resets:set(made.Resets:get() + 1)
			end,
			Props = { LayoutOrder = 1, Parent = root },
		})
		Label(scope, {
			Text = "Type a number or choose one. You can write 5 min, 20k or 1.5 million. "
				.. "Times without a unit are seconds.",
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "Hint", LayoutOrder = 3, Parent = root },
		})
	end
	local numbers = New(scope, "Frame", {
		Name = "Numbers",
		LayoutOrder = 4,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = root,
	}, { Shape.column(scope, 4), Shape.padding(scope, 1, 0) })
	for index, field in CodeLimits.Fields do
		createRow(scope, options.Limits, form, field, index).Parent = numbers
	end
	return root
end
