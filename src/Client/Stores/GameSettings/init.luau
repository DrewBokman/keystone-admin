--!strict
--[[
	The settings of the experience, for whoever may change them, and what they changed but didn't save yet.

		GameSettings.Load()
		GameSettings.Set("Limits.MaxChain", 5)      -- a draft, until Save
		GameSettings.PutBack("Interface.Accent")    -- drafts removing what is saved there
		GameSettings.OpenReview()                   -- asks the server what saving would do
		GameSettings.Save()

	Values.luau works out what each setting is with the drafts. The server decides about everything: this only shows
	what it says and sends what somebody did. Drafts stay when the panel closes or the theme changes, and are lost
	when the player leaves.
]]

local HttpService = game:GetService("HttpService")

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local OptionRules = require(Client.Parent.Shared.OptionRules)
local Questions = require(script.Parent.Questions)
local Session = require(script.Parent.Session)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local State = require(Client.Core.State)
local Values = require(script.Values)

type Change = SettingsTypes.Change
type Drafts = { [string]: Change }
type Outline = SettingsTypes.Outline
type Review = SettingsTypes.Review
type Snapshot = SettingsTypes.Snapshot
type Where = SettingsTypes.Where

--- What became of the last save, for the bar.
export type Progress = {
	Kind: "idle" | "saving" | "saved" | "failed",
	--- For "saving": it takes longer than it should.
	IsSlow: boolean?,
	--- For "failed": why.
	Text: string?,
	--- For "saved": where, unless that isn't the same for all of it, and the Id of the change.
	To: ("place" | "all")?,
	Id: string?,
}

export type Found = {
	Id: number?,
	Name: string?,
	Ranks: { { Rank: number, Name: string } }?,
	Problem: string?,
}

--- Seconds until a review is asked for again after something in it changed.
local REVIEW_PAUSE = 0.25
--- Seconds that what was saved stays in the bar.
local SAVED_SECONDS = 8
--- Seconds to collect IDs before their names are asked for.
local NAMES_PAUSE = 0.05
--- Most IDs of each kind that the server takes at once.
local NAMES_AT_ONCE: { [string]: number } = { Users = 200, Groups = 50, Passes = 20, Places = 50 }
--- From this many changes on, discarding them asks first.
local ASK_FROM = 3
--- Seconds after which a save is said to take long, and between looking whether it got through after that.
local SLOW_SECONDS = 15
--- Seconds after which nobody has to wait for a save any more.
local GIVE_UP_SECONDS = 90
--- Seconds until a save is sent again that the server is still busy with.
local BUSY_PAUSE = 3

local NO_ANSWER = "The server hasn't answered for long, so nobody knows whether this was saved. Trying again can't save "
	.. "it twice."

local IDLE: Progress = { Kind = "idle" }

local GameSettings = {}

--- What the server said last, or nil before that.
GameSettings.Snapshot = State.value(nil :: Snapshot?)
GameSettings.Loading = State.value(false)
--- Why it couldn't be read, or nil.
GameSettings.Problem = State.value(nil :: string?)

GameSettings.Drafts = State.value({} :: Drafts)
--- Everything the page goes by, or nil before the first snapshot.
GameSettings.View = State.value(nil :: Values.View?)
--- What is wrong with the drafts, by path.
GameSettings.Wrong = State.value({} :: { [string]: string })

--- Where changes are saved, and which other places give up their own values for it.
GameSettings.To = State.value("place" :: "place" | "all")
GameSettings.Others = State.value({} :: { [Where]: boolean })

--- What saving would do, or nil before the first answer.
GameSettings.Review = State.value(nil :: Review?)
GameSettings.Reviewing = State.value(false)
GameSettings.ReviewProblem = State.value(nil :: string?)
GameSettings.Progress = State.value(IDLE)

--- What is open: "own" for the player's own choices, the Id of a group, "roles/<id>", "commands/<name>", "history",
--- "export" or "review". Nil is the list.
GameSettings.Page = State.value(nil :: string?)
GameSettings.Search = State.value("")
--- The path of a setting that a search led to. A new table each time.
GameSettings.Shown = State.value(nil :: { Path: string }?)

