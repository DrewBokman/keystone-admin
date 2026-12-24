--!strict
--[[
	Loads and saves the settings that the creator changes in the game, and keeps this server up to date with them.

	Everything is in one key of the data store. A server reads it when it starts, when another server says that it
	changed, and every few minutes in case that message was lost. Whatever goes wrong, Config.luau counts until it has
	been read.

	Only Server/Configure.luau changes settings through this, after checking who asks and for what.
]]

local Bus = require(script.Parent.Bus)
local Document = require(script.Parent.Settings.Document)
local Settings = require(script.Parent.Settings)
local Signal = require(script.Parent.Parent.Shared.Signal)
local Store = require(script.Parent.Store)

local KEY = "settings"
local MESSAGE = "settings"
--- Seconds that joining players wait for the first read. Config.luau counts for them after that.
local SETTLE_SECONDS = 12
local RETRY_SECONDS = 30
--- Seconds within which servers read again after a message, so that they don't all do it at once.
local SPREAD_SECONDS = 3
--- Seconds between two reads without any message, and by how much of that it varies.
local POLL_SECONDS = 300
local POLL_SPREAD = 0.2
--- Seconds that somebody waits for the newest version before they see the one that this server has.
local REFRESH_SECONDS = 3
--- Names of settings in the line that is printed at the start.
local MAX_NAMES = 10

local LOADING =
	"Saved settings couldn't be loaded, so Config.luau counts for now. It is tried again every half minute."
local FAILED = "The change could not be saved, so nothing has changed. Try again in a moment."

local Saved = {}

--- Fires when another version of what is saved is in use, whoever saved it.
Saved.Changed = Signal.new() :: Signal.Signal<>
--- Fires once when the settings could not be loaded at the start, or not in time.
Saved.Failed = Signal.new() :: Signal.Signal<>

local document = Document.new()
local isLoaded, isSettled = false, false
--- Why what is saved can't be changed, though it was read.
local obstacle: string? = nil
local blocked: { [string]: boolean } = {}
--- Goes up when this server saves, so that a read that began before is thrown away.
local revision = 0
local isLoading, isLoadWanted = false, false
local isSaving = false
--- Whether all of it matters here, also what is only about other places. Set while somebody has the page open.
local isFollowed = false

--- Whether what is saved has been read, so that it is known what counts.
function Saved.IsLoaded(): boolean
	return isLoaded
end

--- Whether it is known what the creator wants. Not when there is something that can't be read, or that a newer version
--- saved, which may mean more than is understood here.
function Saved.IsKnown(): boolean
	return isLoaded and obstacle == nil
end

--- Whether players don't have to wait any longer. True after the first read or some seconds, whichever is first.
function Saved.IsSettled(): boolean
	return isSettled
end

--- What is saved, as far as this server knows. Don't change it.
function Saved.GetDocument(): Document.Document
	return document
end

--- Why nothing can be saved, if so: "loading" or "blocked", and a sentence.
function Saved.GetObstacle(): (("loading" | "blocked")?, string?)
	if not isLoaded then
		return "loading", LOADING
	elseif obstacle then
		return "blocked", obstacle
	end
	return nil, nil
end

--- Has all settings go by the document. A mistake in that must not keep anybody from saving or reading again.
local function use()
	local ok, problem = pcall(Settings.Use, document, blocked)
	if not ok then
		warn(`[Keystone] Saved settings could not be used: {problem}`)
	end
end

--- Goes by what the data store has, unless that is known already.
local function adopt(raw: any)
	local new, problem = Document.Read(raw)
	local isNew = not isLoaded or Document.GetStamp(new) ~= Document.GetStamp(document) or problem ~= obstacle
	document, obstacle, isLoaded = new, problem, true
	if isNew then
		use()
		Saved.Changed:Fire()
	end
end

--- Reads it again. When that is going on already, once more after that. Returns whether it worked. Yields.
local function load(): boolean
	if isLoading then
		isLoadWanted = true
		return isLoaded
	end
	isLoading = true
	local ok: boolean, raw: any = false, nil
	repeat
		isLoadWanted = false
		local before = revision
		ok, raw = Store.Get(KEY)
	-- What was saved here in the meantime is newer than what was read.
	until not isLoadWanted and (not ok or before == revision)
	isLoading = false
	if ok then
		adopt(raw)
	end
	return ok
end

