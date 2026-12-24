--!strict
--[[
	What is typed in the command bar and what it means, as states. Makes no instances.

	What the keys do:

	Tab         Accepts the best completion, or the row chosen with the arrow keys.
	Enter       Runs the line exactly as it is read back under it. Only when it can't run yet does
	            Enter finish the word that was started, and it never picks something for a word
	            that wasn't. A row chosen with the arrow keys is always accepted first, and a pinned line that
	            was chosen runs at once.
	Up, Down    Move through the rows. Up from the line itself goes through earlier lines instead,
	            and Down returns to what was typed before that. Held, they go on, but only among the rows
	            or only among the earlier lines, wherever they began.

	Selected is the row that Enter would accept, so what is marked is always what will happen.
]]

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Edits = require(script.Parent.Edits)
local People = require(Client.Stores.People)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shortcuts = require(Client.Stores.Shortcuts)
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)
local Windows = require(Client.Stores.Windows)

export type Content = {
	Text: string,
	--- The byte the caret is in front of.
	Cursor: number,
	--- What is new in the text was completed rather than typed.
	Completed: boolean,
}

--- Which of the quick keys make sense where the caret is.
export type Offers = { Complete: boolean, Person: boolean, People: boolean, Comma: boolean, Chain: boolean }

export type Line = {
	Content: State.State<Content>,
	Completion: State.State<Autocomplete.Completion>,
	Selected: State.State<number?>,
	--- The rest of the line if the row that Tab stands for is accepted.
	Ghost: State.State<string?>,
	Offers: State.State<Offers>,
	--- The player tried to run a line that can't run. Until the text changes.
	Tried: State.State<boolean>,
	--- Why the server refused the line. Until the text changes.
	Failure: State.State<string?>,

	--- The text box holds this after an edit.
	Edit: (raw: string, caret: number) -> (),
	MoveCaret: (caret: number) -> (),
	--- Accepts a suggestion, or the one that Tab stands for. Returns whether that changed anything.
	Accept: (index: number?) -> boolean,
	--- Up is -1 and Down is 1. Held says that the key is still down from the move before.
	Move: (step: number, held: boolean?) -> (),
	--- What Enter does. "run" leaves it to the caller to run the line.
	Enter: () -> "run" | "completed" | "refused",
	PutWord: (word: string) -> (),
	PutComma: () -> (),
	PutChain: () -> (),
	--- Shows why a command failed and leaves the rest of the line to be corrected.
	Fail: (problem: string, rest: string) -> (),
	Clear: () -> (),
	--- Keeps a line that wasn't run, so that Up brings it back. Without one that is what is typed.
	Abandon: (text: string?) -> (),
}

--- Whether accepting a suggestion does something.
local function changes(text: string, suggestion: Autocomplete.Suggestion?): boolean
	return suggestion ~= nil and suggestion.Kind ~= "hint" and Autocomplete.Apply(text, suggestion) ~= text
end

