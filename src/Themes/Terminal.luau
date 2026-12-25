--!strict
--[[
	An amber text terminal: one typeface, square corners, denser rows and next to no motion.

	Shows what a theme can do beyond tokens: it draws its own Button and Toast.
]]

local Client = script.Parent.Parent.Client
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)

local MONO = "rbxasset://fonts/families/RobotoMono.json"
local REGULAR = Font.new(MONO, Enum.FontWeight.Regular)
local MEDIUM = Font.new(MONO, Enum.FontWeight.Medium)
local BOLD = Font.new(MONO, Enum.FontWeight.Bold)

--- What a toast starts with instead of an icon.
local MARKS: { [string]: string } = { success = "ok", error = "error", warning = "warning", info = "note" }

--- A label in brackets that swaps its colours while it is pressed or pointed at.
local function button(scope: Scope.Scope, options: any): TextButton
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local color = if options.Variant == "danger"
		then "Danger"
		elseif options.Variant == "primary" then "Accent"
		else "Text"
	local isSized = options.Props ~= nil and options.Props.Size ~= nil
	local root: TextButton = New(scope, "TextButton", {
		Name = "Button",
		AutomaticSize = if isSized then Enum.AutomaticSize.None else Enum.AutomaticSize.X,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(0, height)
		end),
		Interactable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		Text = State.computed(scope, { State.from(options.Label) }, function(label)
			return `[ {label} ]`
		end),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = Theme.textSize("Body"),
		FontFace = Theme.font("Medium"),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = { Activated = options.OnActivated },
	}, { Shape.padding(scope, 0, 2) }, options.Props)

	local interaction = Interaction.watch(scope, root)
	local lit = State.computed(scope, { interaction.State }, function(state)
		return state ~= "rest"
	end)
	local colors = { lit, disabled, Theme.color(color), Theme.color("Base"), Theme.color("Faint") } :: { any }
	scope:Add(State.computed(scope, colors, function(isLit, off, own, base, faint)
		return if off then faint elseif isLit then base else own
	end):observe(function(current)
		root.TextColor3 = current
	end))
	scope:Add(Theme.color(color):observe(function(current)
		root.BackgroundColor3 = current
	end))
	scope:Add(lit:observe(function(isLit)
		root.BackgroundTransparency = if isLit then 0 else 1
	end))
	return root
end

--- One line that starts with a word, like the output of a program.
local function toast(
	scope: Scope.Scope,
	options: any
): { Root: GuiObject, Time: Frame, Buttons: { GuiObject } }
	local surface = Surface(scope, { Class = "TextButton", BlurRank = 0, Props = options.Props })
	surface.Root.AutomaticSize = Enum.AutomaticSize.Y
	local undo = options.Undo
	local kind: State.State<string> = if undo then undo.Kind else State.value(options.Kind)
	local words: State.Can<string> = if undo
		then undo.Text
		elseif options.Title then `{options.Title}: {options.Text}`
		else options.Text
	local below = New(scope, "Frame", {
		Name = "Below",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = #(options.Actions or {}) > 0,
	}, { Shape.row(scope, 1, { Wraps = true }) })
	local buttons: { GuiObject } = {}
	for index, action in options.Actions or {} do
		buttons[index] = button(scope, {
			Label = action.Label,
			OnActivated = action.OnActivated,
			Props = { Name = action.Label, LayoutOrder = index, Selectable = false, Parent = below },
		})
	end
	if undo then
		local isLeft = State.computed(scope, { undo.Phase }, function(phase)
			return phase ~= "done"
		end)
		local own = button(scope, {
			Label = "Undo",
			OnActivated = undo.OnActivated,
			Disabled = State.computed(scope, { undo.Phase }, function(phase)
				return phase ~= "ready"
			end),
			Props = { Name = "Undo", Visible = isLeft, Selectable = false, Parent = below },
		})
		table.insert(buttons, own)
		scope:Add(isLeft:observe(function(shown)
			below.Visible = shown or #(options.Actions or {}) > 0
		end))
	end
	New(scope, "Frame", {
		Name = "Content",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = surface.Root,
	}, {
		Shape.padding(scope, 2, 3),
		Shape.row(scope, 2, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		Label(scope, {
			Text = State.computed(scope, { kind }, function(name)
				return MARKS[name] or MARKS.info
			end),
			Color = State.computed(
				scope,
				{ kind, Theme.kind(options.Kind), Theme.kind("success"), Theme.kind("error") },
				function(name, first, success, failure)
					return if name == options.Kind then first elseif name == "error" then failure else success
				end
			),
			Font = "Bold",
			Props = { Name = "Mark", LayoutOrder = 1 },
		}),
		New(scope, "Frame", { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Shape.column(scope, 1),
			Label(scope, { Text = words, Wrapped = true, Props = { Name = "Text", LayoutOrder = 1 } }),
			below,
		}),
		Label(scope, {
			Text = State.computed(scope, { options.Count }, function(times)
				return `x{times}`
			end),
			Color = "Secondary",
			Props = {
				Name = "Count",
				LayoutOrder = 3,
				Visible = State.computed(scope, { options.Count }, function(times)
					return times > 1
				end),
			},
		}),
	})
	local time = New(scope, "Frame", {
		Name = "Time",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = Theme.color("Line"),
		BackgroundTransparency = 0,
	})
	New(scope, "Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 2),
		Parent = surface.Body,
	}, { time })
	return { Root = surface.Root, Time = time, Buttons = buttons }
end

return {
	Name = "Terminal",
	Extends = "Graphite",
	Tokens = {
		Colors = {
			Base = "#14100A",
			Raised = "#1E180F",
			Hover = "#2B2214",
			Pressed = "#3A2E1A",
			Line = "#54421F",
			Text = "#FFC45C",
			Secondary = "#C9963F",
			Faint = "#80622E",
			Accent = "#FFE2A8",
			Primary = "#FFC45C",
			OnPrimary = "#14100A",
			OnDanger = "#14100A",
			Success = "#B6D964",
			Warning = "#FFD84A",
			Danger = "#FF7F5C",
			Role = "#C9963F",
			Backdrop = "#0A0805",
			Shadow = "#0A0805",
			SyntaxPlayer = "#B6D964",
			SyntaxSelector = "#FFB08A",
			SyntaxValue = "#FFE88A",
			SyntaxText = "#FFC45C",
			SyntaxInvalid = "#FF7F5C",
			SyntaxGhost = "#94733A",
		},
		Fonts = {
			Regular = REGULAR,
			Medium = MEDIUM,
			SemiBold = BOLD,
			Bold = BOLD,
			Mono = REGULAR,
			MonoMedium = MEDIUM,
		},
		-- The typeface is wide, so it needs less height for the same amount of text.
		TextSizes = { Tiny = 13, Small = 14, Body = 15, Title = 17, Display = 22 },
		Radii = { Surface = 0, Control = 0, Chip = 0, Launcher = 0 },
		Density = { Controls = 0.9 },
		Surface = { Solid = 0, Blur = false, Shadow = 1, Backdrop = 0.6, SceneBlur = 0, Selected = 0.14 },
		Motion = { Speed = 2.2, Bounce = 0 },
	},
	Components = { Button = button, Toast = toast },
}
