--!strict
--- Everyone who is banned, and lifting bans.

local Actions = require("@Client/Apps/Panel/Actions")
local Avatar = require("@Client/Components/Avatar")
local Button = require("@Client/Components/Button")
local Context = require("@Client/Apps/Panel/Context")
local Header = require("@Client/Apps/Panel/Header")
local IconButton = require("@Client/Components/IconButton")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local ListSearch = require("@Client/Apps/Panel/ListSearch")
local Measure = require("@Client/Core/Measure")
local New = require("@Client/Core/New")
local NotesSection = require("@Features/Notes/Client/Panel/NotesSection")
local Pages = require("@Client/Apps/Panel/Pages")
local Panel = require("@Client/Stores/Panel")
local Parts = require("@Client/Apps/Panel/Parts")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Theme = require("@Client/Theme")
local VirtualList = require("@Client/Components/VirtualList")
local Windows = require("@Client/Stores/Windows")
local Words = require("@Client/Apps/Panel/Words")

--- As the "bans" query gives them.
type Ban = {
	UserId: number,
	Name: string,
	Reason: string?,
	By: number,
	ByName: string,
	At: number,
	Expires: number?,
}

local function idOf(ban: Ban): number
	return ban.UserId
end

local function reasonOf(ban: Ban): string
	return if ban.Reason and ban.Reason ~= "" then ban.Reason else "No reason given"
end

