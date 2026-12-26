--!strict
--[[
	The anti-cheat for staff: whether everything is fine at the top, then who stands out and what each check does.

	The overview, a person or a check is shown beside the list, or in its place where there is only one column.
	Everything comes from Stores/AntiCheat.luau and changes while it is looked at. Whatever is done here is a command.
]]

local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local CheckDetails = require("@self/CheckDetails")
local Checks = require("@self/Checks")
local Context = require("@Client/Apps/Panel/Context")
local Header = require("@Client/Apps/Panel/Header")
local Headline = require("@self/Headline")
local Overview = require("@self/Overview")
local People = require("@self/People")
local PersonDetails = require("@self/PersonDetails")
local Scope = require("@Client/Core/Scope")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Summary = require("@self/Summary")
local Swap = require("@Client/Components/Swap")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")

local TABS = { { Id = "people", Label = "Players" }, { Id = "checks", Label = "Checks" } }
local LIST_WIDTH = 340
local GAP = 8
--- How much taller the headline is than a button, for its second line.
local SUMMARY = 24
--- Space for the title of the page when the tabs are beside it.
local TITLE = 124

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local following = scope:Child()
	scope:Add(context.Open:observe(function(isOpen)
		following:Clear()
		if isOpen then
			following:Add(AntiCheat.Follow("Overview"))
			following:Add(AntiCheat.Follow("People"))
		end
	end))

	--- What is beside the list. The key has to be a plain value, so that asking for the same again changes nothing.
	local key = State.computed(scope, { AntiCheat.Shown, context.Narrow }, function(shown, isNarrow): string?
		if shown then
			return `{shown.Kind} {shown.Id or ""}`
		end
		return if isNarrow then nil else "overview "
	end)
	local list = Split(scope, context, {
		Key = key,
		Build = function(own, name: string, content)
			local kind, id = string.match(name, "^(%a+) (.*)$")
			if kind == "person" then
				PersonDetails(own, context, tonumber(id) :: number, content)
			elseif kind == "check" then
				CheckDetails(own, context, id :: string, content)
			else
				Overview(own, context, content)
			end
		end,
		Placeholder = { Icon = "Shield", Title = "Select a player or a check" },
		Direction = function(from: string, to: string)
			-- The overview is above everything in the list.
			return if to == "overview " then -1 elseif from == "overview " then 1 else 0
		end,
		OnBack = function()
			AntiCheat.Show(nil)
		end,
		ListWidth = LIST_WIDTH,
		Parent = parent,
	})
	Header(scope, context, { Title = "Anti-cheat", UnderClose = context.Narrow, Props = { Parent = list } })

	-- Below one another: the headline, the tabs, and the list with its search field. On a low screen the tabs are in the
	-- header, and the headline is beside the search field.
	local isTyping = State.computed(scope, { context.Top }, function(height)
		return height == 0
	end)
	local headline = Headline.new(scope)
	--- Goes to whoever needs a look, and from one of them to the next.
	local function openFirst()
		local current = headline:get()
		local waiting = if current then current.Waiting else {}
		if #waiting == 0 then
			AntiCheat.Show({ Kind = "overview" })
			return
		end
		local shown = AntiCheat.Shown:get()
		local index = if shown and shown.Kind == "person" then table.find(waiting, shown.Id) else nil
		State.batch(function()
			AntiCheat.Tab:set("people")
			AntiCheat.Show({ Kind = "person", Id = waiting[(index or 0) % #waiting + 1] })
		end)
	end
	Summary.Create(scope, {
		Headline = headline,
		Selected = State.computed(scope, { key }, function(current)
			return current == "overview "
		end),
		OnActivated = openFirst,
		OnOverview = function()
			AntiCheat.Show({ Kind = "overview" })
		end,
		Props = {
			Position = State.computed(scope, { context.Top }, function(top)
				return UDim2.fromOffset(12, top)
			end),
			Size = State.computed(scope, { context.Low, Theme.Control }, function(isLow, control)
				return if isLow
					then UDim2.new(0.5, -16, 0, control)
					else UDim2.new(1, -24, 0, control + SUMMARY)
			end),
			-- A keyboard leaves no room for it on a low screen.
			Visible = State.computed(scope, { isTyping }, function(is)
				return not is
			end),
			ZIndex = 2,
			Parent = list,
		},
	})
	Tabs(scope, {
		Items = TABS,
		Selected = AntiCheat.Tab,
		OnSelected = function(id)
			AntiCheat.Tab:set(id)
		end,
		Stretch = true,
		Props = {
			Position = State.computed(
				scope,
				{ context.Low, context.Top, Theme.Control },
				function(isLow, top, control)
					return if isLow
						then UDim2.fromOffset(TITLE, (top - control) / 2)
						else UDim2.fromOffset(12, top + control + SUMMARY + GAP)
				end
			),
			Size = State.computed(scope, { context.Low, Theme.Control }, function(isLow, control)
				-- The close button of the window is at the right.
				return UDim2.new(1, if isLow then -TITLE - control - 20 else -24, 0, control)
			end),
			Visible = State.computed(scope, { isTyping }, function(is)
				return not is
			end),
			ZIndex = 2,
			Parent = list,
		},
	})
	--- What is above the lists.
	local above = State.computed(
		scope,
		{ context.Low, context.Top, Theme.Control },
		function(isLow, top, control)
			return if isLow then top else top + 2 * control + SUMMARY + 2 * GAP
		end
	)
	--- The same as the window's, for lists that start further down.
	local inner = table.clone(context)
	inner.Top = State.value(0)

	Swap(scope, {
		Key = AntiCheat.Tab,
		Axis = "X",
		Direction = function(_, to)
			return if to == "checks" then 1 else -1
		end,
		Build = function(own, tab, content)
			if tab == "checks" then
				Checks.Create(own, inner, content)
			else
				People(own, inner, content)
			end
		end,
		Props = {
			Position = State.computed(scope, { above }, function(height)
				return UDim2.fromOffset(0, height)
			end),
			Size = State.computed(scope, { above }, function(height)
				return UDim2.new(1, 0, 1, -height)
			end),
			Parent = list,
		},
	})
end
