--!strict
--[[
	Adds a script editor and a line for code to Dex, for people who may run code. CodeExecution below this
	module is put into their copy of Dex, and only there.

	Everything it does is a command, so the same rules and the same log apply as anywhere else.
]]

local Server = script.Parent.Parent
local Delivery = require(Server.Delivery)
local Dex = require(Server.Dex)
local Dispatcher = require(Server.Dispatcher)
local Guard = require(Server.Dex.Guard)
local Parser = require(Server.Parent.Shared.Parser)
local Rights = require(script.Parent.Rights)
local Scripts = require(script.Parent.Scripts)
local Syntax = require(script.Parent.Syntax)
local Types = require(Server.Parent.Shared.Types)

local Actions = Dex.Actions

--- Modules that CodeExecution requires from Shared.
local MODULES = {
	"Shared/CodeEditor",
	"Shared/CodeEditor/Popup",
	"Shared/Luau/Assist",
	"Shared/Luau/Completion",
	"Shared/Luau/Format",
	"Shared/Luau/Highlighter",
}

local function needText(value: unknown): string
	if type(value) ~= "string" then
		Guard.Refuse("That is not text.")
	end
	return value :: string
end

local function needRunner(player: Player)
	if not Rights.MayRunAny(player) then
		Guard.Refuse("You can't run code.")
	end
end

--- Runs one command as the player.
local function run(player: Player, line: string): Types.CommandResult
	local results = Dispatcher.Execute(player, line)
	return results[#results] or { Ok = false, Message = "Nothing happened." }
end

--- The same for actions that only have to say what went wrong.
local function change(player: Player, line: string): boolean
	local result = run(player, line)
	if not result.Ok then
		Guard.Refuse(result.Message or "That didn't work.")
	end
	return true
end

function Actions.loadstring(_, player, source)
	return run(player, `run {needText(source)}`)
end

function Actions.loadstringclient(_, player, source)
	return run(player, `runclient @{player.Name} {needText(source)}`)
end

--- Runs a saved script on the "Server", or on the device of whoever asks. With the revision that they have
--- open, so that nothing else runs when someone changed it since.
function Actions.runsavedscript(_, player, name, where, revision)
	local place = if where == "Server" then "server" else "me"
	local version = if type(revision) == "number" then string.format(" %d", revision) else ""
	return run(player, `runscript {Parser.Quote(needText(name))} {place}{version}`)
end

--- Returns the first mistake, or nil.
function Actions.checksyntax(_, player, source)
	needRunner(player)
	return Syntax.Check(player, needText(source))
end

function Actions.listscripts(_, player)
	needRunner(player)
	local list = {}
	for index, entry in Scripts.GetAll(player) do
		list[index] = { Name = entry.Name, Revision = entry.Revision }
	end
	return list
end

function Actions.readscript(_, player, name)
	needRunner(player)
	local entry, problem = Scripts.Find(player, needText(name))
	if not entry then
		Guard.Refuse(problem :: string)
	end
	local found = entry :: Scripts.Script
	return { Name = found.Name, Source = found.Source, Revision = found.Revision }
end

--- Saves a new script, or a changed one when there is a revision that the change is based on.
function Actions.savescript(_, player, name, source, revision)
	local quoted, code = Parser.Quote(needText(name)), needText(source)
	if type(revision) == "number" then
		return change(player, `updatescript {quoted} {string.format("%d", revision)} {code}`)
	end
	return change(player, `savescript {quoted} {code}`)
end

function Actions.renamescript(_, player, name, newName)
	return change(player, `renamescript {Parser.Quote(needText(name))} {Parser.Quote(needText(newName))}`)
end

function Actions.deletescript(_, player, name)
	return change(player, `delscript {Parser.Quote(needText(name))}`)
end

table.insert(Dex.Extenders, function(player: Player, extensions: Instance)
	if Rights.MayRunAny(player) then
		local extension = (script :: any).CodeExecution:Clone()
		-- What it uses of Keystone's own modules, which not everyone who may run code has.
		Delivery.Copy(MODULES, extension)
		extension.Parent = extensions
	end
end)

return {}
