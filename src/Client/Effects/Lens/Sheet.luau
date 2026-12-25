--!strict
--[[
	The slim card at the edge of the screen that a camera of its own is worked with: at the bottom, and at the top with
	touch, where the thumbs don't cover it. It is as high as what is in it, and slides away while Shown is off.

		local sheet = Sheet(scope, {
			Name = "KeystoneFilm",
			Width = 700,
			Shown = isEditing,
			Build = function(inside, content, isLow)
				...                       -- fills the content, again whenever a phone is turned
				return playButton         -- where a gamepad starts
			end,
		})

	With a gamepad the sticks fly the camera until Y picks up the card, and B puts it down again.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Fade = require(Client.Components.Fade)
local Marks = require(script.Parent.Parent.Overlay.Marks)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Surface = require(Client.Components.Surface)
local Windows = require(Client.Stores.Windows)

export type Options = {
	--- Of its layer, with Keystone in front.
	Name: string,
	--- Widest that it gets.
	Width: number,
	Shown: State.State<boolean>,
	--- IsLow is for a phone held sideways.
	Build: (inside: Scope.Scope, content: Frame, isLow: boolean) -> GuiObject?,
}

export type Sheet = {
	--- Has the card, and room for more that belongs to it.
	Layer: ScreenGui,
	Size: State.State<Vector2>,
}

--- Below everything else of Keystone.
local ORDER = 900
--- A screen lower than this is a phone held sideways.
local LOW = 500
local MARGIN = 12
--- Pixels that it comes from.
local AWAY = 28

return function(scope: Scope.Scope, options: Options): Sheet
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = options.Name,
		DisplayOrder = ORDER,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	local layerSize = State.value(layer.AbsoluteSize)
	scope:Connect(layer:GetPropertyChangedSignal("AbsoluteSize"), function()
		layerSize:set(layer.AbsoluteSize)
	end)
	local isAtTop = State.computed(scope, { Device.Input }, function(input)
		return input == "touch"
	end)
	local height = State.value(0)
	local size = State.computed(scope, { height, layerSize }, function(pixels: number, screen: Vector2)
		return Vector2.new(math.min(options.Width, screen.X - MARGIN * 2), pixels)
	end)
	local slid = Motion.spring(scope, 0, Motion.Open)
	local opacity = Motion.fade(scope, 0)
	local smooth = Motion.follow(scope, height, Motion.Glide)
	local surface = Surface(scope, {
		Visible = options.Shown,
		Props = {
			Name = "Card",
			AnchorPoint = State.computed(scope, { isAtTop }, function(top)
				return Vector2.new(0.5, if top then 0 else 1)
			end),
			Position = State.computed(scope, { slid.Value, isAtTop }, function(value: number, top)
				local away = (1 - value) * AWAY
				return if top
					then UDim2.new(0.5, 0, 0, MARGIN / 2 - away)
					else UDim2.new(0.5, 0, 1, away - MARGIN)
			end),
			Size = State.computed(scope, { size, smooth }, function(whole: Vector2, pixels: number)
				return UDim2.fromOffset(whole.X, pixels)
			end),
			-- Presses on it don't reach the game.
			Active = true,
			SelectionGroup = true,
			Parent = layer,
		},
	})
	Fade(scope, surface.Root, opacity.Value)
	-- Notices go next to it.
	scope:Add(State.computed(scope, { size, options.Shown, isAtTop }, function(whole: Vector2, shown, top)
		return if shown then whole + Vector2.new(0, if top then MARGIN / 2 else MARGIN) else Vector2.zero
	end):observe(function(taken)
		Windows.Card:set(taken)
	end))
	scope:Add(function()
		Windows.Card:set(Vector2.zero)
	end)
	scope:Add(Marks.Avoid(surface.Root))

	--- What a gamepad starts on.
	local first: GuiObject? = nil
	local function isSelected(): boolean
		local selected = GuiService.SelectedObject
		return selected ~= nil and selected:IsDescendantOf(layer)
	end
	local function letGo()
		if isSelected() then
			GuiService.SelectedObject = nil
		end
	end
	scope:Add(letGo)

	local inside = scope:Child()
	scope:Add(State.computed(scope, { Device.Viewport }, function(viewport: Vector2)
		return viewport.Y < LOW
	end):observe(function(isLow)
		letGo()
		inside:Clear()
		local content: Frame
		content = New(inside, "Frame", {
			Name = "Content",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Changed = {
				AbsoluteSize = function()
					height:set(Measure.size(content).Y)
				end,
			},
			Parent = surface.Body,
		})
		first = options.Build(inside, content, isLow)
		height:set(Measure.size(content).Y)
	end))

	scope:Add(options.Shown:observe(function(shown)
		if shown then
			surface.Root.Visible = true
			slid:To(1, Motion.Open)
			opacity:To(1)
		else
			letGo()
			slid:To(0, Motion.Close)
			opacity:To(0, Motion.Vanish, function()
				surface.Root.Visible = false
			end)
		end
	end))

	scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		if not options.Shown:get() then
			return
		elseif input.KeyCode == Enum.KeyCode.ButtonY and not isSelected() then
			GuiService.SelectedObject = first
		elseif input.KeyCode == Enum.KeyCode.ButtonB then
			letGo()
		end
	end)
	return { Layer = layer, Size = size }
end
