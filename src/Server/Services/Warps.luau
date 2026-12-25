--!strict
--[[
	Named places, from Config.Warps and from ;setwarp.

	Saved warps belong to one place of the experience and are shared by its servers. Names
	ignore case. Defines the "warp" argument type.

	Saved names went through the text filter, which gets stricter over time. So they are checked again
	when someone is about to see them. A warp whose name isn't allowed any more still works.
]]

local Arguments = require(script.Parent.Parent.Arguments)
local Bus = require(script.Parent.Parent.Bus)
local Filter = require(script.Parent.Parent.Filter)
local Mirror = require(script.Parent.Parent.Mirror)
local Settings = require(script.Parent.Parent.Settings)
local States = require(script.Parent.Undo.States)
local Store = require(script.Parent.Parent.Store)

local STORE_KEY = `warps_{game.PlaceId}`
local MAX_SAVED = 100

export type Warp = {
	Name: string,
	CFrame: CFrame,
	--- Set up in Config.luau, so it can't be changed in game.
	Configured: boolean,
}

--- How a warp is saved. DataStores can't hold a CFrame.
type Saved = { Name: string, X: number, Y: number, Z: number, Heading: number }

local Warps = {}

local configured: { [string]: Warp } = {}
local saved: { [string]: Warp } = {}
--- Whether saved names may still be shown, for those that were checked in this server.
local isAllowed: { [string]: boolean } = {}
local isChecking = false

for name, position in Settings.Warps do
	configured[string.lower(name)] = { Name = name, CFrame = CFrame.new(position), Configured = true }
end

local mirror = Mirror.New(STORE_KEY, function(list: any)
	saved = {}
	for key, entry in if type(list) == "table" then list else {} do
		if type(entry) == "table" and not configured[key] then
			local heading = CFrame.Angles(0, entry.Heading, 0)
			saved[key] = {
				Name = entry.Name,
				CFrame = CFrame.new(entry.X, entry.Y, entry.Z) * heading,
				Configured = false,
			}
		end
	end
	Arguments.ListChanged:Fire("warp")
end)

--- Checks saved names that this server hasn't checked yet, for a player who is about to see them. Yields.
function Warps.Check(reader: Player)
	while isChecking do
		task.wait()
	end
	local names: { string } = {}
	for _, warp in saved do
		if isAllowed[warp.Name] == nil then
			table.insert(names, warp.Name)
		end
	end
	if #names == 0 then
		return
	end
	isChecking = true
	local shown = Filter.Saved(reader, names)
	for _, name in names do
		-- Without an answer they stay: they passed when they were saved, and people need them.
		isAllowed[name] = shown[name] == nil or shown[name] == name
	end
	isChecking = false
	Arguments.ListChanged:Fire("warp")
end

--- What to call a warp in front of someone. Yields.
function Warps.Label(reader: Player, warp: Warp): string
	if not warp.Configured then
		Warps.Check(reader)
	end
	return if warp.Configured or isAllowed[warp.Name] then warp.Name else Filter.HIDDEN
end

--- Every warp, sorted by name.
function Warps.GetAll(): { Warp }
	local all: { Warp } = {}
	for _, source in { configured, saved } do
		for _, warp in source do
			table.insert(all, warp)
		end
	end
	table.sort(all, function(a: Warp, b: Warp)
		return string.lower(a.Name) < string.lower(b.Name)
	end)
	return all
end

