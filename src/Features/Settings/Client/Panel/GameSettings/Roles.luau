--!strict
--- The roles from the highest to the lowest, and a form for a new one.

local Blocks = require("./Blocks")
local Button = require("@Client/Components/Button")
local Choices = require("@Client/Components/Choices")
local Context = require("@Client/Apps/Panel/Context")
local Each = require("@Client/Core/Each")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Label = require("@Client/Components/Label")
local New = require("@Client/Core/New")
local OptionRules = require("@Shared/OptionRules")
local Reveal = require("@Client/Components/Reveal")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local TextField = require("@Client/Components/TextField")
local Theme = require("@Client/Theme")
local Values = require("@Features/Settings/Client/Stores/GameSettings/Values")
local Words = require("@Client/Apps/Panel/Words")

type Scope = Scope.Scope

local Roles = {}

local MAX_NAME = 50
--- How much higher than the highest of the lower roles a new one is, when nothing is above it.
local STEP = 50

--- An Id for a role with this name that no role has or had.
function Roles.MakeId(view: Values.View, name: string): string
	local base = string.sub(string.gsub(string.lower(name), "[^%w_]", ""), 1, OptionRules.MAX_ROLE_ID - 4)
	if base == "" then
		base = "role"
	end
	local id, number = base, 1
	while view.Snapshot.RoleIds[id] or view.Drafts[`Roles.{id}.Exists`] do
		number += 1
		id = `{base}_{number}`
	end
	return id
end

--- A level right above a role that no other role has.
local function getLevelAbove(view: Values.View, below: string): number
	local levels: { number } = {}
	local from = 0
	for _, role in Values.GetPresentRoles(view) do
		table.insert(levels, role.Level)
		if role.Id == below then
			from = role.Level
		end
	end
	local above = math.huge
	for _, level in levels do
		if level > from then
			above = math.min(above, level)
		end
	end
	if above == math.huge then
		return from + STEP
	end
	local middle = (from + above) / 2
	return if above - from >= 2 then math.floor(middle) else middle
end

