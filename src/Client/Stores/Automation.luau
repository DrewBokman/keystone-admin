--!strict
--[[
	The Automation page: which tab and entry is open, and what is being written there. Kept for the session, so nothing
	is lost when the panel closes.

		Automation.New("commands")              -- an empty draft
		Automation.Open("events", entry, from)  -- one that is saved
		Automation.Save("events", from)

	A draft is what the fields of the page hold. Saving it sends a command, and the server decides.
]]

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local Parser = require(Client.Parent.Shared.Parser)
local Query = require(script.Parent.Query)
local Questions = require(script.Parent.Questions)
local Runner = require(script.Parent.Runner)
local Scope = require(Client.Core.Scope)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)
local Steps = require(Client.Parent.Shared.Automation.Steps)
local Toasts = require(script.Parent.Toasts)
local When = require(Client.Parent.Shared.Automation.When)

--- What drafts are about.
export type Kind = "commands" | "events"
export type Tab = "shortcuts" | Kind

--- A custom command, as the query "customcommands" gives it.
export type Command = {
	Name: string,
	Description: string,
	Steps: { string },
	ByName: string,
	At: number,
	Revision: number,
	Off: string?,
	Asks: string?,
}

--- An event, as the query "events" gives it.
export type Event = {
	Id: string,
	Name: string,
	When: string,
	Steps: { string },
	Unasked: boolean,
	IsPaused: boolean,
	PausedHere: string?,
	Next: number?,
	Last: { At: number, Ok: boolean, Text: string }?,
	IsRunning: boolean,
	ByName: string,
	At: number,
	Revision: number,
	Asks: string?,
}

--- One step while it is written. The number tells it apart from the others, wherever it moves.
export type Step = { Id: number, Text: string }

--- What the fields about the time hold. Time and Days are on the player's own clock.
export type Timing = { Kind: When.Kind, Every: any, After: any, Time: string, Days: { boolean } }

--- What the server said about a draft. Without a step it is about the whole.
export type Failure = { Step: number?, Text: string }

export type Draft = {
	Kind: Kind,
	--- What the command or event is called by the commands that change it, or nil when it is new.
	Id: string?,
	Revision: number,
	Name: State.State<string>,
	Description: State.State<string>,
	Steps: State.State<{ Step }>,
	Timing: State.State<Timing>,
	Unasked: State.State<boolean>,
	--- The step that was added last, to go on writing there.
	Newest: State.State<number?>,
	Failure: State.State<Failure?>,
	--- What it was when it was opened or saved.
	Original: State.State<string>,
}

--- What is open on the tab with shortcuts. Index is the place of a pin.
export type Shortcut = { Kind: "pin" | "key", Index: number?, Key: string? }

local Automation = {}

Automation.Tab = State.value("shortcuts" :: Tab)
Automation.Commands = Query.new("customcommands")
Automation.Events = Query.new("events")
Automation.Drafts = {
	commands = State.value(nil :: Draft?),
	events = State.value(nil :: Draft?),
}
Automation.Shortcut = State.value(nil :: Shortcut?)

local QUERIES: { [Tab]: string } = { shortcuts = "shortcuts", commands = "customcommands", events = "events" }
local ORDER: { Tab } = { "shortcuts", "commands", "events" }
--- What the lists in the answers are called.
local LISTS = { commands = "Commands", events = "Events" }
--- Said for a command without a description.
local NOTHING = "-"

local lastStep = 0

--- The tabs that the player has any use for.
Automation.Tabs = State.computed(Scope.new(), { Session.Catalog }, function(catalog): { Tab }
	local tabs: { Tab } = {}
	for _, tab in ORDER do
		if catalog.Queries[QUERIES[tab]] then
			table.insert(tabs, tab)
		end
	end
	return tabs
end)

--- Minutes that the player's clock is ahead of UTC at the moment.
function Automation.GetOffset(): number
	local now = os.time()
	local here, utc = os.date("*t", now), os.date("!*t", now)
	here.isdst, utc.isdst = false, false
	return math.round((os.time(here :: any) - os.time(utc :: any)) / 60)
end

function Automation.GetQuery(kind: Kind): Query.Query
	return if kind == "commands" then Automation.Commands else Automation.Events
end

local function getDraft(kind: Kind): State.State<Draft?>
	return if kind == "commands" then Automation.Drafts.commands else Automation.Drafts.events
