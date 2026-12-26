--!strict
--[[
	What staff did in the last 7 or 30 days: everybody in a list that can be sorted by any of the numbers, and the details
	of one of them or of all together. Whoever may not see others gets only their own, without a list.

	Stores/StaffStats.luau has the data, and the server decides who is in it.
]]

local Avatar = require("@Client/Components/Avatar")
local Context = require("@Client/Apps/Panel/Context")
local Details = require("@self/Details")
local Header = require("@Client/Apps/Panel/Header")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local Meter = require("@Client/Components/Meter")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Scope = require("@Client/Core/Scope")
local Select = require("@Client/Components/Select")
local Split = require("@Client/Apps/Panel/Split")
local StaffStats = require("@Features/StaffStats/Client/Stores/StaffStats")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Swap = require("@Client/Components/Swap")
local Theme = require("@Client/Theme")
local Values = require("@self/Values")
local VirtualList = require("@Client/Components/VirtualList")

type Scope = Scope.Scope
type Data = StaffStats.Data

--- One row: a person, or everybody together first.
type Row = { UserId: number, Name: string, Detail: string, Numbers: StaffStats.Numbers }

--- Pixels at the right of a row for the number and its bar.
local SIDE = 84

local function idOf(row: Row): number
	return row.UserId
end

--- The page for somebody who only sees themselves.
local function own(scope: Scope, context: Context.Context, parent: Frame)
	local data = StaffStats.List.Data:get()
	local me = if data then data.People[1] else nil
	if me then
		Details.Create(scope, context, me.UserId, parent, false)
	end
end

