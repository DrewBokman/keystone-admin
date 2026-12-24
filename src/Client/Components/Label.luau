--!strict
--[[
	Text in one of the theme's styles.

		Label(scope, { Text = name, Size = "Small", Color = "Secondary", Props = { Parent = row } })

	As wide as its text on one line, unless Props gives it a Size. Wraps with Wrapped, and is then
	as high as it needs to be at the full width of its parent.
]]

local Client = script.Parent.Parent
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Text: State.Can<string>,
	--- Names of theme tokens. Default to "Body", "Text" and "Regular".
	Size: string?,
	Color: (string | State.State<Color3>)?,
	Font: (string | State.State<Font>)?,
	Wrapped: boolean?,
	Props: New.Properties?,
}

return Theme.component("Label", function(scope: Scope.Scope, options: Options): TextLabel
	local color = options.Color or "Text"
	local font = options.Font or "Regular"
	local wrapped = options.Wrapped == true
	local sized = options.Props ~= nil and options.Props.Size ~= nil
	local automatic = if wrapped
		then Enum.AutomaticSize.Y
		elseif sized then Enum.AutomaticSize.None
		else Enum.AutomaticSize.XY
	return New(scope, "TextLabel", {
		Name = "Label",
		AutomaticSize = automatic,
		Size = if wrapped then UDim2.fromScale(1, 0) else UDim2.new(),
		Text = options.Text,
		TextWrapped = wrapped,
		TextTruncate = if wrapped then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
		TextColor3 = if type(color) == "string" then Theme.color(color) else color,
		FontFace = if type(font) == "string" then Theme.font(font) else font,
		TextSize = Theme.textSize(options.Size or "Body"),
	}, nil, options.Props)
end)
