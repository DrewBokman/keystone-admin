--!strict
--[[
	What a request to change settings would do, and what would be written for it.

	A review and a save both use this, so what is written is what somebody saw.
]]

local Server = script.Parent.Parent
local Document = require(Server.Settings.Document)
local Impact = require(Server.Settings.Impact)
local Layers = require(Server.Settings.Layers)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Schema = require(Server.Settings.Schema)
local Settings = require(Server.Settings)
local SettingsTypes = require(Server.Parent.Shared.SettingsTypes)
local Snapshot = require(script.Parent.Snapshot)
local Wishes = require(Server.Settings.Wishes)

type Request = SettingsTypes.Request
type Review = SettingsTypes.Review
type Line = SettingsTypes.Line

local FULL = "There is no room for more settings. Put some back, or shorten lists and texts."

--- Other places for which the effects are worked out. Those that lose values of their own come first, and then those
--- where staff differ.
local MAX_PLACES = 20

local place = tostring(game.PlaceId)

--- Names for what a review says. What has none here is shown by its ID.
export type Names = {
	Users: { [number]: string },
	Places: { [string]: string },
}

local function getWorld(names: { [number]: string }): Impact.World
	local commands: { Impact.Command } = {}
	for _, command in Registry.GetRegistered() do
		local isOn = command.Definition.IsOn
		if not isOn or isOn() then
			table.insert(commands, {
				Name = command.Name,
				Permission = Registry.GetOwnPermission(command),
				Dangerous = command.Dangerous,
			})
		end
	end
	return {
		Commands = commands,
		Given = Snapshot.GetGiven(),
		NameOf = function(userId)
			return names[userId] or `User {userId}`
		end,
	}
end

--- What a level has for a setting, as the page gets it.
local function getBox(document: Document.Document, where: string, path: string): SettingsTypes.Box?
	local entry = Document.GetLevel(document, where)[path]
	return if entry then { V = entry.V } else nil
end

--- What a setting would be in a level if nothing was saved for it there.
local function getLabel(path: string): string
	local found = Schema.Find(path)
	if not found then
		return path
	end
	local owner = found.Role or found.Command
	return if owner then `{owner}: {found.Option.Label}` else found.Option.Label
end

--- What is saved but doesn't count, by level and path, with the reason.
local function listUnused(layered: Layers.Layered): { [string]: { Path: string, Text: string } }
	local unused = {}
	for path, value in layered.Values do
		for level, cell in { all = value.All, place = value.Place } :: { [string]: SettingsTypes.Cell } do
			if cell.Unused then
				unused[`{level} {path}`] = { Path = path, Text = cell.Unused }
			end
		end
	end
	for _, entry in layered.Unused do
		unused[`{if entry.In == "all" then "all" else "place"} {entry.Path}`] =
			{ Path = entry.Path, Text = entry.Text }
	end
	return unused
end