--- Names by kind ("Users", "Groups", "Passes", "Places") and ID as text. False when nobody knows it.
GameSettings.Names = State.value({ Users = {}, Groups = {}, Passes = {}, Places = {} } :: {
	[string]: { [string]: any },
})

--- The entries of the settings, from the last snapshot that had them.
local outline: Outline? = nil
local options: { [string]: SettingsTypes.Option } = {}
--- Where the review was opened from.
local before: string? = nil
--- Counts reviews and reads, to tell the latest one apart.
local latestReview, latestRead = 0, 0
--- The Id of a save that nobody knows the outcome of. It is used again, so that nothing is saved twice.
local pending: { Id: string, Request: string }? = nil
--- Goes up when the store is cleared, so that late answers are ignored.
local life = 0

---------------------------------------------------------------------------------- what there is

--- Works out the view again after the snapshot or the drafts changed.
local function update()
	local snapshot, known = GameSettings.Snapshot:get(), outline
	if not snapshot or not known then
		GameSettings.View:set(nil)
		GameSettings.Wrong:set({})
		return
	end
	local view: Values.View =
		{ Snapshot = snapshot, Outline = known, Options = options, Drafts = GameSettings.Drafts:get() }
	State.batch(function()
		GameSettings.View:set(view)
		GameSettings.Wrong:set(Values.FindProblems(view))
	end)
end

--- How a draft would leave the setting the way it is anyway.
local function isIdle(view: Values.View, draft: Change): boolean
	if draft.In then
		if not draft.Reset then
			return false
		elseif string.match(draft.Path, "^Roles%.[%w_]+%.Exists$") then
			local seen = Values.SeenOf(view, draft.Path)
			return (if draft.In == "all" then seen.All else seen.Place) == 0
		end
		local value = Values.GetValue(view, draft.Path)
		if draft.In ~= "all" and draft.In ~= view.Snapshot.Place.Id then
			return view.Snapshot.Others[draft.In] == nil
		end
		return (if draft.In == "all" then value.All else value.Place) == nil
	end
	if string.match(draft.Path, "^Roles%.[%w_]+%.Exists$") then
		return false
	end
	local value = Values.GetValue(view, draft.Path)
	local seen = Values.SeenOf(view, draft.Path)
	-- Somebody else saved the same, so there is nothing left to do.
	local isElsewhere = seen.All ~= draft.Seen.All or seen.Place ~= draft.Seen.Place
	return isElsewhere
		and not value.Instead
		and OptionRules.Same(Values.Read(view, draft.Path).Now, draft.Value)
end

--- Takes over what the server said. Drafts stay, except for those that are the case by now.
local function take(snapshot: Snapshot)
	if snapshot.Outline then
		outline = snapshot.Outline
		options = {}
		for _, option in snapshot.Outline.Options do
			options[option.Path] = option
		end
	end
	State.batch(function()
		GameSettings.Snapshot:set(snapshot)
		update()
		local view = GameSettings.View:get()
		if view then
			local kept: Drafts = {}
			local hasChanged = false
			for key, draft in GameSettings.Drafts:get() do
				if isIdle(view, draft) then
					hasChanged = true
				else
					kept[key] = draft
				end
			end
			if hasChanged then
				GameSettings.Drafts:set(kept)
				update()
			end
		end
	end)
end

--- Asks the server for everything. Returns whether it answered. Yields.
local function read(): boolean
	latestRead += 1
	local own, since = latestRead, life
	GameSettings.Loading:set(true)
	local ok, answer = Net.Settings("read", { Outline = if outline then outline.Id else nil })
	if own ~= latestRead or since ~= life then
		return ok
	end
	State.batch(function()
		GameSettings.Loading:set(false)
		GameSettings.Problem:set(if ok then nil else answer)
		if ok then
			take(answer)
		end
	end)
	return ok
end

--- Reads the settings, again if they were read before.
function GameSettings.Load()
	task.spawn(read)
end

