--!strict
--[[
	Dex, an explorer for looking at a running game and changing it.

	Dex was made by Moon (LorekeeperZinnia) and rebuilt by DrewBokman and the contributors in its About
	window. It comes from Adonis: MIT licence, Copyright (c) 2016-2026 Sceleratis
	(https://github.com/Sceleratis), Epix Incorporated, and the Adonis Community; later versions
	Copyright (c) 2026 Drew Bokman and NewDex contributors. Keystone/Licences has the full text, and
	SOURCE.md in the repository says which version this is and what was changed.

	The interface lives in Dex_Client, below this module and so never where clients can see it. Dex.Open
	clones it into the PlayerGui of one player and opens a session for them. Every request needs that
	session as well as the permission, and Guard decides what even they can't change.

	The Remote Spy shows what everyone's devices send, so it needs a permission of its own. Without it,
	the copy has no such window.

	Requests arrive as the kind "dex" of Keystone's Request remote, followed by an action and its
	arguments. "batch" is several actions in one request. Instances that the player's client doesn't have
	are sent as ids, see ServerContext.
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")

local Guard = require(script.Guard)
local OwnTraffic = require(script.OwnTraffic)
local RemoteSpy = require(script.RemoteSpy)
local ServerContext = require(script.ServerContext)

local Server = script.Parent
local Allowances = require(Server.AntiCheat.Movement.Allowances)
local Characters = require(Server.Characters)
local Delivery = require(Server.Delivery)
local Effects = require(Server.Effects)
local Hold = require(Server.Hold)
local Log = require(Server.Log)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Settings = require(Server.Settings)

local PERMISSION = "developer.dex"
--- For the Remote Spy. "developer.*" doesn't give it, see EXPLICIT in Server/Permissions.
local SPY_PERMISSION = "developer.remotes"

local MAX_ARGUMENTS = 8
--- Actions that one request may carry, see runBatch. Stores/Server in the client has the same number.
local MAX_BATCH = 50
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
--- Bytes that are kept of one message.
local MAX_MESSAGE_LENGTH = 4000
--- Messages collected before they are sent, so that a noisy script doesn't cause an event for each.
local MESSAGE_INTERVAL = 0.2
local MAX_MESSAGES_PER_BATCH = 100
--- Bytes after which a batch takes no further message.
local MAX_BATCH_LENGTH = 100000

--- Seconds in which the same change to several instances ends up in one entry of the command log.
local LOG_GROUP_TIME = 1
local MAX_LOGGED_NAMES = 4
local MAX_LOGGED_LENGTH = 300
local MAX_LOGGED_VALUE = 80

--- Studs from the top of what someone teleports to, to the middle of their character. The same as in the client.
local TELEPORT_HEIGHT = 3
local MAX_TELEPORT_OFFSET = 10000

--- Seconds a copy of Dex has to clean up after itself before it is destroyed.
local CLOSE_TIME = 1
--- The same when it was the player who unloaded it. Then it says goodbye first.
local GOODBYE_TIME = 5

type LogGroup = { Key: string, Text: string, Ok: boolean, Others: { string }, Count: number }
type ClipboardItem = { Instance: Instance, Size: number }
type Session = {
	Id: string,
	Copy: ScreenGui,
	--- Whether the copy has the Remote Spy.
	HasSpy: boolean,
	Clipboard: { ClipboardItem },
	LogGroup: LogGroup?,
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
	--- Set when it failed because only the client has the instance.
	Missing: boolean?,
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

--- The middle of the top of a part or model.
local function topOf(instance: PVInstance): Vector3
	local cframe, size = instance:GetPivot(), Vector3.zero
	if instance:IsA("BasePart") then
		cframe, size = instance.CFrame, instance.Size
	elseif instance:IsA("Model") then
		cframe, size = instance:GetBoundingBox()
	end
	local height = math.abs(cframe.RightVector.Y) * size.X
		+ math.abs(cframe.UpVector.Y) * size.Y
		+ math.abs(cframe.LookVector.Y) * size.Z
	return cframe.Position + Vector3.yAxis * (height / 2)
end

--- Puts the player themselves on top of a part or model, still facing the same way. Done here because flight
--- and the anti-cheat have to know about it. The offset is from Dex's settings.
function Actions.teleport(session, player, target, offset)
	local instance = needInstance(target)
	if not instance:IsA("PVInstance") or instance:IsA("WorldRoot") or instance:IsA("Terrain") then
		Guard.Refuse("Select a part or model to teleport to.")
	end
	local away = if typeof(offset) == "Vector3" then offset else Vector3.zero
	-- Also true for what isn't a number.
	if not (away.Magnitude <= MAX_TELEPORT_OFFSET) then
		Guard.Refuse(`The offset can't be longer than {MAX_TELEPORT_OFFSET} studs.`)
	end
	return change(player, session, "teleported to ", instance, "", function()
		local root = (Characters.Get(player) or Guard.Refuse("Your character hasn't spawned.")).Root
		if Hold.GetPlace(root) or Effects.Has(player, "Jail") then
			Guard.Refuse("You can't teleport while you are held in place.")
		end
		local position = topOf(instance :: PVInstance) + Vector3.yAxis * TELEPORT_HEIGHT + away
		if not (position.Magnitude < math.huge) then
			Guard.Refuse(`{instance.Name} has no place that you could be teleported to.`)
		end
		Characters.Teleport(player, CFrame.new(position) * root.CFrame.Rotation, "other")
		return true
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
		-- Rows show these, and only some of the children of an instance are watched for them.
		if name == "Name" or name == "Enabled" then
			ServerContext.changed(instance)
		end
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

--- The actions that a batch may consist of: those that Dex sends for each instance of a selection.
local BATCHED: { [string]: boolean } = {}
for _, name in
	{
		"destroy",
		"duplicate",
		"copy",
		"paste",
		"setproperty",
		"setpropertyattribute",
		"clear",
		"ungroup",
		"instancenew",
		"addtag",
		"removetag",
	}
do
	BATCHED[name] = true
end

-- ---------------------------------------------------------------- Server console

local history: { Message } = {}
local unsent: { Message } = {}
--- Bytes of those.
local unsentLength = 0
--- Messages since the last batch that didn't fit into it.
local dropped = 0
local lastMessageId = 0

local function sendMessages()
	local batch = { Logs = unsent, Dropped = dropped }
	unsent = {}
	unsentLength = 0
	dropped = 0
	for player in sessions do
		if Permissions.Has(player, PERMISSION) then
			Network.Push(player, "dexlog", batch)
		end
	end
end

--- A message cut to MAX_MESSAGE_LENGTH bytes, saying how many characters are missing.
local function cutMessage(message: string): string
	if #message <= MAX_MESSAGE_LENGTH then
		return message
	end
	-- Without the start of a character that was cut in two.
	local kept = string.gsub(string.sub(message, 1, MAX_MESSAGE_LENGTH), "[\192-\255][\128-\191]*$", "")
	-- Bytes, if the message isn't valid UTF-8.
	local cut = utf8.len(message, #kept + 1) or #message - #kept
	return `{kept}... ({cut} characters cut)`
end

--- The latest messages of the server. Later ones are pushed as the kind "dexlog".
function Actions.getserverloghistory()
	return history
end

LogService.MessageOut:Connect(function(message, messageType)
	lastMessageId += 1
	local entry: Message = {
		id = lastMessageId,
		message = cutMessage(message),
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
	-- Whoever prints more than this only sees the start of it, and how many are missing.
	if #unsent < MAX_MESSAGES_PER_BATCH and unsentLength < MAX_BATCH_LENGTH then
		table.insert(unsent, entry)
		unsentLength += #entry.message
	else
		dropped += 1
	end
end)

-- ---------------------------------------------------------------- Remote Spy

--- Notes that a player doesn't watch any more, whatever ended it. What everyone sends can be private, so the log
--- says for how long somebody saw it.
local function logSpyEnd(player: Player, session: Session)
	logChange(player, session, "stopped the ", "remote spy", "", true)
end

local spy: RemoteSpy.RemoteSpy

--- Records what is sent through the experience's remotes while someone watches. API offers its Log and
--- WrapInvoke for what it can't see by itself. Keystone's own remotes are never listened to: OwnTraffic has what goes
--- through them reported instead, for those who want to see it.
spy = RemoteSpy.new({
	Config = { IgnoredNames = Settings.Dex.IgnoredRemotes },
	Format = require((template :: any).main_NewDex.Extensions.RemoteSpy.Format) :: any,
	Excluded = Guard.IsOwn,
	Send = function(player: Player, batch: { [string]: any })
		local session = sessions[player]
		-- Only set when it ended because the permission is gone.
		if batch.Stopped and session then
			logSpyEnd(player, session)
		end
		Network.Push(player, "dexspy", batch)
	end,
	CanWatch = function(player: Player): boolean
		return sessions[player] ~= nil and Permissions.Has(player, SPY_PERMISSION)
	end,
	OnOwnWanted = function(isWanted: boolean)
		OwnTraffic.SetOn(spy, isWanted)
	end,
})
Dex.Spy = spy
Settings.Follow({ "Dex.IgnoredRemotes" }, function()
	spy:SetIgnored(Settings.Dex.IgnoredRemotes)
end)

--- Starts or stops sending calls to a player, or changes which ones they want.
function Actions.remotespy(session, player, isOn, filters)
	if isOn ~= true then
		if spy:IsWatching(player) then
			spy:Unwatch(player)
			logSpyEnd(player, session)
		end
		return true
	elseif not Permissions.Has(player, SPY_PERMISSION) then
		Guard.Refuse(`Your role needs the permission {SPY_PERMISSION} to see what is sent to the server.`)
	end
	if not spy:IsWatching(player) then
		logChange(player, session, "started the ", "remote spy", "", true)
	end
	spy:Watch(player, filters)
	return true
end

-- ---------------------------------------------------------------- Requests

--- An error message without the script and line it came from.
local function cleanError(problem: unknown): string
	return (string.gsub(tostring(problem), "^[^%s:]+:%d+: ", ""))
end

--- Runs what a request asks for, by its name in lower case. Never fails: what went wrong is in the reply.
local function answer(
	session: Session,
	player: Player,
	name: string,
	arguments: { [any]: any },
	count: number
): Reply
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
		return { Ok = false, Message = "This instance isn't on the server.", Local = true, Missing = true }
	end

	local refusal = Guard.GetRefusal(result)
	return { Ok = false, Message = refusal or cleanError(result), Local = refusal == nil }
end

--- Answers one part of a batch: { Action, Count, Values }, with the arguments by their number as text. An argument
--- that didn't arrive is just missing then, where a list would end early.
local function answerPart(session: Session, player: Player, part: any): Reply
	local isValid = type(part) == "table"
		and type(part.Action) == "string"
		and type(part.Values) == "table"
		and type(part.Count) == "number"
		and part.Count % 1 == 0
		and part.Count >= 0
		and part.Count <= MAX_ARGUMENTS
	local name = if isValid then string.lower(part.Action) else ""
	if not BATCHED[name] then
		return { Ok = false, Message = "This can't be part of a batch." }
	elseif sessions[player] ~= session or not Permissions.Has(player, PERMISSION) then
		return { Ok = false, Message = "Dex isn't open." }
	end
	local arguments = {}
	for index = 1, part.Count do
		arguments[index] = part.Values[tostring(index)]
	end
	return answer(session, player, name, arguments, part.Count)
end

--- Runs several actions of one request, so that a change to a large selection doesn't need a request for each
--- instance. Every one is checked and answered as if it had come alone, and they start in order.
local function runBatch(session: Session, player: Player, batch: any): Reply
	if type(batch) ~= "table" or #batch == 0 or #batch > MAX_BATCH then
		return { Ok = false, Message = `A batch has 1 to {MAX_BATCH} actions.` }
	end
	-- Of that size from the start, since they can end in any order and it has to arrive as a list.
	local replies: { Reply } = table.create(#batch) :: any
	local running = #batch
	for index = 1, #batch do
		-- Some wait for what they made to replicate, which they can do at the same time.
		task.spawn(function()
			replies[index] = answerPart(session, player, batch[index])
			running -= 1
		end)
	end
	while running > 0 do
		task.wait()
	end
	return { Ok = true, Result = replies }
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
			Dex.Close(player, GOODBYE_TIME)
		end
		return { Ok = true }
	elseif count > MAX_ARGUMENTS then
		return { Ok = false, Message = "Too many arguments." }
	end

	if name == "batch" then
		return runBatch(session, player, (...))
	end
	return answer(session, player, name, { ... }, count)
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
	Network.Describe(copy)
	-- Theme/Sounds reads these.
	copy:SetAttribute("Sounds", Settings.Dex.Sounds)
	copy:SetAttribute("SoundVolume", Settings.Dex.SoundVolume)
	for name, sound in Settings.Dex.CustomSounds do
		-- Nothing is what mutes one there.
		copy:SetAttribute(`Sound{name}`, if sound == 0 then "" else sound)
	end
	local hasSpy = Permissions.Has(player, SPY_PERMISSION)
	if not hasSpy then
		(copy :: any).main_NewDex.Extensions.RemoteSpy:Destroy()
	end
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
	Delivery.NameRemotes(player, copy)
	-- Dex can change anything on their device, their own character included.
	Allowances.Allow(player, "dex", { Any = true }, "Dex")
	sessions[player] = { Id = id, Copy = copy, HasSpy = hasSpy, Clipboard = {} }
	copy.Parent = playerGui
	return true, nil
end

--- Ends a player's session, empties their clipboard and removes their copy of Dex.
--- The copy gets some seconds to clean up. Returns false when they didn't have it open.
function Dex.Close(player: Player, closeTime: number?): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	sessions[player] = nil
	Allowances.Revoke(player, "dex")
	Delivery.NameRemotes(player, nil)
	if spy:IsWatching(player) then
		spy:Unwatch(player)
		logSpyEnd(player, session)
	end
	flushLog(player, session)
	emptyClipboard(session)
	ServerContext.remove(player)
	-- With deferred events a script is gone before it hears that it was destroyed, and Dex would leave
	-- its windows behind. So it is told to unload first.
	Network.Push(player, "dexclose", session.Id)
	task.delay(closeTime or CLOSE_TIME, function()
		session.Copy:Destroy()
	end)
	return true
end

-- For everyone who couldn't open Dex, this kind of request doesn't exist.
Network.Handle("dex", onRequest, function(player)
	return sessions[player] ~= nil or (Permissions.IsKnown(player) and Permissions.Has(player, PERMISSION))
end)

Permissions.RoleChanged:Connect(function(player: Player)
	local session = sessions[player]
	if not session then
		return
	elseif not Permissions.Has(player, PERMISSION) then
		Dex.Close(player)
		Network.Toast(player, "Dex was closed, because your role can't use it.", "info")
	elseif not session.HasSpy and Permissions.Has(player, SPY_PERMISSION) then
		Network.Toast(player, "Your role can use Dex's Remote Spy now. Open Dex again to get it.", "info")
	end
end)

Players.PlayerRemoving:Connect(function(player)
	Dex.Close(player)
	copyBudgets[player] = nil
end)

return Dex