local function everybody(scope: Scope, context: Context.Context, parent: Frame)
	local data = StaffStats.List.Data
	local sort = State.computed(scope, { StaffStats.Sort }, Values.Find)
	local rows = State.computed(
		scope,
		{ data, sort, StaffStats.Range },
		function(current: Data?, value: Values.Value, range): { Row }
			if not current then
				return {}
			end
			local list: { Row } = {
				{ UserId = StaffStats.TEAM, Name = "Everybody", Detail = "Together", Numbers = current.Team },
			}
			for _, person in Values.Sort(current.People, value, range) do
				table.insert(list, {
					UserId = person.UserId,
					Name = person.Name,
					Detail = (if person.Role then person.Role.Name else "Left your staff")
						.. (if person.IsMe then " · You" else ""),
					Numbers = person,
				})
			end
			return list
		end
	)
	--- What the longest bar stands for: the most that one person has.
	local most = State.computed(
		scope,
		{ rows, sort, StaffStats.Range },
		function(list: { Row }, value: Values.Value, range)
			local highest = 1
			for _, row in list do
				if row.UserId ~= StaffStats.TEAM and value.Id ~= "Name" then
					highest = math.max(highest, (Values.Of(row.Numbers, range) :: any)[value.Id] or 0)
				end
			end
			return highest
		end
	)
	--- Next to the list there is always something: everybody, until somebody is chosen.
	local shown = State.computed(scope, { StaffStats.Shown, context.Narrow }, function(userId, isNarrow)
		return if userId == nil and not isNarrow then StaffStats.TEAM else userId
	end)
	scope:Add(rows:onChange(function(list)
		local userId = StaffStats.Shown:get()
		if #list > 0 and userId and not ListPage.IndexOf(list, userId, idOf) then
			StaffStats.Shown:set(nil)
		end
	end))

	local list = Split(scope, context, {
		Key = shown,
		Build = function(ownScope, userId, content)
			Details.Create(ownScope, context, userId, content, true)
		end,
		Placeholder = { Icon = "Chart", Title = "Select somebody", Text = "See what they did." },
		Direction = function(from, to)
			local before = ListPage.IndexOf(rows:get(), from, idOf) or 0
			local after = ListPage.IndexOf(rows:get(), to, idOf) or 0
			return if after < before then -1 else 1
		end,
		OnBack = function()
			StaffStats.Shown:set(nil)
		end,
		Parent = parent,
	})
	Header(scope, context, {
		Title = "Staff",
		Count = State.computed(scope, { data }, function(current: Data?)
			return if current then tostring(#current.People) else ""
		end),
		UnderClose = context.Narrow,
		Props = { Parent = list },
	})
	Details.RangeTabs(scope, ListPage.Field(scope, context, list))
	local items: { Select.Item } = {}
	for _, value in Values.All do
		table.insert(items, { Id = value.Id, Label = value.Label })
	end
	Select(scope, {
		Items = items,
		Selected = StaffStats.Sort,
		OnSelected = function(id)
			StaffStats.Sort:set(id)
		end,
		Props = ListPage.Field(scope, context, list, 1),
	})

	local area = ListPage.Area(scope, context, list, { Fields = 2 })
	local view = VirtualList(scope, {
		Items = rows,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = idOf,
		Selected = State.computed(scope, { rows, shown }, function(current, userId)
			return ListPage.IndexOf(current, userId, idOf)
		end),
		CreateRow = function(ownScope, row)
			local item = row.Item
			local isTeam = State.computed(ownScope, { item }, function(current: Row)
				return current.UserId == StaffStats.TEAM
			end)
			local name = State.computed(ownScope, { item }, function(current: Row)
				return current.Name
			end)
			Avatar(ownScope, {
				UserId = State.computed(ownScope, { item }, idOf),
				Name = name,
				Side = 32,
				Props = {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.new(0, 10, 0.5, 0),
					Visible = State.computed(ownScope, { isTeam }, function(is)
						return not is
					end),
					Parent = row.Button,
				},
			})
			Details.TeamMark(ownScope, 32, {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 10, 0.5, 0),
				Visible = isTeam,
				Parent = row.Button,
			})
			Parts.Lines(ownScope, {
				Title = name,
				Detail = State.computed(ownScope, { item }, function(current: Row)
					return current.Detail
				end),
				Left = 52,
				Right = SIDE + 20,
				Parent = row.Button,
			})
			local summary = State.computed(ownScope, { item, StaffStats.Range }, function(current: Row, range)
				return Values.Of(current.Numbers, range)
			end)
			--- Everybody together would only be the longest bar.
			local hasBar = State.computed(ownScope, { isTeam, sort }, function(is, value: Values.Value)
				return not is and value.Id ~= "Name"
			end)
			Label(ownScope, {
				Text = State.computed(ownScope, { summary, sort }, function(current, value)
					return Values.Write(value, current)
				end),
				Font = "SemiBold",
				Props = {
					Name = "Value",
					AnchorPoint = Vector2.new(1, 0.5),
					Position = State.computed(ownScope, { hasBar }, function(has)
						return UDim2.new(1, -12, 0.5, if has then -6 else 0)
					end),
					Size = UDim2.fromOffset(SIDE, 18),
					TextXAlignment = Enum.TextXAlignment.Right,
					Parent = row.Button,
				},
			})
			Meter(ownScope, {
				Content = State.computed(
					ownScope,
					{ item, summary, sort, most, Theme.color("Series1") },
					function(current: Row, numbers, value: Values.Value, highest, color): Meter.Content
						local number = (numbers :: any)[value.Id] or 0
						return {
							Id = current.UserId,
							Max = highest,
							Parts = if number > 0
								then { { Key = "value", Value = number, Color = color } }
								else {},
						}
					end
				),
				Props = {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -12, 0.5, 11),
					Size = UDim2.fromOffset(SIDE, 4),
					Visible = hasBar,
					Parent = row.Button,
				},
			})
		end,
		OnActivated = function(row: Row)
			StaffStats.Shown:set(row.UserId)
		end,
		Props = { Parent = area },
	})
	view.Cascade()
end

return function(scope: Scope, context: Context.Context, parent: Frame)
	local query = StaffStats.List
	scope:Add(context.Open:observe(function(isOpen)
		if isOpen then
			query.Load()
		end
	end))

	Swap(scope, {
		Key = State.computed(scope, { query.Data }, function(data: Data?)
			return if not data then "" elseif data.SeesAll then "all" else "own"
		end),
		Distance = 0,
		Build = function(ownScope, key, content)
			if key == "all" then
				everybody(ownScope, context, content)
			elseif key == "own" then
				own(ownScope, context, content)
			else
				Header(ownScope, context, { Title = "Staff", Props = { Parent = content } })
			end
		end,
		Props = { Parent = parent },
	})
	local area = New(scope, "Frame", {
		Name = "Area",
		Position = UDim2.fromOffset(0, Context.HEADER),
		Size = UDim2.new(1, 0, 1, -Context.HEADER),
		Visible = State.computed(scope, { query.Data }, function(data)
			return data == nil
		end),
		Parent = parent,
	})
	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading },
			function(data, problem, loading): Status.Info?
				return if data then nil else Status.ofQuery(query, "the numbers", data, problem, loading)
			end
		),
		Headshots = true,
		Parent = area,
	})
end
