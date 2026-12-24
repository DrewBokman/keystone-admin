--!strict
--[[
	The arguments of the command that is being typed, with the current one marked, and what to
	put there.
]]

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Describe = require(Client.Parent.Shared.Describe)
local Each = require(Client.Core.Each)
local Label = require(Client.Components.Label)
local Marker = require(Client.Components.Marker)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Types = require(Client.Parent.Shared.Types)

export type Options = {
	Completion: State.State<Autocomplete.Completion>,
	Props: New.Properties?,
}

type Argument = { Command: string, Index: number, Spec: Types.ArgSpec }

local HEIGHT = 24

--- Explains the argument at the caret. A hint knows about what is typed so far.
local function explain(completion: Autocomplete.Completion): string
	local command, index = completion.Command, completion.ArgIndex
	local best = completion.Suggestions[1]
	if not command or not index then
		return ""
	elseif best and best.Kind == "hint" then
		return if best.Detail then `{best.Label}. {best.Detail}` else best.Label
	end
	local pieces = completion.Pieces
	for _, piece in pieces or {} do
		if piece.Index == completion.PieceIndex then
			return `{piece.Spec.Description or piece.Spec.Name}.`
		end
	end
	return Describe.Argument(command.Args[index])
end

return function(scope: Scope.Scope, options: Options): Frame
	--- The last command with arguments, which stays while the strip folds away.
	local shown = State.value(options.Completion:get())
	scope:Add(options.Completion:onChange(function(completion: Autocomplete.Completion)
		if completion.Command and #completion.Command.Args > 0 then
			shown:set(completion)
		end
	end))
	local arguments = State.computed(scope, { shown }, function(completion: Autocomplete.Completion)
		local list: { Argument } = {}
		if completion.Command then
			local name = completion.Command.Name
			for index, spec in completion.Command.Args do
				if completion.Pieces and index == completion.ArgIndex then
					-- They come last, so their numbers can go on from here.
					for _, piece in completion.Pieces do
						table.insert(
							list,
							{ Command = name, Index = index + piece.Index - 1, Spec = piece.Spec }
						)
					end
				else
					table.insert(list, { Command = name, Index = index, Spec = spec })
				end
			end
		end
		return list
	end)
	local current = State.computed(scope, { shown }, function(completion: Autocomplete.Completion)
		local index = completion.ArgIndex
		return if index and completion.PieceIndex then index + completion.PieceIndex - 1 else index
	end)

	local range: State.State<Marker.Range?> = State.value(nil :: Marker.Range?)
	local labels: { [number]: TextLabel } = {}
	local names: Frame = New(scope, "Frame", {
		Name = "Names",
		ZIndex = 2,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
	}, { Shape.row(scope, 0) })

	--- The command that the marker is on. It glides between arguments, not between commands.
	local marked: string? = nil
	local function mark()
		local index = current:get()
		local label = if index then labels[index] else nil
		-- The labels have no scale of their own.
		local scale = if label then Measure.scale(names) else 1
		local width = if label then Measure.size(label, scale).X else 0
		if not label or width == 0 then
			range:set(nil)
			return
		end
		local command = arguments:get()[1].Command
		range:set({
			Start = (label.AbsolutePosition.X - names.AbsolutePosition.X) / scale,
			Size = width,
			Instantly = command ~= marked,
		})
		marked = command
	end

	Each(scope, arguments, function(argument: Argument)
		return `{argument.Command} {argument.Index}`
	end, function(entry)
		local index = entry.Item:get().Index
		local label = Label(entry.Scope, {
			Text = State.computed(entry.Scope, { entry.Item }, function(argument: Argument)
				local spec = argument.Spec
				return if spec.Optional or spec.Default then `[{spec.Name}]` else spec.Name
			end),
			Size = "Small",
			Font = "Mono",
			Color = State.computed(
				entry.Scope,
				{ current, Theme.color("Text"), Theme.color("Secondary") },
				function(at, text, secondary)
					return if at == index then text else secondary
				end
			),
			Props = {
				LayoutOrder = index,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				Changed = { AbsoluteSize = mark, AbsolutePosition = mark },
				Parent = names,
			},
		})
		Shape.padding(entry.Scope, 0, 2).Parent = label
		labels[index] = label
		entry.Scope:Add(function()
			if labels[index] == label then
				labels[index] = nil
			end
		end)
		return nil
	end)
	scope:Add(current:onChange(mark))

	local help = Label(scope, {
		Text = State.computed(scope, { shown }, explain),
		Size = "Small",
		Color = "Secondary",
		Props = { Name = "Help", LayoutOrder = 2, Size = UDim2.fromScale(0, 1) },
	})
	Shape.fill(scope).Parent = help
	return New(scope, "Frame", { Name = "Signature" }, {
		New(scope, "Frame", {
			Name = "Content",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.new(1, 0, 0, HEIGHT),
		}, {
			Shape.row(scope, 2.5),
			New(scope, "Frame", {
				Name = "Arguments",
				LayoutOrder = 1,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
			}, {
				Marker(scope, { Range = range, Axis = "X", Radius = "Chip" }) :: Instance,
				names,
			}),
			help :: Instance,
		}),
	}, options.Props)
end
