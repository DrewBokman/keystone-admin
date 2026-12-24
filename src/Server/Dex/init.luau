--!strict
--[[
	Dex, an explorer for looking at a running game and changing it.

	Dex was made by Moon (LorekeeperZinnia) and rebuilt by DrewBokman and the contributors in its About
	window. It comes from Adonis: MIT licence, Copyright (c) 2016-2026 Sceleratis
	(https://github.com/Sceleratis), Epix Incorporated, and the Adonis Community. Keystone/Licences has
	the full text.

	The interface lives in Dex_Client, below this module and so never where clients can see it. Dex.Open
	clones it into the PlayerGui of one player and opens a session for them. Every request needs that
	session as well as the permission, and Guard decides what even they can't change.

	Requests arrive as the kind "dex" of Keystone's Request remote, followed by an action and its
	arguments. Instances that the player's client doesn't have are sent as ids, see ServerContext.
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")

local Guard = require(script.Guard)
local ServerContext = require(script.ServerContext)

local Server = script.Parent
local Allowances = require(Server.AntiCheat.Movement.Allowances)
local Log = require(Server.Log)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)

local PERMISSION = "developer.dex"

local MAX_ARGUMENTS = 8
local MAX_NAME_LENGTH = 100
local MAX_TEXT_LENGTH = 200000
local MAX_CLIPBOARD_ITEMS = 500
--- Instances that one copy, or a full clipboard, may consist of.
local MAX_COPIED_INSTANCES = 20000
--- Instances that a player may copy and paste in one go, and how many more after each second. Keeps
--- something that is copied into itself, or a held key, from stopping the server.
local COPY_BURST = 60000
local COPY_RATE = 5000

local MAX_HISTORY = 500
local MAX_MESSAGE_LENGTH = 2000
--- Messages collected before they are sent, so that a noisy script doesn't cause an event for each.
local MESSAGE_INTERVAL = 0.2
local MAX_MESSAGES_PER_BATCH = 100

--- Seconds in which the same change to several instances ends up in one entry of the command log.
local LOG_GROUP_TIME = 1
local MAX_LOGGED_NAMES = 4
local MAX_LOGGED_LENGTH = 300
local MAX_LOGGED_VALUE = 80

--- Seconds between notices about changes that failed.
local NOTICE_INTERVAL = 1
--- Seconds a copy of Dex has to clean up after itself before it is destroyed.
local CLOSE_TIME = 1

type LogGroup = { Key: string, Text: string, Ok: boolean, Others: { string }, Count: number }
type ClipboardItem = { Instance: Instance, Size: number }
type Session = {
	Id: string,
	Copy: ScreenGui,
	Clipboard: { ClipboardItem },
	LogGroup: LogGroup?,
	LastNotice: number,
}
type Message = { id: number, message: string, messageType: Enum.MessageType, timestamp: number }

--- What a request is answered with.
type Reply = {
	Ok: boolean,
	Result: any,
	Message: string?,
	--- Set when it failed, but the client may still make the change for itself: the instance only
	--- exists there, or the server isn't able to. Never set when the change was refused.
	Local: boolean?,
}

--- Requests run by name. Each gets the player's session, the player and unchecked arguments.
type Action = (session: Session, player: Player, ...any) -> any

local Dex = {}

local sessions: { [Player]: Session } = {}
--- What is left of each player's COPY_BURST, and since when. Kept when they open Dex again.
local copyBudgets: { [Player]: { Left: number, Updated: number } } = {}
local template = script:FindFirstChild("Dex_Client") :: ScreenGui

-- ---------------------------------------------------------------- Checking arguments

--- Raised when an instance didn't arrive, which happens when only the client has it.
local MISSING = table.freeze({ DexMissing = true })

local function needInstance(value: unknown): Instance
	if value == nil then
		error(MISSING)
	elseif typeof(value) ~= "Instance" then
		Guard.Refuse("That is not an instance.")
	end
	return value :: Instance
end

local function needText(value: unknown, what: string, limit: number): string
	if type(value) ~= "string" or value == "" then
		Guard.Refuse(`The {what} is missing.`)
	elseif #(value :: string) > limit then
		Guard.Refuse(`The {what} can't be longer than {limit} characters.`)
	end
	return value :: string
end

--- A value for a property or attribute. Tables and overlong text are refused.
local function needValue(value: unknown): any
	if value == nil then
		error(MISSING)
	elseif type(value) == "table" then
		Guard.Refuse("Tables can't be used as a value.")
	elseif type(value) == "string" and #value > MAX_TEXT_LENGTH then
		Guard.Refuse(`Text can't be longer than {MAX_TEXT_LENGTH} characters.`)
	end
	return value
end

-- ---------------------------------------------------------------- Log

local function getPath(instance: Instance): string
	local ok, path = pcall(instance.GetFullName, instance)
	return if ok then path else "an instance"
end

local function shorten(text: string, limit: number): string
	-- Names and values can contain line breaks, which would let one entry look like several.
	text = string.gsub(text, "%c+", " ")
	return if #text > limit then `{string.sub(text, 1, limit)}...` else text
end

local function describeValue(value: unknown): string
	if typeof(value) == "Instance" then
		return getPath(value)
	elseif type(value) == "string" then
		return `"{shorten(value, MAX_LOGGED_VALUE)}"`
	end
	return shorten(tostring(value), MAX_LOGGED_VALUE)
end

local function flushLog(player: Player, session: Session)
	local group = session.LogGroup
	if not group then
		return
	end
	session.LogGroup = nil
	local text = group.Text
	if group.Count > 0 then
		local names = table.concat(group.Others, ", ")
		local remaining = group.Count - #group.Others
		text ..= ` (also {names}{if remaining > 0 then ` and {remaining} more` else ""})`
	end
	Log.Add("commands", player, `dex: {shorten(text, MAX_LOGGED_LENGTH)}`, group.Ok)
end

--- Notes a change in the command log, as the path of the instance between two pieces of text.
--- The same change to several instances becomes one entry, so that acting on a large selection doesn't
--- push everything else out of the log.
local function logChange(
	player: Player,
	session: Session,
	before: string,
	path: string,
	after: string,
	ok: boolean
)
	local key = `{before}\0{after}\0{ok}`
	local group = session.LogGroup
	if group and group.Key == key then
		group.Count += 1
		if #group.Others < MAX_LOGGED_NAMES then
			table.insert(group.Others, path)
		end
		return
	end
	flushLog(player, session)
	local new: LogGroup = { Key = key, Text = `{before}{path}{after}`, Ok = ok, Others = {}, Count = 0 }
	session.LogGroup = new
	task.delay(LOG_GROUP_TIME, function()
		if session.LogGroup == new then
			flushLog(player, session)
		end
	end)
end

--- Makes a change and notes in the log whether it worked, as "<before><path of the instance><after>".
--- Errors are passed on.
local function change(
	player: Player,
	session: Session,
	before: string,
	instance: Instance,
	after: string,
	callback: () -> any
): any
	local path = getPath(instance)
	local ok, result = pcall(callback)
	if ok or result ~= MISSING then
		logChange(player, session, before, path, after, ok)
	end
	if not ok then
		error(result, 0)
	end
	return result
end

-- ---------------------------------------------------------------- Copying

--- How many instances copying something would create. Refuses when that is too many.
local function measure(instance: Instance): number
	local size = #instance:GetDescendants() + 1
	if size > MAX_COPIED_INSTANCES then
		Guard.Refuse(
			`{instance.Name} has more than {MAX_COPIED_INSTANCES} instances, which is too many to copy.`
		)
	end
	return size
end

--- Takes from what a player may copy. Refuses when nothing is left.
local function spend(player: Player, count: number)
	local now = os.clock()
	local budget = copyBudgets[player] or { Left = COPY_BURST, Updated = now }
	copyBudgets[player] = budget
	budget.Left = math.min(COPY_BURST, budget.Left + (now - budget.Updated) * COPY_RATE)
	budget.Updated = now
	if budget.Left < count then
		Guard.Refuse("You've copied a lot of instances. Wait a moment.")
	end
	budget.Left -= count
end

local function clone(instance: Instance): Instance
	-- Roblox returns nil for these instead of raising an error.
	return (instance:Clone() :: Instance?)
		or Guard.Refuse(`{instance.Name} can't be copied: it isn't archivable.`)
end

local function emptyClipboard(session: Session)
	for _, item in session.Clipboard do
		item.Instance:Destroy()
	end
	session.Clipboard = {}
end

--- New instances have to replicate first, or the client gets nil.
local function waitForReplication()
	task.wait()
	task.wait()
end

-- ---------------------------------------------------------------- Actions

--- Asset ids may be entered as only a number.
local function completeAssetId(property: string, value: any): any
	if type(value) == "string" and string.find(value, "^%d+$") then
		local lowered = string.lower(property)
		if string.find(lowered, "id$") then
			return `rbxassetid://{value}`
		end
		for _, word in { "texture", "image", "sound", "mesh", "skybox", "decal" } do
			if string.find(lowered, word, 1, true) then
				return `rbxassetid://{value}`
			end
		end
	end
	return value
end

--- By lower case name. An extension's server side can add its own.
local Actions: { [string]: Action } = {}
Dex.Actions = Actions

--- Called with each new copy's folder for extensions before it is sent to the player.
Dex.Extenders = {} :: { (player: Player, extensions: Instance) -> () }

function Actions.destroy(session, player, target)
	local instance = needInstance(target)
	return change(player, session, "deleted ", instance, "", function()
		if instance:IsA("Player") then
			Guard.RemovePlayer(player, instance)
		else
			Guard.Remove(player, instance)
		end
		instance:Destroy()
		return true
	end)
end

function Actions.clearclipboard(session)
	emptyClipboard(session)
	return true
end

function Actions.duplicate(session, player, source, destination)
	local instance, parent = needInstance(source), needInstance(destination)
	return change(player, session, "duplicated ", instance, "", function()
		Guard.Copy(instance)
		Guard.Change(player, parent)
		spend(player, measure(instance))
		local new = clone(instance)
		new.Parent = parent
		waitForReplication()
		return new
	end)
end

function Actions.copy(session, player, source)
	local instance = needInstance(source)
	Guard.Copy(instance)
	if #session.Clipboard >= MAX_CLIPBOARD_ITEMS then
		Guard.Refuse(`Only {MAX_CLIPBOARD_ITEMS} instances can be copied at once.`)
	end
	local size = measure(instance)
	local total = size
	for _, item in session.Clipboard do
		total += item.Size
	end
	if total > MAX_COPIED_INSTANCES then
		Guard.Refuse(
			`Only {MAX_COPIED_INSTANCES} instances can be copied at once, including what they contain.`
		)
	end
	spend(player, size)
	table.insert(session.Clipboard, { Instance = clone(instance), Size = size })
	return true -- Can't return the copy, it isn't parented
end

function Actions.paste(session, player, destination)
	local parent = needInstance(destination)
	local clipboard = table.clone(session.Clipboard)
	if #clipboard == 0 then
		return {}
	end
	local size = 0
	for _, item in clipboard do
		size += item.Size
	end
	local noun = if #clipboard == 1 then "instance" else "instances"
	return change(player, session, `pasted {#clipboard} {noun} into `, parent, "", function()
		Guard.Change(player, parent)
		spend(player, size)
		local pasted = {}
		for _, item in clipboard do
			local new = clone(item.Instance)
			new.Parent = parent
			table.insert(pasted, new)
		end
		waitForReplication()
		return pasted
	end)
end

function Actions.setproperty(session, player, target, property, value)
	local instance = needInstance(target)
	local name = needText(property, "property name", MAX_NAME_LENGTH)
	value = completeAssetId(name, needValue(value))
	local after = `.{shorten(name, MAX_NAME_LENGTH)} to {describeValue(value)}`
	return change(player, session, "set ", instance, after, function()
		Guard.SetProperty(player, instance, name, value);
		(instance :: any)[name] = value
		return true
	end)
end

function Actions.setpropertyattribute(session, player, target, attribute, value)
	local instance = needInstance(target)
	local name = needText(attribute, "attribute name", MAX_NAME_LENGTH)
	value = needValue(value)
	local before = `set attribute {shorten(name, MAX_NAME_LENGTH)} of `
	return change(player, session, before, instance, ` to {describeValue(value)}`, function()
		Guard.SetAttribute(player, instance, name)
		instance:SetAttribute(name, value)
		return true
	end)
end

--- Sets a property or attribute to nil.
function Actions.clear(session, player, target, property, isAttribute)
	local instance = needInstance(target)
	local name = needText(property, "name", MAX_NAME_LENGTH)
	local shown = shorten(name, MAX_NAME_LENGTH)
	local before = if isAttribute then `removed attribute {shown} of ` else "cleared "
	local after = if isAttribute then "" else `.{shown}`
	return change(player, session, before, instance, after, function()
		if isAttribute then
			Guard.SetAttribute(player, instance, name)
			instance:SetAttribute(name, nil)
		else
			Guard.SetProperty(player, instance, name, nil);
			(instance :: any)[name] = nil
		end
		return true
	end)
end

--- Done here because the client might not have every child streamed in.
function Actions.ungroup(session, player, target)
	local model = needInstance(target)
	return change(player, session, "ungrouped ", model, "", function()
		if not model:IsA("Model") or model:IsA("WorldRoot") then
			Guard.Refuse("Only models can be ungrouped.")
		end
		Guard.Remove(player, model)
		local parent = model.Parent or Guard.Refuse("The model has no parent.")
		Guard.Change(player, parent)
		local children = model:GetChildren()
		for _, child in children do
			child.Parent = parent
		end
		model:Destroy()
		waitForReplication()
		return children
	end)
end

function Actions.instancenew(session, player, class, destination)
	local className = needText(class, "class name", MAX_NAME_LENGTH)
	local parent = needInstance(destination)
	return change(
		player,
		session,
		`created a {shorten(className, MAX_NAME_LENGTH)} in `,
		parent,
		"",
		function()
			Guard.Change(player, parent)
			local new = Instance.new(className :: any) :: Instance
			new.Parent = parent
			waitForReplication()
			return new
		end
	)
end

function Actions.addtag(session, player, target, tag)
	local instance = needInstance(target)
	local name = needText(tag, "tag", MAX_NAME_LENGTH)
	return change(player, session, `added tag {describeValue(name)} to `, instance, "", function()
		Guard.Change(player, instance)
		CollectionService:AddTag(instance, name)
		return true
	end)
end

function Actions.removetag(session, player, target, tag)
	local instance = needInstance(target)
	local name = needText(tag, "tag", MAX_NAME_LENGTH)
	return change(player, session, `removed tag {describeValue(name)} from `, instance, "", function()
		Guard.Change(player, instance)
		CollectionService:RemoveTag(instance, name)
		return true
	end)
end

-- ---------------------------------------------------------------- Server console

local history: { Message } = {}
local unsent: { Message } = {}
local lastMessageId = 0

local function sendMessages()
	local batch = unsent
	unsent = {}
	for player in sessions do
		if Permissions.Has(player, PERMISSION) then
			Network.Push(player, "dexlog", batch)
		end
	end
end

--- The latest messages of the server. Later ones are pushed as the kind "dexlog".
function Actions.getserverloghistory()
	return history
end

LogService.MessageOut:Connect(function(message, messageType)
	lastMessageId += 1
	local entry: Message = {
		id = lastMessageId,
		message = if #message > MAX_MESSAGE_LENGTH
			then `{string.sub(message, 1, MAX_MESSAGE_LENGTH)}...`
			else message,
		messageType = messageType,
		timestamp = os.time(),
	}
	table.insert(history, entry)
	if #history > MAX_HISTORY then
		table.remove(history, 1)
	end
	if next(sessions) == nil then
		return
	end
	if #unsent == 0 then
		task.delay(MESSAGE_INTERVAL, sendMessages)
	end
	-- Whoever prints more than this only sees the start of it.
	if #unsent < MAX_MESSAGES_PER_BATCH then
		table.insert(unsent, entry)
	end
end)

-- ---------------------------------------------------------------- Requests

--- An error message without the script and line it came from.
local function cleanError(problem: unknown): string
	return (string.gsub(tostring(problem), "^[^%s:]+:%d+: ", ""))
end

--- Tells the player why a change didn't happen, unless they were just told about another one.
local function notify(player: Player, session: Session, text: string)
	local now = os.clock()
	if now - session.LastNotice >= NOTICE_INTERVAL then
		session.LastNotice = now
		Network.Toast(player, shorten(text, MAX_LOGGED_LENGTH), "error", "Dex")
	end
end

local function onRequest(player: Player, action: unknown, ...: any): Reply
	local session = sessions[player]
	if not session then
		return { Ok = false, Message = "Dex isn't open." }
	elseif not Permissions.Has(player, PERMISSION) then
		Dex.Close(player)
		return { Ok = false, Message = "You can't use Dex anymore." }
	end

	local name = if type(action) == "string" then string.lower(action) else ""
	local count = select("#", ...)
	if name == "close" then
		-- Sent by the unload button. The id keeps an old copy from closing a newer one.
		if (...) == session.Id then
			Dex.Close(player)
		end
		return { Ok = true }
	elseif count > MAX_ARGUMENTS then
		return { Ok = false, Message = "Too many arguments." }
	end

	local arguments = table.pack(...)
	local ok, result = pcall(function(): any
		local usesReferences, value = false, nil :: any
		if name == "servercontext" then
			value = ServerContext.request(player, table.unpack(arguments, 1, count))
		else
			local run = Actions[name] or Guard.Refuse("Dex has no such action.")
			usesReferences = ServerContext.decode(player, arguments)
			value = run(session, player, table.unpack(arguments, 1, count))
		end
		-- These can yield, and the player may have lost their role since.
		if sessions[player] ~= session then
			Guard.Refuse("Dex isn't open.")
		end
		-- They sent ids, so send ids back
		return if usesReferences then ServerContext.encode(player, value) else value
	end)
	if ok then
		return { Ok = true, Result = result }
	elseif result == MISSING then
		return { Ok = false, Message = "This instance isn't on the server.", Local = true }
	end

	local refusal = Guard.GetRefusal(result)
	local message = refusal or cleanError(result)
	if name ~= "servercontext" and sessions[player] == session then
		notify(player, session, message)
	end
	return { Ok = false, Message = message, Local = refusal == nil }
end

-- ---------------------------------------------------------------- Sessions

--- Whether a player has Dex open.
function Dex.IsOpen(player: Player): boolean
	return sessions[player] ~= nil
end

--- Gives a player Dex. Starts over if they already have it open. Check their permission first.
--- Returns false and the reason when it can't be opened.
function Dex.Open(player: Player): (boolean, string?)
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	-- Someone who has already left would never be cleaned up.
	if not playerGui or player.Parent ~= Players then
		return false, "Your interface hasn't loaded yet. Try again in a moment."
	end
	Dex.Close(player)

	local copy = template:Clone()
	local id = HttpService:GenerateGUID(false)
	copy:SetAttribute("Session", id)
	for _, extend in Dex.Extenders do
		extend(player, (copy :: any).main_NewDex.Extensions)
	end
	-- Lets the client wait until all of it has arrived.
	copy:SetAttribute("Size", #copy:GetDescendants())
	-- The template's script is disabled. It has the run context "Client", so it runs once a client has it.
	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("Script") then
			descendant.Enabled = true
		end
	end
	Guard.ProtectCopy(copy)
	-- Dex can change anything on their device, their own character included.
	Allowances.Allow(player, "dex", { Any = true }, "Dex")
	sessions[player] = { Id = id, Copy = copy, Clipboard = {}, LastNotice = -math.huge }
	copy.Parent = playerGui
	return true, nil
end

--- Ends a player's session, empties their clipboard and removes their copy of Dex.
--- Returns false when they didn't have it open.
function Dex.Close(player: Player): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	sessions[player] = nil
	Allowances.Revoke(player, "dex")
	flushLog(player, session)
	emptyClipboard(session)
	ServerContext.remove(player)
	-- With deferred events a script is gone before it hears that it was destroyed, and Dex would leave
	-- its windows behind. So it is told to unload first.
	Network.Push(player, "dexclose", session.Id)
	task.delay(CLOSE_TIME, function()
		session.Copy:Destroy()
	end)
	return true
end

Network.Handle("dex", onRequest)

Permissions.RoleChanged:Connect(function(player: Player)
	if sessions[player] and not Permissions.Has(player, PERMISSION) then
		Dex.Close(player)
		Network.Toast(player, "Dex was closed, because your role can't use it.", "info")
	end
end)

Players.PlayerRemoving:Connect(function(player)
	Dex.Close(player)
	copyBudgets[player] = nil
end)

return Dex
