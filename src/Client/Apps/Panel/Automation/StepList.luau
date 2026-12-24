--!strict
--[[
	The steps of a draft, one below another: commands with their suggestions, and pauses. Custom commands and scheduled
	events both use it.
]]

local Client = script.Parent.Parent.Parent.Parent
local Automation = require(Client.Stores.Automation)
local Button = require(Client.Components.Button)
local Device = require(Client.Core.Device)
local Each = require(Client.Core.Each)
local Icon = require(Client.Components.Icon)
local IconButton = require(Client.Components.IconButton)
local Label = require(Client.Components.Label)
local LineField = require(script.Parent.LineField)
local Measure = require(Client.Core.Measure)
local Menu = require(Client.Components.Menu)
local New = require(Client.Core.New)
local NumberField = require(Client.Components.NumberField)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Steps = require(Client.Parent.Shared.Automation.Steps)
local Theme = require(Client.Theme)
local Types = require(Client.Parent.Shared.Types)

export type Options = {
	Draft: Automation.Draft,
	--- Has only the commands that can be a step.
	Catalog: State.State<Types.Catalog>,
	Props: New.Properties?,
}

--- Seconds of a new pause.
local PAUSE = 5
local NUMBER_WIDTH = 24
--- Until a step that was removed has folded away.
local FOLD_SECONDS = 0.6

--- The number of a step, or the mark of a pause, in front of it.
local function badge(scope: Scope.Scope, number: State.State<string>, isPause: boolean): Frame
	return New(scope, "Frame", {
		Name = "Number",
		LayoutOrder = 1,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(NUMBER_WIDTH, height)
		end),
	}, {
		New(scope, "TextLabel", {
			Name = "Badge",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromOffset(NUMBER_WIDTH, NUMBER_WIDTH),
			BackgroundColor3 = Theme.color("Hover"),
			BackgroundTransparency = 0,
			Text = number,
			TextColor3 = Theme.color("Secondary"),
			TextSize = Theme.textSize("Small"),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Theme.font("SemiBold"),
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "Frame", {
				Name = "Clock",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(12, 12),
				Visible = isPause,
			}, { Icon(scope, { Name = "Clock", Size = 12, Color = Theme.color("Secondary") }) :: Instance }),
		}),
	})
end

