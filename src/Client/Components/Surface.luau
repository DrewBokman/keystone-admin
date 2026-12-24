--!strict
--[[
	The look of a floating window: background, outline, shadow, and blur behind it. What goes in
	it is parented to Body, which fills it and clips what sticks out.

		local surface = Surface(scope, { Visible = open, Props = { Size = ..., Parent = layer } })

	Shell/Floating.luau makes one that opens, closes and moves.
]]

local Client = script.Parent.Parent
local Blur = require(script.Parent.Blur)
local Device = require(Client.Core.Device)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	--- "TextButton" for a surface that is pressed as a whole. Defaults to "Frame".
	Class: string?,
	--- Whether it is on screen, which decides if it may blur.
	Visible: State.Can<boolean>?,
	--- See Components/Blur.luau.
	BlurRank: number?,
	Props: New.Properties?,
}

export type Surface = { Root: GuiObject, Body: Frame }

return Theme.component("Surface", function(scope: Scope.Scope, options: Options): Surface
	local body: Frame = New(scope, "Frame", {
		Name = "Body",
		Size = UDim2.fromScale(1, 1),
		ClipsDescendants = true,
	})
	local root: GuiObject = New(scope, options.Class or "Frame", {
		BackgroundColor3 = Theme.color("Base"),
	}, {
		Shape.corner(scope, "Surface"),
		Shape.stroke(scope),
		New(scope, "UIShadow", {
			Color = Theme.color("Shadow"),
			Transparency = Theme.token("Surface", "Shadow"),
			BlurRadius = State.computed(scope, { Theme.token("Surface", "ShadowSize") }, function(size)
				return UDim.new(0, size)
			end),
			Offset = State.computed(scope, { Theme.token("Surface", "ShadowSize") }, function(size)
				return UDim2.fromOffset(0, size / 3)
			end),
			ShowBehindParent = false,
		}),
		body,
	}, options.Props)

	local blurred = Blur(scope, root, { Visible = options.Visible, Rank = options.BlurRank })
	scope:Add(State.computed(scope, {
		blurred,
		Theme.token("Surface", "Solid"),
		Theme.token("Surface", "Blurred"),
		Device.Transparency,
	}, function(isBlurred, solid, clear, preferred)
		return (if isBlurred then clear else solid) * preferred
	end):observe(function(transparency)
		root.BackgroundTransparency = transparency
	end))
	return { Root = root, Body = body }
end, { "Root", "Body" })