--- Forgets everything, for when the player may not see it any more.
function GameSettings.Clear()
	life += 1
	outline, options, before, pending = nil, {}, nil, nil
	State.batch(function()
		GameSettings.Snapshot:set(nil)
		GameSettings.Loading:set(false)
		GameSettings.Problem:set(nil)
		GameSettings.Drafts:set({})
		GameSettings.Others:set({})
		GameSettings.Review:set(nil)
		GameSettings.Reviewing:set(false)
		GameSettings.ReviewProblem:set(nil)
		GameSettings.Progress:set(IDLE)
		GameSettings.Page:set(nil)
		GameSettings.Search:set("")
		GameSettings.Names:set({ Users = {}, Groups = {}, Passes = {}, Places = {} })
		update()
	end)
end

--- Whether values can be changed at the moment. During a safe start they can only be put back.
function GameSettings.CanChange(view: Values.View): boolean
	return view.Snapshot.State == "ready" and GameSettings.Progress:get().Kind ~= "saving"
end

--- Whether what is saved can be put back at the moment.
function GameSettings.CanPutBack(view: Values.View): boolean
	local state = view.Snapshot.State
	return (state == "ready" or state == "safe") and GameSettings.Progress:get().Kind ~= "saving"
end

--- How many settings the drafts are about, altogether and by group.
function GameSettings.Count(view: Values.View): (number, { [string]: number })
	local paths: { [string]: boolean } = {}
	local count = 0
	local groups: { [string]: number } = {}
	for _, draft in view.Drafts do
		-- What a new or deleted role is like belongs to the change that it is.
		local id, field = string.match(draft.Path, "^Roles%.([%w_]+)%.(.+)$")
		local exists = if id then view.Drafts[`Roles.{id}.Exists`] else nil
		if paths[draft.Path] or (exists and field ~= "Exists") then
			continue
		end
		paths[draft.Path] = true
		count += 1
		local group = Values.GroupOf(view, draft.Path)
		groups[group] = (groups[group] or 0) + 1
	end
	return count, groups
end

------------------------------------------------------------------------------------ changing

local ask: () -> ()

--- Changes the drafts with a function that gets a copy of them. Does nothing while they can't change.
local function edit(change: (drafts: Drafts, view: Values.View) -> (), isNew: boolean?)
	local view = GameSettings.View:get()
	if not view or GameSettings.Progress:get().Kind == "saving" then
		return
	elseif isNew and not GameSettings.CanChange(view) then
		return
	end
	local drafts = table.clone(view.Drafts)
	change(drafts, view)
	State.batch(function()
		GameSettings.Drafts:set(drafts)
		if GameSettings.Progress:get().Kind ~= "idle" then
			GameSettings.Progress:set(IDLE)
		end
		update()
	end)
	if GameSettings.Page:get() == "review" then
		if next(drafts) == nil then
			GameSettings.CloseReview()
		else
			ask()
		end
	end
end

--- Takes everything out of the drafts that is about a setting.
local function clear(drafts: Drafts, path: string)
	for key, draft in drafts do
		if draft.Path == path then
			drafts[key] = nil
		end
	end
end

local function set(drafts: Drafts, view: Values.View, path: string, value: any)
	local first = drafts[path]
	clear(drafts, path)
	local isExists = string.match(path, "^Roles%.[%w_]+%.Exists$") ~= nil
	if isExists or not OptionRules.Same(Values.Read(view, path).Now, value) then
		drafts[path] =
			{ Path = path, Value = value, Seen = if first then first.Seen else Values.SeenOf(view, path) }
	end
end

--- Changes a setting. The value it has already takes the change away.
function GameSettings.Set(path: string, value: any)
	edit(function(drafts, view)
		set(drafts, view, path, value)
	end, true)
end

--- Several at once, by path.
function GameSettings.SetAll(values: { [string]: any })
	edit(function(drafts, view)
		for path, value in values do
			set(drafts, view, path, value)
		end
	end, true)
end

