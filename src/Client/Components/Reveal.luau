--!strict
--[[
	Makes room for something below, and takes the room away again.

		Reveal(scope, {
			Open = isOpen,
			Build = function(own, parent)
				Label(own, { Text = "More about this", Wrapped = true, Props = { Parent = parent } })
			end,
			Props = { LayoutOrder = 3, Parent = column },
		})

	The contents are built when it opens and end once it has closed. They fill the width and decide
	the height. A change of their height is followed too.
]]

local Client = script.Parent.Parent
local Fade = require(script.Parent.Fade)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

export type Options = {
	Open: State.State<boolean>,
	Build: (scope: Scope.Scope, parent: Frame) -> (),
	Props: New.Properties?,
}

return function(scope: Scope.Scope, options: Options): Frame
	local room = Motion.spring(scope, 0, Motion.Size)
	local opacity = Motion.fade(scope, 0)
	local root: Frame = New(scope, "Frame", {
		Name = "Reveal",
		Size = State.computed(scope, { room.Value }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		ClipsDescendants = true,
		Visible = State.computed(scope, { room.Value }, function(height)
			return height > 0
		end),
	}, nil, options.Props)
	Fade(scope, root, opacity.Value)

	--- Owns the contents while there are any.
	local own: Scope.Scope? = nil
	local content: Frame? = nil

	local function resize()
		if content and options.Open:get() then
			room:To(Measure.size(content).Y)
		end
	end

	local function open()
		if not own then
			local created = scope:Child()
			local frame: Frame = New(created, "Frame", {
				Name = "Content",
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Changed = { AbsoluteSize = resize },
				Parent = root,
			})
			own, content = created, frame
			options.Build(created, frame)
		end
		opacity:To(1)
		-- Nothing is measured while it has no room, so it starts with a pixel.
		if room.Value:get() == 0 then
			room:Jump(1)
		end
		resize()
	end

	local function close()
		opacity:To(0)
		room:To(0, nil, function()
			if own then
				own:Destroy()
				own, content = nil, nil
			end
		end)
	end

	scope:Add(options.Open:observe(function(isOpen)
		if isOpen then
			open()
		elseif own then
			close()
		end
	end))
	return root
end
