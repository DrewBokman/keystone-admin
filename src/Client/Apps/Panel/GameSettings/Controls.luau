--!strict
--[[
	A control for each kind of setting, by its rule in Shared/OptionRules. A new setting of a kind that is here needs
	nothing in the interface.

		local control = Controls.Build(scope, { View = view, Path = path, Name = "Theme", Invalid = isWrong })
		control.Root      -- without a parent
		control.Width     -- in pixels, or 0 when it wants the whole width
]]

local Client = script.Parent.Parent.Parent.Parent
local ColorField = require(Client.Components.ColorField)
local ComboField = require(Client.Components.ComboField)
local Duration = require(Client.Parent.Shared.Duration)
local GameSettings = require(Client.Stores.GameSettings)
local KeyField = require(Client.Components.KeyField)
local Label = require(Client.Components.Label)
local ListControl = require(script.Parent.ListControl)
local Menu = require(Client.Components.Menu)
local New = require(Client.Core.New)
local NumberField = require(Client.Components.NumberField)
local OptionRules = require(Client.Parent.Shared.OptionRules)
local Say = require(script.Parent.Say)
local Scope = require(Client.Core.Scope)
local Select = require(Client.Components.Select)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Switch = require(Client.Components.Switch)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local Values = require(Client.Stores.GameSettings.Values)
local Windows = require(Client.Stores.Windows)

type Scope = Scope.Scope

--- Room for the link to an asset with its name in it.
local MAX_LINK = 200

export type Options = {
	View: State.State<Values.View>,
	Path: string,
	--- What it is for.
	Name: string,
	--- Whether what it has can't be used.
	Invalid: State.State<boolean>,
	--- The switch says the opposite of the setting.
	IsOpposite: boolean?,
}

export type Control = { Root: GuiObject, Width: number }

--- What each control gets.
type Given = {
	Option: SettingsTypes.Option,
	Value: State.State<any>,
	Disabled: State.State<boolean>,
	Set: (value: any) -> (),
	Options: Options,
}

local Controls = {}

local WIDTH = 190
local SWITCH_WIDTH = 42
local PREFIX_WIDTH = 96
--- Seconds without another key press before an ID is looked up.
local LOOKUP_PAUSE = 0.6
--- Stands for no value among IDs of choices.
local NONE = "\0none"

--- Common lengths of time, in seconds.
local TIMES = { 0, 1, 3, 5, 10, 30, 60, 300, 600, 3600 }

--- A Size with the height of other controls.
local function sized(scope: Scope, width: number): State.State<UDim2>
	return State.computed(scope, { Theme.Control }, function(height)
		return if width == 0 then UDim2.new(1, 0, 0, height) else UDim2.fromOffset(width, height)
	end)
end

--- A state with a value as text that also passes on what is typed.
local function typed(
	scope: Scope,
	value: State.State<any>,
	write: (value: any) -> string,
	set: (text: string) -> ()
)
	local text = State.value(write(value:get()))
	--- What was typed last, which stays the way it was written.
	local latest: string? = nil
	scope:Add(value:onChange(function(new)
		if latest == nil then
			text:set(write(new))
		end
	end))
	scope:Add(text:onChange(function(now)
		if now ~= write(value:get()) then
			latest = now
			set(now)
			latest = nil
		end
	end))
	return text
end

local function plain(value: any): string
	return if type(value) == "number" then OptionRules.WriteNumber(value) else tostring(value or "")
end

local BUILD: { [string]: (scope: Scope, given: Given) -> Control } = {}

BUILD.boolean = function(scope: Scope, given: Given): Control
	local isOpposite = given.Options.IsOpposite == true
	return {
		Width = SWITCH_WIDTH,
		Root = Switch(scope, {
			On = State.computed(scope, { given.Value }, function(value)
				return (value == true) ~= isOpposite
			end),
			Label = "Switch",
			Disabled = given.Disabled,
			OnChanged = function(on)
				given.Set(on ~= isOpposite)
			end,
		}),
	}
end

