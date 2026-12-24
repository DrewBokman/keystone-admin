--!strict
--[[
	What the player pinned to the top of the command bar, and which keys run a line. The server keeps both, see
	Server/Automation/Shortcuts.

		Shortcuts.Use("heal me", from)        -- runs it, or opens the command bar when something is missing
		Shortcuts.TogglePin("heal me", from)
]]

local Client = script.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Hotkey = require(Client.Parent.Shared.Automation.Hotkey)
local Net = require(script.Parent.Net)
local Parser = require(Client.Parent.Shared.Parser)
local Runner = require(script.Parent.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)
local Toasts = require(script.Parent.Toasts)
local Windows = require(script.Parent.Windows)

export type Key = { Key: string, Line: string }

--- What can be said about a line without asking the server.
export type Reading = {
	--- What it does, in a few words.
	Detail: string,
	--- All its commands can be used.
	Usable: boolean,
	--- Nothing that has to be typed is missing.
	Complete: boolean,
	Dangerous: boolean,
}

local Shortcuts = {}

--- The query, and the permission that the commands need.
local QUERY = "shortcuts"

Shortcuts.Pins = State.value({} :: { string })
Shortcuts.Keys = State.value({} :: { Key })
--- Whether they came from the server. Until then there seem to be none.
Shortcuts.IsLoaded = State.value(false)

--- Whether this player can keep any.
function Shortcuts.CanUse(): boolean
	return Session.Catalog:get().Queries[QUERY] == true
end

--- Takes what the server sent.
function Shortcuts.Receive(payload: any)
	if type(payload) ~= "table" or type(payload.Pins) ~= "table" or type(payload.Keys) ~= "table" then
		return
	end
	State.batch(function()
		Shortcuts.Pins:set(payload.Pins)
		Shortcuts.Keys:set(payload.Keys)
		Shortcuts.IsLoaded:set(true)
	end)
end

--- Asks the server for them. Yields.
function Shortcuts.Load()
	if Shortcuts.CanUse() then
		local ok, answer = Net.Query(QUERY)
		if ok then
			Shortcuts.Receive(answer)
		end
	end
end

--- Forgets them, for when the player has no use for them any more.
function Shortcuts.Clear()
	State.batch(function()
		Shortcuts.Pins:set({})
		Shortcuts.Keys:set({})
		Shortcuts.IsLoaded:set(false)
	end)
end

--- A line without the prefix and the space around it, as the server keeps it.
function Shortcuts.Trim(line: string): string
	local prefix = Session.Catalog:get().Interface.Prefix
	local text = string.match(line, "^%s*(.-)%s*$") :: string
	if prefix ~= "" and string.sub(text, 1, #prefix) == prefix then
		text = string.match(string.sub(text, #prefix + 1), "^%s*(.-)$") :: string
	end
	return text
end

function Shortcuts.Read(line: string): Reading
	local names, missing = {}, {}
	local detail = ""
	local dangerous, usable = false, true
	for _, segment in Parser.Parse(line, "", Session.FindArgs) do
		local token = segment.Tokens[1]
		local command = if token then Session.FindCommand(token.Value) else nil
		if not command then
			usable = usable and token == nil
			continue
		end
		table.insert(names, command.Name)
		detail = command.Description
		dangerous = dangerous or command.Dangerous
		for index, spec in command.Args do
			if not segment.Tokens[index + 1] and not spec.Optional and spec.Default == nil then
				table.insert(missing, spec.Name)
			end
		end
	end
	if not usable then
		detail = "You can't use this here."
	elseif #missing > 0 then
		detail = `Then you type the {table.concat(missing, " and ")}`
	elseif #names > 1 then
		detail = `{#names} commands`
	end
	return {
		Detail = detail,
		Usable = usable and #names > 0,
		Complete = #missing == 0,
		Dangerous = dangerous,
	}
end

--- The pins as the command bar suggests them, without those that the player can't use at the moment.
Shortcuts.Offers = State.computed(
	Scope.new(),
	{ Shortcuts.Pins, Session.Catalog },
	function(pins: { string }): { Autocomplete.Pin }
		local offers: { Autocomplete.Pin } = {}
		for _, line in pins do
			local reading = Shortcuts.Read(line)
			if reading.Usable then
				table.insert(offers, {
					Line = line,
					Detail = reading.Detail,
					Runs = reading.Complete,
					Dangerous = reading.Dangerous,
				})
			end
		end
		return offers
	end
)

--- Runs a line, or puts it into the command bar when something has to be typed first. Yields.
function Shortcuts.Use(line: string, from: Vector2?)
	local reading = Shortcuts.Read(line)
	if not reading.Usable then
		Toasts.Show(
			{ Kind = "error", Text = `You can't use "{line}" here any more. Change or remove that shortcut.` },
			from
		)
	elseif reading.Complete then
		Runner.Run(line, from)
	else
		Windows.OpenBar(`{line} `, from)
	end
end

--- Where a line is among the pins, or nil.
function Shortcuts.FindPin(line: string): number?
	return table.find(Shortcuts.Pins:get(), Shortcuts.Trim(line))
end

--- Sends one of the commands about shortcuts, which the command bar has no use for among earlier lines. Returns whether
--- it worked, once the change is here. Yields.
function Shortcuts.Do(line: string, from: Vector2?): boolean
	local results = Net.Run(line)
	Toasts.Report(results, from)
	local last = results[#results]
	local ok = last ~= nil and last.Ok
	if ok then
		-- What was changed is shown right away, and what the server tells everyone can be a moment behind.
		Shortcuts.Load()
	end
	return ok
end

--- Pins a line, or takes the pin away. Yields.
function Shortcuts.TogglePin(line: string, from: Vector2?): boolean
	local index = Shortcuts.FindPin(line)
	return Shortcuts.Do(if index then `unpin {index}` else `pin {Shortcuts.Trim(line)}`, from)
end

--- The line that a key runs with exactly these held, or nil.
function Shortcuts.FindLine(key: Enum.KeyCode, ctrl: boolean, alt: boolean, shift: boolean): string?
	if key == Enum.KeyCode.None then
		return nil
	end
	local name = Hotkey.Format({ Key = key.Name, Ctrl = ctrl, Alt = alt, Shift = shift })
	for _, entry in Shortcuts.Keys:get() do
		if entry.Key == name then
			return entry.Line
		end
	end
	return nil
end

return Shortcuts
