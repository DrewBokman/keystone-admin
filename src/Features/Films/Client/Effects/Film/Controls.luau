--!strict
--[[
	The card that a film is made with: all points in a row, buttons to set one and to play, and below them one page at a
	time: the point that is chosen, the lens, ready-made moves, whom the camera follows and how the film plays, or the
	films that were saved.
]]

local Players = game:GetService("Players")

local Button = require("@Client/Components/Button")
local Choices = require("@Client/Components/Choices")
local Device = require("@Client/Core/Device")
local Each = require("@Client/Core/Each")
local FilmPath = require("@Features/Films/Shared/FilmPath")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Interaction = require("@Client/Components/Interaction")
local KeyHint = require("@Client/Components/KeyHint")
local Label = require("@Client/Components/Label")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local NumberField = require("@Client/Components/NumberField")
local Scope = require("@Client/Core/Scope")
local Select = require("@Client/Components/Select")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local Sheet = require("@Client/Effects/Lens/Sheet")
local Slider = require("@Client/Components/Slider")
local State = require("@Client/Core/State")
local TextField = require("@Client/Components/TextField")
local Theme = require("@Client/Theme")

export type Move = "orbit" | "push" | "rise"

export type Options = {
	Film: State.State<FilmPath.Film>,
	--- What it was saved as or opened by, or "".
	Name: State.State<string>,
	Saved: State.State<{ string }>,
	--- The point that is chosen, or 0.
	Selected: State.State<number>,
	--- Off while the film plays.
	IsEditing: State.State<boolean>,
	CanUndo: State.State<boolean>,
	Roll: State.State<number>,
	Fov: State.State<number>,
	--- Whom the camera follows, or 0.
	SubjectId: State.State<number>,

	OnAdd: () -> (),
	OnPlay: () -> (),
	OnUndo: () -> (),
	OnRemove: (index: number) -> (),
	OnMoveHere: (index: number) -> (),
	OnLook: (index: number) -> (),
	OnReorder: (index: number, way: number) -> (),
	OnMake: (kind: Move) -> (),
	OnChange: (values: { [string]: any }) -> (),
	OnChangePoint: (index: number, values: { [string]: any }) -> (),
	OnFollow: (userId: number) -> (),
	OnAlong: (isAlong: boolean) -> (),
	--- Yields until it is saved.
	OnSave: (name: string) -> (),
	OnOpen: (name: string) -> (),
	OnShow: (name: string) -> (),
	OnDelete: (name: string) -> (),
	OnClose: () -> (),
}

type Page = "" | "lens" | "moves" | "follow" | "play" | "films"

local WIDTH = 796
--- A card narrower than this has two rows of buttons.
local NARROW = 560
local MAX_NAME = 30

local MOVES: { { Id: Move, Label: string } } = {
	{ Id = "orbit", Label = "Orbit" },
	{ Id = "push", Label = "Push in" },
	{ Id = "rise", Label = "Rise" },
}
local FOLLOWING: { Choices.Item } = {
	{ Id = "Aim", Label = "Look at them" },
	{ Id = "Along", Label = "Go along" },
}
local SWITCHES: { Choices.Item } = {
	{ Id = "Even", Label = "Even speed" },
	{ Id = "Ease", Label = "Gentle start and end" },
	{ Id = "Loop", Label = "Loop" },
	{ Id = "Handheld", Label = "Handheld" },
	{ Id = "Bars", Label = "Black bars" },
	{ Id = "Count", Label = "3-2-1" },
	{ Id = "Clean", Label = "Hide everything else" },
}

--- "3s" and "2.5s"
local function seconds(value: number): string
	return `{math.round(value * 10) / 10}s`
end

--- A small title over something.
local function titled(scope: Scope.Scope, title: string, order: number, width: number, item: Instance): Frame
	return New(scope, "Frame", {
		Name = title,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(width, 0),
	}, {
		Shape.column(scope, 0.5),
		Label(scope, {
			Text = title,
			Size = "Tiny",
			Color = "Secondary",
			Props = { Name = "Title", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 14) },
		}) :: Instance,
		New(scope, "Frame", {
			Name = "Item",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, { item }),
	})
end

--- What a page consists of, next to each other as long as there is room.
local function flow(scope: Scope.Scope, children: { Instance }): Frame
	return New(scope, "Frame", {
		Name = "Page",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.row(scope, 2, { Wraps = true, VerticalAlignment = Enum.VerticalAlignment.Bottom }),
		table.unpack(children),
	})
end

