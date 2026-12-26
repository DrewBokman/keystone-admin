--!strict
--[[
	Where the player is in the panel, what they selected and typed there, and the data of its
	pages. It is all kept for the session, so the panel opens where it was left and survives a
	change of theme.

		Panel.Go("bans")
		Panel.ShowPerson(156)      -- in this server or not
]]

local Client = script.Parent.Parent
local Automation = require(script.Parent.Automation)
local Code = require(script.Parent.Code)
local Query = require(script.Parent.Query)
local State = require(Client.Core.State)
local Windows = require(script.Parent.Windows)

--- The form of a command that is being filled in.
export type Form = {
	--- Where it is open: a name that the page made up.
	Place: string,
	--- What was entered, by position of the argument.
	Values: { [number]: string },
}

local Panel = {}

--- "players", "anticheat", "reports", "commands", "code", "automation", "bans", "logs", "staff", "roles" or "settings", or
--- "more" for the list of those without a tab on a phone. Empty until the first visit.
Panel.Page = State.value("")
--- How far the player dragged the window from the middle.
Panel.Moved = State.value(Vector2.zero)
--- The size they gave it, or nil for the usual one.
Panel.Size = State.value(nil :: Vector2?)

--- What is typed in the search field of each page.
Panel.Search = {
	players = State.value(""),
	commands = State.value(""),
	reports = State.value(""),
	--- Among saved scripts and runs.
	code = State.value(""),
	bans = State.value(""),
	logs = State.value(""),
	--- Among the actions of one player.
	actions = State.value(""),
}

--- User ID of the person that is shown.
Panel.Person = State.value(nil :: number?)
--- Whether several people are being picked, and which.
Panel.Picking = State.value(false)
Panel.Picked = State.value({} :: { [number]: boolean })
--- With one column: whether the actions for them are shown instead of the list.
Panel.Reviewing = State.value(false)

--- Name of the command that is shown.
Panel.Command = State.value(nil :: string?)
--- Categories that are closed on the commands page, and open among the actions of a player.
Panel.ClosedCategories = State.value({} :: { [string]: boolean })
Panel.OpenCategories = State.value({} :: { [string]: boolean })

--- User ID of the ban that is shown.
Panel.Ban = State.value(nil :: number?)
Panel.LogKind = State.value("commands")
--- The log entry that is shown, as the server sent it.
Panel.LogEntry = State.value(nil :: any?)
--- ID of the role that is shown.
Panel.Role = State.value(nil :: string?)
--- Who of those with the role is opened, by a key the page made up.
Panel.RoleHolder = State.value(nil :: string?)

--- The open form, or nil. There is one at a time.
Panel.Form = State.value(nil :: Form?)

-- Described above each Queries.Define in Server/Commands.
Panel.Profile = Query.new("profile")
Panel.Bans = Query.new("bans")
Panel.Logs = Query.new("logs")
Panel.Roles = Query.new("roles")

function Panel.Go(page: string)
	State.batch(function()
		Panel.Page:set(page)
		Panel.Form:set(nil)
	end)
end

--- Selects someone on the players page, by user ID.
function Panel.ShowPerson(userId: number?)
	State.batch(function()
		Panel.Picking:set(false)
		if userId ~= Panel.Person:get() then
			Panel.Person:set(userId)
			Panel.Search.actions:set("")
			Panel.Form:set(nil)
		end
	end)
end

--- Adds a key to a set in a state, or takes it out.
function Panel.Toggle(set: State.State<{ [any]: boolean }>, key: any)
	local copy = table.clone(set:get())
	copy[key] = if copy[key] then nil else true
	set:set(copy)
end

--- Opens a form, or closes it if it is the one that is open.
function Panel.ToggleForm(place: string)
	local form = Panel.Form:get()
	Panel.Form:set(if form and form.Place == place then nil else { Place = place, Values = {} })
end

-- Commands such as ;logs open the panel at a certain place.
Windows.PanelRequest:onChange(function(request)
	local page = request.Page
	if not page then
		return
	end
	State.batch(function()
		Panel.Go(page)
		if page == "logs" and request.Tab then
			Panel.LogKind:set(request.Tab)
			Panel.LogEntry:set(nil)
		elseif page == "code" and request.Tab then
			Code.Tab:set(request.Tab)
			Code.Shown:set(nil)
		elseif page == "automation" and request.Tab then
			Automation.Tab:set(request.Tab :: any)
		end
		local search = Panel.Search[page]
		if search then
			search:set(request.Search or "")
		end
	end)
end)

return Panel
