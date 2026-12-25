--!strict
--[[
	Short messages about what a command did, or why it couldn't. Shell/Toasts.luau shows them
	and decides when each has been up long enough.

		Toasts.Show({ Kind = "success", Text = "Kicked Bob." })

	The same message again counts up instead of adding another. With a Key, a new one takes the place of the last with
	the same Key instead.
]]

local Client = script.Parent.Parent
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)

--- Replaced rather than changed, like everything in a state.
export type Entry = {
	Id: number,
	Kind: Types.MessageKind,
	Title: string?,
	Text: string,
	--- Seconds to stay. Worked out from the length of the text when nil.
	Duration: number?,
	--- How many times the message came.
	Count: number,
	--- Middle of what caused it on the screen, for it to grow out of.
	From: Vector2?,
	Key: string?,
	Actions: { Action },
	--- Whether it is there until somebody takes it away.
	Stays: boolean,
	--- For the answer of a command that can be undone.
	Undo: Undo?,
}

--- What "undo" takes to put back what the command did, and how far that is. Pressing the button leaves the toast where it
--- is, and what came of it takes the place of the words.
export type Undo = { Id: number, Phase: "ready" | "running" | "done" }

--- A button on a toast, for more about what it says. Pressing it takes the toast away.
export type Action = { Label: string, OnActivated: (from: Vector2) -> () }

export type Options = {
	--- What it is about, for toasts of which only the latest matters.
	Key: string?,
	Actions: { Action }?,
	Stays: boolean?,
}

local Toasts = {}

--- Oldest first.
Toasts.List = State.value({} :: { Entry })

--- Undoes something by its ID and returns the answer. Yields. Only staff have it, see Stores/Undo. Without it no toast has
--- the button.
Toasts.OnUndo = nil :: ((id: number) -> Types.CommandResult)?

--- The answer is shown no sooner than this many seconds after a press, so that the button is seen to do something.
local MIN_UNDOING = 0.32

local lastId = 0

--- Whether the same message can count up in place of another toast. One that is being undone has something else to say.
local function isAgain(entry: Entry, toast: Types.Toast, undo: Undo?): boolean
	return entry.Kind == toast.Kind
		and entry.Title == toast.Title
		and entry.Text == toast.Text
		and (entry.Undo == nil) == (undo == nil)
		and (not entry.Undo or entry.Undo.Phase == "ready")
end

function Toasts.Show(toast: Types.Toast, from: Vector2?, options: Options?)
	local extra: Options = options or {}
	local actions = extra.Actions or {}
	local undo: Undo? = if toast.Undo and Toasts.OnUndo then { Id = toast.Undo, Phase = "ready" } else nil
	local list = table.clone(Toasts.List:get())
	for index, entry in list do
		if isAgain(entry, toast, undo) then
			local again = table.clone(entry)
			again.Count += 1
			again.Actions = actions
			again.Undo = undo
			list[index] = again
			Toasts.List:set(list)
			return
		end
	end
	if extra.Key then
		for index = #list, 1, -1 do
			if list[index].Key == extra.Key then
				table.remove(list, index)
			end
		end
	end
	lastId += 1
	table.insert(list, {
		Id = lastId,
		Kind = toast.Kind,
		Title = toast.Title,
		Text = toast.Text,
		Duration = toast.Duration,
		Count = 1,
		From = from,
		Key = extra.Key,
		Actions = actions,
		Stays = extra.Stays == true,
		Undo = undo,
	})
	Toasts.List:set(list)
end

--- Shows what commands answered, growing out of the given place on the screen.
function Toasts.Report(results: { Types.CommandResult }, from: Vector2?)
	for _, result in results do
		if result.Message then
			Toasts.Show({
				Kind = if result.Ok then "success" else "error",
				Text = result.Message,
				Undo = result.Undo,
			}, from)
		end
	end
end

local function keep(matches: (entry: Entry) -> boolean)
	local list = {}
	for _, entry in Toasts.List:get() do
		if matches(entry) then
			table.insert(list, entry)
		end
	end
	if #list < #Toasts.List:get() then
		Toasts.List:set(list)
	end
end

--- Takes one away. Does nothing if it already left.
function Toasts.Dismiss(id: number)
	keep(function(entry)
		return entry.Id ~= id
	end)
end

--- Puts something else into the place of an entry. Returns whether it is still there.
local function change(id: number, update: (entry: Entry) -> ()): boolean
	local list = table.clone(Toasts.List:get())
	for index, entry in list do
		if entry.Id == id then
			local changed = table.clone(entry)
			update(changed)
			list[index] = changed
			Toasts.List:set(list)
			return true
		end
	end
	return false
end

--- Undoes what a toast is about. The toast stays and says what came of it. Does nothing the second time. Yields.
function Toasts.Undo(id: number)
	local run = Toasts.OnUndo
	local undoId: number? = nil
	for _, entry in Toasts.List:get() do
		if entry.Id == id and entry.Undo and entry.Undo.Phase == "ready" then
			undoId = entry.Undo.Id
		end
	end
	if not run or not undoId then
		return
	end
	local commandId = undoId :: number
	change(id, function(entry)
		entry.Undo = { Id = commandId, Phase = "running" }
	end)
	local startedAt = os.clock()
	local result = run(commandId)
	local rest = startedAt + MIN_UNDOING - os.clock()
	if rest > 0 then
		task.wait(rest)
	end
	local kind: Types.MessageKind = if result.Ok then "success" else "error"
	local text = result.Message or "Undone."
	local isThere = change(id, function(entry)
		entry.Kind, entry.Title, entry.Text, entry.Count = kind, nil, text, 1
		entry.Undo = { Id = commandId, Phase = "done" }
	end)
	if not isThere then
		-- It was sent off meanwhile.
		Toasts.Show({ Kind = kind, Text = text })
	end
end

--- Takes away those whose button would undo what was undone in another way.
function Toasts.DismissUndone(ids: { number })
	keep(function(entry)
		return not (entry.Undo and entry.Undo.Phase == "ready" and table.find(ids, entry.Undo.Id))
	end)
end

--- Takes away those with one of these keys, once what they are about is on the screen in another way.
function Toasts.DismissKeys(matches: (key: string) -> boolean)
	keep(function(entry)
		return entry.Key == nil or not matches(entry.Key)
	end)
end

return Toasts
