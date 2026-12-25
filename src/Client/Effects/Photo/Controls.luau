--!strict
--[[
	The card of photo mode: tabs for what the picture looks like, and buttons to take it, to hide the card, and to stop.
	After a picture was taken there is another card with what can be done with it.
]]

local Client = script.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Choices = require(Client.Components.Choices)
local Device = require(Client.Core.Device)
local FilmPath = require(Client.Parent.Shared.FilmPath)
local IconButton = require(Client.Components.IconButton)
local KeyHint = require(Client.Components.KeyHint)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Poses = require(script.Parent.Poses)
local Samples = require(script.Parent.Samples)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Sheet = require(script.Parent.Parent.Lens.Sheet)
local Shutter = require(script.Parent.Shutter)
local Slider = require(Client.Components.Slider)
local State = require(Client.Core.State)
local Tabs = require(Client.Components.Tabs)
local Theme = require(Client.Theme)

--- "edit" is as usual, "hidden" without the card, "shoot" while the picture is taken, and "shot" once there is one.
export type Mode = "edit" | "hidden" | "shoot" | "shot"

export type Options = {
	Mode: State.State<Mode>,
	Page: State.State<string>,
	Shot: State.State<Capture?>,
	IsSafe: boolean,
	HasOwn: boolean,
	Filter: State.State<string>,
	Strength: State.State<number>,
	Fov: State.State<number>,
	Roll: State.State<number>,
	Blur: State.State<number>,
	Hour: State.State<number>,
	Exposure: State.State<number>,
	Others: State.State<boolean>,
	Names: State.State<boolean>,
	Pose: State.State<string>,
	Share: State.State<number>,
	Frame: State.State<string>,
	Grid: State.State<boolean>,
	Vignette: State.State<number>,

	OnPose: (name: string) -> (),
	OnFace: () -> (),
	OnResetLight: () -> (),
	OnTake: () -> (),
	OnHide: () -> (),
	OnClose: () -> (),
	OnSave: () -> (),
	OnShare: () -> (),
	OnDiscard: () -> (),
}

local WIDTH, SHOT_WIDTH = 796, 380
--- A card narrower than this has two rows of buttons.
local NARROW = 560
--- Sliders next to each other are at least so wide.
local SLIDER = 170

local PAGES: { Tabs.Item } = {
	{ Id = "look", Label = "Look" },
	{ Id = "camera", Label = "Lens" },
	{ Id = "light", Label = "Light" },
	{ Id = "people", Label = "People" },
	{ Id = "frame", Label = "Frame" },
}
local FRAMES: { Choices.Item } = {
	{ Id = "none", Label = "None" },
	{ Id = "wide", Label = "Cinema" },
	{ Id = "square", Label = "Square" },
	{ Id = "print", Label = "Print" },
}

local SHOWN: { Choices.Item } =
	{ { Id = "Others", Label = "Other people" }, { Id = "Names", Label = "Names" } }
local LINES: { Choices.Item } = { { Id = "grid", Label = "Lines to compose, not in the photo" } }

local Controls = {}

local function percent(value: number): string
	return `{math.round(value * 100)}%`
end
local function degrees(value: number): string
	return `{math.round(value)}°`
end
--- "6:30 PM"
local function clock(value: number): string
	local minutes = math.round(value * 60) % 1440
	local hour = minutes // 60
	return string.format("%d:%02d %s", (hour + 11) % 12 + 1, minutes % 60, if hour < 12 then "AM" else "PM")
end

