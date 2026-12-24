--!strict
--[[
	One setting: what it is, a control for it, and where its value comes from.

		Row(scope, { View = view, Path = "Limits.MaxChain", Width = width, Parent = section })

	The line below says what counts now and what would count without it, or what isn't saved yet, with a button that
	takes it back. A setting that can't be changed shows its value as text and says why.
]]

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Button = require(Client.Components.Button)
local Controls = require(script.Parent.Controls)
local Fade = require(Client.Components.Fade)
local GameSettings = require(Client.Stores.GameSettings)
local Icon = require(Client.Components.Icon)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local OptionRules = require(Client.Parent.Shared.OptionRules)
local Say = require(script.Parent.Say)
local Scope = require(Client.Core.Scope)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Values = require(Client.Stores.GameSettings.Values)

type Scope = Scope.Scope

export type Options = {
	View: State.State<Values.View>,
	Path: string,
	--- Of the column, which decides whether the control fits next to the text.
	Width: State.State<number>,
	--- Instead of those of the setting.
	Label: string?,
	Explain: State.Can<string>?,
	--- Another reason why it can't be changed.
	Lock: State.State<string?>?,
	--- The switch says the opposite of the setting.
	IsOpposite: boolean?,
	--- It is changed elsewhere on the page, so this only shows its value.
	IsSummary: boolean?,
	Order: number?,
	Parent: Instance,
}

--- A line below the control.
type Line = {
	Text: string,
	--- Colour token of the text, and of the dot in front of it.
	Color: string,
	Dot: string,
	Icon: Icon.Name?,
	Action: { Label: string, Run: () -> () }?,
}

--- A column narrower than this has controls below their text.
local SIDE_FROM = 420
local GAP = 16
--- Least height of a line, so that nothing moves when a button comes.
local LINE = 24
--- Least room for the button at its end.
local ACTION_WIDTH = 72

--- Why a switch that can only be turned off can't be used, or nil while it can.
local function getOnlyOff(view: Values.View, path: string, option: SettingsTypes.Option): string?
	return if option.OnlyOff and Values.GetValue(view, path).Config.V ~= true then option.OnlyOff else nil
end

--- What somebody else did to a setting that is being changed here.
local function describeConflict(view: Values.View, path: string): string
	local value = Values.GetValue(view, path)
	local latest = value.Place or value.All
	if value.Place and value.All and value.All.R > value.Place.R then
		latest = value.All
	end
	return if latest
		then `{Say.Who(latest.By)} saved {Say.Value(view, path, latest.V)} for this meanwhile.`
		else "Somebody put this back meanwhile."
end

local function getLines(view: Values.View, path: string, wrong: string?, lock: string?): { Line }
	local reading = Values.Read(view, path)
	local place = view.Snapshot.Place.Id
	local canPutBack = GameSettings.CanPutBack(view)
	local lines: { Line } = {}
	local function undo(): { Label: string, Run: () -> () }?
		return if canPutBack
			then {
				Label = "Undo",
				Run = function()
					GameSettings.Undo(path)
				end,
			}
			else nil
	end
	local function putBack(where: string): { Label: string, Run: () -> () }?
		return if canPutBack
			then {
				Label = "Put back",
				Run = function()
					GameSettings.PutBack(path, where)
				end,
			}
			else nil
	end

	if lock then
		local line: Line = { Text = lock, Color = "Secondary", Dot = "Secondary", Icon = "Lock" }
		table.insert(lines, line)
	end
	if reading.IsChanged then
		if wrong then
			table.insert(lines, { Text = wrong, Color = "Danger", Dot = "Danger", Action = undo() })
		elseif reading.Back then
			local to = Say.Value(view, path, reading.Value)
			table.insert(lines, {
				Text = `Not saved yet. Goes back to {to}, from {Say.Level(reading.Back)}.`,
				Color = "Accent",
				Dot = "Accent",
				Action = undo(),
			})
		elseif OptionRules.Same(reading.Value, reading.Now) then
			table.insert(lines, {
				Text = "Not saved yet. The same value, but for all places.",
				Color = "Accent",
				Dot = "Accent",
				Action = undo(),
			})
		else
			table.insert(lines, {
				Text = `Not saved yet. Was {Say.Value(view, path, reading.Now)}.`,
				Color = "Accent",
				Dot = "Accent",
				Action = undo(),
			})
		end
		if Values.HasConflict(view, path) then
			table.insert(lines, {
				Text = describeConflict(view, path),
				Color = "Warning",
				Dot = "Warning",
				Action = if canPutBack
					then {
						Label = "Take theirs",
						Run = function()
							GameSettings.Undo(path)
						end,
					}
					else nil,
			})
		end
	elseif reading.From == "place" or reading.From == "all" then
		local below = reading.Below
		local rest = if below then ` {Say.Level(below.From)}: {Say.Value(view, path, below.V)}` else ""
		local isPlace = reading.From == "place"
		table.insert(lines, {
			Text = `Saved for {if isPlace then "this place" else "all places"}.{rest}`,
			Color = "Secondary",
			Dot = "Accent",
			Action = putBack(if isPlace then place else "all"),
		})
		if isPlace and GameSettings.CanChange(view) then
			table.insert(lines, {
				Text = "Other places don't use this value.",
				Color = "Secondary",
				Dot = "Line",
				Action = {
					Label = "Use in all",
					Run = function()
						GameSettings.UseInAll(path)
					end,
				},
			})
		end
	elseif reading.From == "instead" then
		table.insert(lines, { Text = reading.Note or "", Color = "Secondary", Dot = "Accent" })
	else
		table.insert(lines, {
			Text = if reading.From == "config" then "From Config.luau" else "Keystone's default",
			Color = "Secondary",
			Dot = "Line",
		})
	end
	local hint = Values.GetValue(view, path).Hint
	if hint then
		local line: Line = { Text = hint, Color = "Secondary", Dot = "Secondary", Icon = "Info" }
		table.insert(lines, line)
	end
	if not reading.IsChanged then
		for _, unused in reading.Unused do
			table.insert(lines, {
				Text = `Saved for {if unused.In == "all" then "all places" else "this place"}, but not used: {unused.Text}`,
				Color = "Warning",
				Dot = "Warning",
				Action = putBack(unused.In),
			})
		end
	end
	return lines