--- Who has a role, in a few words.
local function describe(view: Values.View, role: Values.Role): string
	if role.IsDefault then
		return "Everyone who has no other role"
	end
	local parts: { string } = {}
	local function add(count: number, noun: string)
		if count > 0 then
			table.insert(parts, Words.count(count, noun))
		end
	end
	if role.IsHighest and Values.Get(view, "CreatorIsOwner") == true then
		table.insert(parts, "The creator")
	end
	local people = #role.Users + role.Given
	if people > 0 then
		table.insert(parts, if people == 1 then "1 person" else `{people} people`)
	end
	add(#role.Groups, "group")
	if #role.Passes > 0 then
		table.insert(parts, if #role.Passes == 1 then "1 game pass" else `{#role.Passes} game passes`)
	end
	return if #parts > 0 then table.concat(parts, ", ") else "Nobody yet"
end

local function newRole(scope: Scope, view: State.State<Values.View>, parent: Instance)
	local isOpen = State.value(false)
	local canChange = State.computed(scope, { view, GameSettings.Progress }, function(current: Values.View)
		return GameSettings.CanChange(current)
	end)
	Button(scope, {
		Label = "New role",
		Icon = "Plus",
		Disabled = State.computed(scope, { canChange }, function(can)
			return not can
		end),
		OnActivated = function()
			isOpen:set(not isOpen:get())
		end,
		Props = { LayoutOrder = 1, Parent = parent },
	})
	Reveal(scope, {
		Open = isOpen,
		Build = function(own, frame)
			local name = State.value("")
			local base = State.value("")
			local items: { Choices.Item } = {}
			for _, role in Values.GetPresentRoles(view:get()) do
				if not role.IsHighest then
					table.insert(items, 1, { Id = role.Id, Label = role.Name, Dot = Theme.hex(role.Color) })
				end
			end
			base:set(if items[1] then items[1].Id else "")
			local function create()
				local current = view:get()
				local title = string.match(name:get(), "^%s*(.-)%s*$") :: string
				if title == "" or not canChange:get() then
					return
				end
				local id = Roles.MakeId(current, title)
				local fields: { [string]: any } = { Name = title, Level = getLevelAbove(current, base:get()) }
				if base:get() ~= "" then
					fields.Inherits = base:get()
				end
				isOpen:set(false)
				GameSettings.AddRole(id, fields)
				GameSettings.Show(`roles/{id}`)
			end
			local content: Frame = New(own, "Frame", {
				Name = "New",
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = frame,
			}, { Shape.padding(own, 2, 0.5), Shape.column(own, 2) })
			TextField(own, {
				Text = name,
				Placeholder = "Name of the role",
				MaxLength = MAX_NAME,
				OnSubmit = create,
				Props = { LayoutOrder = 1, Parent = content },
			})
			Label(own, {
				Text = "There is a role with this name already. Both would be hard to tell apart.",
				Size = "Small",
				Color = "Warning",
				Wrapped = true,
				Props = {
					Name = "Taken",
					LayoutOrder = 1,
					Size = UDim2.fromScale(1, 0),
					Visible = State.computed(own, { name, view }, function(typed, current: Values.View)
						local wanted = string.lower(string.match(typed, "^%s*(.-)%s*$") :: string)
						for _, role in Values.GetPresentRoles(current) do
							if string.lower(role.Name) == wanted then
								return true
							end
						end
						return false
					end),
					Parent = content,
				},
			})
			Label(own, {
				Text = "Can do everything that this role can",
				Size = "Small",
				Color = "Secondary",
				Props = { LayoutOrder = 2, Parent = content },
			})
			Choices(own, {
				Items = items,
				Selected = base,
				OnSelected = function(id)
					base:set(id)
				end,
				Props = { LayoutOrder = 3, Parent = content },
			})
			Button(own, {
				Label = "Create role",
				Variant = "primary",
				Disabled = State.computed(own, { name }, function(typed)
					return not string.find(typed, "%S")
				end),
				OnActivated = create,
				Props = { LayoutOrder = 4, Parent = content },
			})
		end,
		Props = { LayoutOrder = 2, Parent = parent },
	})
end

function Roles.Build(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	back: () -> ()
)
	local column = Blocks.Page(scope, context, parent, "Roles and staff", { Back = back })
	Blocks.Notes(scope, column, 1)
	local about = Blocks.Section(scope, column, 2)
	about.Name = "About"
	Blocks.Prose(
		scope,
		about,
		1,
		"Who your staff are and what they may do. Commands only affect people with a lower role."
	)
	newRole(scope, view, Blocks.Section(scope, column, 3))

	local list = Blocks.Section(scope, column, 4)
	list.Name = "List"
	local roles = Blocks.From(scope, view, Values.GetRoles)
	Each(scope, roles, function(role: Values.Role)
		return role.Id
	end, function(entry)
		local own, id = entry.Scope, entry.Item:get().Id
		local link = Blocks.Link(own, list, entry.Index, {
			Name = id,
			Title = State.computed(own, { entry.Item }, function(role: Values.Role)
				return role.Name
			end),
			Detail = State.computed(
				own,
				{ entry.Item, view },
				function(role: Values.Role, current: Values.View)
					if role.Gone then
						return if role.Gone == "draft"
							then "Deleted, not saved yet"
							elseif role.Gone == "place" then "Deleted for this place"
							else "Deleted for all places"
					end
					return describe(current, role)
				end
			),
			Aside = State.computed(
				own,
				{ entry.Item, view },
				function(role: Values.Role, current: Values.View)
					local isChanged = false
					for _, draft in current.Drafts do
						isChanged = isChanged or string.match(draft.Path, "^Roles%.([%w_]+)%.") == id
					end
					return if role.IsNew
						then "New"
						elseif role.Gone then ""
						elseif isChanged then "Not saved yet"
						else `Level {string.format("%.10g", role.Level)}`
				end
			),
			Dot = State.computed(own, { entry.Item, Theme.color("Role") }, function(role: Values.Role, rest)
				return Theme.hex(role.Color) or rest
			end),
			Dimmed = State.computed(own, { entry.Item }, function(role: Values.Role)
				return role.Gone ~= nil
			end),
			OnActivated = function()
				GameSettings.Page:set(`roles/{id}`)
			end,
		})
		link.Parent = list
		return nil
	end)
	Blocks.End(scope, column)
end

return Roles