--- A length of time, as a field with common ones to choose from.
local function buildTime(scope: Scope, given: Given): Control
	local option = given.Option
	local rule = option.Rule
	local function write(value: any): string
		if value == nil then
			return option.None or ""
		elseif type(value) ~= "number" then
			return tostring(value)
		end
		return if value == 0 and rule.Zero then rule.Zero else Duration.Format(value)
	end
	local function read(text: string): any
		local lowered = string.lower((string.gsub(text, "%s", "")))
		if option.None and (lowered == "" or text == option.None) then
			return nil
		elseif rule.Zero and lowered == string.lower(rule.Zero) then
			return 0
		end
		-- Without a unit these are seconds.
		return tonumber(lowered) or Duration.Parse(lowered) or text
	end
	local items: { Menu.Item } = {}
	if option.None then
		table.insert(items, { Id = NONE, Label = option.None })
	end
	for _, seconds in TIMES do
		if seconds <= (rule.Max or math.huge) and (seconds > 0 or rule.Zero or rule.Min == 0) then
			table.insert(items, { Id = tostring(seconds), Label = write(seconds) })
		end
	end
	local text = State.value(write(given.Value:get()))
	local isTyping = false
	scope:Add(given.Value:onChange(function(value)
		if not isTyping then
			text:set(write(value))
		end
	end))
	scope:Add(text:onChange(function(new)
		local value = read(new)
		if not OptionRules.Same(value, given.Value:get()) then
			isTyping = true
			given.Set(value)
			isTyping = false
		end
	end))
	return {
		Width = WIDTH,
		Root = ComboField(scope, {
			Text = text,
			Placeholder = option.None or "Such as 30 seconds",
			MaxLength = 40,
			Items = items,
			Selected = State.computed(scope, { given.Value }, function(value)
				return if value == nil then NONE else tostring(value)
			end),
			OnSelected = function(id)
				given.Set(if id == NONE then nil else tonumber(id))
			end,
			Invalid = given.Options.Invalid,
			OnLeft = function()
				text:set(write(given.Value:get()))
			end,
			Props = { Size = sized(scope, WIDTH) },
		}).Root,
	}
end

BUILD.number = function(scope: Scope, given: Given): Control
	local rule = given.Option.Rule
	if rule.Unit == "s" then
		return buildTime(scope, given)
	end
	return {
		Width = WIDTH,
		Root = NumberField(scope, {
			Value = given.Value,
			Show = function(value)
				return Say.Value(given.Options.View:get(), given.Options.Path, value)
			end,
			Min = rule.Min,
			Max = rule.Max,
			Step = given.Option.Step or (if rule.IsWhole or (rule.Max or 0) > 20 then 1 else 0.1),
			HasZero = rule.Zero ~= nil,
			Disabled = given.Disabled,
			Invalid = given.Options.Invalid,
			OnChanged = given.Set,
			Props = { Size = sized(scope, WIDTH) },
		}),
	}
end

BUILD.asset = function(scope: Scope, given: Given): Control
	local option = given.Option
	local rule = option.Rule
	-- Where no ID means the usual thing, nothing at all has to be typed as a word.
	local text = typed(scope, given.Value, function(value)
		return if value == 0 then (if option.None then rule.Zero or "" else "") else plain(value)
	end, function(new)
		if option.None and (new == "" or string.lower(new) == string.lower(rule.Zero or "")) then
			given.Set(if new == "" then nil else 0)
			return
		end
		local digits = string.match(new, "^%s*(%d+)%s*$")
			or string.match(new, "[?&]id=(%d+)")
			or string.match(new, "/(%d+)")
		given.Set(if new == "" then 0 else tonumber(digits) or new)
	end)
	--- What the ID is of, and whether that is good.
	local found = State.value({ Text = "", Color = "Secondary" })
	local looking = scope:Child()
	scope:Add(given.Value:observe(function(id)
		looking:Clear()
		found:set({ Text = "", Color = "Secondary" })
		if type(id) ~= "number" or id == 0 then
			return
		end
		looking:Delay(LOOKUP_PAUSE, function()
			found:set({ Text = "Looking it up", Color = "Secondary" })
			local answer = GameSettings.Find(rule.Asset or "sound", tostring(id))
			if given.Value:get() == id and not scope:IsDestroyed() then
				found:set(
					if answer.Problem
						then { Text = answer.Problem, Color = "Warning" }
						else { Text = answer.Name or "", Color = "Success" }
				)
			end
		end)
	end))
	local color = State.computed(
		scope,
		{ found, Theme.color("Secondary"), Theme.color("Warning"), Theme.color("Success") },
		function(current, rest, warning, good): Color3
			return if current.Color == "Warning"
				then warning
				elseif current.Color == "Success" then good
				else rest
		end
	)
	return {
		Width = WIDTH,
		Root = New(scope, "Frame", {
			Name = "Asset",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromOffset(WIDTH, 0),
		}, {
			Shape.column(scope, 1),
			TextField(scope, {
				Text = text,
				Placeholder = if option.None
					then option.None
					elseif rule.Zero then `ID, or empty for {string.lower(rule.Zero)}`
					else "ID",
				MaxLength = MAX_LINK,
				Invalid = given.Options.Invalid,
				Props = { LayoutOrder = 1, Size = sized(scope, WIDTH) },
			}).Root,
			Label(scope, {
				Text = State.computed(scope, { found }, function(current)
					return current.Text
				end),
				Size = "Small",
				Color = color,
				Wrapped = true,
				Props = {
					Name = "Found",
					LayoutOrder = 2,
					Size = UDim2.fromOffset(WIDTH, 0),
					Visible = State.computed(scope, { found }, function(current)
						return current.Text ~= ""
					end),
				},
			}) :: Instance,
		}),
	}