end

local function buildLine(scope: Scope, line: Line, order: number, parent: Instance)
	local root: Frame = New(scope, "Frame", {
		Name = "Line",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, LINE),
		Parent = parent,
	})
	local action = line.Action
	--- Room for the button.
	local taken = State.value(0)
	if action then
		taken:set(ACTION_WIDTH + 8)
		local button: TextButton = Button(scope, {
			Label = action.Label,
			Variant = "ghost",
			OnActivated = action.Run,
			Props = {
				Name = action.Label,
				AnchorPoint = Vector2.new(1, 0.5),
				Parent = root,
			},
		})
		-- Its label ends where the controls do, whatever room a theme has around it, and it is larger than the line for
		-- fingers.
		local padding = button:FindFirstChildWhichIsA("UIPadding")
		local beside = if padding then padding.PaddingRight.Offset else 0
		button.Position = UDim2.new(1, beside, 0, 10)
		local function measure()
			taken:set(math.max(ACTION_WIDTH, math.ceil(Measure.size(button).X) - beside) + 8)
		end
		scope:Connect(button:GetPropertyChangedSignal("AbsoluteSize"), measure)
		measure()
	end
	if line.Icon then
		Icon(
			scope,
			{ Name = line.Icon, Size = 12, Props = { Position = UDim2.fromOffset(-2, 4), Parent = root } }
		)
	else
		New(scope, "Frame", {
			Name = "Dot",
			Position = UDim2.fromOffset(0, 7),
			Size = UDim2.fromOffset(6, 6),
			BackgroundColor3 = Theme.color(line.Dot),
			BackgroundTransparency = 0,
			Parent = root,
		}, { Shape.corner(scope, "Round") })
	end
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(14, 3),
		Size = State.computed(scope, { taken }, function(room)
			return UDim2.new(1, -14 - room, 0, 0)
		end),
		Parent = root,
	})
	Blocks.Prose(scope, words, 1, line.Text, { Size = "Small", Color = line.Color })
end