--- Drafts saving for all places what this place has now, and chooses that.
function GameSettings.UseInAll(path: string)
	edit(function(drafts, view)
		clear(drafts, path)
		drafts[path] = { Path = path, Value = Values.Read(view, path).Now, Seen = Values.SeenOf(view, path) }
		GameSettings.To:set("all")
	end, true)
end

--- Removes what is saved for a setting at one level, so that the next lower one counts.
function GameSettings.PutBack(path: string, where: Where)
	GameSettings.PutBackAll({ { Path = path, In = where } })
end

function GameSettings.PutBackAll(list: { { Path: string, In: Where } })
	edit(function(drafts, view)
		for _, entry in list do
			drafts[entry.Path] = nil
			drafts[Values.KeyOf(entry.Path, entry.In)] = {
				Path = entry.Path,
				In = entry.In,
				Reset = true,
				Value = nil,
				Seen = Values.SeenOf(view, entry.Path),
			}
		end
	end)
end

--- Makes everything that a saved change did the way it was before. Leaves out what is too long to be known.
function GameSettings.Revert(past: SettingsTypes.Past)
	edit(function(drafts, view)
		for _, item in past.Items do
			local isHere = item.In == "all" or item.In == view.Snapshot.Place.Id
			if item.IsLong or not isHere then
				continue
			end
			drafts[item.Path] = nil
			local old = item.Old
			local draft: Change = {
				Path = item.Path,
				In = item.In,
				Reset = if old then nil else true,
				Value = if old then old.V else nil,
				Seen = Values.SeenOf(view, item.Path),
			}
			drafts[Values.KeyOf(item.Path, item.In)] = draft
		end
	end)
end

--- Takes back the changes of a setting that aren't saved.
function GameSettings.Undo(path: string)
	edit(function(drafts)
		clear(drafts, path)
	end)
end

--- Goes on with a change although somebody else saved something for the same setting since it was begun.
function GameSettings.KeepMine(path: string)
	edit(function(drafts, view)
		local seen = Values.SeenOf(view, path)
		-- The review can know more than what was read last.
		local review = GameSettings.Review:get()
		for _, conflict in if review then review.Conflicts else {} do
			if conflict.Path == path then
				local number = if conflict.Cell then conflict.Cell.R else 0
				if conflict.In == "all" then
					seen = { All = number, Place = seen.Place }
				else
					seen = { All = seen.All, Place = number }
				end
			end
		end
		for key, draft in drafts do
			if draft.Path == path then
				local kept = table.clone(draft)
				kept.Seen = seen
				drafts[key] = kept
			end
		end
	end)
end

--- Adds a role with the values of its fields.
function GameSettings.AddRole(id: string, fields: { [string]: any })
	edit(function(drafts, view)
		set(drafts, view, `Roles.{id}.Exists`, true)
		for field, value in fields do
			set(drafts, view, `Roles.{id}.{field}`, value)
		end
	end, true)
end

--- Deletes a role. One that was never saved is just forgotten.
function GameSettings.DeleteRole(id: string)
	edit(function(drafts, view)
		for key, draft in drafts do
			if string.match(draft.Path, "^Roles%.([%w_]+)%.") == id then
				drafts[key] = nil
			end
		end
		local role = Values.FindRole(view, id)
		if role and not role.Gone then
			set(drafts, view, `Roles.{id}.Exists`, false)
		end
	end, true)
end

--- Undoes that a role is deleted, whether that is saved or not.
function GameSettings.RestoreRole(id: string)
	local view = GameSettings.View:get()
	local role = if view then Values.FindRole(view, id) else nil
	local path = `Roles.{id}.Exists`
	if view and view.Drafts[path] then
		GameSettings.Undo(path)
	elseif view and role and role.Gone then
		GameSettings.PutBack(path, if role.Gone == "place" then view.Snapshot.Place.Id else "all")
	end
end

--- Forgets all changes. Asks first when there are more than a few. Yields.
function GameSettings.Discard(from: Vector2?)
	local view = GameSettings.View:get()
	if not view then
		return
	end
	local count = GameSettings.Count(view)
	if count >= ASK_FROM then
		local agreed = Questions.Ask({
			Title = `Discard {count} changes?`,
			Text = "They haven't been saved. You would have to make them again.",
			ConfirmLabel = "Discard",
			Danger = true,
			From = from,
		})
		if not agreed then
			return
		end
	end
	edit(function(drafts)
		table.clear(drafts)
	end)