--- Which places to compare: this one, "" for one without settings of its own, and those that have some and are
--- affected. Also returns how many were left out.
local function listPlaces(document: Document.Document, wishes: { Wishes.Wish }): ({ string }, number)
	local isForAll = false
	local losing: { [string]: boolean } = {}
	for _, wish in wishes do
		if wish.In == "all" then
			isForAll = true
		elseif wish.In ~= place then
			losing[wish.In] = true
		end
	end
	local others: { string } = {}
	for where in if isForAll then document.Places else losing do
		if where ~= place then
			table.insert(others, where)
		end
	end
	local first: { [string]: number } = {}
	for _, where in others do
		first[where] = if losing[where] then 2 else 0
		for path in Document.GetLevel(document, where) do
			if string.match(path, "^Roles%.") or string.match(path, "^Commands%.") then
				first[where] += 1
				break
			end
		end
	end
	table.sort(others, function(a: string, b: string)
		return if first[a] == first[b] then a < b else first[a] > first[b]
	end)
	local places = if isForAll then { place, "" } else { place }
	local shown = math.min(#others, MAX_PLACES)
	return table.move(others, 1, shown, #places + 1, places), #others - shown
end

--- Works out what a request does to a document, which it doesn't change. Returns the review and what to write. Doesn't
--- yield, since a save asks this while the data store waits.
local function evaluate(
	player: Player,
	document: Document.Document,
	request: Request,
	names: Names
): (Review, { Wishes.Wish })
	local file = Settings.GetFile()
	local expanded = Wishes.Expand(document, file, place, request)
	local problems = expanded.Problems
	local state, obstacle = Snapshot.GetState()
	if state ~= "ready" and state ~= "safe" then
		table.insert(problems, { Text = obstacle or "" })
	elseif state == "safe" then
		for _, change in request.Changes do
			if not change.Reset then
				table.insert(problems, { Path = change.Path, Text = Snapshot.SAFE })
				break
			end
		end
	end

	local changed = Document.Read(document)
	Document.Apply(changed, expanded.Wishes :: { Document.Wish }, { Id = "review", By = 0, At = 0 })
	if
		Document.GetSize(changed) > Document.MAX_SIZE
		and Document.GetSize(changed) > Document.GetSize(document)
	then
		table.insert(problems, { Text = FULL })
	end

	-- Putting something back is the way out of trouble, so what is wrong after that is said but doesn't stop it.
	local isWayBack = #request.Changes > 0
	for _, change in request.Changes do
		isWayBack = isWayBack and change.Reset == true
	end

	local world = getWorld(names.Users)
	local lines: { Line } = {}
	local known: { [string]: boolean } = {}
	local places, left = listPlaces(document, expanded.Wishes)
	for _, where in places do
		local isOther = where ~= place and where ~= ""
		local prefix = if where == place
			then ""
			elseif where == "" then "In places without their own settings: "
			else `In {names.Places[where] or `place {where}`}: `
		--- Says it once, for the first place that it is true in.
		local function say(line: Line)
			local text = line.Text
			-- Which commands it is about can differ, and matters most here.
			local key = if line.Kind == "danger" and line.Names
				then `{text} {table.concat(line.Names, " ")} {line.More}`
				else text
			if where == place or not known[key] then
				known[key], known[text] = true, true
				line.Text = prefix .. text
				table.insert(lines, line)
			end
		end
		local before = Impact.Read(Layers.Build(file, document, where), world)
		local after = Impact.Read(Layers.Build(file, changed, where), world)
		for _, reason in Impact.Refuse(before, after) do
			if isOther or isWayBack then
				say({ Kind = "danger", Text = reason.Text })
			elseif not known[reason.Text] then
				known[reason.Text] = true
				table.insert(problems, reason)
			end
		end
		for _, line in Impact.Compare(before, after, world) do
			say(line)
		end

		-- What was asked for has to count. That something else gives way for it is only said.
		local unused, wasUnused = listUnused(after.Layered), listUnused(before.Layered)
		if state ~= "safe" then
			for _, wish in expanded.Wishes do
				local key = `{if wish.In == "all" then "all" else "place"} {wish.Path}`
				local entry = unused[key]
				if entry and not wish.Reset and (where == "") == (wish.In == "all") and not isOther then
					table.insert(problems, { Path = wish.Path, Text = entry.Text })
					unused[key] = nil
				end
			end
			for key, entry in unused do
				if not wasUnused[key] then
					say({
						Kind = "note",
						Text = `What is saved for "{getLabel(entry.Path)}" doesn't count any more. {entry.Text}`,
					})
				end
			end
		end

		if where == place then
			for _, person in Permissions.Preview(after.Roles :: { any }) do
				local isSelf = person.Player == player
				local isLoss = person.To.Level < person.From.Level
				table.insert(
					lines,
					{
						Kind = if isSelf and isLoss then "danger" elseif isLoss then "lose" else "gain",
						Role = person.To.Id,
						Text = `{if isSelf then "You go" else `{person.Player.Name} goes`} from {person.From.Name} to `
							.. `{person.To.Name}.`,
					} :: Line
				)
			end
		end
	end
	if left > 0 then
		table.insert(
			lines,
			{
				Kind = "danger",
				Text = `{left} more {if left == 1 then "place has" else "places have"} settings of their own. What this does `
					.. "there wasn't worked out.",
			} :: Line
		)
	end

	-- About single changes.
	local changes: { any } = {}
	local keeps: { [string]: { string } } = {}
	for _, wish in expanded.Wishes do
		local found = Schema.Find(wish.Path)
		local option = if found then found.Option else nil
		local note = if option
				and option.Caution
				and not wish.Reset
				and wish.V ~= nil
			then option.Caution(wish.V)
			else nil
		local list = if option
				and found
				and found.Field == "Members.Users"
				and wish.In == place
				and not wish.Reset
			then Layers.Get(Layers.Build(file, document, ""), wish.Path)
			else nil
		for _, userId in (list or {}) :: { number } do
			if not table.find(wish.V, userId) then
				note = "Everyone who is taken off here still has it in all other places."
				break
			end
		end
		local inFile = file.Values[wish.Path]
		if not note and option and found and found.Field == "Members.Users" and wish.V and inFile then
			for _, userId in inFile.V do
				if not table.find(wish.V, userId) then
					note = "Config.luau names someone who is taken off here. Remove them there as well, or they are back "
						.. "whenever saved settings can't be loaded."
					break
				end
			end
		end
		table.insert(changes, {
			Path = wish.Path,
			In = wish.In,
			Old = getBox(document, wish.In, wish.Path),
			New = if wish.Reset then nil else { V = wish.V },
			Why = wish.Why,
			Note = note,
			When = if option then option.When else nil,
		})

		if wish.In == "all" and not wish.Reset then
			for where in document.Places do
				if where ~= place and Document.GetLevel(changed, where)[wish.Path] then
					keeps[where] = keeps[where] or {}
					table.insert(keeps[where], wish.Path)
				end
			end
		end
	end
	table.sort(problems, function(a: Wishes.Problem, b: Wishes.Problem)
		return getLabel(a.Path or "") < getLabel(b.Path or "")
	end)

	local kept: { { Place: string, Paths: { string } } } = {}
	for where, paths in keeps do
		table.insert(kept, { Place = where, Paths = paths })
	end
	table.sort(kept, function(a: any, b: any)
		return a.Place < b.Place
	end)
	local needsConfirm = false
	for _, line in lines do
		needsConfirm = needsConfirm or line.Kind == "danger"
	end
	return {
		Stamp = Document.GetStamp(document),
		CanSave = #problems == 0 and #expanded.Conflicts == 0 and #expanded.Wishes > 0,
		Problems = problems,
		Conflicts = expanded.Conflicts,
		Lines = lines,
		Changes = changes,
		Keeps = kept,
		NeedsConfirm = needsConfirm,
	},
		expanded.Wishes
end

return evaluate
