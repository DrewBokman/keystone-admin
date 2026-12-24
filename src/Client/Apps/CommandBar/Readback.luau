--!strict
--[[
	The line under the command that says what it will do: the command, headshots of the people it
	is for, and the rest in words. Or why it can't run, which is only red once that was tried.
]]

local Client = script.Parent.Parent.Parent
local ChipRow = require(Client.Components.ChipRow)
local Icon = require(Client.Components.Icon)
local KeyHint = require(Client.Components.KeyHint)
local Label = require(Client.Components.Label)
local Meaning = require(script.Parent.Meaning)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Meaning: State.State<Meaning.Meaning>,
	--- The player's own ID, who is called "You".
	UserId: number,
	--- What Enter does when the line can run, e.g. "Run 2 commands".
	RunLabel: State.State<string>,
	--- Least height, in pixels.
	MinHeight: State.State<number>,
	Props: New.Properties?,
}

export type Readback = {
	Root: Frame,
	--- What it needs to show everything.
	Height: State.State<number>,
}

--- About how wide a chip is, apart from its name and with the gap after it, and a character.
local CHIP_WIDTH = 38
local CHARACTER_WIDTH = 7.5
local MAX_CHIP_WIDTH = 160
--- Kept free for the count of people, the key hint, and the start of the other arguments.
local COUNT_WIDTH = 60
local HINT_WIDTH = 76
local MAX_REST_WIDTH = 130

--- The people that fit in a width, and how many are left over.
local function fit(people: { any }, userId: number, width: number): ({ ChipRow.Item }, number)
	local items: { ChipRow.Item } = {}
	local used = 0
	for _, person in people do
		local name = if person.UserId == userId then "You" else person.DisplayName
		used += math.min(CHIP_WIDTH + (utf8.len(name) or #name) * CHARACTER_WIDTH, MAX_CHIP_WIDTH)
		if #items > 0 and used > width then
			break
		end
		table.insert(items, { Key = person.UserId, Label = name, UserId = person.UserId })
	end
	local left = #people - #items
	if left > 0 then
		table.insert(items, { Key = "+", Label = `+{left}` })
	end
	return items, left
end

return function(scope: Scope.Scope, options: Options): Readback
	--- The last one that had something to say, which stays while the line folds away.
	local shown = State.value(options.Meaning:get())
	scope:Add(options.Meaning:onChange(function(meaning)
		if meaning.Kind ~= "none" then
			shown:set(meaning)
		end
	end))
	local width = State.value(0)
	local messageHeight = State.value(0)

	local isSentence = State.computed(scope, { shown }, function(meaning: Meaning.Meaning)
		return meaning.Lead ~= ""
	end)
	local isProblem = State.computed(scope, { shown }, function(meaning: Meaning.Meaning)
		return meaning.Kind == "problem"
	end)
	local isMessage = State.computed(scope, { isSentence }, function(sentence)
		return not sentence
	end)
	local people = State.computed(scope, { shown, width }, function(meaning: Meaning.Meaning, space)
		local others = (#meaning.Lead * CHARACTER_WIDTH + COUNT_WIDTH)
			+ math.min(#meaning.Rest * CHARACTER_WIDTH, MAX_REST_WIDTH)
			+ HINT_WIDTH
		local items, left = fit(meaning.People, options.UserId, space - others)
		return { Items = items, Left = left, Total = #meaning.People }
	end)

	local mark = Motion.spring(scope, 1, Motion.Pop)
	scope:Add(isProblem:onChange(function(problem)
		if problem then
			mark:Jump(0.4)
			mark:To(1)
		end
	end))

	local message: Frame
	message = New(scope, "Frame", {
		Name = "Message",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = isMessage,
		Changed = {
			AbsoluteSize = function()
				messageHeight:set(Measure.size(message).Y)
			end,
		},
	}, {
		Shape.padding(scope, 2, 0),
		Shape.row(scope, 2, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		New(scope, "Frame", {
			Name = "Mark",
			LayoutOrder = 1,
			Size = State.computed(scope, { Theme.textSize("Body") }, function(height: number)
				return UDim2.fromOffset(16, height)
			end),
			Visible = isProblem,
		}, {
			New(scope, "Frame", {
				Name = "Middle",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(16, 16),
			}, {
				Icon(scope, { Name = "Alert", Color = Theme.color("Danger") }) :: Instance,
				New(scope, "UIScale", { Scale = mark.Value }),
			}),
		}),
		New(scope, "Frame", {
			Name = "Words",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
		}, {
			Shape.fill(scope),
			Label(scope, {
				Text = State.computed(scope, { shown }, function(meaning: Meaning.Meaning)
					return meaning.Rest
				end),
				Color = State.computed(
					scope,
					{ isProblem, Theme.color("Text"), Theme.color("Secondary") },
					function(problem, text, secondary)
						return if problem then text else secondary
					end
				),
				Wrapped = true,
				Props = { Name = "Text" },
			}) :: Instance,
		}),
	})

	local sentence: Frame = New(scope, "Frame", {
		Name = "Sentence",
		Size = State.computed(scope, { options.MinHeight }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Visible = isSentence,
	}, {
		Shape.row(scope, 2),
		Label(scope, {
			Text = State.computed(scope, { shown, people }, function(meaning: Meaning.Meaning, who)
				return if who.Left > 0 then `{meaning.Lead} {who.Total} people` else meaning.Lead
			end),
			Font = "SemiBold",
			Props = { Name = "Lead", LayoutOrder = 1 },
		}) :: Instance,
		ChipRow(scope, {
			Items = State.computed(scope, { people }, function(who)
				return who.Items
			end),
			-- Cut to what fits already.
			Max = math.huge,
			Props = {
				LayoutOrder = 2,
				Visible = State.computed(scope, { people }, function(who)
					return who.Total > 0
				end),
			},
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { shown }, function(meaning: Meaning.Meaning)
				return meaning.Rest
			end),
			Color = "Secondary",
			Props = { Name = "Rest", LayoutOrder = 3, Size = UDim2.fromScale(0, 1) },
		}) :: Instance,
		New(scope, "Frame", {
			Name = "RunHint",
			LayoutOrder = 4,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			Visible = State.computed(scope, { shown }, function(meaning: Meaning.Meaning)
				return meaning.Kind == "outcome"
			end),
		}, {
			Shape.row(scope, 0),
			KeyHint(scope, { Key = "Enter", Label = options.RunLabel }) :: Instance,
		}),
	})
	Shape.fill(scope).Parent = sentence:FindFirstChild("Rest")

	local root: Frame
	root = New(scope, "Frame", {
		Name = "Readback",
		Changed = {
			AbsoluteSize = function()
				width:set(Measure.size(root).X)
			end,
		},
	}, { sentence, message }, options.Props)

	return {
		Root = root,
		Height = State.computed(
			scope,
			{ isMessage, messageHeight, options.MinHeight },
			function(wraps, tall, least): number
				return if wraps then math.max(tall, least) else least
			end
		),
	}
end
