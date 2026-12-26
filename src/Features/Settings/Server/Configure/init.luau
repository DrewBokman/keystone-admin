--!strict
--[[
	The server's side of the Settings page: requests of the kind "settings", for whoever Server/Creators.luau allows.
	For everyone else this kind of request is as unknown as one that was made up.

		read     everything the page shows
		review   what a change would do, without doing it
		save     does it, if nothing has been saved since the review that somebody saw
		names    names of people, groups, game passes and places
		find     one of them, or a sound or mesh, by what somebody typed
		discord  what is known about posting to Discord, and with Test = true, tries it

	A review and a save run the same function over the same document, so what is written is what was reviewed. Nothing
	from a client is trusted: each request is checked for its shape and size here, and each value by the rules in
	Settings/Schema.luau.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Alerts = require("@Features/Discord/Server/Alerts")
local Calibration = require("@Features/AntiCheat/Server/AntiCheat/Calibration")
local Creators = require("@Server/Creators")
local Document = require("@Server/Settings/Document")
local Filter = require("@Server/Filter")
local Layers = require("@Server/Settings/Layers")
local Log = require("@Server/Log")
local Lookup = require("@self/Lookup")
local Names = require("@Server/Names")
local Network = require("@Server/Network")
local Saved = require("@Server/Saved")
local Schema = require("@Server/Settings/Schema")
local Settings = require("@Server/Settings")
local SettingsTypes = require("@Shared/SettingsTypes")
local Snapshot = require("@self/Snapshot")
local Wishes = require("@Server/Settings/Wishes")
local evaluate = require("@self/Review")

type Request = SettingsTypes.Request
type Review = SettingsTypes.Review

local MAX_CHANGES = 500
local MAX_REQUEST = 100000
local MAX_PATH = 200
local MAX_PLACES = 100
--- People whose names are looked up for one review.
local MAX_NAMES = 200
--- Settings that a message to Discord names.
local MAX_LABELS = 8

local MALFORMED = "This request can't be understood."
local TOO_LARGE = "This is too much for one change. Save some of it first."
local LOADING_TOAST = "Saved settings couldn't be loaded, so Config.luau counts for now. People you removed in the game "
	.. "may have their roles back."
local BUSY = "Your last change is still being saved."
local USED = "This was saved already, and something else after it. Have another look."
local MEANWHILE = "Something else was saved meanwhile. Have another look."

local Configure = {}

local place = tostring(game.PlaceId)
--- People who have the page, or had it open.
local readers: { [Player]: boolean } = {}
--- People of whom something is being saved.
local saving: { [Player]: boolean } = {}
local hasFailed = false
--- People who were told that Config.luau counts for now.
local warned: { [Player]: boolean } = {}

----------------------------------------------------------------------------------- reading

local function isNumber(value: any): boolean
	return type(value) == "number" and value == value
end

--- Reads a request to change something. Returns nil and a sentence when it isn't one.
local function readRequest(params: any): (Request?, string?)
	if type(params) ~= "table" or type(params.Changes) ~= "table" then
		return nil, MALFORMED
	elseif params.To ~= "place" and params.To ~= "all" then
		return nil, MALFORMED
	end
	if #params.Changes > MAX_CHANGES then
		return nil, TOO_LARGE
	end
	local ok, text = pcall(HttpService.JSONEncode, HttpService, params)
	if not ok then
		return nil, MALFORMED
	elseif #text > MAX_REQUEST then
		return nil, TOO_LARGE
	end

	local changes: { SettingsTypes.Change } = {}
	for index = 1, #params.Changes do
		local change = params.Changes[index]
		if type(change) ~= "table" or type(change.Path) ~= "string" or #change.Path > MAX_PATH then
			return nil, MALFORMED
		elseif change.In ~= nil and (type(change.In) ~= "string" or #change.In > MAX_PATH) then
			return nil, MALFORMED
		elseif change.Reset ~= nil and type(change.Reset) ~= "boolean" then
			return nil, MALFORMED
		end
		local seen = change.Seen
		if type(seen) ~= "table" or not isNumber(seen.All) or not isNumber(seen.Place) then
			return nil, MALFORMED
		end
		table.insert(changes, {
			Path = change.Path,
			In = change.In,
			Reset = change.Reset,
			Value = change.Value,
			Seen = { All = seen.All, Place = seen.Place },
		})
	end

	local others: { string } = {}
	if params.Others ~= nil then
		if type(params.Others) ~= "table" or #params.Others > MAX_PLACES then
			return nil, MALFORMED
		end
		for index = 1, #params.Others do
			if type(params.Others[index]) ~= "string" then
				return nil, MALFORMED
			end
			table.insert(others, params.Others[index])
		end
	end
	return { Changes = changes, To = params.To, Others = others }, nil
end

--- User IDs that a value has, if it is one about people.
local function getUserIds(option: Schema.Option, value: any): { number }
	local of = option.Rule.Of
	return if of and of.Kind == "user" and type(value) == "table" then value else {}
end

--- Names of everyone and of the places that a request is about, for the review. Yields.
local function getNames(request: Request): evaluate.Names
	local ids: { number } = {}
	local function collect(path: string, value: any)
		local found = Schema.Find(path)
		for _, id in if found then getUserIds(found.Option, value) else {} do
			if isNumber(id) and #ids < MAX_NAMES then
				table.insert(ids, id)
			end
		end
	end
	for _, change in request.Changes do
		-- Those who are taken off a list as well.
		collect(change.Path, Layers.Get(Settings.GetLayered(), change.Path))
		collect(change.Path, change.Value)
	end
	local places: { string } = {}
	for _, change in request.Changes do
		if change.In and change.In ~= "all" and change.In ~= place and not table.find(places, change.In) then
			table.insert(places, change.In)
		end
	end
	if request.To == "all" then
		for where in Saved.GetDocument().Places do
			if where ~= place and not table.find(places, where) then
				table.insert(places, where)
			end
		end
	end
	return { Users = Names.Of(ids), Places = Lookup.GetPlaceNames(places) }
end

------------------------------------------------------------------------------------ saving

--- Texts that others will read and that weren't there before, by what they are for.
local function getNewTexts(wishes: { Wishes.Wish }): { { Text: string, Label: string } }
	local texts: { { Text: string, Label: string } } = {}
	local layered = Settings.GetLayered()
	for _, wish in wishes do
		local found = Schema.Find(wish.Path)
		if wish.Reset or not found or not found.Option.IsPublic then
			continue
		end
		local current = Layers.Get(layered, wish.Path)
		for _, text in if type(wish.V) == "table" then wish.V else { wish.V } do
			local isKnown = text == current or (type(current) == "table" and table.find(current, text) ~= nil)
			if not isKnown and string.find(text, "%S") then
				table.insert(texts, { Text = text, Label = found.Option.Label })
			end
		end
	end
	return texts
end

--- Asks the text filter about what others will read. Returns a sentence when something isn't allowed, and whether
--- this took the person's one text a minute. Yields.
local function checkTexts(player: Player, wishes: { Wishes.Wish }): (string?, boolean)
	local texts = getNewTexts(wishes)
	if #texts == 0 then
		return nil, false
	end
	local refused = "The text filter of Roblox doesn't allow this in "
	if not Creators.IsNamed(player) then
		for _, entry in texts do
			local filtered, problem = Filter.ForBroadcast(player, entry.Text)
			if filtered ~= entry.Text then
				return problem or `{refused}"{entry.Label}": {entry.Text}`, false
			end
		end
		return nil, false
	end
	-- People who aren't the creator write for others like everyone else.
	local lines: { string } = {}
	for index, entry in texts do
		lines[index] = entry.Text
	end
	local joined = table.concat(lines, "\n")
	local filtered, problem = Filter.Submit(player, joined)
	if not filtered then
		return problem, false
	elseif filtered ~= joined then
		Filter.TakeBack(player)
		return `{refused}"{texts[1].Label}"{if #texts > 1 then " or another text" else ""}.`, false
	end
	return nil, true
end

--- Notes in the command log that somebody changed settings, without the values: more people read logs than may see
--- those. Discord gets the same with the names of the settings, also when this is what turned that off.
local function note(player: Player, wishes: { Wishes.Wish }, wasPosted: boolean)
	local labels: { string } = {}
	local groups: { string } = {}
	local levels: { [string]: boolean } = {}
	for _, wish in wishes do
		local found = Schema.Find(wish.Path)
		local id = if found then found.Option.Group elseif Schema.FindExists(wish.Path) then "roles" else nil
		for _, group in Schema.Groups do
			if group.Id == id and not table.find(groups, group.Label) then
				table.insert(groups, group.Label)
			end
		end
		local label = if found then found.Option.Label elseif id then "A role" else nil
		if label and not table.find(labels, label) then
			table.insert(labels, label)
		end
		levels[if wish.In == "all" or wish.In == place then wish.In else "others"] = true
	end
	table.sort(groups)
	local where = if levels.all
		then "for all places"
		elseif levels[place] then "for this place"
		else "for another place"
	local count = if #wishes == 1 then "a setting" else `{#wishes} settings`
	local about = if #groups > 0 then ` ({table.concat(groups, ", ")})` else ""
	Log.Add("commands", player, `Changed {count} {where}{about}`, true)
	local more = #labels - MAX_LABELS
	Alerts.Post("Settings", {
		By = player,
		Fields = {
			{ Name = "Changed", Value = `{count} {where}` },
			{
				Name = "Which",
				Value = table.concat(labels, ", ", 1, math.min(#labels, MAX_LABELS))
					.. (if more > 0 then ` and {more} more` else ""),
			},
		},
	}, wasPosted)
end

--- What has to happen in this server once something is saved, besides that it counts. Yields.
local function follow(player: Player, wishes: { Wishes.Wish }, wasPosted: boolean)
	note(player, wishes, wasPosted)
	local checks: { string } = {}
	local target: string? = nil
	for index, wish in wishes do
		local check = string.match(wish.Path, "^AntiCheat%.Checks%.([%w_]+)$")
		if check and (wish.In == "all" or wish.In == place) and Calibration.GetOwnMode(check) then
			table.insert(checks, check)
		end
		target = if index == 1 or target == wish.In then wish.In else "all"
	end
	task.spawn(Saved.Tell, if target ~= "all" then target else nil)
	if #checks > 0 then
		-- The latest decision counts, and that isn't the one of ;acmode any more.
		Calibration.ForgetModes(checks)
	end
end

--- What somebody gets who has to look at a change again.
local function sendBack(review: Review, params: any): any
	local isOld = review.Stamp ~= params.Stamp
	return {
		Saved = false,
		Message = if isOld then MEANWHILE else nil,
		Review = review,
		Snapshot = if isOld then Snapshot.Build(params.Outline) else nil,
	}
end

local function save(player: Player, params: any): any
	local request, malformed = readRequest(params)
	if not request then
		return { Saved = false, Message = malformed }
	end
	local id = params.Id
	if
		type(id) ~= "string"
		or #id < 8
		or #id > 40
		or string.find(id, "[^%w%-]")
		or type(params.Stamp) ~= "string"
	then
		return { Saved = false, Message = MALFORMED }
	end
	if Document.Has(Saved.GetDocument(), id) then
		if Document.IsSame(Saved.GetDocument(), id, params.Stamp, player.UserId) then
			return { Saved = true, Snapshot = Snapshot.Build(params.Outline) }
		end
		return { Saved = false, Message = USED, Snapshot = Snapshot.Build(params.Outline) }
	end
	local isAllowed, reason = Creators.Check(player)
	local _, obstacle = Saved.GetObstacle()
	if not isAllowed or obstacle then
		return { Saved = false, Message = reason or obstacle }
	end

	local names = getNames(request)
	local first, wanted = evaluate(player, Saved.GetDocument(), request, names)
	-- Only what was checked here may be written. The stamp says below that it is still the same.
	if
		first.Stamp ~= params.Stamp
		or not first.CanSave
		or (first.NeedsConfirm and params.Confirmed ~= true)
	then
		return sendBack(first, params)
	end
	local unfit, tookMinute = checkTexts(player, wanted)
	if unfit then
		return { Saved = false, Message = unfit }
	end

	local review: Review? = nil
	local written: { Wishes.Wish }? = nil
	local isRefused = false
	local wasPosted = Alerts.IsOn("Settings")
	local isSaved, problem = Saved.Change(id, function(document)
		written, isRefused = nil, Creators.Get(player) ~= "yes"
		if isRefused then
			return false
		end
		local latest, wishes = evaluate(player, document, request, names)
		review = latest
		if latest.Stamp ~= params.Stamp or not latest.CanSave then
			return false
		elseif latest.NeedsConfirm and params.Confirmed ~= true then
			return false
		end
		written = wishes
		Document.Apply(
			document,
			wishes :: { Document.Wish },
			{ Id = id, By = player.UserId, At = os.time(), Creator = Snapshot.GetCreator() }
		)
		return true
	end)

	if not isSaved then
		if tookMinute then
			Filter.TakeBack(player)
		end
		if problem then
			return { Saved = false, Message = problem }
		elseif isRefused or not review then
			return { Saved = false, Message = "You can't change these settings any more." }
		end
		return sendBack(review, params)
	end
	if written then
		follow(player, written, wasPosted)
	elseif not Document.IsSame(Saved.GetDocument(), id, params.Stamp, player.UserId) then
		return { Saved = false, Message = USED, Snapshot = Snapshot.Build(params.Outline) }
	end
	return { Saved = true, Snapshot = Snapshot.Build(params.Outline) }
end

---------------------------------------------------------------------------------- requests

local function onRequest(player: Player, payload: any): any
	local action = if type(payload) == "table" then payload.Action else nil
	local params: any = if type(payload) == "table" and type(payload.Params) == "table"
		then payload.Params
		else {}
	local data: any, problem: string? = nil, nil
	if action == "read" then
		local isFirst = next(readers) == nil
		readers[player] = true
		Saved.SetFollowed(true)
		if isFirst then
			-- Until now this server only had to hear of changes for its own place.
			Saved.Refresh()
		end
		data = Snapshot.Build(params.Outline)
	elseif action == "review" then
		local request, malformed = readRequest(params)
		problem = malformed
		if request then
			local people = getNames(request)
			data = evaluate(player, Saved.GetDocument(), request, people)
		end
	elseif action == "save" then
		if saving[player] then
			-- With each of them waiting for the data store, one person could keep everyone else from it.
			data = { Saved = false, IsBusy = true, Message = BUSY }
		else
			saving[player] = true
			local ok, result = pcall(save, player, params)
			saving[player] = nil
			if not ok then
				error(result, 0)
			end
			data = result
		end
	elseif action == "names" then
		data = Lookup.Names(params)
	elseif action == "find" then
		data = Lookup.Find(params)
	elseif action == "discord" then
		data = if params.Test == true then Alerts.Test(player) else Alerts.GetStatus()
	else
		problem = MALFORMED
	end
	-- All of these take a moment, in which it can have changed who may see the answer.
	if Creators.Get(player) ~= "yes" then
		return { Ok = false, Message = "Unknown request." }
	elseif data == nil then
		return { Ok = false, Message = problem or MALFORMED }
	end
	return { Ok = true, Data = data }
end

--- Tells everyone who has the page that something else is saved now.
local function tellReaders()
	local stamp = Document.GetStamp(Saved.GetDocument())
	for player in readers do
		if Creators.Get(player) == "yes" then
			Network.Push(player, "settings", { Stamp = stamp })
		end
	end
end

--- Asks the text filter again about texts that were saved earlier, as what it lets through changes. In the name of
--- whoever is here first. Yields.
local function checkSavedTexts()
	local reader = Players:GetPlayers()[1]
	if not reader then
		return
	end
	local texts: { string } = {}
	for path, value in Settings.GetLayered().Values do
		local found = Schema.Find(path)
		if not found or not found.Option.IsPublic then
			continue
		end
		for _, cell in { value.All or false, value.Place or false } :: { any } do
			if cell and not cell.Unused then
				for _, text in if type(cell.V) == "table" then cell.V else { cell.V } do
					if string.find(text, "%S") then
						table.insert(texts, text)
					end
				end
			end
		end
	end
	if #texts == 0 then
		return
	end
	local refused: { string } = {}
	for text, shown in Filter.Saved(reader, texts) do
		if shown ~= text then
			table.insert(refused, text)
		end
	end
	if #refused > 0 then
		Saved.Block(refused)
	end
end

local function warnAbout(player: Player)
	if hasFailed and not warned[player] and not Saved.IsLoaded() and Creators.Get(player) == "yes" then
		warned[player] = true
		Network.Toast(player, LOADING_TOAST, "warning")
	end
end

--- Starts answering. Call before Network.Start and after Creators.Start.
function Configure.Start()
	Network.Handle("settings", onRequest, function(player)
		return Creators.Get(player) == "yes"
	end)
	Saved.Changed:Connect(tellReaders)
	Saved.Changed:Connect(checkSavedTexts)
	Saved.Failed:Connect(function()
		hasFailed = true
		for _, player in Players:GetPlayers() do
			warnAbout(player)
		end
	end)
	Creators.Changed:Connect(warnAbout)
	Players.PlayerAdded:Connect(checkSavedTexts)
	Players.PlayerRemoving:Connect(function(player)
		readers[player], warned[player] = nil, nil
		Saved.SetFollowed(next(readers) ~= nil)
	end)
end

return Configure
