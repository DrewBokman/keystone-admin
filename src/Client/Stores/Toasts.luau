--!strict
--[[
	Short messages about what a command did, or why it couldn't. Shell/Toasts.luau shows them
	and decides when each has been up long enough.

		Toasts.Show({ Kind = "success", Text = "Kicked Bob." })

	The same message again counts up instead of adding another.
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
}

local Toasts = {}

--- Oldest first.
Toasts.List = State.value({} :: { Entry })

local lastId = 0

function Toasts.Show(toast: Types.Toast, from: Vector2?)
	local list = table.clone(Toasts.List:get())
	for index, entry in list do
		if entry.Kind == toast.Kind and entry.Title == toast.Title and entry.Text == toast.Text then
			local again = table.clone(entry)
			again.Count += 1
			list[index] = again
			Toasts.List:set(list)
			return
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
	})
	Toasts.List:set(list)
end

--- Takes one away. Does nothing if it already left.
function Toasts.Dismiss(id: number)
	local list = {}
	for _, entry in Toasts.List:get() do
		if entry.Id ~= id then
			table.insert(list, entry)
		end
	end
	if #list < #Toasts.List:get() then
		Toasts.List:set(list)
	end
end

return Toasts
