--!strict
--- A player's headshot in a circle. Shows the first letter of their name until it has loaded.

local Client = script.Parent.Parent
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	UserId: State.Can<number>,
	--- For the letter.
	Name: State.Can<string>,
	--- Width and height in pixels.
	Side: number,
	Props: New.Properties?,
}

return Theme.component("Avatar", function(scope: Scope.Scope, options: Options): Frame
	local loaded = State.value(false)
	local image: ImageLabel
	image = New(scope, "ImageLabel", {
		Size = UDim2.fromScale(1, 1),
		Image = State.computed(scope, { State.from(options.UserId) }, function(userId)
			-- Test players in Studio have negative IDs, which have no picture.
			return if userId > 0 then `rbxthumb://type=AvatarHeadShot&id={userId}&w=100&h=100` else ""
		end),
		Changed = {
			IsLoaded = function()
				loaded:set(image.IsLoaded)
			end,
		},
	}, { Shape.corner(scope, "Round") })

	return New(scope, "Frame", {
		Name = "Avatar",
		Size = UDim2.fromOffset(options.Side, options.Side),
		BackgroundColor3 = Theme.color("Line"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Round"),
		New(scope, "TextLabel", {
			Size = UDim2.fromScale(1, 1),
			Text = State.computed(scope, { State.from(options.Name) }, function(name)
				return string.upper(string.match(name, "%w") or "")
			end),
			TextXAlignment = Enum.TextXAlignment.Center,
			-- A picture rather than text, so it goes by the circle and not by the type scale.
			TextSize = math.floor(options.Side * 0.6),
			TextColor3 = Theme.color("Secondary"),
			FontFace = Theme.font("SemiBold"),
			Visible = State.computed(scope, { loaded }, function(isLoaded)
				return not isLoaded
			end),
		}),
		image,
	}, options.Props)
end)
