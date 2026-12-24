--!strict
--[[
	A field for one command, with the same suggestions as the command bar in a menu below it, and what the command does
	or what is wrong with it in words.

		LineField(scope, { Text = line, Catalog = Session.Catalog, Placeholder = "Type a command" })

	Tab takes the best suggestion. The arrow keys and Enter choose another one.
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent.Parent
local Shared = Client.Parent.Shared
local Alone = require(Shared.Automation.Alone)
local Autocomplete = require(Shared.Autocomplete)
local Describe = require(Shared.Describe)
local Label = require(Client.Components.Label)
local Menu = require(Client.Components.Menu)
local New = require(Client.Core.New)
local Parser = require(Shared.Parser)
local People = require(Client.Stores.People)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Steps = require(Shared.Automation.Steps)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local Types = require(Shared.Types)
local Values = require(Shared.Completion.Values)

export type Options = {
	Text: State.State<string>,
	--- Has the commands that can be used here.
	Catalog: State.State<Types.Catalog>,
	Placeholder: string,
	--- Names of the placeholders that are used so far. Offers placeholders if it is there.
	Placeholders: State.State<{ string }>?,
	--- Nobody will be there who runs it, so only words for players that work without are offered.
	Alone: boolean?,
	--- Several commands can be joined by &&.
	Chains: boolean?,
	MaxLength: number?,
	--- What the server said about it.
	Problem: State.State<string?>,
	--- Said while it is empty.
	Hint: string?,
	--- Enter was pressed and there was nothing to choose.
	OnEnter: (() -> ())?,
	Props: New.Properties?,
}

export type LineField = {
	Root: Frame,
	Focus: () -> (),
	--- What keeps the line from being used, or nil. Also for an empty one.
	Problem: State.State<string?>,
}

type Suggestion = Autocomplete.Suggestion

--- More than anybody looks through. Typing another letter is quicker.
local MAX_OFFERS = 40

local PLAYER_TYPES: { [string]: boolean } = { player = true, players = true, user = true }

--- A list of the commands in a catalog that has only some of them.
local function findIn(catalog: Types.Catalog): (name: string) -> { Types.ArgSpec }?
	local args: { [string]: { Types.ArgSpec } } = {}
	for _, command in catalog.Commands do
		args[command.Name] = command.Args
		for _, alias in command.Aliases do
			args[alias] = command.Args
		end
	end
	return function(name)
		return args[string.lower(name)]
	end
end

--- What is wrong with one command, as far as it can be known here. The server looks again when it is saved.
local function findProblem(
	step: string,
	catalog: Types.Catalog,
	findArgs: (name: string) -> { Types.ArgSpec }?
): string?
	local problem = Steps.CheckOne(step, findArgs)
	if problem then
		return problem
	end
	local segment = Parser.Parse(step, "")[1]
	for index, spec in findArgs(Steps.GetName(step)) or {} do
		local token = segment.Tokens[index + 1]
		if not token then
			break
		end
		local raw = if spec.Type == "text" then Parser.Rest(step, segment, index + 1) else token.Value
		-- Who is here can be different when it runs.
		if raw ~= "" and not PLAYER_TYPES[spec.Type] and not string.find(raw, "{%a+%d?}") then
			local check = Values.Check(catalog, People.World:get(), spec, raw)
			if check.Problem then
				return check.Problem
			end
		end
	end
	return nil
end

--- The names of placeholders to offer for an argument: one of each kind that fits, those that are there already, and
--- one more where that makes sense.
local function offerNames(argType: string, used: { string }): { string }
	local names: { string } = {}
	local kinds = Steps.GetFitting(argType)
	if argType == "text" then
		-- Everything fits into a text, and a text is the likeliest.
		kinds = { "text" }
		for _, kind in Steps.GetFitting(argType) do
			if kind ~= "text" then
				table.insert(kinds, kind)
			end
		end
	end
	for _, kind in kinds do
		table.insert(names, kind)
		local highest = if table.find(used, kind) then 1 else 0
		for number = 2, 9 do
			if table.find(used, `{kind}{number}`) then
				table.insert(names, `{kind}{number}`)
				highest = number
			end
		end
		if highest > 0 and highest < 9 and kind ~= "text" and #used < Steps.MAX_PLACEHOLDERS then
			table.insert(names, `{kind}{highest + 1}`)
		end
	end
	return names
end

--- Placeholders that fit where the caret is.
local function suggestPlaceholders(
	text: string,
	cursor: number,
	completion: Autocomplete.Completion,
	used: { string }
): { Suggestion }
	local command, index = completion.Command, completion.ArgIndex
	local spec = if command and index then command.Args[index] else nil
	if not command or not spec then
		return {}
	end
	local before, after = string.sub(text, 1, cursor - 1), string.sub(text, cursor)
	local typed = string.match(before, "{%w*$") or ""
	local isText = spec.Type == "text"
	-- In the middle of a sentence they would be in the way.
	local isNew = string.match(before, "%s$") ~= nil and string.match(after, "^%S") == nil
	local isFirst = isText and select(2, string.gsub(before, "%S+", "")) <= (index :: number)
	if typed == "" and not (isNew and (not isText or isFirst)) then
		return {}
	end
	local offers: { Suggestion } = {}
	for _, name in offerNames(spec.Type, used) do
		local insert = `\{{name}}`
		if string.sub(insert, 1, #typed) ~= string.lower(typed) then
			continue
		end
		local kind = string.match(name, "^%a+") :: string
		local offer: Suggestion = {
			Label = insert,
			Detail = `Asks for {Steps.KINDS[kind].Words}`,
			Kind = "value",
			Insert = insert,
			ReplaceStart = cursor - #typed,
			ReplaceFinish = cursor - 1,
			Matches = {},
			KeepOpen = false,
			Continues = (index :: number) < #command.Args or isText,
		}
		table.insert(offers, offer)
	end
	return offers
end

return function(scope: Scope.Scope, options: Options): LineField
	local text, catalog = options.Text, options.Catalog
	local cursor = State.value(#text:get() + 1)
	local focused = State.value(false)
	local isOpen = State.value(false)
	local used = options.Placeholders
	local findArgs = findIn(catalog:get())
	scope:Add(catalog:onChange(function(new)
		findArgs = findIn(new)
	end))

	local completion = State.computed(
		scope,
		{ text, cursor, catalog, People.World, Runner.Usage },
		function(typed, at, commands, world, usage)
			return Autocomplete.Complete({
				Text = typed,
				Cursor = at,
				Catalog = commands,
				World = world,
				Usage = usage,
			})
		end
	)
	local offers = State.computed(
		scope,
		{ completion, used or State.value({}) },
		function(result: Autocomplete.Completion, names): { Suggestion }
			local list = if used then suggestPlaceholders(text:get(), cursor:get(), result, names) else {}
			for _, suggestion in result.Suggestions do
				local isWho = suggestion.Kind == "player"
					or suggestion.Kind == "selector"
					or suggestion.Kind == "team"
				local isFine = suggestion.Kind ~= "hint"
					and not (options.Alone and isWho and not Alone.Fits(suggestion.Insert))
				if isFine and #list < MAX_OFFERS then
					table.insert(list, suggestion)
				end
			end
			return list
		end
	)
	local items = State.computed(scope, { offers }, function(list: { Suggestion }): { Menu.Item }
		local rows: { Menu.Item } = {}
		for index, suggestion in list do
			rows[index] = { Id = tostring(index), Label = suggestion.Label, Detail = suggestion.Detail }
		end
		return rows
	end)

	local problem = State.computed(
		scope,
		{ text, catalog, options.Problem },
		function(typed, commands, said): string?
			if said then
				return said
			elseif not string.find(typed, "%S") then
				return "Write a command."
			end
			local prefix = commands.Interface.Prefix
			local steps = Steps.Split(typed, prefix)
			if not options.Chains and #steps > 1 then
				return "Write one command for each step."
			end
			for _, step in steps do
				local found = findProblem(step, commands, findArgs)
				if found then
					return found
				end
			end
			return nil
		end
	)
	--- Said in the colour for problems once nobody is typing any more.
	local isWrong = State.computed(
		scope,
		{ problem, focused, text, options.Problem },
		function(found, active, typed, said)
			return said ~= nil or (found ~= nil and not active and string.find(typed, "%S") ~= nil)
		end
	)

	local field: TextField.TextField
	--- The last time something was chosen with Enter, which also leaves the field.
	local chosenAt = -math.huge

	--- Puts a suggestion in. The keyboard comes back a moment later: at once it would close and open forever on iOS.
	local function accept(suggestion: Suggestion?)
		if not suggestion then
			return
		end
		local new, at = Autocomplete.Apply(text:get(), suggestion)
		text:set(new)
		cursor:set(at)
		task.defer(function()
			if scope:IsDestroyed() then
				return
			end
			if not field.Box:IsFocused() then
				field.Box:CaptureFocus()
			end
			field.Box.CursorPosition = at
		end)
	end

	field = TextField(scope, {
		Text = text,
		Placeholder = options.Placeholder,
		MaxLength = options.MaxLength or Steps.MAX_LENGTH,
		Invalid = isWrong,
		OnSubmit = function()
			task.defer(function()
				if os.clock() - chosenAt > 0.1 and options.OnEnter and not scope:IsDestroyed() then
					options.OnEnter()
				end
			end)
		end,
	})
	local box = field.Box

	--- The suggestions are there while somebody writes and there are any.
	local function follow()
		isOpen:set(focused:get() and #items:get() > 0)
	end
	scope:Connect(box.Focused, function()
		focused:set(true)
		follow()
	end)
	scope:Connect(box.FocusLost, function()
		focused:set(false)
	end)
	scope:Connect(box:GetPropertyChangedSignal("CursorPosition"), function()
		if box.CursorPosition > 0 then
			cursor:set(box.CursorPosition)
		end
	end)
	scope:Add(items:onChange(follow))
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.Tab and box:IsFocused() then
			local typed = string.gsub(box.Text, "\t", "")
			if typed ~= box.Text then
				box.Text = typed
			end
			accept(offers:get()[1])
		end
	end)
	Menu(scope, {
		Open = isOpen,
		Anchor = field.Root,
		Box = box,
		Items = items,
		Selected = State.value(""),
		Font = "Mono",
		OnSelected = function(id)
			chosenAt = os.clock()
			accept(offers:get()[tonumber(id) :: number])
		end,
	})

	local said = State.computed(
		scope,
		{ completion, problem, isWrong, focused, offers },
		function(result: Autocomplete.Completion, found, wrong, active): string
			local command, index = result.Command, result.ArgIndex
			if wrong then
				return found or ""
			elseif not command then
				if active and #offers:get() > 0 then
					return ""
				end
				return if string.find(text:get(), "%S") then found or "" else options.Hint or ""
			elseif active and index then
				local spec = command.Args[index]
				return `{spec.Name}: {Describe.Argument(spec)}`
			end
			return command.Description
		end
	)
	local root: Frame = New(scope, "Frame", {
		Name = "LineField",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.column(scope, 1),
		field.Root,
		Label(scope, {
			Text = said,
			Size = "Small",
			Color = State.computed(
				scope,
				{ isWrong, Theme.color("Danger"), Theme.color("Secondary") },
				function(wrong, danger, rest): Color3
					return if wrong then danger else rest
				end
			),
			Wrapped = true,
			Props = {
				Name = "Said",
				LayoutOrder = 2,
				Visible = State.computed(scope, { said }, function(words)
					return words ~= ""
				end),
			},
		}) :: Instance,
	}, options.Props)
	field.Root.LayoutOrder = 1

	return {
		Root = root,
		Problem = problem,
		Focus = function()
			if UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
				GuiService.SelectedObject = box
			else
				box:CaptureFocus()
				box.CursorPosition = #box.Text + 1
			end
		end,
	}
end