--- The argument the caret is in, and the one before it.
local function argumentsAt(completion: Autocomplete.Completion): (Types.ArgSpec?, Types.ArgSpec?)
	local command = completion.Command
	if not command then
		return nil, nil
	end
	local index = completion.ArgIndex
	return if index then command.Args[index] else nil, command.Args[(index or #command.Args + 1) - 1]
end

--- The start and end of a word are where the caret has no space in front of it.
local function isInWord(content: Content): boolean
	return string.find(string.sub(content.Text, 1, content.Cursor - 1), "%S$") ~= nil
end

local function readOffers(content: Content, completion: Autocomplete.Completion): Offers
	local current, previous = argumentsAt(completion)
	local kind = if current then current.Type else ""
	local inWord = isInWord(content)
	local afterComma = string.sub(content.Text, content.Cursor - 1, content.Cursor - 1) == ","
	local listed = if inWord then current else previous
	return {
		Complete = changes(content.Text, completion.Suggestions[1]),
		Person = kind == "players" or kind == "player" or kind == "user",
		People = kind == "players",
		Comma = listed ~= nil and listed.Type == "players" and not afterComma,
		Chain = completion.Ready,
	}
end

return function(scope: Scope.Scope, open: State.State<boolean>): Line
	local content: State.State<Content> = State.value({
		Text = Windows.BarText:get(),
		Cursor = #Windows.BarText:get() + 1,
		Completed = false,
	})

	local function complete(): Autocomplete.Completion
		local current = content:get()
		return Autocomplete.Complete({
			Text = current.Text,
			Cursor = current.Cursor,
			Catalog = Session.Catalog:get(),
			World = People.World:get(),
			Usage = Runner.Usage:get(),
			Pins = Shortcuts.Offers:get(),
		})
	end

	local completion = State.value(complete())
	--- The row chosen with the arrow keys.
	local chosen = State.value(nil :: number?)
	local tried = State.value(false)
	local failure = State.value(nil :: string?)

	--- While going through earlier lines: which one is shown, and what was typed before.
	local recalled: { Index: number, Text: string, Draft: string }? = nil
	--- Whether the last move was among those, rather than the rows.
	local movedLines = false
	--- A line that was closed without running it.
	local abandoned: string? = nil
	--- The text right after someone was added to a list by completing.
	local listed: string? = nil

	local function set(text: string, cursor: number, completed: boolean?)
		State.batch(function()
			if text ~= content:get().Text then
				tried:set(false)
				failure:set(nil)
			end
			chosen:set(nil)
			content:set({ Text = text, Cursor = cursor, Completed = completed == true })
			completion:set(complete())
			Windows.BarText:set(text)
		end)
	end

	local selected = State.computed(
		scope,
		{ content, completion, chosen },
		function(current: Content, result: Autocomplete.Completion, index: number?): number?
			if index then
				return index
			end
			local finishes = not result.Ready
				and isInWord(current)
				and changes(current.Text, result.Suggestions[1])
			return if finishes then 1 else nil
		end
	)

	local ghost = State.computed(
		scope,
		{ content, completion, chosen },
		function(current: Content, result: Autocomplete.Completion, index: number?): string?
			local text, suggestion = current.Text, if index then result.Suggestions[index] else nil
			if not index or index == 1 or not suggestion then
				return result.Ghost
			end
			local new = Autocomplete.Apply(text, suggestion)
			local extends = string.lower(string.sub(new, 1, #text)) == string.lower(text)
			return if extends then string.match(string.sub(new, #text + 1), "^(.-)%s*$") else nil
		end
	)

	local function accept(index: number?): boolean
		local current = content:get()
		local suggestion = completion:get().Suggestions[index or chosen:get() or 1]
		if not suggestion or not changes(current.Text, suggestion) then
			return false
		end
		local argument = argumentsAt(completion:get())
		local text, cursor = Autocomplete.Apply(current.Text, suggestion)
		recalled = nil
		set(text, cursor, true)
		listed = if argument and argument.Type == "players" then text else nil
		return true
	end

	--- Shows an earlier (-1) or later (1) line. Later than the last is what was typed before.
	local function recall(step: number)
		local lines = table.clone(Runner.History:get())
		if abandoned and not table.find(lines, abandoned) then
			table.insert(lines, abandoned)
		end
		local text = content:get().Text
		local from = if recalled and recalled.Text == text
			then recalled
			else { Index = #lines + 1, Text = text, Draft = text }
		local index = from.Index + step
		if index < 1 or index > #lines + 1 then
			return
		end
		local shown = lines[index] or from.Draft
		recalled = if index > #lines then nil else { Index = index, Text = shown, Draft = from.Draft }
		set(shown, #shown + 1, true)
	end

	--- Follows what changed on the server. The chosen row stays the same one, wherever it is now.
	local function refresh()
		if not open:get() then
			return
		end
		local index = chosen:get()
		local row = if index then completion:get().Suggestions[index] else nil
		State.batch(function()
			completion:set(complete())
			chosen:set(nil)
			if not row then
				return
			end
			for position, suggestion in completion:get().Suggestions do
				if suggestion.Kind == row.Kind and suggestion.Insert == row.Insert then
					chosen:set(position)
					break
				end
			end
		end)
	end
	for _, source in { open, Session.Catalog, People.World, Shortcuts.Offers } :: { any } do
		scope:Add(source:onChange(refresh))
	end
	scope:Add(Windows.BarText:onChange(function(text)
		if text ~= content:get().Text then
			set(text, #text + 1)
		end
	end))

	return {
		Content = content,
		Completion = completion,
		Selected = selected,
		Ghost = ghost,
		Offers = State.computed(scope, { content, completion }, readOffers),
		Tried = tried,
		Failure = failure,

		Edit = function(raw, caret)
			local before = content:get().Text
			local interface = Session.Catalog:get().Interface
			-- Whether a line is too long depends on its commands, which the completion says.
			local limit = interface.MaxInputLength + (interface.MaxCodeLength or 0)
			local text, cursor = Edits.Clean(raw, before, caret, limit)
			if listed == before and text == `{before},` then
				-- Completing added a space, which a list that goes on has no use for.
				text, cursor = Edits.PutComma(before, #before + 1)
			end
			listed = nil
			set(text, cursor)
		end,
		MoveCaret = function(caret)
			if caret ~= content:get().Cursor then
				set(content:get().Text, caret)
			end
		end,
		Accept = accept,
		Move = function(step, held)
			local index = chosen:get()
			local isRecalled = recalled ~= nil and recalled.Text == content:get().Text
			local isLines = not index and (step < 0 or isRecalled)
			if held and isLines ~= movedLines then
				return
			end
			movedLines = isLines
			if isLines then
				recall(step)
				return
			end
			local new = (index or selected:get() or 0) + step
			local suggestion = completion:get().Suggestions[new]
			if new < 1 then
				chosen:set(nil)
			elseif suggestion and suggestion.Kind ~= "hint" then
				chosen:set(new)
			end
		end,
		Enter = function()
			local index = selected:get()
			local suggestion = if index then completion:get().Suggestions[index] else nil
			if suggestion and suggestion.Runs and accept(index) then
				-- A pinned line only has to be chosen.
				tried:set(not completion:get().Ready)
				return if completion:get().Ready then "run" else "refused"
			elseif index and accept(index) then
				return "completed"
			elseif completion:get().Ready then
				return "run"
			end
			tried:set(true)
			return "refused"
		end,
		PutWord = function(word)
			local current, result = content:get(), completion:get()
			local command, index = result.Command, result.ArgIndex
			if command and index then
				local text, cursor = Edits.PutWord(current.Text, current.Cursor, word, index < #command.Args)
				set(text, cursor, true)
				listed = if command.Args[index].Type == "players" then text else nil
			end
		end,
		PutComma = function()
			local current = content:get()
			set(Edits.PutComma(current.Text, current.Cursor))
		end,
		PutChain = function()
			set(Edits.PutChain(content:get().Text))
		end,
		Fail = function(problem, rest)
			set(rest, #rest + 1)
			failure:set(problem)
		end,
		Clear = function()
			set("", 1)
		end,
		Abandon = function(unfinished)
			local text = string.match(unfinished or content:get().Text, "^%s*(.-)%s*$") :: string
			if text ~= "" then
				abandoned = if table.find(Runner.History:get(), text) then nil else text
			end
		end,
	}
end
