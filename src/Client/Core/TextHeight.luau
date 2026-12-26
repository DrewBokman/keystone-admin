--!strict
--[[
	Makes sure that a wrapped label is as high as its text.

		local height = TextHeight(scope, label, width)

	AutomaticSize alone isn't enough for messages: while something above the label grows with a UIScale or gets its
	width from a layout, Roblox can go on using the height for another width, and lines are cut off. So this measures
	the text for the width that is known, in the label's own units, and gives the label that height as its least.
	Returns the height, 0 until it is known.
]]

local TextService = game:GetService("TextService")

local Measure = require("./Measure")
local Scope = require("./Scope")
local State = require("./State")

--- Without a width it is the one that the label has.
return function(scope: Scope.Scope, label: TextLabel, width: State.State<number>?): State.State<number>
	local height = State.value(0)
	local latest = ""

	local function update()
		local across = math.floor(if width then width:get() else Measure.size(label).X)
		if across <= 0 then
			return
		end
		local text, size, font = label.Text, label.TextSize, label.FontFace
		local key = `{across} {size} {font.Family} {font.Weight.Value} {font.Style.Value} {text}`
		if key == latest then
			return
		end
		latest = key
		-- Yields until the font has loaded.
		scope:Add(task.spawn(function()
			local params = Instance.new("GetTextBoundsParams")
			params.Text, params.Size, params.Font, params.Width = text, size, font, across
			local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
			params:Destroy()
			if latest ~= key then
				return
			end
			-- What the label says itself is better than nothing, should the font not load.
			height:set(math.ceil(if ok then bounds.Y else label.TextBounds.Y / Measure.scale(label)))
		end))
	end
	for _, property in { "Text", "TextSize", "FontFace" } do
		scope:Connect(label:GetPropertyChangedSignal(property), update)
	end
	if width then
		scope:Add(width:onChange(update))
	else
		scope:Connect(label:GetPropertyChangedSignal("AbsoluteSize"), update)
	end
	scope:Add(height:onChange(function(tall)
		local across = label.Size.X
		label.Size = UDim2.new(across.Scale, across.Offset, 0, tall)
	end))
	update()
	return height
end