end

------------------------------------------------------------------------------- review and save

--- What the drafts are as a request. Fields that another draft makes pointless are left out by the server.
local function getRequest(): SettingsTypes.Request
	local changes: { Change } = {}
	for _, draft in GameSettings.Drafts:get() do
		table.insert(changes, draft)
	end
	table.sort(changes, function(a: Change, b: Change)
		return Values.KeyOf(a.Path, a.In) < Values.KeyOf(b.Path, b.In)
	end)
	local others: { Where } = {}
	if GameSettings.To:get() == "all" then
		for where in GameSettings.Others:get() do
			table.insert(others, where)
		end
		table.sort(others)
	end
	return { Changes = changes, To = GameSettings.To:get(), Others = others }
end

--- Asks what saving would do. The last answer stays until the new one is there.
function ask()
	latestReview += 1
	local own, since = latestReview, life
	GameSettings.Reviewing:set(true)
	local pause = if GameSettings.Review:get() then REVIEW_PAUSE else 0
	task.delay(pause, function()
		if own ~= latestReview or since ~= life then
			return
		end
		local ok, answer = Net.Settings("review", getRequest() :: any)
		if own ~= latestReview or since ~= life then
			return
		end
		State.batch(function()
			GameSettings.Reviewing:set(false)
			GameSettings.ReviewProblem:set(if ok then nil else answer)
			if ok then
				GameSettings.Review:set(answer)
			end
		end)
	end)
end

--- Asks again for the review that is open, for example after it failed.
function GameSettings.AskAgain()
	ask()
end

--- Opens the page with what saving would do.
function GameSettings.OpenReview()
	local view = GameSettings.View:get()
	if not view or next(view.Drafts) == nil then
		return
	end
	if GameSettings.Page:get() ~= "review" then
		before = GameSettings.Page:get()
	end
	State.batch(function()
		GameSettings.Review:set(nil)
		GameSettings.ReviewProblem:set(nil)
		GameSettings.Progress:set(IDLE)
		GameSettings.Page:set("review")
	end)
	ask()
end

--- Goes back to where the review was opened.
function GameSettings.CloseReview()
	if GameSettings.Page:get() == "review" then
		latestReview += 1
		State.batch(function()
			GameSettings.Reviewing:set(false)
			GameSettings.Page:set(before)
		end)
	end
end

--- Chooses where the changes are saved.
function GameSettings.SaveFor(to: "place" | "all")
	if GameSettings.To:get() ~= to and GameSettings.Progress:get().Kind ~= "saving" then
		State.batch(function()
			GameSettings.To:set(to)
			GameSettings.Progress:set(IDLE)
		end)
		ask()
	end
end

--- Whether another place gives up its own values, so that what is saved for all places counts there.
function GameSettings.ToggleOther(where: Where)
	local others = table.clone(GameSettings.Others:get())
	others[where] = if others[where] then nil else true
	GameSettings.Others:set(others)
	ask()
end

--- Whether a change was saved, by what the server has now.
local function isInPast(id: string): boolean
	local snapshot = GameSettings.Snapshot:get()
	for _, past in if snapshot then snapshot.Past else {} do
		if past.Id == id then
			return true
		end
	end
	return false
end

local function finish(id: string, request: SettingsTypes.Request, snapshot: Snapshot?)
	pending = nil
	local isFree, isFixed = false, false
	for _, change in request.Changes do
		isFree = isFree or change.In == nil
		isFixed = isFixed or change.In ~= nil
	end
	local progress: Progress = {
		Kind = "saved",
		Id = id,
		To = if isFree and not isFixed then request.To else nil,
	}
	latestReview += 1
	State.batch(function()
		GameSettings.Drafts:set({})
		GameSettings.Others:set({})
		GameSettings.Reviewing:set(false)
		GameSettings.Progress:set(progress)
		if snapshot then
			take(snapshot)
		else
			update()
		end
		if GameSettings.Page:get() == "review" then
			GameSettings.Page:set(before)
		end
	end)
	task.delay(SAVED_SECONDS, function()
		if GameSettings.Progress:get() == progress then
			GameSettings.Progress:set(IDLE)
		end
	end)
