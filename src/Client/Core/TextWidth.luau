--!strict
--[[
	How wide the text of a label is on one line.

		local width = TextWidth(scope, label)

	For what has to be as wide as its text, but must not leave that to AutomaticSize: something with it can grow because of what is
	drawn inside of it, such as light that reaches past its edges, until it fills all the room there is. In the label's own units.
	Returns the width, 0 until it is known.
]]

local TextService = game:GetService("TextService")

local Measure = require("./Measure")
local Scope = require("./Scope")
local State = require("./State")

return function(scope: Scope.Scope, label: TextLabel | TextButton): State.State<number>
	local width = State.value(0)
	local latest = ""
	local object = label :: any

	local function update()
		local text, size, font: Font = object.Text, object.TextSize, object.FontFace
		local key = `{size} {font.Family} {font.Weight.Value} {font.Style.Value} {text}`
		if key == latest then
			return
		end
		latest = key
		-- Yields until the font has loaded.
		scope:Add(task.spawn(function()
			local params = Instance.new("GetTextBoundsParams")
			params.Text, params.Size, params.Font = text, size, font
			local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
			params:Destroy()
			if latest ~= key then
				return
			end
			-- What the label says itself is better than nothing, should the font not load.
			width:set(math.ceil(if ok then bounds.X else object.TextBounds.X / Measure.scale(object)))
		end))
	end
	for _, property in { "Text", "TextSize", "FontFace" } do
		scope:Connect(object:GetPropertyChangedSignal(property), update)
	end
	update()
	return width
end
