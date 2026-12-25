--!strict
--- The details of a pinned line or of a key that runs one, and the fields for a new one.

local ContextActionService = game:GetService("ContextActionService")

local Client = script.Parent.Parent.Parent.Parent
local Shared = Client.Parent.Shared
local Automation = require(Client.Stores.Automation)
local Button = require(Client.Components.Button)
local Context = require(script.Parent.Parent.Context)
local Disguise = require(Shared.Disguise)
local Header = require(script.Parent.Parent.Header)
local Hotkey = require(Shared.Automation.Hotkey)
local KeyField = require(Client.Components.KeyField)
local Keys = require(Shared.Keys)
local Label = require(Client.Components.Label)
local LineField = require(script.Parent.LineField)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Parts = require(script.Parent.Parent.Parts)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local Shortcuts = require(Client.Stores.Shortcuts)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Windows = require(Client.Stores.Windows)

--- Bytes that the server keeps of a line.
local MAX_LINE = 200

local function close()
	Automation.Shortcut:set(nil)
end

local function buttonRow(scope: Scope.Scope, parent: Instance, order: number): Frame
	return New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, { Shape.padding(scope, 1, 0, 0, 0), Shape.row(scope, 2, { Wraps = true }) })
end

--- A button whose action can wait for the server. It can't be pressed again meanwhile.
local function action(
	scope: Scope.Scope,
	options: {
		Label: string,
		Order: number,
		Variant: Button.Variant?,
		Disabled: State.State<boolean>?,
		Run: (from: Vector2) -> (),
		Parent: Instance?,
	}
): TextButton
	local busy = State.value(false)
	local root: TextButton
	root = Button(scope, {
		Label = options.Label,
		Variant = options.Variant,
		Disabled = State.computed(
			scope,
			{ busy, options.Disabled or State.value(false) },
			function(isBusy, off)
				return isBusy or off
			end
		),
		OnActivated = function()
			busy:set(true)
			task.spawn(function()
				options.Run(Measure.center(root))
				busy:set(false)
			end)
		end,
		Props = { LayoutOrder = options.Order, Parent = options.Parent },
	}) :: TextButton
	return root
end

--- What the game itself does with a key, as far as it said so, or nil. A game that keeps the key for itself wins.
local function findGameAction(name: string): string?
	local hotkey = Hotkey.Parse(name)
	if not hotkey then
		return nil
	end
	for bound, info in ContextActionService:GetAllBoundActionInfo() do
		if Disguise.IsOwn(bound) or string.find(bound, "^Keystone") then
			continue
		end
		for _, input in (info :: any).inputTypes or {} do
			if typeof(input) == "EnumItem" and input.Name == hotkey.Key then
				return bound
			end
		end
	end
	return nil
end

--- Why a key can't be used, or nil. The server decides the same way.
local function whyNotKey(name: string): string?
	local hotkey = Hotkey.Parse(name)
	if not hotkey then
		return `There is no key "{name}".`
	end
	local interface = Session.Catalog:get().Interface
	local own = {
		[interface.CommandBarKey] = "opens the command bar",
		[interface.PanelKey] = "opens the panel",
	}
	if interface.FlightKey then
		own[interface.FlightKey] = "starts and stops flight"
	end
	local reason = Hotkey.WhyNot(hotkey, own)
	return if reason
		then `{string.upper(string.sub(reason, 1, 1))}{string.sub(reason, 2)}. Choose another one.`
		else nil
end

--- What to know about a key that can be used, or nil.
local function cautionAbout(name: string, own: string?): string?
	for _, entry in Shortcuts.Keys:get() do
		if entry.Key == name and name ~= own then
			return `It runs "{entry.Line}" now, which this replaces.`
		end
	end
	local game_ = findGameAction(name)
	if game_ then
		return `This game uses it too, for "{game_}". It may keep the key for itself, so try it out.`
	end
	if name == "Ctrl+Z" and Session.Catalog:get().Interface.UndoShortcut then
		return "It undoes your last command now, which this replaces."
	end
	local hotkey = Hotkey.Parse(name)
	return if hotkey and not Hotkey.HasModifier(hotkey) then Keys.GetCaution(hotkey.Key) else nil
