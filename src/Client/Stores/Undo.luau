--!strict
--[[
	Undoes what the player's own commands did, from the button in an answer, the one in the log, and Ctrl+Z.

		scope:Add(Undo.Start())      gives answers their button
		Undo.Run(id)                 what the server calls "undo #id"
		Undo.Shortcut()              the same as pressing the button of the answer that came last, or else "undo"

	The server decides what can be undone. This only knows which of it was offered, so that Ctrl+Z means nothing to
	somebody who has done nothing, and what is undone by now, so that no button for it is left.
]]

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local Scope = require(Client.Core.Scope)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)
local Toasts = require(script.Parent.Toasts)
local Types = require(Client.Parent.Shared.Types)

--- The command.
local COMMAND = "undo"
--- Seconds for which something that was offered counts for the shortcut, as long as the server keeps it.
local KEEP = 300

local Undo = {}

--- IDs of what was undone while the player was here.
Undo.Done = State.value({} :: { [number]: boolean })

--- When each ID that isn't undone was offered.
local offered: { [number]: number } = {}
--- Whether the shortcut waits for an answer.
local isBusy = false

--- Takes the IDs of what was undone, in whatever way, from the server.
function Undo.Receive(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local ids: { number } = {}
	local done = table.clone(Undo.Done:get())
	for _, id in payload do
		if type(id) == "number" then
			table.insert(ids, id)
			done[id] = true
			offered[id] = nil
		end
	end
	State.batch(function()
		Undo.Done:set(done)
		Toasts.DismissUndone(ids)
	end)
end

--- Undoes something by its ID. Yields until it is answered. Showing the answer is up to the caller.
function Undo.Run(id: number): Types.CommandResult
	local results = Net.Run(`{COMMAND} #{id}`)
	return results[#results] or { Ok = false, Message = "The server didn't answer." }
end

--- Whether the player can undo anything at all.
function Undo.CanUse(): boolean
	return Session.CanUse(COMMAND)
end

--- Undoes the last thing. Returns false without doing anything when nothing was offered in the last minutes, so that the
--- keys can mean something else in the game. Yields.
function Undo.Shortcut(): boolean
	local hasAny = false
	for id, at in offered do
		if os.clock() - at < KEEP then
			hasAny = true
		else
			offered[id] = nil
		end
	end
	if not hasAny or isBusy or not Undo.CanUse() then
		return false
	end
	isBusy = true
	local list = Toasts.List:get()
	local latest = list[#list]
	if latest and latest.Undo and latest.Undo.Phase == "ready" then
		Toasts.Undo(latest.Id)
	else
		-- The server knows what came last, also when that has no button.
		Toasts.Report(Net.Run(COMMAND))
	end
	isBusy = false
	return true
end

--- Gives answers their button, for as long as the scope that is returned.
function Undo.Start(): Scope.Scope
	local scope = Scope.new()
	Toasts.OnUndo = Undo.Run
	scope:Add(Toasts.List:observe(function(list: { Toasts.Entry })
		for _, entry in list do
			local undo = entry.Undo
			if undo and undo.Phase == "ready" and not offered[undo.Id] and not Undo.Done:get()[undo.Id] then
				offered[undo.Id] = os.clock()
			end
		end
	end))
	scope:Add(function()
		Toasts.OnUndo = nil
		table.clear(offered)
		Undo.Done:set({})
	end)
	return scope
end

return Undo
