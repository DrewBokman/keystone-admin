--!strict
--[[
	The Settings page. Everyone has what is just for them, which Settings.luau next to this shows. Whoever may set up
	the experience, which the server says, also has its settings here.

	List has what there is, and the rest are its pages: Group for most of them, one Row for each setting with one of
	the Controls, Roles and Commands, Review for what saving does, History and Export. Stores/GameSettings.luau keeps
	what somebody changed until it is saved. A new setting needs an entry in Server/Settings/Schema.luau and nothing
	here.
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Bar = require("@self/Bar")
local Blocks = require("@self/Blocks")
local CommandDetails = require("@self/CommandDetails")
local Commands = require("@self/Commands")
local Context = require("@Client/Apps/Panel/Context")
local Device = require("@Client/Core/Device")
local EmptyState = require("@Client/Components/EmptyState")
local Export = require("@self/Export")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Group = require("@self/Group")
local Header = require("@Client/Apps/Panel/Header")
local History = require("@self/History")
local List = require("@self/List")
local New = require("@Client/Core/New")
local Questions = require("@Client/Stores/Questions")
local Review = require("@self/Review")
local RoleDetails = require("@self/RoleDetails")
local Roles = require("@self/Roles")
local Scope = require("@Client/Core/Scope")
local Selection = require("@Client/Shell/Selection")
local Session = require("@Client/Stores/Session")
local Settings = require("./Settings")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Values = require("@Features/Settings/Client/Stores/GameSettings/Values")
local Windows = require("@Client/Stores/Windows")

type Scope = Scope.Scope

local LIST_WIDTH = 232

--- What the details show until there are any settings.
local WAITING = "waiting"

--- The page above one, or nil for the list.
local function getParent(page: string): string?
	return string.match(page, "^(.-)/")
end

--- Goes back by one page.
local function back()
	local page = GameSettings.Page:get()
	if page == "review" then
		GameSettings.CloseReview()
	elseif page then
		GameSettings.Page:set(getParent(page))
	end
end

--- Where a page is among the others, to tell which way to move.
local function getPlace(page: string): number
	if page == "review" then
		return 1000
	end
	local first = string.match(page, "^[^/]+")
	for index, entry in List.GetEntries(GameSettings.View:get()) do
		if entry.Id == first then
			return index + (if getParent(page) then 0.5 else 0)
		end
	end
	return 0
end

local function waiting(scope: Scope, context: Context.Context, parent: Frame)
	Header(scope, context, { Title = "", OnBack = back, Props = { Parent = parent } })
	local own = scope:Child()
	scope:Add(GameSettings.Problem:observe(function(problem)
		own:Clear()
		if problem then
			EmptyState(own, {
				Icon = "Warning",
				Title = "Couldn't load the settings",
				Text = problem,
				Action = { Label = "Try again", OnActivated = GameSettings.Load },
				Props = { Parent = parent },
			})
		else
			EmptyState(own, { Loading = true, Title = "Loading the settings", Props = { Parent = parent } })
		end
	end))
end

--- The page for whoever may set up the experience.
local function build(scope: Scope, context: Context.Context, parent: Frame)
	local selected = State.computed(
		scope,
		{ GameSettings.Page, context.Narrow, GameSettings.View },
		function(page: string?, isNarrow, view): string?
			if not page then
				return if isNarrow then nil else "own"
			end
			return if page ~= "own" and not view then WAITING else page
		end
	)
	local columns: Frame =
		New(scope, "Frame", { Name = "Columns", Size = UDim2.fromScale(1, 1), Parent = parent })
	local taken = Bar(scope, context, parent)
	scope:Add(taken:observe(function(room)
		columns.Size = UDim2.new(1, 0, 1, -room)
	end))
	local list = Split(scope, context, {
		Key = selected,
		Build = function(own, page: string, frame)
			if page == "own" then
				Settings(own, context, frame, { Title = "Just for you", OnBack = back })
				return
			elseif page == WAITING then
				waiting(own, context, frame)
				return
			end
			local view = Blocks.View(own)
			local family, name = string.match(page, "^(%a+)/(.+)$")
			if family == "roles" then
				RoleDetails(own, context, frame, view, name :: string, back)
			elseif family == "commands" then
				CommandDetails(own, context, frame, view, name :: string, back)
			elseif page == "roles" then
				Roles.Build(own, context, frame, view, back)
			elseif page == "commands" then
				Commands(own, context, frame, view, back)
			elseif page == "review" then
				Review.Build(own, context, frame, view, back)
			elseif page == "history" then
				History(own, context, frame, view, back)
			elseif page == "export" then
				Export(own, context, frame, view, back)
			else
				Group.Build(own, context, frame, view, page, back)
			end
		end,
		Placeholder = { Icon = "Gear", Title = "Choose what to set" },
		Direction = function(from: string, to: string)
			return if getPlace(to) >= getPlace(from) then 1 else -1
		end,
		OnBack = back,
		ListWidth = LIST_WIDTH,
		Parent = columns,
	})
	List.Build(scope, context, list, selected)

	-- What a gamepad had selected may be on a page that is gone. Whoever is in the list stays there.
	scope:Add(GameSettings.Page:onChange(function()
		if Device.Input:get() ~= "gamepad" or not context.Open:get() or context.Narrow:get() then
			return
		end
		scope:Delay(0, function()
			local object = GuiService.SelectedObject
			local detail = columns:FindFirstChild("DetailPane") :: GuiObject?
			if detail and not (object and object:IsDescendantOf(list)) then
				Selection.Enter(detail)
			end
		end)
	end))

	-- Escape takes one step back from pages that lie below another one.
	scope:Add(GameSettings.Page:observe(function(page)
		local isBelow = page ~= nil and (page == "review" or getParent(page) ~= nil)
		context.Escape:set(if isBelow then back else nil)
	end))
	scope:Add(function()
		context.Escape:set(nil)
	end)
	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		if
			input.KeyCode ~= Enum.KeyCode.S
			or not context.Open:get()
			or Questions.Current:get()
			or Windows.Capturing:get()
		then
			return
		end
		local isHeld = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
		if not isHeld then
			return
		elseif GameSettings.Page:get() == "review" then
			task.spawn(GameSettings.Save, nil)
		elseif next(GameSettings.Wrong:get()) == nil then
			GameSettings.OpenReview()
		end
	end)

	-- Read when the page first opens, and again if that didn't work out.
	scope:Add(context.Open:observe(function(isOpen)
		local view: Values.View? = GameSettings.View:get()
		if isOpen and not GameSettings.Loading:get() and (not view or view.Snapshot.State ~= "ready") then
			GameSettings.Load()
		end
	end))
end

return function(scope: Scope, context: Context.Context, parent: Frame)
	local contents = scope:Child()
	scope:Add(State.computed(scope, { Session.Catalog }, function(catalog)
		return catalog.CanConfigure == true
	end):observe(function(canConfigure)
		contents:Clear()
		if canConfigure then
			build(contents, context, parent)
		else
			Settings(contents, context, parent)
		end
	end))
end