--- Says once what doesn't come from Config.luau, for whoever wonders why that has no effect.
local function announce()
	if Settings.InGameSettings.IgnoreSaved then
		print(
			"[Keystone] Config.InGameSettings.IgnoreSaved is on, so nothing that was saved in the game counts."
		)
		return
	end
	local names: { string } = {}
	for path, value in Settings.GetLayered().Values do
		if (value.All and not value.All.Unused) or (value.Place and not value.Place.Unused) then
			table.insert(names, path)
		end
	end
	if #names == 0 then
		return
	end
	table.sort(names)
	local shown = table.concat(names, ", ", 1, math.min(#names, MAX_NAMES))
	print(
		`[Keystone] Settings that were changed in the game and win over Config.luau: {shown}`
			.. `{if #names > MAX_NAMES then ` and {#names - MAX_NAMES} more` else ""}. `
			.. "Set Config.InGameSettings.IgnoreSaved to go by the file alone."
	)
end

--- Changes what is saved. `change` gets a copy of what the data store has now, changes it and returns true, or returns
--- false to leave everything as it is. It may be called more than once and must not yield. `id` is what the change
--- has as its Id in the document: a change that is saved already is not made twice.
--- Returns whether it is saved, and otherwise a sentence, or nil when `change` didn't want it. Yields.
function Saved.Change(id: string, change: (document: Document.Document) -> boolean): (boolean, string?)
	while isSaving do
		task.wait()
	end
	local _, reason = Saved.GetObstacle()
	if reason then
		return false, reason
	end
	isSaving = true
	local problem: string? = nil
	local isWanted = false
	local ok, raw = Store.Update(KEY, function(current)
		problem, isWanted = nil, false
		local new: Document.Document
		new, problem = Document.Read(current)
		if problem then
			return nil
		elseif Document.Has(new, id) then
			isWanted = true
			return nil
		end
		isWanted = change(new)
		return if isWanted then new else nil
	end)
	revision += 1
	if not ok then
		-- Roblox can say so about something that it did save.
		local found, latest = Store.Get(KEY)
		if not found or not Document.Has((Document.Read(latest)), id) then
			isSaving = false
			return false, FAILED
		end
		raw, isWanted = latest, true
	end
	adopt(raw)
	isSaving = false
	if problem then
		return false, problem
	end
	return isWanted, nil
end

--- Tells other servers that something was saved, for all places or only for one. Yields.
function Saved.Tell(place: string?)
	Bus.Send(MESSAGE, place)
end

--- Names of roles and other texts that players may not see any more. What has one of them doesn't count.
function Saved.Block(texts: { string })
	for _, text in texts do
		blocked[text] = true
	end
	use()
	Saved.Changed:Fire()
end

--- Reads again what is saved now, for somebody who wants to change it. Doesn't wait long for that. Yields.
function Saved.Refresh()
	local isDone = false
	task.spawn(function()
		load()
		isDone = true
	end)
	local started = os.clock()
	while not isDone and os.clock() - started < REFRESH_SECONDS do
		task.wait()
	end
end

--- Whether somebody looks at everything that is saved, so that changes for other places matter here as well.
function Saved.SetFollowed(value: boolean)
	isFollowed = value
end

--- Deletes a person from all settings, also from what was there before. Not from Config.luau. Returns whether that
--- could be saved. Yields.
function Saved.Erase(userId: number): boolean
	local problem: string? = nil
	local ok, raw = Store.Update(KEY, function(current)
		local latest: Document.Document
		latest, problem = Document.Read(current)
		-- A newer version knows better what is where.
		return if not problem and Document.Forget(latest, userId) then latest else nil
	end)
	revision += 1
	if not ok then
		return false
	end
	adopt(raw)
	task.spawn(Saved.Tell, nil)
	return problem == nil
end

--- Starts loading. Doesn't wait for it. Call before anyone is given a role.
function Saved.Start()
	Bus.On(MESSAGE, function(payload)
		-- It only says who has to look. What counts is always read from the data store.
		if isFollowed or type(payload) ~= "string" or payload == tostring(game.PlaceId) then
			task.wait(math.random() * SPREAD_SECONDS)
			load()
		end
	end)
	local hasFailed = false
	local function fail()
		isSettled = true
		if not hasFailed then
			hasFailed = true
			Saved.Failed:Fire()
		end
	end
	task.delay(SETTLE_SECONDS, function()
		-- An answer that doesn't come is a failure like any other.
		if not isLoaded then
			fail()
		end
		isSettled = true
	end)
	task.spawn(function()
		while not load() do
			fail()
			task.wait(RETRY_SECONDS)
		end
		isSettled = true
		announce()
		while true do
			task.wait(POLL_SECONDS * (1 + (math.random() * 2 - 1) * POLL_SPREAD))
			load()
		end
	end)
end

return Saved