end

local function buildText(scope: Scope, given: Given, width: number, placeholder: string): Control
	return {
		Width = width,
		Root = TextField(scope, {
			Text = typed(scope, given.Value, plain, given.Set),
			Placeholder = placeholder,
			Invalid = given.Options.Invalid,
			MaxLength = (given.Option.Rule.Max or 200) * 4,
			Props = { Size = sized(scope, width) },
		}).Root,
	}
end

BUILD.text = function(scope: Scope, given: Given): Control
	return buildText(scope, given, 0, given.Option.Label)
end

BUILD.appeal = function(scope: Scope, given: Given): Control
	return buildText(scope, given, 0, "Nothing is added")
end

BUILD.prefix = function(scope: Scope, given: Given): Control
	return buildText(scope, given, PREFIX_WIDTH, ";")
end

BUILD.key = function(scope: Scope, given: Given): Control
	return {
		Width = WIDTH,
		Root = KeyField(scope, {
			Value = given.Value,
			Capturing = Windows.Capturing,
			Disabled = given.Disabled,
			Invalid = given.Options.Invalid,
			OnChanged = given.Set,
			Props = { Size = sized(scope, WIDTH) },
		}),
	}
end

BUILD.color = function(scope: Scope, given: Given): Control
	return {
		Width = 0,
		Root = ColorField(scope, {
			Value = given.Value,
			None = given.Option.None,
			Without = if given.Options.Path == "Interface.Accent" then Theme.color("Accent") else nil,
			Disabled = given.Disabled,
			Invalid = given.Options.Invalid,
			OnChanged = given.Set,
		}),
	}
end

local function buildSelect(
	scope: Scope,
	given: Given,
	items: State.Can<{ Select.Item }>,
	read: (id: string) -> any
): Control
	return {
		Width = WIDTH,
		Root = Select(scope, {
			Items = items,
			Selected = State.computed(scope, { given.Value }, function(value)
				return if value == nil then NONE else tostring(value)
			end),
			OnSelected = function(id)
				given.Set(read(id))
			end,
			Disabled = given.Disabled,
			Invalid = given.Options.Invalid,
			Props = { Size = sized(scope, WIDTH) },
		}),
	}
end

BUILD.choice = function(scope: Scope, given: Given): Control
	local choices: { { Value: any, Label: string } } = given.Option.Rule.Choices or {}
	local items: { Select.Item } = {}
	for index, choice in choices do
		items[index] = { Id = tostring(choice.Value), Label = choice.Label }
	end
	return buildSelect(scope, given, items, function(id)
		for _, choice in choices do
			if tostring(choice.Value) == id then
				return choice.Value
			end
		end
		return nil
	end)
end

--- A role, of those that are lower than the one it is for.
BUILD.role = function(scope: Scope, given: Given): Control
	local _, own = Values.Split(given.Options.Path)
	local items = State.computed(scope, { given.Options.View }, function(view: Values.View): { Select.Item }
		local list: { Select.Item } = { { Id = NONE, Label = given.Option.None or "None" } }
		local level = math.huge
		local roles = Values.GetPresentRoles(view)
		for _, role in roles do
			if role.Id == own then
				level = role.Level
			end
		end
		for _, role in roles do
			if role.Level < level then
				table.insert(list, { Id = role.Id, Label = role.Name, Dot = Theme.hex(role.Color) })
			end
		end
		return list
	end)
	return buildSelect(scope, given, items, function(id)
		return if id == NONE then nil else id
	end)
end

BUILD.list = function(scope: Scope, given: Given): Control
	return {
		Width = 0,
		Root = ListControl(scope, {
			View = given.Options.View,
			Rule = given.Option.Rule,
			Value = given.Value,
			Disabled = given.Disabled,
			OnChanged = given.Set,
		}),
	}
end

--- Builds the control of a setting. Only for kinds that have one, see Has.
function Controls.Build(scope: Scope, options: Options): Control
	local view, path = options.View, options.Path
	local option = Values.FindOption(view:get(), path) :: SettingsTypes.Option
	local build = BUILD[option.Rule.Kind]
	assert(build, `There is no control for settings of the kind "{option.Rule.Kind}"`)
	local disabled = State.computed(scope, { view, GameSettings.Progress }, function(current: Values.View)
		return not GameSettings.CanChange(current)
	end)
	local control = build(scope, {
		Option = option,
		Value = State.computed(scope, { view }, function(current: Values.View)
			return Values.Get(current, path)
		end),
		Disabled = disabled,
		Set = function(value)
			GameSettings.Set(path, value)
		end,
		Options = options,
	})
	control.Root.Name = "Control"
	scope:Add(disabled:observe(function(off)
		control.Root.Interactable = not off
	end))
	return control
end

--- Whether there is a control for a kind of rule.
function Controls.Has(kind: string): boolean
	return BUILD[kind] ~= nil
end

return Controls
