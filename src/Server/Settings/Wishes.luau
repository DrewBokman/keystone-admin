--!strict
--[[
	Works out what a request to change settings means for what is saved: which values go where, and what has to go or
	change along with them. So the page only sends what somebody did, and everything that follows from it is decided here
	and shown to them before it is saved.

	Never trusts the request. Nothing in here yields or changes what it is given.
]]

local Document = require(script.Parent.Document)
local File = require(script.Parent.File)
local Layers = require(script.Parent.Layers)
local OptionRules = require(script.Parent.Parent.Parent.Shared.OptionRules)
local Schema = require(script.Parent.Schema)
local SettingsTypes = require(script.Parent.Parent.Parent.Shared.SettingsTypes)

type Where = SettingsTypes.Where

--- Why is for what somebody didn't ask for themselves.
export type Wish = { Path: string, In: Where, Reset: boolean?, V: any, Why: string? }
export type Problem = { Path: string?, Text: string }
export type Conflict = { Path: string, In: Where, Cell: SettingsTypes.Cell? }

export type Expanded = { Wishes: { Wish }, Problems: { Problem }, Conflicts: { Conflict } }

local Wishes = {}

local COUNTS_HERE = "So that the new value counts here too."
local COUNTS_THERE = "So that the new value counts there too."
local MOVES_UP = "This role was only in this place, and is in all places now."
local ROLE_GONE = "The role is deleted."

local function getRole(path: string): string?
	return string.match(path, "^Roles%.([%w_]+)%.")
end

--- Paths of everything that a level says about a role, in order.
local function listRole(level: Document.Level, id: string): { string }
	local paths: { string } = {}
	for path in level do
		if getRole(path) == id then
			table.insert(paths, path)
		end
	end
	table.sort(paths)
	return paths
end

