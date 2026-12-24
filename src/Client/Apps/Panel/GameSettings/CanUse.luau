--!strict
--- What a role can use, as boxes to tick by category. A tick says that it can, whatever the reason is.

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Checkbox = require(Client.Components.Checkbox)
local GameSettings = require(Client.Stores.GameSettings)
local Grants = require(Client.Parent.Shared.Grants)
local Icon = require(Client.Components.Icon)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Reveal = require(Client.Components.Reveal)
local Rights = require(script.Parent.Rights)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local TickRow = require(script.Parent.TickRow)
local Ticks = require(script.Parent.Ticks)
local Values = require(Client.Stores.GameSettings.Values)

type Scope = Scope.Scope

--- What a role can do now and could do before the changes. Worked out once for all boxes.
type Answers = {
	Now: Grants.Grants,
	Before: Grants.Grants,
	Roles: Ticks.Roles,
	Names: { [string]: string },
	CanChange: boolean,
}

local OFF_CODE = "Has no effect while running code is off in Config.luau."

local function getAnswers(view: Values.View): Answers
	local roles = Rights.GetRoles(view)
	local names: { [string]: string } = {}
	for _, role in Values.GetPresentRoles(view) do
		names[role.Id] = role.Name
	end
	return {
		Now = (Grants.Compile(roles)),
		Before = (Grants.Compile(Rights.GetSavedRoles(view))),
		Roles = roles,
		Names = names,
		CanChange = GameSettings.CanChange(view),
	}
end

local function entryRow(
	scope: Scope,
	view: State.State<Values.View>,
	answers: State.State<Answers>,
	id: string,
	entry: Rights.Entry,
	isFixed: boolean,
	order: number,
	parent: Instance
)
	local permission = entry.Permission
	local isOn = State.computed(scope, { answers }, function(current: Answers)
		return Grants.Has(current.Now, id, permission)
	end)
	local isNew = State.computed(scope, { answers }, function(current: Answers)
		return Grants.Has(current.Now, id, permission) ~= Grants.Has(current.Before, id, permission)
	end)
	TickRow(scope, {
		Name = permission,
		Title = entry.Name,
		Detail = if entry.Text ~= "" and entry.Text ~= entry.Name then entry.Text else nil,
		Checked = isOn,
		Disabled = State.computed(scope, { answers }, function(current: Answers)
			return isFixed or not current.CanChange
		end),
		IsNew = isNew,
		Aside = State.computed(scope, { answers, isNew, isOn }, function(current: Answers, new, on): string
			if new then
				return if on then "New" else "Taken"
			end
			local why, from = Ticks.Why(current.Roles, id, permission)
			local name = if from then current.Names[from] or from else ""
			if why == "inherited" then
				return `From {name}`
			end
			return if why == "taken" then `Taken away. {name} has it` else ""
		end),
		OnActivated = function()
			Rights.Set(view:get(), id, { permission }, not isOn:get())
		end,
		Order = order,
		Parent = parent,
	})
end

--- The box of a whole category, with a line that opens it.
local function categoryRow(
	scope: Scope,
	view: State.State<Values.View>,
	answers: State.State<Answers>,
	id: string,
	category: Rights.Category,
	isFixed: boolean,
	order: number,
	parent: Instance
)
	local isOpen = State.value(false)
	local total = #category.Entries
	local count = State.computed(scope, { answers }, function(current: Answers): number
		local has = 0
		for _, entry in category.Entries do
			has += if Grants.Has(current.Now, id, entry.Permission) then 1 else 0
		end
		return has
	end)
	local isAll = State.computed(scope, { count }, function(has)
		return has == total
	end)
	local isOff = State.computed(scope, { answers }, function(current: Answers)
		return isFixed or not current.CanChange
	end)
	local root: Frame = New(scope, "Frame", {
		Name = category.Name,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, { Shape.column(scope, 0) })
	local head: Frame = New(scope, "Frame", {
		Name = "Head",
		LayoutOrder = 1,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height + 4)
		end),
		Parent = root,
	})
	local boxWidth = if category.IsCode then 0 else 44
	if not category.IsCode then
		New(scope, "TextButton", {
			Name = "All",
			Size = UDim2.new(0, boxWidth, 1, 0),
			Interactable = State.computed(scope, { isOff }, function(off)
				return not off
			end),
			SelectionImageObject = Shape.selection(scope, "Control"),
			On = {
				Activated = function()
					local permissions: { string } = {}
					for index, entry in category.Entries do
						permissions[index] = entry.Permission
					end
					Rights.Set(view:get(), id, permissions, not isAll:get())
				end,
			},
			Parent = head,
		}, {
			Checkbox(scope, {
				Checked = isAll,
				Disabled = isOff,
				Props = { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0) },
			}) :: Instance,
		})
	end
	local open: TextButton = New(scope, "TextButton", {
		Name = "Open",
		Position = UDim2.fromOffset(boxWidth, 0),
		Size = UDim2.new(1, -boxWidth, 1, 0),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				isOpen:set(not isOpen:get())
			end,
		},
		Parent = head,
	}, { Shape.corner(scope, "Control") })
	Interaction.wash(scope, open)
	Label(scope, {
		Text = category.Name,
		Font = "Medium",
		Props = {
			Name = "Title",
			Position = UDim2.fromOffset(if category.IsCode then 8 else 0, 0),
			Size = UDim2.new(1, -110, 1, 0),
			Parent = open,
		},
	})
	Label(scope, {
		Text = State.computed(scope, { count }, function(has)
			return if has == 0 then "None" elseif has == total then `All {total}` else `{has} of {total}`
		end),
		Size = "Small",
		Color = "Secondary",
		Props = {
			Name = "Count",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -30, 0.5, 0),
			Parent = open,
		},
	})
	Icon(scope, {
		Name = "ChevronDown",
		Size = 12,
		Props = {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8, 0.5, 0),
			Rotation = Motion.follow(
				scope,
				State.computed(scope, { isOpen }, function(opened)
					return if opened then 180 else 0
				end),
				Motion.Glide
			),
			Parent = open,
		},
	})
	Reveal(scope, {
		Open = isOpen,
		Build = function(own, frame)
			local list: Frame = New(own, "Frame", {
				Name = "Entries",
				AutomaticSize = Enum.AutomaticSize.Y,
				Position = UDim2.fromOffset(if category.IsCode then 0 else 20, 0),
				Size = UDim2.new(1, if category.IsCode then 0 else -20, 0, 0),
				Parent = frame,
			}, { Shape.column(own, 0) })
			if category.IsCode then
				local isAvailable = Values.Get(view:get(), "CodeExecution.Enabled") == true
				Blocks.Prose(
					own,
					list,
					0,
					`Each of these has to be ticked itself.{if isAvailable then "" else ` {OFF_CODE}`}`,
					{ Size = "Small" }
				)
			end
			for index, entry in category.Entries do
				entryRow(own, view, answers, id, entry, isFixed, index, list)
			end
		end,
		Props = { LayoutOrder = 2, Parent = root },
	})
end

--- isFixed is for the highest role, which always has everything.
return function(scope: Scope, view: State.State<Values.View>, id: string, isFixed: boolean, parent: Instance)
	local answers = State.computed(scope, { view, GameSettings.Progress }, getAnswers)
	for index, category in Rights.GetCategories(view:get()) do
		if index > 1 then
			Blocks.Divider(scope, parent, index * 2 - 1)
		end
		categoryRow(scope, view, answers, id, category, isFixed, index * 2, parent)
	end
end
