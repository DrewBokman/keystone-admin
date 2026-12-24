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
}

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

local lastId = 0

function Toasts.Show(toast: Types.Toast, from: Vector2?, options: Options?)
	local extra: Options = options or {}
	local actions = extra.Actions or {}
	local list = table.clone(Toasts.List:get())
	for index, entry in list do
		if entry.Kind == toast.Kind and entry.Title == toast.Title and entry.Text == toast.Text then
			local again = table.clone(entry)
			again.Count += 1
			again.Actions = actions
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
	})
	Toasts.List:set(list)
end

--- Shows what commands answered, growing out of the given place on the screen.
function Toasts.Report(results: { Types.CommandResult }, from: Vector2?)
	for _, result in results do
		if result.Message then
			Toasts.Show({ Kind = if result.Ok then "success" else "error", Text = result.Message }, from)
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

--- Takes away those with one of these keys, once what they are about is on the screen in another way.
function Toasts.DismissKeys(matches: (key: string) -> boolean)
	keep(function(entry)
		return entry.Key == nil or not matches(entry.Key)
	end)
end

return Toasts