end

local function newPin(scope: Scope.Scope, context: Context.Context, parent: Frame)
	Header(scope, context, {
		Title = "Pin a line",
		Subtitle = "It is first in your command bar",
		OnBack = close,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)
	local section = Parts.Section(scope, column, 1, "What it runs")
	local text = State.value("")
	local said = State.value(nil :: string?)
	scope:Add(text:onChange(function()
		said:set(nil)
	end))
	local function pin(from: Vector2?)
		if Shortcuts.Do(`pin {Shortcuts.Trim(text:get())}`, from) then
			Automation.Shortcut:set({ Kind = "pin", Index = #Shortcuts.Pins:get() })
		end
	end
	local field = LineField(scope, {
		Text = text,
		Catalog = Session.Catalog,
		Placeholder = "Such as kick bob or night",
		Chains = true,
		MaxLength = MAX_LINE,
		Problem = said,
		Hint = "Leave out what changes each time. The command bar asks for it when you use the pin.",
		OnEnter = function()
			task.spawn(pin, nil)
		end,
		Props = { LayoutOrder = 1, Parent = section },
	})
	action(scope, {
		Label = "Pin it",
		Order = 1,
		Variant = "primary",
		Disabled = State.computed(scope, { text }, function(typed)
			return not string.find(typed, "%S")
		end),
		Run = pin,
		Parent = buttonRow(scope, section, 2),
	})
	if not context.Narrow:get() then
		scope:Delay(0.1, field.Focus)
	end
end

local function pinDetails(scope: Scope.Scope, context: Context.Context, index: number, parent: Frame)
	local line = Shortcuts.Pins:get()[index]
	if not line then
		return
	end
	-- It can also be moved or taken away in the command bar meanwhile.
	scope:Add(Shortcuts.Pins:onChange(function()
		local now = Shortcuts.FindPin(line)
		if now ~= index then
			Automation.Shortcut:set(if now then { Kind = "pin", Index = now } else nil)
		end
	end))
	local function move(by: number)
		local now = Shortcuts.FindPin(line)
		if now then
			Shortcuts.Do(`movepin {now} {now + by}`)
		end
	end
	Header(scope, context, {
		Title = line,
		Font = "MonoMedium",
		Subtitle = `Pin {index}`,
		Tools = {
			action(scope, {
				Label = if Shortcuts.Read(line).Complete then "Run" else "Use",
				Order = 1,
				Variant = "primary",
				Run = function(from)
					Shortcuts.Use(line, from)
				end,
			}) :: Instance,
		},
		OnBack = close,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)
	local section = Parts.Section(scope, column, 1)
	Parts.CopyBox(scope, section, 1, line, "Mono")
	Label(scope, {
		Text = Shortcuts.Read(line).Detail,
		Color = "Secondary",
		Wrapped = true,
		Props = { LayoutOrder = 2, Parent = section },
	})
	local buttons = buttonRow(scope, section, 3)
	if index > 1 then
		action(scope, {
			Label = "Move up",
			Order = 1,
			Run = function()
				move(-1)
			end,
			Parent = buttons,
		})
	end
	if index < #Shortcuts.Pins:get() then
		action(scope, {
			Label = "Move down",
			Order = 2,
			Run = function()
				move(1)
			end,
			Parent = buttons,
		})
	end
	action(scope, {
		Label = "Unpin",
		Order = 3,
		Variant = "ghost",
		Run = function(from)
			if Shortcuts.FindPin(line) then
				Shortcuts.TogglePin(line, from)
			end
		end,
		Parent = buttons,
	})
end

--- For a new key without a name, and otherwise for one that runs something.
local function keyDetails(scope: Scope.Scope, context: Context.Context, name: string?, parent: Frame)
	local saved: Shortcuts.Key? = nil
	for _, entry in Shortcuts.Keys:get() do
		saved = if entry.Key == name then entry else saved
	end
	local before = saved
	local key = State.value(if before then before.Key else "")
	local text = State.value(if before then before.Line else "")
	local said = State.value(nil :: string?)
	scope:Add(text:onChange(function()
		said:set(nil)
	end))
	local isSame = State.computed(scope, { key, text }, function(current, typed)
		return before ~= nil and before.Key == current and before.Line == Shortcuts.Trim(typed)
	end)
	local problem = State.computed(scope, { key, Session.Catalog }, function(current): string?
		return if current == "" then nil else whyNotKey(current)
	end)
	local note = State.computed(scope, { key, problem }, function(current, wrong): string
		local caution = if current == "" or wrong then nil else cautionAbout(current, name)
		if wrong then
			return wrong
		elseif caution then
			return caution
		elseif current == "" or current == name then
			return "Works while nobody is typing. Holding it down runs the line only once."
		end
		return "This key is free."
	end)
	local save = action(scope, {
		Label = if before then "Save" else "Add",
		Order = 1,
		Variant = "primary",
		Disabled = State.computed(
			scope,
			{ key, text, problem, isSame },
			function(current, typed, wrong, same)
				return current == "" or wrong ~= nil or same or not string.find(typed, "%S")
			end
		),
		Run = function(from)
			local chosen = key:get()
			if Shortcuts.Do(`bindkey {chosen} {Shortcuts.Trim(text:get())}`, from) then
				if before and before.Key ~= chosen then
					Shortcuts.Do(`unbindkey {before.Key}`)
				end
				local hotkey = Hotkey.Parse(chosen)
				Automation.Shortcut:set({
					Kind = "key",
					Key = if hotkey then Hotkey.Format(hotkey) else chosen,
				})
			end
		end,
	})
	Header(scope, context, {
		Title = if before then string.gsub(before.Key, "%+", " + ") else "New key",
		Subtitle = if before then "Runs a line" else "Let a key run a line",
		Tools = { save },
		OnBack = close,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)
	local section = Parts.Section(scope, column, 1, "Key")
	KeyField(scope, {
		Value = key,
		Capturing = Windows.Capturing,
		Modifiers = true,
		Invalid = State.computed(scope, { problem }, function(wrong)
			return wrong ~= nil
		end),
		OnChanged = function(chosen)
			key:set(chosen)
		end,
		Props = { LayoutOrder = 1, Parent = section },
	})
	Label(scope, {
		Text = note,
		Size = "Small",
		Color = State.computed(
			scope,
			{ problem, Theme.color("Danger"), Theme.color("Secondary") },
			function(wrong, danger, rest): Color3
				return if wrong then danger else rest
			end
		),
		Wrapped = true,
		Props = { Name = "About", LayoutOrder = 2, Parent = section },
	})
	local running = Parts.Section(scope, column, 2, "What it runs")
	LineField(scope, {
		Text = text,
		Catalog = Session.Catalog,
		Placeholder = "Such as fly or heal me",
		Chains = true,
		MaxLength = MAX_LINE,
		Problem = said,
		Hint = "Leave out what changes each time. The command bar asks for it when you press the key.",
		Props = { LayoutOrder = 1, Parent = running },
	})
	if before then
		action(scope, {
			Label = "Free this key",
			Order = 1,
			Variant = "ghost",
			Run = function(from)
				if Shortcuts.Do(`unbindkey {before.Key}`, from) then
					close()
				end
			end,
			Parent = buttonRow(scope, running, 2),
		})
	end
end

return function(scope: Scope.Scope, context: Context.Context, shortcut: Automation.Shortcut, parent: Frame)
	if shortcut.Kind == "key" then
		keyDetails(scope, context, shortcut.Key, parent)
	elseif shortcut.Index then
		pinDetails(scope, context, shortcut.Index, parent)
	else
		newPin(scope, context, parent)
	end
end
