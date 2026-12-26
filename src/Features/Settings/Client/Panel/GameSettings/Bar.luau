--!strict
--- The bar at the bottom of the page: how much isn't saved yet, what becomes of it, and the buttons for that.

local Blocks = require("./Blocks")
local Button = require("@Client/Components/Button")
local Context = require("@Client/Apps/Panel/Context")
local Device = require("@Client/Core/Device")
local Fade = require("@Client/Components/Fade")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Icon = require("@Client/Components/Icon")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Review = require("./Review")
local Scope = require("@Client/Core/Scope")
local SettingsTypes = require("@Shared/SettingsTypes")
local Shape = require("@Client/Components/Shape")
local Spinner = require("@Client/Components/Spinner")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")
local Values = require("@Features/Settings/Client/Stores/GameSettings/Values")
local Windows = require("@Client/Stores/Windows")

type Scope = Scope.Scope

type Action = {
	Label: string,
	Variant: Button.Variant?,
	Disabled: boolean?,
	Run: (from: Vector2) -> (),
}

type Info = {
	Title: string,
	Detail: string?,
	Icon: Icon.Name?,
	Color: string?,
	Busy: boolean?,
	Actions: { Action },
}

--- Room above and below what is in it, together.
local PADDING = 24

local FOLLOWS = "Other servers follow within seconds, at the latest in six minutes."

--- When the changes of a review count, in one sentence.
local function describeWhen(review: SettingsTypes.Review): string
	local later = 0
	for _, change in review.Changes do
		later += if change.When then 1 else 0
	end
	if later == 0 then
		return "Counts at once"
	end
	return if later == #review.Changes
		then "Counts as described at each"
		else `{later} {if later == 1 then "counts" else "count"} later, as described`
end

local function getInfo(
	view: Values.View?,
	page: string?,
	progress: GameSettings.Progress,
	review: SettingsTypes.Review?,
	isReviewing: boolean,
	wrong: { [string]: string },
	to: string,
	isNarrow: boolean
): Info?
	if not view then
		return nil
	end
	local where = if to == "all" then "all places" else "this place"
	if progress.Kind == "saving" then
		return {
			Title = `Saving for {where}`,
			Detail = if progress.IsSlow then "This takes longer than usual." else nil,
			Busy = true,
			Actions = {},
		}
	elseif progress.Kind == "saved" then
		return {
			Title = if progress.To then `Saved for {where}` else "Saved",
			Detail = if isNarrow then "Other servers follow within seconds." else FOLLOWS,
			Icon = "Check",
			Color = "Success",
			Actions = {
				{
					Label = "Undo",
					Run = GameSettings.UndoSaved,
				},
			},
		}
	end

	local count = GameSettings.Count(view)
	local state = view.Snapshot.State
	if count == 0 then
		if state == "ready" then
			return nil
		end
		return {
			Title = if state == "safe" then "Safe start" else "Nothing can be changed right now",
			Detail = view.Snapshot.Obstacle,
			Icon = if state == "loading" then "Clock" else "Lock",
			Actions = {},
		}
	end

	if page == "review" then
		local hasFree = false
		for _, draft in view.Drafts do
			hasFree = hasFree or draft.In == nil
		end
		local canSave = review ~= nil and review.CanSave and not isReviewing
		local actions: { Action } = {}
		if not isNarrow then
			local keep: Action = { Label = "Keep editing", Variant = "ghost", Run = GameSettings.CloseReview }
			table.insert(actions, keep)
		end
		local isFailed = progress.Kind == "failed"
		local save: Action = {
			Label = if isFailed and canSave
				then "Try again"
				elseif hasFree then `Save for {where}`
				else "Save",
			Variant = "primary",
			Disabled = not canSave,
			Run = function(from)
				task.spawn(GameSettings.Save, from)
			end,
		}
		table.insert(actions, save)
		if isFailed then
			return {
				Title = "Not saved",
				Detail = progress.Text,
				Icon = "Warning",
				Color = "Danger",
				Actions = actions,
			}
		end
		return {
			Title = if count == 1 then "1 change" else `{count} changes`,
			Detail = if review and not isReviewing
				then (if review.CanSave
					then describeWhen(review)
					elseif #review.Conflicts > 0 then "Choose whose value to keep first"
					else "Not possible like this")
				else "Checking",
			Actions = actions,
		}
	end

	local discard: Action = {
		Label = "Discard",
		Variant = "ghost",
		Run = function(from)
			task.spawn(GameSettings.Discard, from)
		end,
	}
	local problems: { string } = {}
	for path in wrong do
		table.insert(problems, path)
	end
	table.sort(problems)
	if #problems > 0 then
		return {
			Title = if #problems == 1
				then "One can't be saved as it is"
				else `{#problems} can't be saved as they are`,
			Detail = `{count} not saved`,
			Icon = "Warning",
			Color = "Danger",
			Actions = {
				discard,
				{
					Label = "Show",
					Run = function()
						GameSettings.Show(Review.PageOf(view, problems[1]), problems[1])
					end,
				},
			},
		}
	end
	return {
		Title = if count == 1 then "1 change not saved" else `{count} changes not saved`,
		Detail = if state == "ready" or state == "safe" then nil else view.Snapshot.Obstacle,
		Actions = {
			discard,
			{
				Label = if isNarrow then "Review" else "Review and save",
				Variant = "primary",
				Disabled = state ~= "ready" and state ~= "safe",
				Run = GameSettings.OpenReview,
			},
		},
	}