local function details(
	scope: Scope.Scope,
	context: Context.Context,
	ban: Ban,
	parent: Frame,
	reload: () -> ()
)
	Header(scope, context, {
		Title = ban.Name,
		Subtitle = State.computed(scope, { context.Now }, function(now)
			return Words.ending(ban.Expires, now)
		end),
		Lead = Avatar(scope, { UserId = ban.UserId, Name = ban.Name, Side = 40 }),
		OnBack = function()
			Panel.Ban:set(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)
	local main = Parts.Section(scope, column, 1, "Reason")
	Parts.CopyBox(scope, main, 1, reasonOf(ban), "Regular")

	local buttons: Frame = New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, { Shape.row(scope, 2, { Wraps = true }) })
	New(scope, "Frame", {
		Name = "ButtonRow",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = main,
	}, { Shape.padding(scope, 1, 0, 0), buttons })

	local unban = Session.FindCommand("unban")
	if unban then
		local busy = State.value(false)
		local button: TextButton
		button = Button(scope, {
			Label = State.computed(scope, { busy }, function(isBusy)
				return if isBusy then "Unbanning" else "Unban"
			end),
			Variant = "primary",
			Disabled = busy,
			OnActivated = function()
				busy:set(true)
				task.spawn(function()
					Runner.Run(Actions.Compose(unban, { tostring(ban.UserId) }), Measure.center(button))
					reload()
					if not scope:IsDestroyed() then
						busy:set(false)
					end
				end)
			end,
			Props = { Name = "Unban", LayoutOrder = 1, Parent = buttons },
		}) :: TextButton
	end
	if Pages.IsAllowed("players", Session.Catalog:get()) then
		Button(scope, {
			Label = "Show profile",
			OnActivated = function()
				State.batch(function()
					Panel.Go("players")
					Panel.ShowPerson(ban.UserId)
				end)
			end,
			Props = { LayoutOrder = 2, Parent = buttons },
		})
	end

	NotesSection(scope, context, ban.UserId, column, 2)

	local facts = Parts.Section(scope, column, 3, "About")
	Parts.Fact(scope, facts, 1, "Banned by", ban.ByName)
	Parts.Fact(scope, facts, 2, "Banned", Words.exact(ban.At))
	Parts.Fact(scope, facts, 3, "Ends", if ban.Expires then Words.exact(ban.Expires) else "Never")
	Parts.Fact(scope, facts, 4, "User ID", tostring(ban.UserId), { Copy = true })
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local query = Panel.Bans
	local search = Panel.Search.bans
	local bans = State.computed(scope, { query.Data }, function(data): { Ban }
		return if data then data.Bans else {}
	end)
	local function load(page: number)
		query.Load({ Search = search:get(), Page = page })
	end
	local function reload()
		local data = query.Data:get()
		load(if data then data.Page else 1)
	end
	scope:Add(context.Open:observe(function(isOpen)
		if isOpen then
			reload()
		end
	end))
	scope:Add(search:onChange(function(text)
		query.LoadSoon({ Search = text, Page = 1 })
	end))
	-- Whoever was unbanned, or isn't on this page of the list, is no longer shown.
	scope:Add(bans:onChange(function(list)
		if not ListPage.IndexOf(list, Panel.Ban:get(), idOf) then
			Panel.Ban:set(nil)
		end
	end))

	local list = Split(scope, context, {
		Key = Panel.Ban,
		Build = function(own, userId, content)
			local index = ListPage.IndexOf(bans:get(), userId, idOf)
			if index then
				details(own, context, bans:get()[index], content, reload)
			end
		end,
		Placeholder = {
			Icon = "Ban",
			Title = "Select a ban",
			Text = "See why someone was banned, or lift it.",
		},
		Direction = function(from, to)
			local before = ListPage.IndexOf(bans:get(), from, idOf) or 0
			local after = ListPage.IndexOf(bans:get(), to, idOf) or 0
			return if after < before then -1 else 1
		end,
		OnBack = function()
			Panel.Ban:set(nil)
		end,
		Parent = parent,
	})

	local tools: { Instance } = {}
	if Session.CanUse("ban") then
		local add: TextButton
		add = IconButton(scope, {
			Icon = "Plus",
			Label = "Ban someone",
			OnActivated = function()
				Windows.OpenBar("ban ", Measure.center(add))
			end,
		}) :: TextButton
		table.insert(tools, add)
	end
	Header(scope, context, {
		Title = "Bans",
		Count = State.computed(scope, { query.Data }, function(data)
			return if data then tostring(data.Total) else ""
		end),
		UnderClose = context.Narrow,
		Tools = tools,
		Props = { Parent = list },
	})
	ListSearch(scope, context, {
		Text = search,
		Placeholder = "Search by name or reason",
		OnMove = function(step)
			local ban = ListPage.Neighbour(bans:get(), Panel.Ban:get(), idOf, step)
			if ban and not context.Narrow:get() then
				Panel.Ban:set(ban.UserId)
			end
		end,
		OnSubmit = function()
			local first = bans:get()[1]
			if first and not Panel.Ban:get() then
				Panel.Ban:set(first.UserId)
			end
		end,
		Props = ListPage.Field(scope, context, list),
	})

	local hasPages = State.computed(scope, { query.Data }, function(data)
		return data ~= nil and data.Pages > 1
	end)
	local area = ListPage.Area(scope, context, list, { Footer = hasPages })
	local view = VirtualList(scope, {
		Items = bans,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = idOf,
		Selected = State.computed(scope, { bans, Panel.Ban }, function(items, userId)
			return ListPage.IndexOf(items, userId, idOf)
		end),
		CreateRow = function(own, row)
			local item = row.Item
			local name = State.computed(own, { item }, function(ban: Ban)
				return ban.Name
			end)
			Avatar(own, {
				UserId = State.computed(own, { item }, idOf),
				Name = name,
				Side = 32,
				Props = {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.new(0, 10, 0.5, 0),
					Parent = row.Button,
				},
			})
			Parts.Lines(own, {
				Title = name,
				Detail = State.computed(own, { item }, reasonOf),
				Aside = State.computed(own, { item, context.Now }, function(ban: Ban, now)
					return Words.left(ban.Expires, now)
				end),
				Left = 52,
				Parent = row.Button,
			})
		end,
		OnActivated = function(ban: Ban)
			Panel.Ban:set(ban.UserId)
		end,
		Props = { Parent = area },
	})
	view.Cascade()

	--- Of the page that is shown.
	local function goTo(step: number)
		local data = query.Data:get()
		if data and not query.Loading:get() then
			load(math.clamp(data.Page + step, 1, data.Pages))
			view.ScrollToTop()
		end
	end
	local function canGo(own: Scope.Scope, step: number): State.State<boolean>
		return State.computed(own, { query.Data, query.Loading }, function(data, loading)
			return data ~= nil and not loading and data.Page + step >= 1 and data.Page + step <= data.Pages
		end)
	end
	New(scope, "Frame", {
		Name = "Paging",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height + 16)
		end),
		Visible = hasPages,
		Parent = list,
	}, {
		Shape.row(scope, 2),
		Shape.padding(scope, 0, 3),
		New(scope, "Frame", { Name = "Space", LayoutOrder = 1, Size = UDim2.fromScale(0, 1) }, {
			Shape.fill(scope),
			Label(scope, {
				Text = State.computed(scope, { query.Data }, function(data)
					return if data then `Page {data.Page} of {data.Pages}` else ""
				end),
				Size = "Small",
				Color = "Secondary",
				Props = { Size = UDim2.fromScale(1, 1) },
			}) :: Instance,
		}),
		Button(scope, {
			Label = "Previous",
			Disabled = State.computed(scope, { canGo(scope, -1) }, function(can)
				return not can
			end),
			OnActivated = function()
				goTo(-1)
			end,
			Props = { LayoutOrder = 2 },
		}) :: Instance,
		Button(scope, {
			Label = "Next",
			Disabled = State.computed(scope, { canGo(scope, 1) }, function(can)
				return not can
			end),
			OnActivated = function()
				goTo(1)
			end,
			Props = { LayoutOrder = 3 },
		}) :: Instance,
	})

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading, search },
			function(data, problem, loading, text): Status.Info?
				-- What the store itself couldn't do comes with an answer.
				local waiting =
					Status.ofQuery(query, "the bans", data, problem or (data and data.Problem), loading)
				if waiting or #data.Bans > 0 then
					return waiting
				elseif text ~= "" then
					return {
						Icon = "Search",
						Title = `No ban matches "{text}"`,
						Text = "Search by username, user ID or reason.",
					}
				end
				return {
					Icon = "Check",
					Title = "Nobody is banned",
					Text = "Bans you make show up here.",
				}
			end
		),
		RowHeight = 48,
		Headshots = true,
		Parent = area,
	})
end