local function flow(scope: Scope.Scope, children: { Instance }): Frame
	return New(scope, "Frame", {
		Name = "Page",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, {
		Shape.row(scope, 2, { Wraps = true }),
		table.unpack(children),
	})
end

--- Sliders that share the width.
--- Beside is what is left for something next to them.
local function sliders(scope: Scope.Scope, order: number, list: { Slider.Options }, beside: number?): Frame
	local row = New(scope, "Frame", {
		Name = "Sliders",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, -(beside or 0), 0, 0),
	}, { Shape.row(scope, 2, { Wraps = true }) })
	for index, options in list do
		local slider = Slider(scope, options)
		slider.LayoutOrder = index
		slider.Size = UDim2.fromOffset(SLIDER, Theme.TOUCH_TARGET)
		New(scope, "UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill, Parent = slider })
		slider.Parent = row
	end
	return row
end

local function set(state: State.State<number>): (value: number) -> ()
	return function(value)
		state:set(value)
	end
end

local pages: { [string]: (scope: Scope.Scope, options: Options, isLow: boolean) -> Frame } = {}

function pages.look(scope, options, isLow)
	local isOn = State.computed(scope, { options.Filter }, function(id)
		return id ~= "none"
	end)
	local strength = sliders(scope, 2, {
		{
			Label = "Strength",
			Value = options.Strength,
			Min = 0,
			Max = 1,
			Step = 0.05,
			Show = percent,
			OnChanged = set(options.Strength),
		},
	})
	scope:Add(isOn:observe(function(on)
		strength.Visible = on
	end))
	return flow(scope, {
		Samples(scope, options.Filter, options.Strength, isLow, { LayoutOrder = 1 }) :: Instance,
		strength,
	})
end

function pages.camera(scope, options)
	return flow(scope, {
		sliders(scope, 1, {
			{
				Label = "Zoom",
				Value = options.Fov,
				Min = FilmPath.MIN_FOV,
				Max = FilmPath.MAX_FOV,
				Step = 1,
				Usual = 70,
				Show = degrees,
				OnChanged = set(options.Fov),
			},
			{
				Label = "Tilt",
				Value = options.Roll,
				Min = -90,
				Max = 90,
				Step = 1,
				Usual = 0,
				Show = degrees,
				OnChanged = set(options.Roll),
			},
			{
				Label = "Blur",
				Value = options.Blur,
				Min = 0,
				Max = 1,
				Step = 0.05,
				Show = percent,
				OnChanged = set(options.Blur),
			},
		}),
		Label(scope, {
			Text = State.computed(scope, { Device.Input }, function(input)
				return if input == "touch"
					then "Tap what should be sharp."
					elseif input == "gamepad" then "Press L1 for what is in the middle to be sharp."
					else "Click what should be sharp."
			end),
			Size = "Small",
			Color = "Secondary",
			Props = { LayoutOrder = 2 },
		}) :: Instance,
	})
end

function pages.light(scope, options)
	return flow(scope, {
		sliders(scope, 1, {
			{
				Label = "Time of day",
				Value = options.Hour,
				Min = 0,
				Max = 24,
				Step = 0.25,
				Show = clock,
				OnChanged = set(options.Hour),
			},
			{
				Label = "Brightness",
				Value = options.Exposure,
				Min = -2,
				Max = 2,
				Step = 0.1,
				Usual = 0,
				Show = function(value)
					return string.format("%+.1f", value)
				end,
				OnChanged = set(options.Exposure),
			},
		}, 100),
		Button(scope, {
			Label = "As it is",
			OnActivated = options.OnResetLight,
			Props = { LayoutOrder = 2 },
		}) :: Instance,
	})
end

function pages.people(scope, options)
	local children: { Instance } = {}
	table.insert(
		children,
		Choices(scope, {
			Items = SHOWN,
			Several = State.computed(scope, { options.Others, options.Names }, function(others, names)
				local on = {}
				if others then
					table.insert(on, "Others")
				end
				if names then
					table.insert(on, "Names")
				end
				return on
			end),
			OnSelected = function(id)
				local state = if id == "Others" then options.Others else options.Names
				state:set(not state:get())
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance
	)
	if options.HasOwn then
		local items: { Choices.Item } = { { Id = "", Label = "As I stood" } }
		for _, pose in Poses.List do
			table.insert(items, { Id = pose.Id, Label = pose.Label })
		end
		table.insert(
			children,
			Choices(scope, {
				Items = items,
				Selected = options.Pose,
				OnSelected = function(id)
					options.OnPose(id)
				end,
				Props = { LayoutOrder = 2 },
			}) :: Instance
		)
		local moment = sliders(scope, 3, {
			{
				Label = "Moment of the pose",
				Value = options.Share,
				Min = 0,
				Max = 1,
				Step = 0.02,
				Show = percent,
				OnChanged = set(options.Share),
			},
		}, 150)
		scope:Add(options.Pose:observe(function(name)
			moment.Visible = name ~= ""
		end))
		table.insert(children, moment)
		table.insert(
			children,
			Button(scope, {
				Label = "Look at camera",
				OnActivated = options.OnFace,
				Props = { LayoutOrder = 4 },
			}) :: Instance
		)
	end
	return flow(scope, children)
end

function pages.frame(scope, options)
	return flow(scope, {
		Choices(scope, {
			Items = FRAMES,
			Selected = options.Frame,
			OnSelected = function(id)
				options.Frame:set(id)
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		sliders(scope, 2, {
			{
				Label = "Darker edges",
				Value = options.Vignette,
				Min = 0,
				Max = 1,
				Step = 0.05,
				Show = percent,
				OnChanged = set(options.Vignette),
			},
		}),
		Choices(scope, {
			Items = LINES,
			Several = State.computed(scope, { options.Grid }, function(on): { string }
				return if on then { "grid" } else {}
			end),
			OnSelected = function()
				options.Grid:set(not options.Grid:get())
			end,
			Props = { LayoutOrder = 3 },
		}) :: Instance,
	})
end

local function tool(scope: Scope.Scope, order: number, options: IconButton.Options): Frame
	options.IconSize = 18
	options.Props = { Size = UDim2.fromScale(1, 1) }
	return New(scope, "Frame", {
		Name = options.Label,
		LayoutOrder = order,
		Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
	}, { IconButton(scope, options) :: Instance })
end

--- What can be done with a picture that was taken.
local function shotCard(scope: Scope.Scope, options: Options)
	local mayShare = State.value(false)
	scope:Add(task.spawn(function()
		local may = Shutter.MayShare()
		if not scope:IsDestroyed() then
			mayShare:set(may)
		end
	end))
	Sheet(scope, {
		Name = "KeystonePhotoTaken",
		Width = SHOT_WIDTH,
		Shown = State.computed(scope, { options.Mode }, function(mode)
			return mode == "shot"
		end),
		Build = function(inside, content)
			Shape.padding(inside, 3, 3).Parent = content
			Shape.column(inside, 2.5).Parent = content
			Label(inside, {
				Text = "Your photo",
				Font = "SemiBold",
				Size = "Title",
				Props = { LayoutOrder = 1, Parent = content },
			})
			Label(inside, {
				Text = "Roblox asks before anything is saved or shared.",
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { LayoutOrder = 2, Parent = content },
			})
			local save = Button(inside, {
				Label = "Save",
				Variant = "primary",
				OnActivated = options.OnSave,
				Props = { LayoutOrder = 1 },
			}) :: TextButton
			New(inside, "Frame", {
				Name = "Buttons",
				LayoutOrder = 3,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = content,
			}, {
				Shape.row(inside, 2, { Wraps = true }),
				save,
				Button(inside, {
					Label = "Share",
					OnActivated = options.OnShare,
					Props = { LayoutOrder = 2, Visible = mayShare },
				}) :: Instance,
				Button(inside, {
					Label = "Take another",
					Variant = "ghost",
					OnActivated = options.OnDiscard,
					Props = { LayoutOrder = 3 },
				}) :: Instance,
			})
			return save
		end,
	})
end

function Controls.new(scope: Scope.Scope, options: Options)
	Sheet(scope, {
		Name = "KeystonePhoto",
		Width = WIDTH,
		Shown = State.computed(scope, { options.Mode }, function(mode)
			return mode == "edit"
		end),
		Build = function(inside, content, isLow)
			local isNarrow = Device.Viewport:get().X < NARROW
			Shape.padding(inside, 1.5, 2).Parent = content
			Shape.column(inside, 1).Parent = content
			local tabs = Tabs(inside, {
				Items = PAGES,
				Selected = options.Page,
				OnSelected = function(id)
					options.Page:set(id)
				end,
				Stretch = isNarrow,
				Props = {
					LayoutOrder = 1,
					Size = UDim2.new(if isNarrow then 1 else 0, 0, 0, Theme.TOUCH_TARGET),
				},
			})
			local takeButton = Button(inside, {
				Label = "Take photo",
				Icon = "Camera",
				Variant = "primary",
				OnActivated = options.OnTake,
				Props = { LayoutOrder = 3 },
			}) :: TextButton
			local tools: { Instance } = {
				takeButton,
				tool(inside, 4, { Icon = "Eye", Label = "Hide the buttons", OnActivated = options.OnHide }),
				tool(
					inside,
					5,
					{ Icon = "Close", Label = "Leave photo mode", OnActivated = options.OnClose }
				),
			}
			local function row(name: string, order: number, children: { Instance }): Frame
				return New(inside, "Frame", {
					Name = name,
					LayoutOrder = order,
					Size = UDim2.new(1, 0, 0, Theme.TOUCH_TARGET),
					Parent = content,
				}, { Shape.row(inside, 1), table.unpack(children) })
			end
			local safety = Label(inside, {
				Text = if options.IsSafe
					then "Only your screen stands still. Your character is safe."
					else "Only your screen stands still. Your character can be hurt.",
				Size = "Tiny",
				Color = if options.IsSafe then "Secondary" else "Warning",
				Wrapped = isNarrow,
				Props = { Name = "Safety", LayoutOrder = 2 },
			}) :: TextLabel
			if isNarrow then
				local spring = New(
					inside,
					"Frame",
					{ Name = "Words", LayoutOrder = 1, Size = UDim2.fromOffset(0, 32) },
					{
						Shape.fill(inside),
						safety,
					}
				)
				row("Tools", 1, { spring, table.unpack(tools) })
				tabs.LayoutOrder = 2
				tabs.Parent = content
			else
				Shape.fill(inside).Parent = tabs
				row("Top", 1, { tabs, table.unpack(tools) })
			end

			local shown = inside:Child()
			inside:Add(options.Page:observe(function(page)
				shown:Clear()
				local body = pages[page](shown, options, isLow)
				body.LayoutOrder = 3
				Shape.padding(shown, 0.5, 0.5, 1).Parent = body
				body.Parent = content
			end))

			if not isNarrow and not isLow then
				local hints: Frame = New(inside, "Frame", {
					Name = "Hints",
					LayoutOrder = 4,
					Size = UDim2.new(1, 0, 0, 20),
					ClipsDescendants = true,
					Parent = content,
				}, { Shape.row(inside, 3) })
				safety.LayoutOrder = 0
				safety.Parent = hints
				for order, hint in
					{
						{ "Space", "R1", "Take" },
						{ nil, "L1", "Focus" },
						{ nil, "Y", "Use the buttons" },
						{ "H", nil, "Hide" },
						{ "Right mouse", "Right stick", "Look" },
					} :: { { any } }
				do
					KeyHint(inside, {
						Key = State.computed(inside, { Device.Input }, function(input)
							return if input == "gamepad" then hint[2] or "" else hint[1] or ""
						end),
						Label = hint[3],
						Props = {
							LayoutOrder = order,
							Parent = hints,
							Visible = State.computed(inside, { Device.Input }, function(input)
								return input ~= "touch" and hint[if input == "gamepad" then 2 else 1] ~= nil
							end),
						},
					})
				end
			end
			return takeButton
		end,
	})
	shotCard(scope, options)
end

return Controls
