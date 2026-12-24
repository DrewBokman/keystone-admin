--!strict
--- When an event runs: again and again, at a time of day, or once after a server started. Times are the player's own.

local Client = script.Parent.Parent.Parent.Parent
local Automation = require(Client.Stores.Automation)
local Choices = require(Client.Components.Choices)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local NumberField = require(Client.Components.NumberField)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local When = require(Client.Parent.Shared.Automation.When)

type Timing = Automation.Timing

local KINDS: { Choices.Item } = {
	{ Id = "every", Label = "Again and again" },
	{ Id = "at", Label = "At a time of day" },
	{ Id = "after", Label = "After a server starts" },
}
local OFTEN: { Choices.Item } = {
	{ Id = "15", Label = "15 min" },
	{ Id = "30", Label = "30 min" },
	{ Id = "60", Label = "1 hour" },
	{ Id = "120", Label = "2 hours" },
	{ Id = "360", Label = "6 hours" },
}
local FIELD_WIDTH = 180

local function showMinutes(value: any): string
	return if value == 1 then "1 minute" else `{value} minutes`
end

return function(scope: Scope.Scope, draft: Automation.Draft, props: New.Properties?): Frame
	local timing = draft.Timing
	local function change(key: string, value: any)
		local new = table.clone(timing:get()) :: any
		new[key] = value
		timing:set(new)
	end
	local function read<T>(get: (timing: Timing) -> T): State.State<T>
		return State.computed(scope, { timing }, get)
	end
	--- The fields for one kind, which are only there with that kind.
	local function part(kind: string, children: { Instance }): Frame
		return New(scope, "Frame", {
			Name = kind,
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Visible = read(function(current)
				return current.Kind == kind
			end),
		}, { Shape.column(scope, 2), table.unpack(children) })
	end
	local size = State.computed(scope, { Theme.Control }, function(height)
		return UDim2.fromOffset(FIELD_WIDTH, height)
	end)

	local days: { Choices.Item } = {}
	for offset = 1, 7 do
		-- Monday first, as most calendars have it.
		local index = offset % 7 + 1
		days[offset] = { Id = tostring(index), Label = string.sub(When.DAY_NAMES[index], 1, 3) }
	end
	local time = State.value(timing:get().Time)
	scope:Add(time:onChange(function(text)
		if text ~= timing:get().Time then
			change("Time", text)
		end
	end))

	local problem = read(function(): string?
		return (select(2, Automation.WriteWhen(timing:get())))
	end)
	local isWrong = State.computed(scope, { problem }, function(found)
		return found ~= nil
	end)
	return New(scope, "Frame", {
		Name = "Timing",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.column(scope, 2.5),
		Choices(scope, {
			Items = KINDS,
			Selected = read(function(current): string
				return current.Kind
			end),
			OnSelected = function(id)
				change("Kind", id)
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		part("every", {
			Choices(scope, {
				Items = OFTEN,
				Selected = read(function(current)
					return tostring(current.Every)
				end),
				OnSelected = function(id)
					change("Every", tonumber(id))
				end,
				Props = { LayoutOrder = 1 },
			}) :: Instance,
			NumberField(scope, {
				Value = read(function(current)
					return current.Every
				end),
				Show = showMinutes,
				Min = When.MIN_EVERY,
				Max = When.MAX_MINUTES,
				Step = 5,
				OnChanged = function(value)
					change("Every", value)
				end,
				Props = { LayoutOrder = 2, Size = size },
			}) :: Instance,
		}),
		part("at", {
			TextField(scope, {
				Text = time,
				Placeholder = "18:30 or 6:30 PM",
				Icon = "Clock",
				MaxLength = 10,
				Invalid = isWrong,
				Props = { LayoutOrder = 1, Size = size },
			}).Root :: Instance,
			Choices(scope, {
				Items = days,
				Several = read(function(current): { string }
					local on: { string } = {}
					for index, isOn in current.Days do
						if isOn then
							table.insert(on, tostring(index))
						end
					end
					return on
				end),
				OnSelected = function(id)
					local index = tonumber(id) :: number
					local new = table.clone(timing:get().Days)
					new[index] = not new[index]
					change("Days", new)
				end,
				Props = { LayoutOrder = 2 },
			}) :: Instance,
		}),
		part("after", {
			NumberField(scope, {
				Value = read(function(current)
					return current.After
				end),
				Show = showMinutes,
				Min = 1,
				Max = When.MAX_MINUTES,
				Step = 5,
				OnChanged = function(value)
					change("After", value)
				end,
				Props = { LayoutOrder = 1, Size = size },
			}) :: Instance,
		}),
		Label(scope, {
			Text = read(function(current): string
				local text, wrong = Automation.WriteWhen(current)
				if not text then
					return wrong or ""
				end
				local when = Automation.ReadWhen(text) :: When.When
				return if when.Kind == "at"
					then `{When.Describe(when)}, by your clock. That's {When.FormatTime(
						(When.Parse(text) :: When.When).Time :: number
					)} UTC.`
					elseif when.Kind == "every" then `{When.Describe(when)}, in each server by itself.`
					else `Once, {When.Describe(when)}.`
			end),
			Size = "Small",
			Color = State.computed(
				scope,
				{ isWrong, Theme.color("Danger"), Theme.color("Secondary") },
				function(wrong, danger, rest): Color3
					return if wrong then danger else rest
				end
			),
			Wrapped = true,
			Props = { Name = "Said", LayoutOrder = 3 },
		}) :: Instance,
	}, props)
end