end

--- One more step with some text.
local function newStep(text: string): Step
	lastStep += 1
	return { Id = lastStep, Text = text }
end

--- The texts of steps, without empty ones.
local function getTexts(steps: { Step }): { string }
	local texts: { string } = {}
	for _, step in steps do
		local text = string.match(step.Text, "^%s*(.-)%s*$") :: string
		if text ~= "" then
			table.insert(texts, text)
		end
	end
	return texts
end

--- What the fields say, as Shared/Automation/When writes it, or nil and what is wrong.
function Automation.WriteWhen(timing: Timing): (string?, string?)
	if timing.Kind ~= "at" then
		local amount = if timing.Kind == "every" then timing.Every else timing.After
		local when, problem = When.Parse(`{timing.Kind} {amount}`)
		return if when then When.Format(when) else nil, if when then nil else problem
	end
	local names: { string } = {}
	for index, name in When.DAYS do
		if timing.Days[index] then
			table.insert(names, name)
		end
	end
	if #names == 0 then
		return nil, "Choose at least one day."
	end
	local when, problem = When.Parse(`at {timing.Time} {table.concat(names, ",")}`)
	if not when then
		return nil, problem
	end
	return When.Format(When.Shift(when, -Automation.GetOffset())), nil
end

--- What a saved text means on the player's own clock.
function Automation.ReadWhen(text: string): When.When?
	local when = When.Parse(text)
	return if when then When.Shift(when, Automation.GetOffset()) else nil
end

local function readTiming(text: string?): Timing
	local timing: Timing =
		{ Kind = "every", Every = 60, After = 10, Time = "18:00", Days = table.create(7, true) }
	local when = if text then Automation.ReadWhen(text) else nil
	if when then
		timing.Kind = when.Kind
		if when.Kind == "every" then
			timing.Every = when.Minutes
		elseif when.Kind == "after" then
			timing.After = when.Minutes
		else
			timing.Time, timing.Days = When.FormatTime(when.Time :: number), when.Days :: { boolean }
		end
	end
	return timing
end

--- Everything in a draft that can change, as one text.
local function write(draft: Draft): string
	local timing = draft.Timing:get()
	local days: { string } = {}
	for index = 1, 7 do
		days[index] = tostring(timing.Days[index])
	end
	return table.concat({
		draft.Name:get(),
		draft.Description:get(),
		Steps.Join(getTexts(draft.Steps:get())),
		`{timing.Kind} {timing.Every} {timing.After} {timing.Time} {table.concat(days, " ")}`,
		tostring(draft.Unasked:get()),
	}, "\n")
end

--- Whether a draft has something that isn't saved.
function Automation.IsDirty(draft: Draft): boolean
	return write(draft) ~= draft.Original:get()
end

--- Texts of the steps of a draft, without empty ones.
function Automation.GetSteps(draft: Draft): { string }
	return getTexts(draft.Steps:get())
end

local function makeDraft(kind: Kind, entry: any?, isCopy: boolean?): Draft
	local steps: { Step } = {}
	for _, text in if entry then entry.Steps else {} do
		table.insert(steps, newStep(text))
	end
	if #steps == 0 then
		table.insert(steps, newStep(""))
	end
	local isNew = entry == nil or isCopy == true
	local name = if entry then entry.Name else ""
	if isCopy then
		name = if kind == "commands" then `{name}2` else `{name} 2`
	end
	local draft: Draft = {
		Kind = kind,
		Id = if isNew then nil elseif kind == "commands" then entry.Name else entry.Id,
		Revision = if isNew then 0 else entry.Revision,
		Name = State.value(name),
		Description = State.value(if entry then entry.Description or "" else ""),
		Steps = State.value(steps),
		Timing = State.value(readTiming(if entry then entry.When else nil)),
		Unasked = State.value(entry ~= nil and entry.Unasked == true),
		Newest = State.value(nil :: number?),
		Failure = State.value(nil :: Failure?),
		Original = State.value(""),
	}
	draft.Original:set(if isCopy then "" else write(draft))
	for _, state in { draft.Name, draft.Description, draft.Steps, draft.Timing, draft.Unasked } :: { any } do
		state:onChange(function()
			draft.Failure:set(nil)
		end)
	end
	return draft
end

