--!strict
--[[
	What people with a role set up for themselves: command lines they pinned, which the command bar shows first, and lines
	that a key runs. Saved for each person under shortcuts_<user ID>, for the whole experience.

	A shortcut only holds a line. Running it is the same as typing it, with every check that goes with that.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Keystone = Server.Parent
local Hotkey = require(Keystone.Shared.Automation.Hotkey)
local Network = require(Server.Network)
local Parser = require(Keystone.Shared.Parser)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)
local States = require(Server.Services.Undo.States)
local Store = require(Server.Store)

export type Key = { Key: string, Line: string }
export type Shortcuts = { Pins: { string }, Keys: { Key } }

type State = {
	Shortcuts: Shortcuts,
	IsLoaded: boolean,
	IsLoading: boolean,
	--- Something changed that isn't saved yet.
	IsDirty: boolean,
	IsSaving: boolean,
}

local Shortcuts = {}

--- As many as fit on the number keys and into the command bar.
Shortcuts.MAX_PINS = 8
Shortcuts.MAX_KEYS = 16
Shortcuts.MAX_LINE = 200

--- Seconds between two saves for one player, so that moving pins around doesn't use up requests.
local SAVE_INTERVAL = 8
--- The longest that a closing server waits for what is being saved.
local CLOSE_SECONDS = 20
local NOT_LOADED = "Your shortcuts couldn't be loaded, so nothing was changed. Try again in a moment."

local states: { [Player]: State } = {}
--- Requests under way that save something.
local saving = 0

local function keyOf(userId: number): string
	return `shortcuts_{userId}`
end

local function isLine(value: any): boolean
	return type(value) == "string"
		and #value > 0
		and #value <= Shortcuts.MAX_LINE
		and utf8.len(value) ~= nil
		and not string.find(value, "%c")
end

local function read(saved: any): Shortcuts
	local result: Shortcuts = { Pins = {}, Keys = {} }
	if type(saved) ~= "table" then
		return result
	end
	for _, line in if type(saved.Pins) == "table" then saved.Pins else {} do
		if isLine(line) and #result.Pins < Shortcuts.MAX_PINS then
			table.insert(result.Pins, line)
		end
	end
	for _, entry in if type(saved.Keys) == "table" then saved.Keys else {} do
		local hotkey = if type(entry) == "table" and type(entry.Key) == "string"
			then Hotkey.Parse(entry.Key)
			else nil
		if hotkey and isLine(entry.Line) and #result.Keys < Shortcuts.MAX_KEYS then
			table.insert(result.Keys, { Key = Hotkey.Format(hotkey), Line = entry.Line })
		end
	end
	return result
end

--- Saves what a player has now. Yields.
local function saveNow(player: Player, state: State)
	state.IsDirty = false
	saving += 1
	local ok = Store.Update(keyOf(player.UserId), function()
		-- What they are now, so that a late attempt can't bring back older ones.
		return state.Shortcuts
	end, player.UserId)
	saving -= 1
	if not ok then
		state.IsDirty = true
	end
end

--- Saves what changed, now and again a little later while there are more changes or it fails.
local function save(player: Player, state: State)
	state.IsDirty = true
	if state.IsSaving then
		return
	end
	state.IsSaving = true
	task.spawn(function()
		while state.IsDirty and states[player] == state do
			saveNow(player, state)
			task.wait(SAVE_INTERVAL)
		end
		state.IsSaving = false
	end)
end

--- Loads what a player saved, unless that was done. Returns nil when it can't be reached. Yields.
local function load(player: Player): State?
	local state = states[player]
	if not state then
		state = {
			Shortcuts = { Pins = {}, Keys = {} },
			IsLoaded = false,
			IsLoading = false,
			IsDirty = false,
			IsSaving = false,
		}
		states[player] = state
	end
	while state.IsLoading do
		task.wait()
	end
	if not state.IsLoaded then
		state.IsLoading = true
		local ok, saved = Store.Get(keyOf(player.UserId))
		state.IsLoading = false
		if ok then
			state.Shortcuts, state.IsLoaded = read(saved), true
		end
	end
	return if state.IsLoaded and player.Parent == Players and states[player] == state then state else nil
end

--- What a player has. Nil when it couldn't be loaded. Yields.
function Shortcuts.Get(player: Player): Shortcuts?
	local state = load(player)
	return if state then state.Shortcuts else nil
end

--- Changes what a player has. The transform gets a copy and returns a reason to refuse it. Returns false and a reason
--- when nothing was changed. Yields.
local function change(player: Player, transform: (shortcuts: Shortcuts) -> string?): (boolean, string?)
	local state = load(player)
	if not state then
		return false, NOT_LOADED
	end
	local copy: Shortcuts = {
		Pins = table.clone(state.Shortcuts.Pins),
		Keys = table.clone(state.Shortcuts.Keys),
	}
	local refusal = transform(copy)
	if refusal then
		return false, refusal
	end
	state.Shortcuts = copy
	Network.Push(player, "shortcuts", copy)
	save(player, state)
	return true, nil
end

--- Checks a line that somebody wants to keep. Returns it without spaces and the prefix, or nil and the reason.
local function checkLine(player: Player, text: string): (string?, string?)
	local line = string.match(text, "^%s*(.-)%s*$") :: string
	local prefix = Settings.Interface.Prefix
	if prefix ~= "" and string.sub(line, 1, #prefix) == prefix then
		line = string.match(string.sub(line, #prefix + 1), "^%s*(.-)$") :: string
	end
	if line == "" then
		return nil, "Write a command first."
	elseif not isLine(line) then
		return nil, `A line can be at most {Shortcuts.MAX_LINE} characters long.`
	end
	for _, segment in Parser.Parse(line, "", Registry.FindArgs) do
		local token = segment.Tokens[1]
		local command = if token then Registry.Find(token.Value) else nil
		if token and (not command or not Permissions.Has(player, command.Permission)) then
			return nil, `There is no command "{token.Value}" you can use.`
		elseif command and command.HasCode then
			return nil, "Code can't be kept here. Save it as a script on the Code page."
		elseif command and command.Category == "Shortcuts" then
			return nil, `{command.Name} can't be kept as a shortcut itself.`
		end
	end
	return line, nil
end

--- Pins a line after the others. Yields.
function Shortcuts.Pin(player: Player, text: string): (boolean, string?)
	local line, problem = checkLine(player, text)
	if not line then
		return false, problem
	end
	return change(player, function(shortcuts)
		if table.find(shortcuts.Pins, line) then
			return "That line is pinned already."
		elseif #shortcuts.Pins >= Shortcuts.MAX_PINS then
			return `You can pin at most {Shortcuts.MAX_PINS} lines. Unpin one first.`
		end
		table.insert(shortcuts.Pins, line)
		return nil
	end)
end

--- Takes a pin away and returns its line. Yields.
function Shortcuts.Unpin(player: Player, position: number): (boolean, string?, string?)
	local line: string? = nil
	local ok, problem = change(player, function(shortcuts)
		line = table.remove(shortcuts.Pins, position)
		return if line then nil else `You have no pin number {position}.`
	end)
	return ok, problem, line
end

--- Moves a pin to another place in the row. Yields.
function Shortcuts.Move(player: Player, from: number, to: number): (boolean, string?)
	return change(player, function(shortcuts)
		local pins = shortcuts.Pins
		if not pins[from] then
			return `You have no pin number {from}.`
		end
		local line = table.remove(pins, from) :: string
		table.insert(pins, math.min(to, #pins + 1), line)
		return nil
	end)
end

--- Lets a key run a line, instead of what it ran before. Returns the key as it is written. Yields.
function Shortcuts.Bind(player: Player, key: string, text: string): (boolean, string?, string?)
	local hotkey = Hotkey.Parse(key)
	if not hotkey then
		return false, `There is no key "{key}". Write it as K, F6 or Ctrl+Shift+K.`, nil
	end
	local reason = Hotkey.WhyNot(hotkey, {
		[Settings.Interface.CommandBarKey] = "opens the command bar",
		[Settings.Interface.PanelKey] = "opens the panel",
		[Settings.Interface.FlightKey.Name] = "starts and stops flight",
	})
	if reason then
		return false,
			`{string.upper(string.sub(reason, 1, 1))}{string.sub(reason, 2)}. Choose another one.`,
			nil
	end
	local line, problem = checkLine(player, text)
	if not line then
		return false, problem, nil
	end
	local name = Hotkey.Format(hotkey)
	local ok, refusal = change(player, function(shortcuts)
		for _, entry in shortcuts.Keys do
			if entry.Key == name then
				shortcuts.Keys[table.find(shortcuts.Keys, entry) :: number] = { Key = name, Line = line }
				return nil
			end
		end
		if #shortcuts.Keys >= Shortcuts.MAX_KEYS then
			return `You can give at most {Shortcuts.MAX_KEYS} keys a line. Free one first.`
		end
		table.insert(shortcuts.Keys, { Key = name, Line = line })
		return nil
	end)
	return ok, refusal, name
end

--- Frees a key. Returns how it is written and the line it had. Yields.
function Shortcuts.Unbind(player: Player, key: string): (boolean, string?, Key?)
	local hotkey = Hotkey.Parse(key)
	local name = if hotkey then Hotkey.Format(hotkey) else key
	local old: Key? = nil
	local ok, problem = change(player, function(shortcuts)
		for index, entry in shortcuts.Keys do
			if entry.Key == name then
				old = table.remove(shortcuts.Keys, index)
				return nil
			end
		end
		return `{name} doesn't run anything.`
	end)
	return ok, problem, old
end

States.Define("Shortcuts", {
	Of = "self",
	Noun = "your shortcuts",
	Read = function(userId: number)
		local player = Players:GetPlayerByUserId(userId)
		local state = if player then states[player] else nil
		return if state and state.IsLoaded then { All = state.Shortcuts } else nil
	end,
	Put = function(userId: number, _, before: Shortcuts)
		local player = Players:GetPlayerByUserId(userId)
		if not player then
			return false, nil
		end
		local ok, problem = change(player, function(shortcuts)
			shortcuts.Pins, shortcuts.Keys = table.clone(before.Pins), table.clone(before.Keys)
			return nil
		end)
		return ok, problem, if ok and states[player] then states[player].Shortcuts else nil
	end,
})

--- Deletes what somebody saved, who may not be here. Returns whether that worked. Yields.
function Shortcuts.Erase(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	local state = if player then states[player] else nil
	if player and state then
		state.Shortcuts, state.IsDirty = { Pins = {}, Keys = {} }, false
		Network.Push(player, "shortcuts", state.Shortcuts)
	end
	return Store.Remove(keyOf(userId))
end

--- Forgets people who leave, once what they changed is saved.
function Shortcuts.Start()
	Players.PlayerRemoving:Connect(function(player)
		local state = states[player]
		states[player] = nil
		if state and state.IsDirty then
			saveNow(player, state)
		end
	end)
	-- Roblox gives a server that closes 30 seconds, but only while something waits.
	game:BindToClose(function()
		local deadline = os.clock() + CLOSE_SECONDS
		for player, state in table.clone(states) do
			if state.IsDirty then
				task.spawn(saveNow, player, state)
			end
		end
		while saving > 0 and os.clock() < deadline do
			task.wait()
		end
	end)
end

return Shortcuts