return function(scope: Scope, options: Options): Frame
	local view, path = options.View, options.Path
	local option = Values.FindOption(view:get(), path) :: SettingsTypes.Option
	local title = options.Label or option.Label
	local root: Frame = New(scope, "Frame", {
		Name = path,
		LayoutOrder = options.Order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = options.Parent,
	})

	-- Lights up when a search led here.
	local glow = Motion.fade(scope, 0)
	New(scope, "Frame", {
		Name = "Glow",
		Position = UDim2.fromOffset(-8, 0),
		Size = UDim2.new(1, 16, 1, 0),
		BackgroundColor3 = Theme.color("Selected"),
		BackgroundTransparency = State.computed(scope, { glow.Value }, function(value)
			return 1 - value * 0.6
		end),
		ZIndex = 0,
		Parent = root,
	}, { Shape.corner(scope, "Control") })
	scope:Add(GameSettings.Shown:observe(function(shown)
		if shown and shown.Path == path then
			glow:To(1)
			scope:Delay(1.6, function()
				glow:To(0, { Speed = 5, Bounce = 0 })
				-- Not again when the page is built the next time.
				if GameSettings.Shown:get() == shown then
					GameSettings.Shown:set(nil)
				end
			end)
		end
	end))

	local body: Frame = New(scope, "Frame", {
		Name = "Body",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = root,
	}, { Shape.padding(scope, 2.5, 0), Shape.column(scope, 2) })

	local lock = State.computed(
		scope,
		{ view, options.Lock or State.value(nil :: string?) },
		function(current: Values.View, given: string?): string?
			return given or Values.GetLock(current, path) or getOnlyOff(current, path, option)
		end
	)
	local isLocked = State.computed(scope, { lock }, function(reason)
		return reason ~= nil
	end)
	local wrong = State.computed(scope, { GameSettings.Wrong }, function(problems): string?
		return problems[path]
	end)

	local size = State.value({ Width = 0, IsWide = false })
	local isBelow = State.computed(scope, { size, options.Width }, function(control, width)
		return control.IsWide or (control.Width > 60 and width < SIDE_FROM)
	end)
	local top: Frame = New(scope, "Frame", {
		Name = "Top",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = body,
	})
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = State.computed(scope, { size, isBelow }, function(control, below)
			return UDim2.new(1, if below or control.Width == 0 then 0 else -control.Width - GAP, 0, 0)
		end),
		Parent = top,
	}, { Shape.column(scope, 0.5) })
	Blocks.Prose(scope, words, 1, title, { Color = "Text", Font = "Medium", Size = "Body" }).Name = "Title"
	local explain = State.from(options.Explain or option.Explain) :: State.State<string>
	Blocks.Prose(
		scope,
		words,
		2,
		State.computed(scope, { explain }, function(text)
			return if option.When then `{text} {option.When}` else text
		end),
		{ Size = "Small" }
	).Name =
		"Explain"
	local below: Frame = New(scope, "Frame", {
		Name = "Below",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = isBelow,
		Parent = body,
	})

	local controls = scope:Child()
	local function place(object: GuiObject, isUnder: boolean)
		object.AnchorPoint = Vector2.new(if isUnder then 0 else 1, 0)
		object.Position = UDim2.fromScale(if isUnder then 0 else 1, 0)
		object.Parent = if isUnder then below else top
	end
	scope:Add(isLocked:observe(function(locked)
		controls:Clear()
		if locked or options.IsSummary or not Controls.Has(option.Rule.Kind) then
			local text = Blocks.From(controls, view, function(current)
				local value = Values.Get(current, path)
				return Say.Value(current, path, value)
			end)
			-- Long values, such as lists of people, get a line of their own.
			local width = if option.Rule.Kind == "list" or option.Rule.Kind == "positions" then 0 else 150
			size:set({ Width = width, IsWide = width == 0 })
			local value = Label(controls, {
				Text = text,
				Color = "Text",
				Font = "Medium",
				Wrapped = true,
				Props = {
					Name = "Value",
					Size = if width == 0 then UDim2.fromScale(1, 0) else UDim2.fromOffset(width, 0),
					TextXAlignment = if width == 0
						then Enum.TextXAlignment.Left
						else Enum.TextXAlignment.Right,
				},
			})
			controls:Add(isBelow:observe(function(under)
				value.TextXAlignment = if under then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right
				place(value, under)
			end))
			return
		end
		local control = Controls.Build(controls, {
			View = view,
			Path = path,
			Name = title,
			IsOpposite = options.IsOpposite,
			Invalid = State.computed(controls, { wrong }, function(problem)
				return problem ~= nil
			end),
		})
		size:set({ Width = control.Width, IsWide = control.Width == 0 })
		controls:Add(isBelow:observe(function(under)
			place(control.Root, under)
		end))
	end))

	local lines: Frame = New(scope, "Frame", {
		Name = "Lines",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = body,
	}, { Shape.column(scope, 0) })
	local own = scope:Child()
	local known: string? = nil
	scope:Add(
		State.computed(
			scope,
			{ view, wrong, lock, GameSettings.Names, GameSettings.Progress },
			function(current: Values.View, problem, reason): { Line }
				return getLines(current, path, problem, reason)
			end
		):observe(function(list)
			local parts: { string } = {}
			for index, line in list do
				parts[index] = `{line.Text}|{line.Color}|{if line.Action then line.Action.Label else ""}`
			end
			local text = table.concat(parts, "\n")
			if text == known then
				return
			end
			local isFirst = known == nil
			known = text
			own:Clear()
			local frame: Frame = New(own, "Frame", {
				Name = "Shown",
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = lines,
			}, { Shape.column(own, 0) })
			for index, line in list do
				buildLine(own, line, index, frame)
			end
			if not isFirst then
				local opacity = Motion.fade(own, 0)
				Fade(own, frame, opacity.Value)
				opacity:To(1)
			end
		end)
	)
	return root
end