--- Asks whether an open draft may go, if it isn't saved. Yields.
local function mayReplace(kind: Kind, from: Vector2?): boolean
	local draft = getDraft(kind):get()
	if not draft or not Automation.IsDirty(draft) then
		return true
	end
	local name = draft.Id and draft.Name:get()
	return Questions.Ask({
		Title = "Discard your changes?",
		Text = if name
			then `The changes to {name} haven't been saved.`
			else "What you wrote hasn't been saved.",
		ConfirmLabel = "Discard",
		Danger = true,
		From = from,
	})
end

--- Opens what is saved. Yields.
function Automation.Open(kind: Kind, entry: Command | Event, from: Vector2?)
	local draft = getDraft(kind):get()
	local id = if kind == "commands" then entry.Name else (entry :: Event).Id
	if not (draft and draft.Id == id) and mayReplace(kind, from) then
		getDraft(kind):set(makeDraft(kind, entry))
	end
end

--- Starts something new, or a copy. Yields.
function Automation.New(kind: Kind, from: Vector2?, copied: (Command | Event)?)
	if mayReplace(kind, from) then
		getDraft(kind):set(makeDraft(kind, copied, copied ~= nil))
	end
end

--- Closes what is open. Yields.
function Automation.Close(kind: Kind, from: Vector2?)
	if mayReplace(kind, from) then
		getDraft(kind):set(nil)
	end
end

--- Loads a list and waits for it. Yields.
function Automation.Reload(kind: Kind)
	local query = Automation.GetQuery(kind)
	local ok, answer = Net.Query(QUERIES[kind])
	if ok then
		query.Data:set(answer)
	end
end

--- What is saved with a name or number, as the list has it, or nil.
function Automation.Find(kind: Kind, id: string?): any?
	local data = Automation.GetQuery(kind).Data:get()
	for _, entry in if data and id then data[LISTS[kind]] else {} do
		if (if kind == "commands" then entry.Name else entry.Id) == id then
			return entry
		end
	end
	return nil
end

--- Takes over what others changed, unless somebody is writing. Then saving says that it was changed.
local function follow(kind: Kind)
	local draft = getDraft(kind):get()
	local data = Automation.GetQuery(kind).Data:get()
	if not draft or not draft.Id or not data or not data.IsLoaded or Automation.IsDirty(draft) then
		return
	end
	local entry = Automation.Find(kind, draft.Id)
	if not entry then
		getDraft(kind):set(nil)
	elseif entry.Revision ~= draft.Revision then
		getDraft(kind):set(makeDraft(kind, entry))
	end
end
for _, kind in { "commands", "events" } :: { Kind } do
	Automation.GetQuery(kind).Data:onChange(function()
		follow(kind)
	end)
end