--- Finds a warp by its name or a unique beginning of it.
function Warps.Find(text: string): (Warp?, string?)
	local lowered = string.lower(text)
	local exact = configured[lowered] or saved[lowered]
	if exact then
		return exact, nil
	end

	local found: { Warp } = {}
	for _, warp in Warps.GetAll() do
		if lowered ~= "" and string.sub(string.lower(warp.Name), 1, #lowered) == lowered then
			table.insert(found, warp)
		end
	end
	if #found == 1 then
		return found[1], nil
	elseif #found > 1 then
		return nil,
			`"{text}" could be {found[1].Name} or {found[2].Name}{if #found > 2 then ", among others" else ""}. Type more of the name.`
	end
	return nil, `There is no warp called "{text}".`
end

--- Saves a change made by the transform, which returns a reason to refuse it. Yields.
local function change(transform: (list: { [string]: Saved }) -> string?): (boolean, string?)
	local refusal: string? = nil
	local ok = mirror.Update(function(current)
		local latest = if type(current) == "table" then current else {}
		refusal = transform(latest)
		return if refusal then nil else latest
	end)
	if refusal then
		return false, refusal
	end
	if not ok then
		return false, "The change could not be saved. Try again in a moment."
	end
	task.spawn(Bus.Send, "warps", game.PlaceId)
	return true, nil
end

--- Saves a warp, replacing a saved one with the same name. The name must already be safe to
--- show to others. Returns false and a reason when that isn't possible. Yields.
function Warps.Set(name: string, cframe: CFrame): (boolean, string?)
	local key = string.lower(name)
	if configured[key] then
		return false, `{configured[key].Name} is set in Config.luau. Choose another name.`
	end
	-- One that only moves keeps what the filter said about its name.
	if not saved[key] or saved[key].Name ~= name then
		isAllowed[name] = true
	end
	local _, heading = cframe:ToOrientation()
	local entry: Saved = {
		Name = name,
		X = cframe.X,
		Y = cframe.Y,
		Z = cframe.Z,
		Heading = heading,
	}
	return change(function(list)
		if not list[key] then
			local count = 0
			for _ in list do
				count += 1
			end
			if count >= MAX_SAVED then
				return `There can be at most {MAX_SAVED} saved warps. Remove one first.`
			end
		end
		list[key] = entry
		return nil
	end)
end

--- Deletes a saved warp. Returns false and a reason when that isn't possible. Yields.
function Warps.Remove(warp: Warp): (boolean, string?)
	if warp.Configured then
		return false, `{warp.Name} is set in Config.luau and can only be removed there.`
	end
	return change(function(list)
		list[string.lower(warp.Name)] = nil
		return nil
	end)
end

States.Define("Warps", {
	Of = "server",
	Noun = "that warp",
	Read = function()
		return table.clone(saved)
	end,
	-- Every change reads all of them again.
	Same = function(first: Warp, second: Warp)
		return first.Name == second.Name and first.CFrame == second.CFrame
	end,
	Put = function(_, _, before: Warp?, after: Warp?)
		if before then
			return Warps.Set(before.Name, before.CFrame)
		end
		return Warps.Remove(after :: Warp)
	end,
})

--- Older versions saved who made a warp. Removes that from every place of the experience, for everyone.
--- Returns whether it worked. Yields.
function Warps.Erase(): boolean
	local ok, keys = Store.List("warps_")
	for _, key in keys do
		ok = Store.Update(key, function(list)
			local isFound = false
			for _, entry in if type(list) == "table" then list else {} do
				if type(entry) == "table" and entry.By ~= nil then
					entry.By = nil
					isFound = true
				end
			end
			return if isFound then list else nil
		end) and ok
	end
	return ok
end

Arguments.Define("warp", {
	Parse = function(_, text)
		local warp, problem = Warps.Find(text)
		return warp ~= nil, warp or problem
	end,
	List = function(reader)
		-- Fires ListChanged once it has checked something.
		task.spawn(Warps.Check, reader)
		local names = {}
		for _, warp in Warps.GetAll() do
			if warp.Configured or isAllowed[warp.Name] then
				table.insert(names, warp.Name)
			end
		end
		return names
	end,
})

-- The message only says that something changed. The warps themselves come from saved data.
Bus.On("warps", function(placeId)
	if placeId == game.PlaceId then
		mirror.Load()
	end
end)
mirror.Start()

return Warps
