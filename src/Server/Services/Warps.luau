--!strict
--[[
	Named places, from Config.Warps and from ;setwarp.

	Saved warps belong to one place of the experience and are shared by its servers. Names
	ignore case. Defines the "warp" argument type.
]]

local Arguments = require(script.Parent.Parent.Arguments)
local Bus = require(script.Parent.Parent.Bus)
local Settings = require(script.Parent.Parent.Settings)
local Store = require(script.Parent.Parent.Store)

local STORE_KEY = `warps_{game.PlaceId}`
local MAX_SAVED = 100
local RETRY_SECONDS = 30

export type Warp = {
	Name: string,
	CFrame: CFrame,
	--- Set up in Config.luau, so it can't be changed in game.
	Configured: boolean,
}

--- How a warp is saved. DataStores can't hold a CFrame.
type Saved = { Name: string, X: number, Y: number, Z: number, Heading: number, By: number }

local Warps = {}

local configured: { [string]: Warp } = {}
local saved: { [string]: Warp } = {}

for name, position in Settings.Warps do
	configured[string.lower(name)] = { Name = name, CFrame = CFrame.new(position), Configured = true }
end

--- Replaces the saved warps with what the store holds.
local function apply(list: { [string]: Saved })
	saved = {}
	for key, entry in list do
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
end

local function load(): boolean
	local ok, list = Store.Get(STORE_KEY)
	if ok then
		apply(if type(list) == "table" then list else {})
	end
	return ok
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
	local ok, list = Store.Update(STORE_KEY, function(current)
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
	apply(list)
	task.spawn(Bus.Send, "warps", game.PlaceId)
	return true, nil
end

--- Saves a warp, replacing a saved one with the same name. The name must already be safe to
--- show to others. Returns false and a reason when that isn't possible. Yields.
function Warps.Set(name: string, cframe: CFrame, author: Player): (boolean, string?)
	local key = string.lower(name)
	if configured[key] then
		return false, `{configured[key].Name} is set in Config.luau. Choose another name.`
	end
	local _, heading = cframe:ToOrientation()
	local entry: Saved = {
		Name = name,
		X = cframe.X,
		Y = cframe.Y,
		Z = cframe.Z,
		Heading = heading,
		By = author.UserId,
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

Arguments.Define("warp", {
	Parse = function(_, text)
		local warp, problem = Warps.Find(text)
		return warp ~= nil, warp or problem
	end,
	List = function()
		local names = {}
		for _, warp in Warps.GetAll() do
			table.insert(names, warp.Name)
		end
		return names
	end,
})

-- The message only says that something changed. The warps themselves come from saved data.
Bus.On("warps", function(placeId)
	if placeId == game.PlaceId then
		load()
	end
end)

task.spawn(function()
	while not load() do
		task.wait(RETRY_SECONDS)
	end
end)

return Warps