--- What can be done with a step, behind a button at its end.
local function actions(
	scope: Scope.Scope,
	draft: Automation.Draft,
	step: State.State<Automation.Step>
): GuiObject
	local isOpen = State.value(false)
	local id = step:get().Id
	local button = IconButton(scope, {
		Icon = "More",
		Label = "Move or remove",
		OnActivated = function()
			isOpen:set(not isOpen:get())
		end,
		Props = { LayoutOrder = 3 },
	})
	Menu(scope, {
		Open = isOpen,
		Anchor = button,
		Selected = State.value(""),
		Items = State.computed(scope, { draft.Steps }, function(steps: { Automation.Step }): { Menu.Item }
			local items: { Menu.Item } = {}
			if steps[1] and steps[1].Id ~= id then
				table.insert(items, { Id = "up", Label = "Move up" })
			end
			if steps[#steps] and steps[#steps].Id ~= id then
				table.insert(items, { Id = "down", Label = "Move down" })
				table.insert(items, { Id = "pause", Label = "Add a pause after it" })
			end
			table.insert(items, { Id = "copy", Label = "Make a copy" })
			table.insert(items, { Id = "remove", Label = "Remove" })
			return items
		end),
		OnSelected = function(action)
			if action == "up" or action == "down" then
				Automation.MoveStep(draft, id, if action == "up" then -1 else 1)
			elseif action == "pause" then
				Automation.AddStep(draft, Steps.Wait(PAUSE), id)
			elseif action == "copy" then
				Automation.AddStep(draft, step:get().Text, id)
			else
				Automation.RemoveStep(draft, id)
			end
		end,
	})
	return button
end

return function(scope: Scope.Scope, options: Options): Frame
	local draft = options.Draft
	local used = State.computed(scope, { draft.Steps }, function(steps: { Automation.Step }): { string }
		local texts: { string }, names: { string } = {}, {}
		for index, step in steps do
			texts[index] = step.Text
		end
		for index, placeholder in Steps.GetPlaceholders(texts) do
			names[index] = placeholder.Name
		end
		return names
	end)

	local list: Frame = New(scope, "Frame", {
		Name = "List",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, { Shape.column(scope, 0) })

	local function fillCommand(
		own: Scope.Scope,
		step: State.State<Automation.Step>,
		position: State.State<number>
	): GuiObject
		local id = step:get().Id
		local text = State.value(step:get().Text)
		own:Add(text:onChange(function(typed)
			if typed ~= step:get().Text then
				Automation.SetStep(draft, id, typed)
			end
		end))
		own:Add(step:onChange(function(new: Automation.Step)
			text:set(new.Text)
		end))
		local field = LineField(own, {
			Text = text,
			Catalog = options.Catalog,
			Placeholder = "Type a command, such as announce",
			Placeholders = if draft.Kind == "commands" then used else nil,
			Alone = draft.Kind == "events",
			Problem = State.computed(own, { draft.Failure, position }, function(failure, index): string?
				return if failure and failure.Step == index then failure.Text else nil
			end),
			OnEnter = function()
				if string.find(text:get(), "%S") then
					Automation.AddStep(draft, "", id)
				end
			end,
		})
		if draft.Newest:get() == id and Device.Input:get() ~= "gamepad" then
			draft.Newest:set(nil)
			-- Once it has some room, so that the page can scroll to it.
			own:Delay(0.05, field.Focus)
		end
		return field.Root
	end

	local function fillPause(own: Scope.Scope, step: State.State<Automation.Step>): GuiObject
		local id = step:get().Id
		return New(own, "Frame", {
			Name = "Pause",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, {
			Shape.row(own, 2),
			Label(own, { Text = "Wait", Color = "Secondary", Props = { LayoutOrder = 1 } }) :: Instance,
			NumberField(own, {
				Value = State.computed(own, { step }, function(current: Automation.Step)
					return Steps.GetWait(current.Text) or 0
				end),
				Show = function(value)
					return if value == 1 then "1 second" else `{value} seconds`
				end,
				Min = 1,
				Max = Steps.MAX_WAIT,
				OnChanged = function(value)
					local seconds = if type(value) == "number" then math.round(value) else 0
					Automation.SetStep(draft, id, Steps.Wait(math.clamp(seconds, 1, Steps.MAX_WAIT)))
				end,
				Props = {
					LayoutOrder = 2,
					Size = State.computed(own, { Theme.Control }, function(height)
						return UDim2.fromOffset(180, height)
					end),
				},
			}) :: Instance,
		})
	end

	--- Counts commands only, because pauses belong to what comes after them.
	local numbers = State.computed(
		scope,
		{ draft.Steps },
		function(steps: { Automation.Step }): { [number]: string }
			local byId: { [number]: string } = {}
			local count = 0
			for _, step in steps do
				if Steps.GetWait(step.Text) and string.find(step.Text, "%d") then
					byId[step.Id] = ""
				else
					count += 1
					byId[step.Id] = tostring(count)
				end
			end
			return byId
		end
	)

	Each(scope, draft.Steps, function(step: Automation.Step)
		return step.Id
	end, function(entry)
		local own, step = entry.Scope, entry.Item
		local first = step:get()
		local position = State.computed(own, { draft.Steps }, function(steps: { Automation.Step }): number
			for index, other in steps do
				if other.Id == first.Id then
					return index
				end
			end
			return 0
		end)
		local isPause = Steps.GetWait(first.Text) ~= nil and string.find(first.Text, "%d") ~= nil
		Reveal(own, {
			Open = entry.Present,
			Build = function(inner, parent)
				New(inner, "Frame", {
					Name = "Step",
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
					Parent = parent,
				}, {
					Shape.padding(inner, 0.5, 0.25, 1.5, 0),
					Shape.row(inner, 2, { VerticalAlignment = Enum.VerticalAlignment.Top }),
					badge(
						inner,
						State.computed(inner, { numbers }, function(all): string
							return all[first.Id] or ""
						end),
						isPause
					),
					New(inner, "Frame", {
						Name = "Contents",
						LayoutOrder = 2,
						AutomaticSize = Enum.AutomaticSize.Y,
					}, {
						Shape.fill(inner),
						if isPause then fillPause(inner, step) else fillCommand(inner, step, position),
					}),
					actions(inner, draft, step),
				})
			end,
			Props = { LayoutOrder = entry.Index, Parent = list },
		})
		own:Add(entry.Present:onChange(function(isHere)
			if not isHere then
				own:Delay(FOLD_SECONDS, entry.Remove)
			end
		end))
		return true
	end)

	local test: TextButton
	test = Button(scope, {
		Label = "Try it out",
		Icon = "Play",
		Variant = "ghost",
		OnActivated = function()
			task.spawn(Automation.Test, draft, Measure.center(test))
		end,
		Props = {
			LayoutOrder = 3,
			-- Events run like this with their own button once they are saved.
			Visible = draft.Kind == "commands",
		},
	}) :: TextButton
	return New(scope, "Frame", {
		Name = "Steps",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.column(scope, 1),
		list,
		New(scope, "Frame", {
			Name = "Add",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, {
			Shape.row(scope, 2, { Wraps = true }),
			Button(scope, {
				Label = "Command",
				Icon = "Plus",
				OnActivated = function()
					Automation.AddStep(draft, "")
				end,
				Props = { LayoutOrder = 1 },
			}) :: Instance,
			Button(scope, {
				Label = "Pause",
				Icon = "Clock",
				OnActivated = function()
					Automation.AddStep(draft, Steps.Wait(PAUSE))
				end,
				Props = { LayoutOrder = 2 },
			}) :: Instance,
			test :: Instance,
		}),
	}, options.Props)
end
