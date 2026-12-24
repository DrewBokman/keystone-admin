--!strict
--[[
	What the anti-cheat tells staff, and where they are on its page. Only for those with the permission: everyone
	else has none of the queries in their catalog, so nothing is ever asked for or kept here.

		local stop = AntiCheat.Follow("People")     -- loads it, and keeps it up to date until stop is called
		AntiCheat.People.Data:observe(function(people) ... end)
		AntiCheat.Open(156)                         -- the page, with that person on it

	The server sends a view again as a whole whenever it changed. The shapes are in Shared/AntiCheatTypes.luau.
]]

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local Panel = require(script.Parent.Panel)
local Query = require(script.Parent.Query)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)
local Views = require(Client.Parent.Shared.AntiCheatTypes)
local Windows = require(script.Parent.Windows)

export type View = "Overview" | "People" | "Details"

--- What is shown beside the list: the overview, or somebody or a check by their ID.
export type Shown = { Kind: "overview" | "person" | "check", Id: any? }

--- The names of the queries.
local QUERIES: { [string]: string } = { Overview = "acoverview", People = "acpeople", Details = "acperson" }
--- Going through a list quickly only asks about the one it ends on.
local PAUSE = 0.25

local AntiCheat = {}

AntiCheat.Overview = Query.new(QUERIES.Overview)
AntiCheat.People = Query.new(QUERIES.People)
AntiCheat.Details = Query.new(QUERIES.Details)

--- "people" or "checks".
AntiCheat.Tab = State.value("people")
--- What is typed in the search field of each.
AntiCheat.Search = { people = State.value(""), checks = State.value("") }
--- Nil for nothing in particular, which is the overview where there is room for it.
AntiCheat.Shown = State.value(nil :: Shown?)
--- Whether the list of players is on the screen, with a headline for whoever needs a look.
AntiCheat.IsListing = State.value(false)
--- Whether those with few points or none are listed too. That is everything there is while checks learn.
AntiCheat.Everyone = State.value(false)

--- Counts what follows each view. Only the latest one may end it.
local followers: { [string]: number } = { Overview = 0, People = 0, Details = 0 }
local following: { [string]: boolean } = {}
--- Who Details were last asked about, and when.
local asked: number? = nil
local askedAt = 0

--- Whether this player may see any of it.
function AntiCheat.IsAllowed(): boolean
	return Session.Catalog:get().Queries[QUERIES.Overview] == true
end

local function getParams(view: View): Query.Params
	return if view == "People"
		then { Everyone = AntiCheat.Everyone:get() }
		elseif view == "Details" then { UserId = asked }
		else {}
end

--- Whether what is known about somebody is on the screen right now, so that nobody has to be told about them.
function AntiCheat.IsShowing(userId: number): boolean
	return following.Details == true and asked == userId and Panel.Page:get() == "anticheat"
end

--- Loads a view and keeps it up to date until the returned function is called. UserId is who Details are about.
--- There is one of each: following somebody else takes the place of the one before.
function AntiCheat.Follow(view: View, userId: number?): () -> ()
	followers[view] += 1
	local own = followers[view]
	following[view] = true
	if view == "People" then
		AntiCheat.IsListing:set(true)
	end
	local query = (AntiCheat :: any)[view] :: Query.Query
	local now = os.clock()
	local isHasty = view == "Details" and now - askedAt < PAUSE
	if view == "Details" then
		if userId ~= asked then
			query.Clear()
		end
		asked, askedAt = userId, now
	end
	if isHasty then
		query.LoadSoon(getParams(view))
	else
		query.Load(getParams(view))
	end
	return function()
		if own ~= followers[view] or not following[view] then
			return
		end
		following[view] = nil
		if view == "People" then
			AntiCheat.IsListing:set(false)
		end
		-- Another page often follows the same thing right away.
		task.delay(PAUSE, function()
			if own == followers[view] and AntiCheat.IsAllowed() then
				local params = getParams(view)
				params.Follow = false
				Net.Query(QUERIES[view], params)
			end
		end)
	end
end

--- Lists those with few points or none as well, or leaves them out.
function AntiCheat.SetEveryone(everyone: boolean)
	AntiCheat.Everyone:set(everyone)
	if following.People then
		AntiCheat.People.Load(getParams("People"))
	end
end

--- Has the overview come right away if it is followed. By itself it comes only every few seconds, which is too late for
--- somebody who just changed something on it.
function AntiCheat.Refresh()
	if following.Overview then
		AntiCheat.Overview.Load(getParams("Overview"))
	end
end

--- Takes in the "anticheat" message.
function AntiCheat.Receive(update: Views.Update)
	if not AntiCheat.IsAllowed() then
		return
	end
	State.batch(function()
		for view in QUERIES do
			local data = (update :: any)[view]
			-- The last ones about somebody else may still be on their way.
			local isOther = view == "Details" and data ~= nil and data.UserId ~= asked
			if data and following[view] and not isOther then
				(AntiCheat :: any)[view].Data:set(data)
			end
		end
	end)
end

--- Opens the page with somebody on it.
function AntiCheat.Open(userId: number, from: Vector2?)
	State.batch(function()
		Panel.Go("anticheat")
		AntiCheat.Tab:set("people")
		AntiCheat.Shown:set({ Kind = "person", Id = userId })
		if not Windows.PanelOpen:get() then
			Windows.OpenPanel(nil, from)
		end
	end)
end

--- Shows something beside the list, or the list again.
function AntiCheat.Show(shown: Shown?)
	State.batch(function()
		Panel.Form:set(nil)
		AntiCheat.Shown:set(shown)
	end)
end

-- Losing the permission takes away what was seen with it.
Session.Catalog:onChange(function()
	if not AntiCheat.IsAllowed() then
		State.batch(function()
			for view in QUERIES do
				following[view] = nil
				(AntiCheat :: any)[view].Clear()
			end
			AntiCheat.Shown:set(nil)
		end)
	end
end)

return AntiCheat