--- One point in the row, with the seconds to the next.
local function chip(scope: Scope.Scope, options: Options, entry: Each.Entry<number>): TextButton
	local index = entry.Item:get()
	local isChosen = State.computed(scope, { options.Selected }, function(selected)
		return selected == index
	end)
	local root: TextButton
	root = New(scope, "TextButton", {
		Name = `Point{index}`,
		LayoutOrder = index,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				options.Selected:set(if isChosen:get() then 0 else index)
			end,
		},
	})
	local interaction = Interaction.watch(scope, root)
	local fill = State.computed(scope, {
		isChosen,
		interaction.State,
		Theme.color("Selected"),
		Theme.color("Raised"),
		Theme.color("Hover"),
	}, function(chosen, state, selected: Color3, rest: Color3, hover: Color3): Color3
		return if chosen then selected elseif state == "rest" then rest else hover
	end)
	local line = State.computed(
		scope,
		{ isChosen, Theme.color("Accent"), Theme.color("Line") },
		function(chosen, accent: Color3, rest: Color3): Color3
			return if chosen then accent else rest
		end
	)
	--- How long it takes from here, where the camera goes on from.
	local time = State.computed(scope, { options.Film }, function(film: FilmPath.Film)
		local point = film.Points[index]
		if not point or (index == #film.Points and not film.Loop) then
			return if point and point.Hold > 0 then `+{seconds(point.Hold)}` else ""
		end
		return if point.Hold > 0 then `{seconds(point.Time)} +{seconds(point.Hold)}` else seconds(point.Time)
	end)
	local pop = Motion.spring(scope, if Motion.Reduced:get() then 1 else 0.6, Motion.Pop)
	pop:To(1)
	New(scope, "Frame", {
		Name = "Face",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(36, 32),
		BackgroundColor3 = Motion.follow(scope, fill, Motion.Hover),
		BackgroundTransparency = 0,
		Parent = root,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		Shape.padding(scope, 0, 2.5),
		Shape.row(scope, 1.5, { HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		New(scope, "UIScale", {
			Scale = State.computed(
				scope,
				{ pop.Value, interaction.Scale },
				function(popped: number, pressed: number)
					return popped * pressed
				end
			),
		}),
		Label(scope, {
			Text = tostring(index),
			Font = "SemiBold",
			Size = "Small",
			Props = { Name = "Number", LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = time,
			Size = "Tiny",
			Color = "Secondary",
			Props = {
				Name = "Time",
				LayoutOrder = 2,
				Visible = State.computed(scope, { time }, function(text)
					return text ~= ""
				end),
			},
		}) :: Instance,
	})
	return root
end

--- All points in a row that scrolls, or what to do while there are none.
local function strip(scope: Scope.Scope, options: Options, order: number): Frame
	local numbers = State.computed(scope, { options.Film }, function(film: FilmPath.Film)
		local list = {}
		for index in film.Points do
			list[index] = index
		end
		return list
	end)
	local isEmpty = State.computed(scope, { options.Film }, function(film: FilmPath.Film)
		return #film.Points == 0
	end)
	local list: ScrollingFrame = New(scope, "ScrollingFrame", {
		Name = "Points",
		Size = UDim2.fromScale(1, 1),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 0,
	}, { Shape.row(scope, 1) })
	Each(scope, numbers, function(index: number)
		return index
	end, function(entry)
		local button = chip(entry.Scope, options, entry)
		button.Parent = list
		-- The newest one is seen.
		entry.Scope:Add(task.defer(function()
			list.CanvasPosition = Vector2.new(math.max(0, list.AbsoluteCanvasSize.X - list.AbsoluteSize.X), 0)
		end))
		return nil
	end)
	return New(scope, "Frame", {
		Name = "Strip",
		LayoutOrder = order,
		Size = UDim2.fromOffset(0, Theme.TOUCH_TARGET),
	}, {
		Shape.fill(scope),
		list,
		Label(scope, {
			Text = "Fly where the film begins and add a point there.",
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "Empty", Size = UDim2.fromScale(1, 1), Visible = isEmpty, TextWrapped = true },
		}) :: Instance,
	})
end

local function iconButton(
	scope: Scope.Scope,
	icon: Icon.Name,
	label: string,
	order: number,
	press: () -> (),
	isLit: State.State<boolean>?
): Frame
	local lit = isLit or State.value(false)
	return New(scope, "Frame", {
		Name = label,
		LayoutOrder = order,
		Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
	}, {
		New(scope, "Frame", {
			Name = "Lit",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -4, 0, 36),
			BackgroundColor3 = Theme.color("Selected"),
			BackgroundTransparency = Motion.follow(
				scope,
				State.computed(scope, { lit }, function(on)
					return if on then 0 else 1
				end),
				Motion.Hover
			),
		}, { Shape.corner(scope, "Control") }),
		IconButton(scope, {
			Icon = icon,
			Label = label,
			IconSize = 18,
			OnActivated = press,
			Props = { Size = UDim2.fromScale(1, 1) },
		}) :: Instance,
	})
end

--- The page about the point that is chosen.
local function pointPage(scope: Scope.Scope, options: Options, index: number): Frame
	local point = State.computed(scope, { options.Film }, function(film: FilmPath.Film)
		return film.Points[index] or film.Points[1]
	end)
	local function field(
		name: string,
		title: string,
		order: number,
		min: number,
		max: number,
		step: number
	): Frame
		return titled(
			scope,
			title,
			order,
			124,
			NumberField(scope, {
				Value = State.computed(scope, { point }, function(now: any): any
					return if now then now[name] else min
				end),
				Min = min,
				Max = max,
				Step = step,
				Show = seconds,
				OnChanged = function(value)
					if type(value) == "number" and value == value then
						options.OnChangePoint(index, { [name] = math.clamp(value, min, max) })
					end
				end,
			}) :: Instance
		)
	end
	local tools: Frame = New(scope, "Frame", {
		Name = "Tools",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, Theme.TOUCH_TARGET),
	}, {
		Shape.row(scope, 1),
		Button(scope, {
			Label = "Move here",
			OnActivated = function()
				options.OnMoveHere(index)
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		iconButton(scope, "Eye", "Look from this point", 2, function()
			options.OnLook(index)
		end),
		iconButton(scope, "ChevronLeft", "Earlier", 3, function()
			options.OnReorder(index, -1)
		end),
		iconButton(scope, "ChevronRight", "Later", 4, function()
			options.OnReorder(index, 1)
		end),
		iconButton(scope, "Trash", "Remove this point", 5, function()
			options.OnRemove(index)
		end),
	})
	return flow(scope, {
		field("Time", "To the next point", 1, FilmPath.MIN_TIME, FilmPath.MAX_TIME, 0.5),
		field("Hold", "Rests here", 2, 0, FilmPath.MAX_HOLD, 0.5),
		tools,
	})
end

local function lensPage(scope: Scope.Scope, options: Options): Frame
	local half = UDim2.new(0.5, -4, 0, Theme.TOUCH_TARGET)
	return flow(scope, {
		Slider(scope, {
			Label = "Zoom",
			Value = options.Fov,
			Min = FilmPath.MIN_FOV,
			Max = FilmPath.MAX_FOV,
			Step = 1,
			Usual = 70,
			Show = function(value)
				return `{math.round(value)}°`
			end,
			OnChanged = function(value)
				options.Fov:set(value)
			end,
			Props = { LayoutOrder = 1, Size = half },
		}) :: Instance,
		Slider(scope, {
			Label = "Tilt",
			Value = options.Roll,
			Min = -90,
			Max = 90,
			Step = 1,
			Usual = 0,
			Show = function(value)
				return `{math.round(value)}°`
			end,
			OnChanged = function(value)
				options.Roll:set(value)
			end,
			Props = { LayoutOrder = 2, Size = half },
		}) :: Instance,
	})
end

local function movesPage(scope: Scope.Scope, options: Options): Frame
	local children: { Instance } = {}
	for order, move in MOVES do
		table.insert(
			children,
			Button(scope, {
				Label = move.Label,
				OnActivated = function()
					options.OnMake(move.Id)
				end,
				Props = { LayoutOrder = order },
			}) :: Instance
		)
	end
	table.insert(
		children,
		Label(scope, {
			Text = State.computed(scope, { options.SubjectId }, function(userId: number)
				local who = if userId ~= 0 then Players:GetPlayerByUserId(userId) else nil
				return if who
					then `From here, around or towards {who.DisplayName}. It takes the place of the points.`
					else "From here, around or towards what is in the middle. It takes the place of the points."
			end),
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { LayoutOrder = 9 },
		}) :: Instance
	)
	return flow(scope, children)
end

local function followPage(scope: Scope.Scope, options: Options): Frame
	local people = State.value({} :: { Select.Item })
	local function read()
		local own = Players.LocalPlayer :: Player
		local list: { Select.Item } = {
			{ Id = "0", Label = "Nobody" },
			{ Id = tostring(own.UserId), Label = `{own.DisplayName} (you)` },
		}
		for _, player in Players:GetPlayers() do
			if player ~= own then
				table.insert(list, { Id = tostring(player.UserId), Label = player.DisplayName })
			end
		end
		people:set(list)
	end
	read()
	scope:Connect(Players.PlayerAdded, read)
	scope:Connect(Players.PlayerRemoving, function()
		task.defer(function()
			if not scope:IsDestroyed() then
				read()
			end
		end)
	end)
	local isSomebody = State.computed(scope, { options.SubjectId }, function(userId)
		return userId ~= 0
	end)
	return flow(scope, {
		titled(
			scope,
			"Whom the camera follows",
			1,
			210,
			Select(scope, {
				Items = people,
				Selected = State.computed(scope, { options.SubjectId }, tostring),
				OnSelected = function(id)
					options.OnFollow(tonumber(id) or 0)
				end,
			}) :: Instance
		),
		New(scope, "Frame", {
			Name = "How",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromOffset(230, 0),
			Visible = isSomebody,
		}, {
			Choices(scope, {
				Items = FOLLOWING,
				Several = State.computed(scope, { options.Film }, function(film: any)
					local chosen = {}
					for _, name in { "Aim", "Along" } do
						if film[name] then
							table.insert(chosen, name)
						end
					end
					return chosen
				end),
				OnSelected = function(id)
					local film: any = options.Film:get()
					if id == "Along" then
						options.OnAlong(not film.Along)
					else
						options.OnChange({ Aim = not film.Aim })
					end
				end,
			}) :: Instance,
		}),
		Label(scope, {
			Text = "Look at somebody, or let the points go where they go.",
			Size = "Small",
			Color = "Secondary",
			Props = {
				LayoutOrder = 3,
				Visible = State.computed(scope, { isSomebody }, function(is)
					return not is
				end),
			},
		}) :: Instance,
	})
end

local function playPage(scope: Scope.Scope, options: Options): Frame
	return flow(scope, {
		Choices(scope, {
			Items = SWITCHES,
			Several = State.computed(scope, { options.Film }, function(film: any)
				local on = {}
				for _, item in SWITCHES do
					if film[item.Id] then
						table.insert(on, item.Id)
					end
				end
				return on
			end),
			OnSelected = function(id)
				options.OnChange({ [id] = not (options.Film:get() :: any)[id] })
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		Slider(scope, {
			Label = "Speed",
			Value = State.computed(scope, { options.Film }, function(film: FilmPath.Film)
				return film.Speed
			end),
			Min = FilmPath.MIN_SPEED,
			Max = FilmPath.MAX_SPEED,
			Step = 0.25,
			Usual = 1,
			Show = function(value)
				return `{value}x`
			end,
			OnChanged = function(value)
				options.OnChange({ Speed = value })
			end,
			Props = { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, Theme.TOUCH_TARGET) },
		}) :: Instance,
	})
end

local function filmsPage(scope: Scope.Scope, options: Options, isLow: boolean): Frame
	local text = State.value(options.Name:get())
	scope:Add(options.Name:onChange(function(name)
		text:set(name)
	end))
	local isBusy = State.value(false)
	local function save()
		local name = string.match(text:get(), "^%s*(.-)%s*$") :: string
		if name == "" or isBusy:get() then
			return
		end
		isBusy:set(true)
		options.OnSave(name)
		isBusy:set(false)
	end
	local isSaved = State.computed(
		scope,
		{ options.Name, options.Saved },
		function(name: string, saved: { string })
			return name ~= "" and table.find(saved, name) ~= nil
		end
	)
	--- Whether it would take the place of another one, whose name can be written in another way.
	local isTaken = State.computed(
		scope,
		{ text, options.Name, options.Saved },
		function(typed: string, name: string, saved: { string })
			local wanted = string.lower(string.match(typed, "^%s*(.-)%s*$") :: string)
			if wanted == string.lower(name) then
				return false
			end
			for _, other in saved do
				if string.lower(other) == wanted then
					return true
				end
			end
			return false
		end
	)
	local children: { Instance } = {}
	if Session.CanUse("removefilm") then
		table.insert(
			children,
			New(scope, "Frame", {
				Name = "Save",
				LayoutOrder = 1,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromOffset(270, 0),
			}, {
				Shape.row(scope, 1.5),
				New(
					scope,
					"Frame",
					{ Name = "Name", LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y },
					{
						Shape.fill(scope),
						TextField(scope, {
							Text = text,
							Placeholder = "Name of the film",
							MaxLength = MAX_NAME,
							OnSubmit = function()
								task.spawn(save)
							end,
						}).Root :: Instance,
					}
				),
				Button(scope, {
					Label = State.computed(scope, { isTaken }, function(taken: boolean): string
						return if taken then "Replace" else "Save"
					end),
					Disabled = State.computed(
						scope,
						{ text, options.Film, isBusy },
						function(name: string, film: FilmPath.Film, busy)
							return busy or #film.Points < 2 or string.match(name, "%S") == nil
						end
					),
					OnActivated = function()
						task.spawn(save)
					end,
					Props = { LayoutOrder = 2 },
				}) :: Instance,
			})
		)
	end
	if Session.CanUse("playfilm") then
		table.insert(
			children,
			Button(scope, {
				Label = "Show to others",
				Variant = "ghost",
				OnActivated = function()
					options.OnShow(options.Name:get())
				end,
				Props = { LayoutOrder = 2, Visible = isSaved },
			}) :: Instance
		)
	end
	if Session.CanUse("removefilm") then
		table.insert(
			children,
			Button(scope, {
				Label = "Delete",
				Variant = "ghost",
				OnActivated = function()
					options.OnDelete(options.Name:get())
				end,
				Props = { LayoutOrder = 3, Visible = isSaved },
			}) :: Instance
		)
	end
	local items = State.computed(scope, { options.Saved }, function(names: { string })
		local list: { Choices.Item } = {}
		for _, name in names do
			table.insert(list, { Id = name, Label = name })
		end
		return list
	end)
	table.insert(
		children,
		New(scope, "ScrollingFrame", {
			Name = "Saved",
			LayoutOrder = 8,
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, {
			New(scope, "UISizeConstraint", { MaxSize = Vector2.new(math.huge, if isLow then 50 else 112) }),
			Choices(scope, {
				Items = items,
				Selected = options.Name,
				OnSelected = function(id)
					options.OnOpen(id)
				end,
			}) :: Instance,
		})
	)
	table.insert(
		children,
		Label(scope, {
			Text = "No film has been saved in this place yet.",
			Size = "Small",
			Color = "Secondary",
			Props = {
				LayoutOrder = 9,
				Visible = State.computed(scope, { options.Saved }, function(names: { string })
					return #names == 0
				end),
			},
		}) :: Instance
	)
	return flow(scope, children)
end

return function(scope: Scope.Scope, options: Options): Sheet.Sheet
	local page = State.value("" :: Page)
	local function toggle(which: Page): () -> ()
		return function()
			options.Selected:set(0)
			page:set(if page:get() == which then "" else which)
		end
	end
	local function isOn(inside: Scope.Scope, which: Page): State.State<boolean>
		return State.computed(inside, { page, options.Selected }, function(current, selected)
			return current == which and selected == 0
		end)
	end

	local sheet: Sheet.Sheet
	sheet = Sheet(scope, {
		Name = "KeystoneFilm",
		Width = WIDTH,
		Shown = options.IsEditing,
		Build = function(inside, content, isLow)
			local isNarrow = Device.Viewport:get().X < NARROW
			local addButton = Button(inside, {
				Label = "Add point",
				Icon = "Plus",
				Variant = "primary",
				OnActivated = options.OnAdd,
				Props = { LayoutOrder = 3 },
			}) :: TextButton
			local ready = State.computed(inside, { options.Film }, function(film: FilmPath.Film)
				return #film.Points >= 2
			end)
			local play: Frame = New(inside, "Frame", {
				Name = "Play",
				LayoutOrder = 1,
				Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
				BackgroundColor3 = Motion.follow(
					inside,
					State.computed(
						inside,
						{ ready, Theme.color("Accent"), Theme.color("Raised") },
						function(isReady, accent: Color3, rest: Color3): Color3
							return if isReady then accent else rest
						end
					),
					Motion.Hover
				),
				BackgroundTransparency = 0,
			}, {
				Shape.corner(inside, "Round"),
				IconButton(inside, {
					Icon = "Play",
					Label = "Play the film",
					IconSize = 20,
					Color = "Secondary",
					LitColor = "Text",
					Radius = "Round",
					OnActivated = options.OnPlay,
					Props = {
						Size = UDim2.fromScale(1, 1),
						Visible = State.computed(inside, { ready }, function(isReady)
							return not isReady
						end),
					},
				}) :: Instance,
				IconButton(inside, {
					Icon = "Play",
					Label = "Play the film",
					IconSize = 20,
					Color = "OnPrimary",
					LitColor = "OnPrimary",
					Radius = "Round",
					OnActivated = options.OnPlay,
					Props = { Size = UDim2.fromScale(1, 1), Visible = ready },
				}) :: Instance,
			})
			local tools: { Instance } = {
				iconButton(inside, "Undo", "Take back the last change", 4, options.OnUndo),
				iconButton(inside, "Camera", "Zoom and tilt", 5, toggle("lens"), isOn(inside, "lens")),
				iconButton(inside, "Orbit", "Ready-made moves", 6, toggle("moves"), isOn(inside, "moves")),
				iconButton(inside, "Person", "Follow somebody", 7, toggle("follow"), isOn(inside, "follow")),
				iconButton(inside, "Gear", "How it plays", 8, toggle("play"), isOn(inside, "play")),
				iconButton(inside, "Film", "Saved films", 9, toggle("films"), isOn(inside, "films")),
				iconButton(inside, "Close", "Close", 10, options.OnClose),
			}
			inside:Add(options.CanUndo:observe(function(can: boolean)
				(tools[1] :: Frame).Visible = can
			end))
			Shape.padding(inside, 1.5, 2).Parent = content
			Shape.column(inside, 1).Parent = content
			local function row(name: string, order: number, children: { Instance }): Frame
				return New(inside, "Frame", {
					Name = name,
					LayoutOrder = order,
					Size = UDim2.new(1, 0, 0, Theme.TOUCH_TARGET),
					Parent = content,
				}, { Shape.row(inside, if isNarrow then 0 else 1), table.unpack(children) })
			end
			if isNarrow then
				local points = strip(inside, options, 2)
				addButton.LayoutOrder = 3
				row("Top", 1, {
					play,
					New(inside, "Frame", { Size = UDim2.fromOffset(6, 1), LayoutOrder = 1 }),
					points,
					addButton,
				})
				local bottom = row("Tools", 2, tools)
				local layout = bottom:FindFirstChildOfClass("UIListLayout") :: UIListLayout
				layout.HorizontalFlex = Enum.UIFlexAlignment.SpaceBetween
			else
				row("Top", 1, { play, strip(inside, options, 2), addButton, table.unpack(tools) })
			end

			local hints: Frame = New(inside, "Frame", {
				Name = "Hints",
				LayoutOrder = 4,
				Size = UDim2.new(1, 0, 0, 20),
				ClipsDescendants = true,
				Visible = State.computed(
					inside,
					{ Device.Input, page, options.Selected },
					function(input, current, selected)
						return input ~= "touch" and not isLow and current == "" and selected == 0
					end
				),
				Parent = content,
			}, { Shape.row(inside, 3, { HorizontalAlignment = Enum.HorizontalAlignment.Center }) })
			for order, hint in
				{
					{ "P", "X", "Set a point" },
					{ "Space", "R1", "Play" },
					{ "Right mouse", "Right stick", "Look" },
					{ "Q E", "B A", "Down and up" },
					{ "Z C", "D-pad", "Tilt" },
					{ "Shift", "Y", "Faster", "Use the buttons" },
				} :: { { string } }
			do
				KeyHint(inside, {
					Key = State.computed(inside, { Device.Input }, function(input)
						return if input == "gamepad" then hint[2] else hint[1]
					end),
					Label = State.computed(inside, { Device.Input }, function(input)
						return if input == "gamepad" then hint[4] or hint[3] else hint[3]
					end),
					Props = { LayoutOrder = order, Parent = hints },
				})
			end

			local shown = inside:Child()
			inside:Add(
				State.computed(inside, { page, options.Selected }, function(current: string, selected: number)
					return if selected > 0 then `point{selected}` else current
				end):observe(function(which: string)
					shown:Clear()
					local selected = options.Selected:get()
					local body: Frame? = if selected > 0
						then pointPage(shown, options, selected)
						elseif which == "lens" then lensPage(shown, options)
						elseif which == "moves" then movesPage(shown, options)
						elseif which == "follow" then followPage(shown, options)
						elseif which == "play" then playPage(shown, options)
						elseif which == "films" then filmsPage(shown, options, isLow)
						else nil
					if body then
						body.LayoutOrder = 5
						Shape.padding(shown, 0.5, 0.5, 1).Parent = body
						body.Parent = content
					end
				end)
			)
			return addButton
		end,
	})
	return sheet
end