end

--- Sends a save until the server says what became of it, and looks for it in what is saved if that takes long. Returns
--- whether there was an answer, and the answer, a reason, or nothing when it is known to be saved. Yields.
local function send(id: string, params: { [string]: any }): (boolean, any)
	local since = life
	local started = os.clock()
	local result: { Ok: boolean, Answer: any }? = nil
	local function call()
		task.spawn(function()
			local ok, answer = Net.Settings("save", params)
			if ok and answer.IsBusy and os.clock() - started < GIVE_UP_SECONDS then
				task.wait(BUSY_PAUSE)
				if not result and since == life then
					call()
				end
				return
			end
			result = result or { Ok = ok, Answer = answer }
		end)
	end
	call()
	local looks = 0
	while not result and since == life do
		local waited = os.clock() - started
		if waited >= GIVE_UP_SECONDS then
			result = { Ok = false, Answer = NO_ANSWER }
		elseif waited >= SLOW_SECONDS * (looks + 1) then
			looks += 1
			if looks == 1 then
				GameSettings.Progress:set({ Kind = "saving", IsSlow = true })
			end
			task.spawn(function()
				read()
				if not result and since == life and isInPast(id) then
					result = { Ok = true, Answer = nil }
				end
			end)
		end
		if not result then
			task.wait()
		end
	end
	local final = result :: { Ok: boolean, Answer: any }?
	return if final then final.Ok else false, if final then final.Answer else nil
end

--- Saves what the open review shows. Asks first when it has something dangerous. Yields.
function GameSettings.Save(from: Vector2?)
	local review = GameSettings.Review:get()
	if
		GameSettings.Page:get() ~= "review"
		or not review
		or not review.CanSave
		or GameSettings.Reviewing:get()
		or GameSettings.Progress:get().Kind == "saving"
	then
		return
	end
	if review.NeedsConfirm then
		local texts: { string } = {}
		for _, line in review.Lines do
			if line.Kind == "danger" then
				table.insert(texts, line.Text)
			end
		end
		local agreed = Questions.Ask({
			Title = "Save this anyway?",
			Text = table.concat(texts, " "),
			ConfirmLabel = "Save anyway",
			Danger = true,
			From = from,
		})
		if not agreed or GameSettings.Review:get() ~= review or GameSettings.Page:get() ~= "review" then
			return
		end
	end

	local request = getRequest()
	-- The same changes keep their Id, so that trying again can't save them twice.
	local key = HttpService:JSONEncode(request)
	local id = if pending and pending.Request == key then pending.Id else HttpService:GenerateGUID(false)
	pending = { Id = id, Request = key }
	local since = life
	GameSettings.Progress:set({ Kind = "saving" })
	local ok, answer = send(id, {
		Id = id,
		Stamp = review.Stamp,
		Confirmed = review.NeedsConfirm,
		Changes = request.Changes,
		To = request.To,
		Others = request.Others,
		Outline = if outline then outline.Id else nil,
	})
	if since ~= life then
		return
	end
	if not ok then
		-- It may have been saved although the answer got lost.
		local isRead = read()
		if since ~= life then
			return
		elseif isRead and isInPast(id) then
			finish(id, request, nil)
			return
		end
		GameSettings.Progress:set({ Kind = "failed", Text = answer })
		return
	end
	if answer == nil or answer.Saved then
		finish(id, request, if answer then answer.Snapshot else nil)
		return
	end
	State.batch(function()
		if answer.Snapshot then
			take(answer.Snapshot)
		end
		if answer.Review then
			GameSettings.Review:set(answer.Review)
			pending = nil
		end
		GameSettings.Progress:set({
			Kind = "failed",
			Text = answer.Message or "Have a look at what is in the way.",
		})
	end)
