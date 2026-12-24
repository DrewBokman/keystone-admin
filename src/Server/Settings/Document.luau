--!strict
--[[
	What is saved about settings: one document for all places of the experience.

		Rev      goes up with every change. Last is the Id of that change
		Creator  who owned the experience then
		All      values for all places, by path
		Places   values for single places, by place ID and path
		Past     the last changes, newest first, with what was there before

	Nothing in here trusts what it reads: it can be from another version, or changed by another script. What can't be
	understood is left out. Whether a value may count is for Layers to say. Nothing here yields.
]]

local HttpService = game:GetService("HttpService")

local Names = require(script.Parent.Parent.Names)
local Schema = require(script.Parent.Schema)
local SettingsTypes = require(script.Parent.Parent.Parent.Shared.SettingsTypes)

type Box = SettingsTypes.Box
type Where = SettingsTypes.Where
type Past = SettingsTypes.Past
type PastItem = SettingsTypes.PastItem

--- A value without V is that the setting has none.
export type Entry = { V: any, R: number, At: number, By: number }
export type Level = { [string]: Entry }

export type Document = {
	Version: number,
	Rev: number,
	Last: string,
	Creator: string?,
	All: Level,
	Places: { [string]: Level },
	Past: { Past },
}

--- A value to save at one level, or to remove there.
export type Wish = { Path: string, In: Where, Reset: boolean?, V: any }

local Document = {}

--- Characters of all values together, as JSON.
Document.MAX_SIZE = 48000
--- The same for the history, for one of its items, and how many changes it has.
local MAX_PAST_SIZE = 16000
local MAX_ITEM_SIZE = 4000
local MAX_PAST = 30
local MAX_PATH = 200
--- Tables in tables that a value can have. A rank of a group has the most, with 2.
local MAX_DEPTH = 4

Document.UNREADABLE = 'What is saved can\'t be read. Delete the key "settings" of the data store on the Creator Hub to '
	.. "start over."
Document.NEWER = "The settings were saved by a newer version of Keystone, so this server can't change them."

--- A copy that shares no table with the original. Functions, instances and what is nested too deep are left out.
local function copy(value: any, depth: number?): any
	if type(value) ~= "table" then
		local kind = type(value)
		return if kind == "string" or kind == "number" or kind == "boolean" then value else nil
	end
	local level = depth or 0
	if level >= MAX_DEPTH then
		return nil
	end
	local result: any = {}
	for key, entry in value do
		result[key] = copy(entry, level + 1)
	end
	return result
end
Document.Copy = copy

local function sizeOf(value: any): number
	local ok, text = pcall(HttpService.JSONEncode, HttpService, value)
	return if ok then #text else math.huge
end

local function toNumber(value: any): number
	return if type(value) == "number" and value == value and math.abs(value) < 2 ^ 53 then value else 0
end

--- A path with its present name, or nil.
local function readPath(value: any): string?
	return if type(value) == "string" and #value <= MAX_PATH then Schema.Rename(value) else nil
end

local function readLevel(raw: any): Level
	local level: Level = {}
	for name, entry in if type(raw) == "table" then raw else {} do
		local path = readPath(name)
		local found = if path and type(entry) ~= "table" then Schema.Find(path) else nil
		if found and found.Option.OnlyOff then
			-- Something was turned off, and Layers keeps it that way without a value.
			level[path :: string] = { V = nil, R = 0, At = 0, By = 0 }
			continue
		end
		-- With both names, the new one was saved later.
		if path and type(entry) == "table" and (path == name or raw[path] == nil) then
			level[path] = {
				V = copy(entry.V),
				R = toNumber(entry.R),
				At = toNumber(entry.At),
				By = Names.ReadId(entry.By),
			}
		end
	end
	return level
end

local function readBox(raw: any): Box?
	return if type(raw) == "table" then { V = copy(raw.V) } else nil
end

local function readPast(raw: any): { Past }
	local past: { Past } = {}
	for _, entry in if type(raw) == "table" then raw else {} do
		if type(entry) ~= "table" or type(entry.Id) ~= "string" or type(entry.Items) ~= "table" then
			continue
		end
		local items: { PastItem } = {}
		for _, item in entry.Items do
			local path = if type(item) == "table" then readPath(item.Path) else nil
			if path and type(item.In) == "string" then
				table.insert(items, {
					Path = path,
					In = item.In,
					Old = readBox(item.Old),
					New = readBox(item.New),
					IsLong = if item.IsLong == true then true else nil,
				})
			end
		end
		table.insert(past, {
			Id = entry.Id,
			Rev = toNumber(entry.Rev),
			At = toNumber(entry.At),
			By = Names.ReadId(entry.By),
			Items = items,
		})
	end
	table.sort(past, function(a: Past, b: Past)
		return a.Rev > b.Rev
	end)
	return past
end

function Document.new(): Document
	return { Version = Schema.VERSION, Rev = 0, Last = "", Creator = nil, All = {}, Places = {}, Past = {} }
end

