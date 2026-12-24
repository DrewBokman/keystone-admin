--!strict
--[[
	A window that floats over the game: the command bar, panel, listings and dialogs.

		local window = Floating(scope, {
			Layer = layer,
			Name = "Listing",
			Open = open,                    -- a state, which decides
			Width = 480,
			Height = contentHeight,         -- a state or number, what it would like
			From = Windows.ListingFrom,     -- grows out of there and returns to it
			OnDismiss = close,
		})
		title.Parent = window.Body

	It owns opening and closing, dragging, pulling its sides and corners to another size where Resize allows
	it, and staying on screen when that is resized or a keyboard appears. Opening while it closes, or the reverse, carries on from where it is.

	On phones it is a sheet that slides up from the bottom, as wide as the screen, and is dragged
	down to dismiss. Give Sheet = false to windows that aren't.
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Edges = require(script.Parent.Edges)
local Fade = require(Client.Components.Fade)
local Input = require(Client.Core.Input)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local SceneBlur = require(script.Parent.SceneBlur)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Theme = require(Client.Theme)

--- May lie above the layer, in the top bar.
export type Place = (available: Vector2, size: Vector2) -> Vector2

export type Resize = {
	--- The size that the player gave it, instead of Width and Height, or nil. Give a state from a store.
	Size: State.State<Vector2?>,
	--- It can't be made smaller than this.
	Least: Vector2,
}

export type Options = {
	Layer: ScreenGui,
	Name: string,
	Open: State.State<boolean>,
	--- What it would like. Kept inside the screen.
	Width: State.Can<number>,
	Height: State.Can<number>,
	--- Where the top left corner of a window of this size goes. Centred without it. As a state, the window
	--- moves when it changes.
	Place: State.Can<Place>?,
	--- How far the player has dragged it from there. Give a state from a store to have it kept
	--- when the interface is built again.
	Moved: State.State<Vector2>?,
	--- Lets the player change its size, unless it is a sheet. Two presses on a side bring back the usual one.
	Resize: Resize?,
	--- Whether it is a sheet on phones. Defaults to true.
	Sheet: boolean?,
	--- Middle of what opened it, on the screen.
	From: State.State<Vector2?>?,
	--- Where it comes from when nothing opened it, in pixels from its place, and how large it
	--- is there.
	Offset: Vector2?,
	Scale: number?,
	--- Dims the game behind and catches clicks outside. Sheets always do.
	Modal: boolean?,
	--- How it opens. Defaults to Motion.Open.
	Preset: Motion.Preset?,
	--- See Components/Blur.luau.
	BlurRank: number?,
	--- What to select first when the player uses a gamepad.
	Focus: (() -> GuiObject?)?,
	--- The player pressed B on a gamepad, clicked outside or dragged a sheet down.
	OnDismiss: (() -> ())?,
	--- It has finished closing and is hidden.
	OnClosed: (() -> ())?,
}

export type Floating = {
	--- The window itself. Parent contents to Body instead.
	Root: GuiObject,
	--- Fills the window and clips what is inside.
	Body: Frame,
	--- Whether it is a sheet at the moment.
	Sheet: State.State<boolean>,
	--- Bottom of the window below the top of its layer, once it is in place.
	Bottom: State.State<number>,
	--- Lets the player move the window, or dismiss the sheet, by dragging something in it.
	DragFrom: (handle: GuiObject) -> (),
	--- Shakes it to say no.
	Shake: () -> (),
}

--- Space always kept between a window and the edges of the screen.
local MARGIN = 8
--- A sheet on a phone held sideways isn't wider than this, so that lines stay readable.
local SHEET_WIDTH = 640
--- Space that a sheet leaves at the top.
local SHEET_GAP = 12
--- A sheet goes on below the edge of the screen, for when it bounces.
local OVERHANG = 80
--- Height of the strip with the grab handle.
local GRAB = 20
--- A sheet dragged this part of its height, or thrown faster than this, goes away.
local DISMISS_PART = 0.35
local DISMISS_SPEED = 700
--- Seconds within which a second press on a side brings back the usual size.
local TWICE_SECONDS = 0.35
--- How large a window is at the thing that opened it.
local ORIGIN_SCALE = 0.2
--- Above the default priority, so B closes a window before the game reacts to it.
local DISMISS_PRIORITY = Enum.ContextActionPriority.High.Value

local PRESET_SHEET: Motion.Preset = { Speed = 22, Bounce = 0.14 }
local PRESET_SIZE: Motion.Preset = { Speed = 28, Bounce = 0.2 }

local function centre(available: Vector2, size: Vector2): Vector2
	return (available - size) / 2
end

local created = 0

return function(scope: Scope.Scope, options: Options): Floating
	created += 1
	local id = created
	local dismissAction = Disguise.Get(`KeystoneDismiss{id}`)
	local layer = options.Layer
	local open = options.Open
	local from = options.From or State.value(nil :: Vector2?) :: State.State<Vector2?>
	local offset = options.Offset or Vector2.new(0, 14)
	local startScale = options.Scale or 0.94
	local place = State.from(options.Place or centre) :: State.State<Place>
	local wantedWidth = State.from(options.Width) :: State.State<number>
	local wantedHeight = State.from(options.Height) :: State.State<number>

	local visible = State.value(false)
	local bottom = State.value(0)
	local layerSize = State.value(layer.AbsoluteSize)
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), function()
		layerSize:set(layer.AbsoluteSize)
	end)
	--- The part of the layer that isn't under an on-screen keyboard.
	local available = State.computed(scope, { layerSize, Device.KeyboardHeight }, function(size, keyboard)
		return Vector2.new(size.X, math.max(1, size.Y - Device.coveredBy(keyboard, layer)))
	end)
	local sheet = State.computed(scope, { Device.Compact }, function(compact)
		return compact and options.Sheet ~= false
	end)

	--- 0 when closed and 1 when open: how visible it is, and where on its way.
	local opacity = Motion.fade(scope, 0)
	local progress = Motion.spring(scope, 0, options.Preset or Motion.Open)
	--- Top left corner and size, without what opening adds.
	local corner = Motion.spring(scope, Vector2.zero, PRESET_SIZE)
	local size = Motion.spring(scope, Vector2.zero, PRESET_SIZE)
	--- How far a sheet is dragged down, and a shake.
	local pulled = Motion.spring(scope, 0, PRESET_SHEET)
	local shaken = Motion.spring(scope, 0, Motion.Shake)
	local moved = options.Moved or State.value(Vector2.zero) :: State.State<Vector2>

	local dims = State.computed(scope, { sheet }, function(isSheet)
		return isSheet or options.Modal == true
	end)
	New(scope, "TextButton", {
		Name = `{options.Name}Shade`,
		-- Reaches past the safe area so that the edges of the screen are covered too.
		Position = UDim2.fromScale(-0.5, -0.5),
		Size = UDim2.fromScale(2, 2),
		BackgroundColor3 = Theme.color("Backdrop"),
		BackgroundTransparency = State.computed(
			scope,
			{ opacity.Value, Theme.token("Surface", "Backdrop") },
			function(value, strength)
				return 1 - strength * value
			end
		),
		Selectable = false,
		Visible = State.computed(scope, { visible, dims }, function(isVisible, isDim)
			return isVisible and isDim
		end),
		On = {
			Activated = function()
				if open:get() and options.OnDismiss then
					options.OnDismiss()
				end
			end,
		},
		Parent = layer,
	})
	SceneBlur(
		scope,
		State.computed(scope, { opacity.Value, dims }, function(value, isDim)
			return if isDim then value else 0
		end)
	)

	--- 1 at the place that opened it or 0 at its own, and how large it is drawn.
	local away = State.computed(scope, { progress.Value }, function(value)
		return 1 - value
	end)
	local scale = State.computed(scope, { progress.Value, sheet, from }, function(value, isSheet, origin)
		if isSheet then
			return 1
		end
		local start = if origin then ORIGIN_SCALE else startScale
		return math.max(0.05, start + (1 - start) * value)
	end)
	local position = State.computed(scope, {
		corner.Value,
		size.Value,
		away,
		sheet,
		from,
		pulled.Value,
		shaken.Value,
	}, function(at, extent, out, isSheet, origin, pull, shake)
		local middle = at + extent / 2 + Vector2.new(shake, 0)
		if isSheet then
			middle += Vector2.new(0, pull + (extent.Y - OVERHANG) * out)
		elseif origin then
			middle = middle:Lerp(origin - layer.AbsolutePosition, out)
		else
			middle += offset * out
		end
		return UDim2.fromOffset(middle.X, middle.Y)
	end)

	local surface = Surface(scope, {
		Visible = visible,
		BlurRank = options.BlurRank,
		Props = {
			Name = options.Name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = position,
			Size = State.computed(scope, { size.Value }, function(extent)
				return UDim2.fromOffset(extent.X, extent.Y)
			end),
			Visible = visible,
			ZIndex = 2,
			-- Clicks on the window must not reach the game behind it.
			Active = true,
			SelectionGroup = true,
			SelectionBehaviorUp = Enum.SelectionBehavior.Stop,
			SelectionBehaviorDown = Enum.SelectionBehavior.Stop,
			SelectionBehaviorLeft = Enum.SelectionBehavior.Stop,
			SelectionBehaviorRight = Enum.SelectionBehavior.Stop,
			Parent = layer,
		},
	})
	local root = surface.Root
	New(scope, "UIScale", { Scale = scale, Parent = root })
	-- Frees the mouse in first person and shift lock while the window is visible.
	New(scope, "TextButton", {
		Name = "FreeMouse",
		Modal = true,
		Selectable = false,
		Size = UDim2.new(),
		Parent = root,
	})
	local body: Frame = New(scope, "Frame", {
		Name = "Content",
		Position = State.computed(scope, { sheet }, function(isSheet)
			return UDim2.fromOffset(0, if isSheet then GRAB else 0)
		end),
		Size = State.computed(scope, { sheet }, function(isSheet)
			return UDim2.new(1, 0, 1, if isSheet then -GRAB - OVERHANG else 0)
		end),
		Interactable = open,
		Parent = surface.Body,
	})
	Fade(scope, root, opacity.Value)

	--- Works out where it belongs. Sizes are whole pixels, so that text stays sharp.
	local function arrange(instantly: boolean?)
		local room = available:get()
		local chosen = if options.Resize and not sheet:get() then options.Resize.Size:get() else nil
		local wanted = chosen or Vector2.new(wantedWidth:get(), wantedHeight:get())
		local target: Vector2, extent: Vector2
		if sheet:get() then
			local height = math.min(wanted.Y + GRAB, room.Y - SHEET_GAP)
			extent = Vector2.new(math.min(room.X, SHEET_WIDTH), height):Floor()
			target = Vector2.new((room.X - extent.X) / 2, room.Y - extent.Y)
			extent += Vector2.new(0, OVERHANG)
		else
			local margin = Vector2.new(MARGIN, MARGIN)
			extent = wanted:Min(room - margin * 2):Max(Vector2.one):Floor()
			local home = place:get()(room, extent)
			target = (home + moved:get()):Min(room - extent - margin):Max(margin:Min(home))
			moved:set(target - home)
		end
		bottom:set(target.Y + extent.Y - (if sheet:get() then OVERHANG else 0))
		-- Contents are only measured once they are drawn. That mustn't show while it appears.
		if instantly or opacity.Value:get() < 0.2 then
			corner:Jump(target:Floor())
			size:Jump(extent)
		else
			corner:To(target:Floor())
			size:To(extent)
		end
	end

	local function holdsSelection(): boolean
		local selected = GuiService.SelectedObject
		return selected ~= nil and selected:IsDescendantOf(root)
	end

	local previousSelection: GuiObject? = nil
	local function show()
		arrange()
		visible:set(true)
		pulled:To(0)
		opacity:To(1)
		progress:To(1, if sheet:get() then PRESET_SHEET else options.Preset or Motion.Open)

		local onDismiss = options.OnDismiss
		if onDismiss then
			ContextActionService:BindActionAtPriority(dismissAction, function(_, state)
				if state ~= Enum.UserInputState.Begin or not holdsSelection() then
					return Enum.ContextActionResult.Pass
				end
				onDismiss()
				return Enum.ContextActionResult.Sink
			end, false, DISMISS_PRIORITY + id, Enum.KeyCode.ButtonB)
		end
		local focus = options.Focus
		if focus and Device.Input:get() == "gamepad" then
			-- A window that opens as it is made has no contents before the end of this frame.
			task.defer(function()
				if open:get() and not scope:IsDestroyed() then
					previousSelection = GuiService.SelectedObject
					GuiService.SelectedObject = focus()
				end
			end)
		end
	end

	local function hide()
		ContextActionService:UnbindAction(dismissAction)
		if holdsSelection() then
			local previous = previousSelection
			GuiService.SelectedObject = if previous and previous:IsDescendantOf(game) then previous else nil
		end
		previousSelection = nil
		-- With reduced motion it would jump to where it came from. Fading in place is enough.
		if not Motion.Reduced:get() then
			progress:To(0, Motion.Close)
		end
		opacity:To(0, nil, function()
			visible:set(false)
			progress:Jump(0)
			pulled:Jump(0)
			if options.OnClosed then
				options.OnClosed()
			end
		end)
	end

	scope:Add(function()
		ContextActionService:UnbindAction(dismissAction)
	end)
	scope:Add(open:onChange(function(isOpen)
		if isOpen then
			show()
		elseif visible:get() then
			hide()
		end
	end))
	scope:Add(sheet:onChange(function()
		moved:set(Vector2.zero)
		arrange(true)
	end))
	for _, state in { available, wantedWidth, wantedHeight, place } :: { any } do
		scope:Add(state:onChange(function()
			if visible:get() then
				arrange()
			end
		end))
	end

	local drag = scope:Child()
	--- Changes the size with the pointer. The sides that aren't pulled stay where they are.
	local function makeResizable(resize: Resize)
		local edges: Edges.Edges
		local isPulled = false
		local pressedAt = -math.huge
		local function pull(side: Vector2, input: InputObject)
			if not open:get() or sheet:get() then
				return
			end
			drag:Clear()
			local now = os.clock()
			local isSecond = now - pressedAt < TWICE_SECONDS
			pressedAt = if isSecond then -math.huge else now
			if isSecond then
				resize.Size:set(nil)
				return
			end
			-- Where it is drawn, in case it was still on its way.
			local first = corner.Value:get()
			local last = first + size.Value:get()
			edges.Hold(side)
			-- Also when the drag is cut short, such as by another press.
			drag:Add(function()
				edges.Hold(nil)
			end)
			Input.drag(drag, input, {
				OnMove = function(delta)
					if delta.Magnitude > 2 then
						pressedAt = -math.huge
					elseif resize.Size:get() == nil then
						return
					end
					local room = available:get()
					local least = resize.Least:Min(room - Vector2.new(MARGIN, MARGIN) * 2)
					--- Both ends along one axis.
					local function along(
						near: number,
						far: number,
						way: number,
						by: number,
						most: number,
						min: number
					)
						if way < 0 then
							near = math.clamp(near + by, math.min(MARGIN, far - min), far - min)
						elseif way > 0 then
							far = math.clamp(far + by, near + min, math.max(most - MARGIN, near + min))
						end
						return math.round(near), math.round(far)
					end
					local left, right = along(first.X, last.X, side.X, delta.X, room.X, least.X)
					local top, below = along(first.Y, last.Y, side.Y, delta.Y, room.Y, least.Y)
					local extent = Vector2.new(right - left, below - top)
					isPulled = true
					State.batch(function()
						resize.Size:set(extent)
						moved:set(Vector2.new(left, top) - place:get()(room, extent))
					end)
					isPulled = false
					arrange(true)
				end,
				OnEnd = function()
					edges.Hold(nil)
					arrange()
				end,
			})
		end
		edges = Edges(scope, {
			Root = root,
			Visible = State.computed(scope, { sheet, open }, function(isSheet, isOpen)
				return isOpen and not isSheet
			end),
			OnPress = pull,
		})
		scope:Add(resize.Size:onChange(function()
			if visible:get() and not isPulled then
				arrange()
			end
		end))
	end
	if options.Resize then
		makeResizable(options.Resize)
	end

	local function startDrag(input: InputObject)
		if not Input.isPrimary(input) or not open:get() then
			return
		end
		drag:Clear()
		local start = corner.Value:get()
		Input.drag(drag, input, {
			OnMove = function(delta)
				if sheet:get() then
					-- Upwards it resists, because there is nowhere to go.
					pulled:Jump(if delta.Y > 0 then delta.Y else delta.Y / 6)
				else
					corner:Jump(start + delta)
				end
			end,
			OnEnd = function(delta, velocity)
				if not sheet:get() then
					moved:set(moved:get() + delta)
					arrange()
					return
				end
				local far = delta.Y > (size.Value:get().Y - OVERHANG) * DISMISS_PART
				if options.OnDismiss and (far or velocity.Y > DISMISS_SPEED) then
					options.OnDismiss()
				else
					pulled:To(0)
				end
			end,
		})
	end

	local function dragFrom(handle: GuiObject)
		handle.Active = true
		scope:Connect(handle.InputBegan, startDrag)
	end

	local grab: Frame = New(scope, "Frame", {
		Name = "Grab",
		Size = UDim2.new(1, 0, 0, GRAB),
		Visible = sheet,
		Parent = surface.Body,
	}, {
		New(scope, "Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(36, 4),
			BackgroundColor3 = Theme.color("Faint"),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }),
	})
	dragFrom(grab)

	if open:get() then
		show()
	end

	return {
		Root = root,
		Body = body,
		Sheet = sheet,
		Bottom = bottom,
		DragFrom = dragFrom,
		Shake = function()
			shaken:Push(Motion.SHAKE_SPEED)
		end,
	}
end