end

--- Fills in the opposite of what was just saved, for the review to show.
function GameSettings.UndoSaved()
	local id = GameSettings.Progress:get().Id
	local view = GameSettings.View:get()
	for _, past in if view then view.Snapshot.Past else {} do
		if past.Id == id then
			GameSettings.Revert(past)
			GameSettings.OpenReview()
			return
		end
	end
end

------------------------------------------------------------------------------- names

local wanted: { [string]: { [string]: number } } = { Users = {}, Groups = {}, Passes = {}, Places = {} }
local isAsking = false

local function askNames()
	isAsking = true
	local since = life
	task.delay(NAMES_PAUSE, function()
		local params: { [string]: { number } } = {}
		local count = 0
		for kind, ids in wanted do
			params[kind] = {}
			for key, id in ids do
				if #params[kind] >= NAMES_AT_ONCE[kind] then
					break
				end
				table.insert(params[kind], id)
				ids[key] = nil
				count += 1
			end
		end
		if count == 0 then
			isAsking = false
			return
		end
		local ok, answer = Net.Settings("names", params :: any)
		if since == life then
			local names = table.clone(GameSettings.Names:get())
			for kind, ids in params do
				names[kind] = table.clone(names[kind])
				for _, id in ids do
					local key = tostring(id)
					names[kind][key] = if ok then answer[kind][key] or false else false
				end
			end
			GameSettings.Names:set(names)
		end
		askNames()
	end)
end

--- Makes sure that names of these IDs come, if they aren't there yet. Kind is a key of Names.
function GameSettings.Want(kind: string, ids: { number })
	local known = GameSettings.Names:get()[kind]
	local isNew = false
	for _, id in ids do
		local key = tostring(id)
		if known[key] == nil and not wanted[kind][key] then
			wanted[kind][key] = id
			isNew = true
		end
	end
	if isNew and not isAsking then
		askNames()
	end
end

--- The name of something, or nil while or when it isn't known.
function GameSettings.NameOf(kind: string, id: number | string): string?
	local entry = GameSettings.Names:get()[kind][tostring(id)]
	if not entry then
		return nil
	end
	return if type(entry) == "table" then entry.Name else entry
end

--- Remembers a name that came with something else.
local function remember(kind: string, id: number, entry: any)
	local names = table.clone(GameSettings.Names:get())
	names[kind] = table.clone(names[kind])
	names[kind][tostring(id)] = entry
	GameSettings.Names:set(names)
end

--- Finds a "user", "group", "pass", "sound" or "mesh" by what somebody typed. Yields.
function GameSettings.Find(kind: string, text: string): Found
	local ok, answer = Net.Settings("find", { Kind = kind, Text = text })
	if not ok then
		return { Problem = answer }
	end
	if answer.Id then
		if kind == "user" then
			remember("Users", answer.Id, { Name = answer.Name, DisplayName = answer.Name })
		elseif kind == "group" then
			remember("Groups", answer.Id, { Name = answer.Name, Ranks = answer.Ranks })
		elseif kind == "pass" then
			remember("Passes", answer.Id, answer.Name)
		end
	end
	return answer
end

--- Another server, or somebody else here, saved something.
function GameSettings.Receive(payload: { Stamp: string })
	local snapshot = GameSettings.Snapshot:get()
	if not snapshot or GameSettings.Progress:get().Kind == "saving" then
		return
	elseif snapshot.Stamp == payload.Stamp and snapshot.State == "ready" then
		return
	end
	task.spawn(function()
		if read() and GameSettings.Page:get() == "review" then
			ask()
		end
	end)
end

--- Opens a page and lights up a setting on it.
function GameSettings.Show(page: string, path: string?)
	State.batch(function()
		GameSettings.Page:set(page)
		GameSettings.Shown:set(if path then { Path = path } else nil)
	end)
end

Session.Catalog:onChange(function(catalog)
	if not catalog.CanConfigure and GameSettings.Snapshot:get() then
		GameSettings.Clear()
	end
end)

return GameSettings