--- Reads what the data store has. Shares no table with it. Also returns a sentence when it can't be changed,
--- though what could be read of it still counts.
function Document.Read(raw: any): (Document, string?)
	local document = Document.new()
	if raw == nil then
		return document, nil
	elseif type(raw) ~= "table" then
		return document, Document.UNREADABLE
	end
	document.Rev = toNumber(raw.Rev)
	document.Last = if type(raw.Last) == "string" then raw.Last else ""
	document.Creator = if type(raw.Creator) == "string" then raw.Creator else nil
	document.All = readLevel(raw.All)
	for place, level in if type(raw.Places) == "table" then raw.Places else {} do
		if type(place) == "string" then
			document.Places[place] = readLevel(level)
		end
	end
	document.Past = readPast(raw.Past)
	local isNewer = type(raw.Version) == "number" and raw.Version > Schema.VERSION
	return document, if isNewer then Document.NEWER else nil
end

--- Tells one state of a document from another. Not the number alone, since a data store can be put back to an
--- older version.
function Document.GetStamp(document: Document): string
	return `{document.Rev}:{document.Last}`
end

--- The values of one level. Changing the table does nothing when the level has none yet.
function Document.GetLevel(document: Document, where: Where): Level
	return if where == "all" then document.All else document.Places[where] or {}
end

--- Characters that all values take up.
function Document.GetSize(document: Document): number
	return sizeOf({ document.All, document.Places })
end

--- Whether a change has been saved, by its Id.
function Document.Has(document: Document, id: string): boolean
	if document.Last == id then
		return true
	end
	for _, past in document.Past do
		if past.Id == id then
			return true
		end
	end
	return false
end

--- Whether a change was saved by this person right after the state that a stamp stands for. An Id alone can also be one
--- that was used before.
function Document.IsSame(document: Document, id: string, stamp: string, userId: number): boolean
	for _, past in document.Past do
		if past.Id == id then
			return past.By == userId and tostring(past.Rev - 1) == string.match(stamp, "^(%d+):")
		end
	end
	return false
end

--- Shortens the history. The newest change always stays, without what is too long to keep.
local function trimPast(past: { Past })
	while #past > MAX_PAST or (#past > 1 and sizeOf(past) > MAX_PAST_SIZE) do
		table.remove(past)
	end
	local newest = past[1]
	while newest and sizeOf(newest) > MAX_PAST_SIZE do
		local longest: PastItem? = nil
		local most = 0
		for _, item in newest.Items do
			local size = if item.IsLong then 0 else sizeOf(item)
			if size > most then
				longest, most = item, size
			end
		end
		if not longest then
			-- Nothing but paths. There can't be this many, but nothing may go on forever.
			newest.Items = {}
			return
		end
		longest.Old, longest.New, longest.IsLong = nil, nil, true
	end
end

--- Changes a document and notes what was there before. Values have to be checked already.
function Document.Apply(
	document: Document,
	wishes: { Wish },
	about: { Id: string, By: number, At: number, Creator: string? }
)
	document.Version = Schema.VERSION
	document.Rev += 1
	document.Last = about.Id
	document.Creator = about.Creator or document.Creator
	local items: { PastItem } = {}
	for _, wish in wishes do
		if wish.In ~= "all" and not document.Places[wish.In] then
			document.Places[wish.In] = {}
		end
		local level = Document.GetLevel(document, wish.In)
		local before = level[wish.Path]
		level[wish.Path] = if wish.Reset
			then nil
			else { V = copy(wish.V), R = document.Rev, At = about.At, By = about.By }
		local item: PastItem = {
			Path = wish.Path,
			In = wish.In,
			Old = if before then { V = copy(before.V) } else nil,
			New = if wish.Reset then nil else { V = copy(wish.V) },
		}
		if sizeOf(item) > MAX_ITEM_SIZE then
			item.Old, item.New, item.IsLong = nil, nil, true
		end
		table.insert(items, item)
		if wish.In ~= "all" and next(level) == nil then
			document.Places[wish.In] = nil
		end
	end
	table.insert(
		document.Past,
		1,
		{ Id = about.Id, Rev = document.Rev, At = about.At, By = about.By, Items = items }
	)
	trimPast(document.Past)
end

--- Settings that are lists of people.
local function isPeople(path: string): boolean
	return path == "AntiCheat.Exempt.Users" or string.find(path, "^Roles%.[%w_]+%.Members%.Users$") ~= nil
end

--- Removes a person from everything: lists of people, and who changed what. Returns whether there was anything.
function Document.Forget(document: Document, userId: number): boolean
	local hasChanged = false
	local function clean(path: string, box: any)
		local index = if box
				and isPeople(path)
				and type(box.V) == "table"
			then table.find(box.V, userId)
			else nil
		while index do
			table.remove(box.V, index)
			hasChanged = true
			index = table.find(box.V, userId)
		end
	end
	local function cleanAuthor(entry: any)
		if entry.By == userId then
			entry.By = 0
			hasChanged = true
		end
	end
	local levels = { document.All }
	for _, level in document.Places do
		table.insert(levels, level)
	end
	for _, level in levels do
		for path, entry in level do
			clean(path, entry)
			cleanAuthor(entry)
		end
	end
	for _, past in document.Past do
		cleanAuthor(past)
		for _, item in past.Items do
			clean(item.Path, item.Old)
			clean(item.Path, item.New)
		end
	end
	if hasChanged then
		document.Rev += 1
	end
	return hasChanged
end

return Document