--- Sends one of the commands of the page. They aren't kept among the lines that the command bar can bring back. Yields.
local function send(line: string): (boolean, string)
	local results = Net.Run(line)
	local last = results[#results]
	return last ~= nil and last.Ok, if last then last.Message or "" else ""
end

--- Sends a command of the page, shows its answer and loads the list again. Yields.
function Automation.Do(kind: Kind, line: string, from: Vector2?): boolean
	local ok, message = send(line)
	if message ~= "" then
		Toasts.Show({ Kind = if ok then "success" else "error", Text = message }, from)
	end
	Automation.Reload(kind)
	return ok
end

--- Saves the open draft. What the server doesn't like is said next to it. Returns whether it worked. Yields.
function Automation.Save(kind: Kind, from: Vector2?): boolean
	local draft = getDraft(kind):get()
	if not draft then
		return false
	end
	local name = string.match(draft.Name:get(), "^%s*(.-)%s*$") :: string
	if name == "" then
		draft.Failure:set({ Text = "Give it a name first." })
		return false
	end
	local steps = Steps.Join(getTexts(draft.Steps:get()))
	if steps == "" then
		draft.Failure:set({ Step = 1, Text = "Add at least one command." })
		return false
	end
	local line: string
	if kind == "commands" then
		local description = string.match(draft.Description:get(), "^%s*(.-)%s*$") :: string
		line = `savecommand {draft.Id or "new"} {draft.Revision} {Parser.Quote(name)} {Parser.Quote(
			if description == "" then NOTHING else description
		)} {steps}`
	else
		local when, problem = Automation.WriteWhen(draft.Timing:get())
		if not when then
			draft.Failure:set({ Text = problem or "" })
			return false
		end
		local unasked = if draft.Unasked:get() then "yes" else "no"
		line =
			`saveevent {draft.Id or "new"} {draft.Revision} {Parser.Quote(name)} "{when}" {unasked} {steps}`
	end
	local written = write(draft)
	local ok, message = send(line)
	if not ok then
		local position, text = string.match(message, "^Step (%d+): (.*)$")
		local failure: Failure =
			{ Step = tonumber(position), Text = if text then text :: string else message }
		-- Empty steps weren't sent, so the server counts without them.
		local left = failure.Step
		for index, step in if left then draft.Steps:get() else {} do
			if string.find(step.Text, "%S") then
				left = (left :: number) - 1
				if left == 0 then
					failure.Step = index
					break
				end
			end
		end
		draft.Failure:set(failure)
		return false
	end
	Toasts.Show({ Kind = "success", Text = message }, from)
	Automation.Reload(kind)
	if getDraft(kind):get() ~= draft then
		return true
	end
	for _, entry in (Automation.GetQuery(kind).Data:get() or {})[LISTS[kind]] or {} do
		if string.lower(entry.Name) ~= string.lower(name) then
			continue
		elseif draft.Id == (if kind == "commands" then entry.Name else entry.Id) then
			-- Somebody may have gone on writing meanwhile, which stays.
			draft.Revision = entry.Revision
			draft.Original:set(written)
		else
			getDraft(kind):set(makeDraft(kind, entry))
		end
		break
	end
	return true
end

--- Deletes what is saved, and offers to bring it back. Yields.
function Automation.Delete(kind: Kind, id: string, from: Vector2?)
	local ok, message = send(if kind == "commands" then `deletecommand {id}` else `deleteevent {id}`)
	Toasts.Show(
		{ Kind = if ok then "success" else "error", Text = message, Duration = if ok then 10 else nil },
		from,
		if ok
			then {
				Actions = {
					{
						Label = "Undo",
						OnActivated = function(at)
							Automation.Do(
								kind,
								if kind == "commands" then `restorecommand {id}` else `restoreevent {id}`,
								at
							)
						end,
					},
				},
			}
			else nil
	)
	local draft = getDraft(kind):get()
	if ok and draft and draft.Id == id then
		getDraft(kind):set(nil)
	end
	Automation.Reload(kind)
end

--- Runs the steps of a draft once without saving them, with examples for placeholders. Asks first when one of its
--- commands would. Yields.
function Automation.Test(draft: Draft, from: Vector2?)
	local line = `testcommand {Steps.Join(getTexts(draft.Steps:get()))}`
	if Runner.Ask(line, from) then
		Toasts.Report(Net.Run(line), from)
	end
end

--- Changes the steps of a draft. The transform gets a copy of the list.
local function change(draft: Draft, transform: (steps: { Step }) -> ())
	local steps = table.clone(draft.Steps:get())
	transform(steps)
	draft.Steps:set(steps)
end

local function indexOf(steps: { Step }, id: number): number
	for index, step in steps do
		if step.Id == id then
			return index
		end
	end
	return #steps + 1
end

function Automation.SetStep(draft: Draft, id: number, text: string)
	change(draft, function(steps)
		local index = indexOf(steps, id)
		if steps[index] then
			steps[index] = { Id = id, Text = text }
		end
	end)
end

--- Adds a step after another, or at the end.
function Automation.AddStep(draft: Draft, text: string, after: number?)
	local step = newStep(text)
	State.batch(function()
		change(draft, function(steps)
			table.insert(
				steps,
				if after then math.min(indexOf(steps, after), #steps) + 1 else #steps + 1,
				step
			)
		end)
		draft.Newest:set(step.Id)
	end)
end

function Automation.RemoveStep(draft: Draft, id: number)
	change(draft, function(steps)
		table.remove(steps, indexOf(steps, id))
	end)
end

--- Moves a step up (-1) or down (1).
function Automation.MoveStep(draft: Draft, id: number, by: number)
	change(draft, function(steps)
		local index = indexOf(steps, id)
		local step = table.remove(steps, index)
		if step then
			table.insert(steps, math.clamp(index + by, 1, #steps + 1), step)
		end
	end)
end

return Automation