end

--- Shows it. tall gets how high it has to be, or 0 when the usual height is enough.
local function fill(scope: Scope, info: Info, parent: Frame, tall: State.State<number>)
	tall:set(0)
	-- Without buttons there is nothing else that says it.
	local isLong = #info.Actions == 0
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		LayoutOrder = 2,
		Size = UDim2.fromScale(0, 1),
	}, {
		Shape.fill(scope),
		Shape.column(scope, 0.25, { VerticalAlignment = Enum.VerticalAlignment.Center }),
		Label(scope, {
			Text = info.Title,
			Font = "SemiBold",
			Props = {
				Name = "Title",
				LayoutOrder = 1,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
			},
		}) :: Instance,
	})
	if info.Detail and isLong then
		Blocks.Prose(scope, words, 2, info.Detail, { Size = "Small" }).Name = "Detail"
	elseif info.Detail then
		Label(scope, {
			Text = info.Detail,
			Size = "Small",
			Color = "Secondary",
			Props = {
				Name = "Detail",
				LayoutOrder = 2,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = words,
			},
		})
	end
	if isLong then
		local function measure()
			local lines = 0
			for _, child in words:GetChildren() do
				lines += if child:IsA("TextLabel") then Measure.size(child).Y + 2 else 0
			end
			tall:set(lines + PADDING)
		end
		for _, child in words:GetChildren() do
			if child:IsA("TextLabel") then
				scope:Connect(child:GetPropertyChangedSignal("AbsoluteSize"), measure)
			end
		end
		measure()
	end
	local row: Frame = New(scope, "Frame", {
		Name = "Row",
		Size = UDim2.fromScale(1, 1),
		Parent = parent,
	}, { Shape.padding(scope, 0, 3, 0, 4), Shape.row(scope, 2.5), words })
	if info.Busy then
		Spinner(scope, { Side = 18, Props = { LayoutOrder = 1, Parent = row } })
	elseif info.Icon then
		Icon(scope, {
			Name = info.Icon,
			Color = Theme.color(info.Color or "Secondary"),
			Props = { LayoutOrder = 1, Parent = row },
		})
	end
	for index, action in info.Actions do
		local button: TextButton
		button = Button(scope, {
			Label = action.Label,
			Variant = action.Variant,
			Disabled = action.Disabled,
			OnActivated = function()
				action.Run(Measure.center(button))
			end,
			Props = { Name = action.Label, LayoutOrder = 2 + index, Parent = row },
		})
	end
end

--- Returns how much of the page it takes at the moment, for what is above it.
return function(scope: Scope, context: Context.Context, parent: Frame): State.State<number>
	local info = State.computed(scope, {
		GameSettings.View,
		GameSettings.Page,
		GameSettings.Progress,
		GameSettings.Review,
		GameSettings.Reviewing,
		GameSettings.Wrong,
		GameSettings.To,
		context.Narrow,
	}, getInfo)
	local tall = State.value(0)
	local height = State.computed(scope, { Theme.Control, tall }, function(control, least): number
		return math.max(control + PADDING, least)
	end)
	local isShown = State.computed(scope, { info, Device.KeyboardHeight }, function(current, keyboard)
		return current ~= nil and keyboard == 0
	end)
	local room = Motion.follow(
		scope,
		State.computed(scope, { isShown, height }, function(shown, high): number
			return if shown then high else 0
		end),
		Motion.Glide
	)
	local bar: Frame = New(scope, "Frame", {
		Name = "SaveBar",
		Position = State.computed(scope, { room }, function(taken)
			return UDim2.new(0, 0, 1, -taken)
		end),
		Size = State.computed(scope, { height }, function(high)
			return UDim2.new(1, 0, 0, high)
		end),
		Visible = State.computed(scope, { room }, function(taken)
			return taken > 0.5
		end),
		ZIndex = 4,
		Parent = parent,
	}, {
		New(scope, "Frame", {
			Name = "Divider",
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Theme.color("Line"),
			BackgroundTransparency = 0,
		}),
	})
	-- Toasts keep clear of it when the page reaches to the bottom of the screen.
	scope:Add(
		State.computed(scope, { isShown, height, context.Narrow }, function(shown, high, isNarrow): number
			return if shown and isNarrow then high else 0
		end):observe(function(taken)
			Windows.PanelButtons:set(taken)
		end)
	)
	scope:Add(function()
		Windows.PanelButtons:set(0)
	end)

	local own = scope:Child()
	local known: string? = nil
	scope:Add(info:observe(function(current: Info?)
		if not current then
			-- What it said stays while it leaves.
			known = nil
			return
		end
		local parts = { current.Title, current.Detail or "", tostring(current.Busy) }
		for _, action in current.Actions do
			table.insert(parts, `{action.Label} {action.Disabled}`)
		end
		local text = table.concat(parts, "\n")
		if text == known then
			return
		end
		local isFirst = known == nil
		known = text
		own:Clear()
		local content: Frame =
			New(own, "Frame", { Name = "Content", Size = UDim2.fromScale(1, 1), Parent = bar })
		fill(own, current, content, tall)
		if not isFirst then
			local opacity = Motion.fade(own, 0)
			Fade(own, content, opacity.Value)
			opacity:To(1)
		end
	end))
	return room
end