--- Returns what to save, what is wrong with the request, and what somebody else changed since it was begun. place is
--- the ID of this place. The request has to have the shape of its type already, but nothing in it has to make sense.
function Wishes.Expand(
	document: Document.Document,
	file: File.File,
	place: string,
	request: SettingsTypes.Request
): Expanded
	local wishes: { Wish } = {}
	local problems: { Problem } = {}
	local conflicts: { Conflict } = {}
	local target: Where = if request.To == "all" then "all" else place
	--- What is asked for or added already, by level and path.
	local known: { [string]: Wish } = {}

	local function complain(path: string?, text: string)
		table.insert(problems, { Path = path, Text = text })
	end

	local function put(wish: Wish)
		local before = Document.GetLevel(document, wish.In)[wish.Path]
		known[`{wish.In} {wish.Path}`] = wish
		if wish.Reset and not before then
			return
		elseif
			not wish.Reset
			and before
			and OptionRules.Same(before.V, wish.V)
			and (before.V ~= nil or wish.V == nil)
		then
			-- It is there already, so the history doesn't need it.
			return
		end
		table.insert(wishes, wish)
	end

	--- The same for what follows from something else, unless the request says something about that itself.
	local function addOwn(wish: Wish)
		if not known[`{wish.In} {wish.Path}`] then
			put(wish)
		end
	end

	--- Whether a role exists without what this place says about it.
	local function existsForAll(id: string): boolean
		local entry = document.All[`Roles.{id}.Exists`]
		return if entry and type(entry.V) == "boolean" then entry.V else file.Roles[id] == true
	end

	-- What was asked for.
	local asked: { { Wish: Wish, IsFixed: boolean } } = {}
	for _, change in request.Changes do
		local path = change.Path
		local where: Where = change.In or target
		local found, role = Schema.Find(path), Schema.FindExists(path)
		if known[`{where} {path}`] then
			complain(path, "This is in the request twice.")
			continue
		elseif where ~= "all" and where ~= place and not change.Reset then
			complain(path, "Values of other places can only be removed here.")
			continue
		end

		local wish: Wish = { Path = path, In = where, Reset = if change.Reset then true else nil, V = nil }
		if not change.Reset then
			if role then
				if role == file.DefaultRole then
					complain(path, "Everyone who plays has this role, so it always exists.")
					continue
				elseif type(change.Value) ~= "boolean" then
					complain(path, "A role either exists or not.")
					continue
				end
				wish.V = change.Value
			elseif not found then
				complain(path, "This version of Keystone doesn't have this setting.")
				continue
			else
				local usable, wrong, unused =
					Layers.ReadSaved(found.Option, found.Role, file.DefaultRole, change.Value)
				if unused or #wrong > 0 then
					complain(path, unused or OptionRules.Sentence(wrong[1]))
					continue
				end
				wish.V = usable
			end
		end

		-- Whoever began with something else than what is there now has to see it first. What they would remove by saving
		-- for all places counts, too.
		local isFixed = change.In ~= nil
		for _, level in
			if where == "all"
					and not isFixed
					and not change.Reset
				then { "all", place }
				elseif where == "all" or where == place then { where }
				else {}
		do
			local entry = Document.GetLevel(document, level)[path]
			local seen = if level == "all" then change.Seen.All else change.Seen.Place
			local isSame = if change.Reset
				then entry == nil
				else entry ~= nil and OptionRules.Same(entry.V, wish.V)
			-- That a role is deleted which Config.luau doesn't have any more either, isn't shown to anyone.
			local isLeftOver = role ~= nil and entry ~= nil and entry.V == false and not file.Roles[role]
			if (if entry then entry.R else 0) ~= seen and not isSame and not isLeftOver then
				table.insert(conflicts, {
					Path = path,
					In = level,
					Cell = if entry then { V = entry.V, R = entry.R, At = entry.At, By = entry.By } else nil,
				})
			end
		end
		put(wish)
		table.insert(asked, { Wish = wish, IsFixed = isFixed })
	end

	-- What follows from that.
	local moved: { [string]: boolean } = {}
	for _, entry in asked do
		local wish = entry.Wish
		if wish.Reset then
			continue
		end
		local id = getRole(wish.Path)
		local isExists = Schema.FindExists(wish.Path) ~= nil

		if id and isExists and wish.V == false then
			-- Nothing of a deleted role stays behind, or it would come back with whatever is put back later.
			local levels: { Where } = if wish.In == "all" then { "all", place } else { place }
			for _, level in levels do
				for _, path in listRole(Document.GetLevel(document, level), id) do
					addOwn({ Path = path, In = level, Reset = true, Why = ROLE_GONE })
				end
			end
			local isBelow = if wish.In == "all" then file.Roles[id] == true else existsForAll(id)
			if not isBelow then
				-- There is nothing that has to be hidden.
				wish.Reset, wish.V = true, nil
				local index = table.find(wishes, wish)
				if index and not Document.GetLevel(document, wish.In)[wish.Path] then
					table.remove(wishes, index)
				end
			end
		elseif id and wish.In == "all" and not entry.IsFixed and not moved[id] and not existsForAll(id) then
			local level = Document.GetLevel(document, place)
			local exists = level[`Roles.{id}.Exists`]
			if exists and exists.V == true then
				moved[id] = true
				for _, path in listRole(level, id) do
					addOwn({ Path = path, In = "all", V = Document.Copy(level[path].V), Why = MOVES_UP })
					addOwn({ Path = path, In = place, Reset = true, Why = MOVES_UP })
				end
			end
		end

		if wish.In == "all" and not entry.IsFixed then
			addOwn({ Path = wish.Path, In = place, Reset = true, Why = COUNTS_HERE })
			for _, other in request.Others or {} do
				if other == "all" or other == place or not document.Places[other] then
					continue
				end
				local paths = if id and isExists then listRole(document.Places[other], id) else { wish.Path }
				for _, path in paths do
					addOwn({ Path = path, In = other, Reset = true, Why = COUNTS_THERE })
				end
			end
		end
	end

	-- Roles that had what a deleted one could do.
	for _, entry in asked do
		local wish = entry.Wish
		local id = Schema.FindExists(wish.Path)
		if not id or entry.IsFixed or (wish.V ~= false and not wish.Reset) then
			continue
		end
		local why = `Inherited from {id}, which is deleted.`
		local layered = Layers.Build(file, document, place)
		for other in layered.Roles do
			local path = `Roles.{other}.Inherits`
			local value = layered.Values[path]
			if other == id or not value or Layers.GetCurrent(value) ~= id then
				continue
			end
			local isHere = value.Place ~= nil and not value.Place.Unused
			if wish.In ~= "all" or isHere then
				addOwn({ Path = path, In = place, V = nil, Why = why })
			end
			if wish.In == "all" then
				local forAll = if value.All and not value.All.Unused then value.All.V else value.Config.V
				if forAll == id then
					addOwn({ Path = path, In = "all", V = nil, Why = why })
				end
			end
		end
	end

	return { Wishes = wishes, Problems = problems, Conflicts = conflicts }
end

return Wishes
