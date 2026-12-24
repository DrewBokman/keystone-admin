--!strict
--[[
	Blurs what is behind a floating surface: the game and other windows.

		local blurred = Blur(scope, surface, { Visible = open })

	Returns a state that says whether it really does, so that the surface can be more transparent
	then. Not for rows, buttons or chips: Roblox draws only a few of these, so this module gives
	them out. With too many, or too much of the screen covered, the ones with the lowest Rank go
	without.

	UIBlur is a Studio beta for now. Config.Interface.Blur decides where it is used, and nothing
	depends on it being there.
]]

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	--- Whether the surface is on screen.
	Visible: State.Can<boolean>?,
	--- Which ones to keep when there are too many. Higher stays. Defaults to 1.
	Rank: number?,
}

type Request = {
	Parent: GuiObject,
	Rank: number,
	Wanted: State.State<boolean>,
	Active: State.State<boolean>,
}

--- Roblox draws 10, over an area of 1.5 screens. The experience may want some too.
local MAX_ACTIVE = 8
local MAX_SCREENS = 1.5

--- In the order they were made.
local requests: { Request } = {}

local function share()
	local order = table.clone(requests)
	table.sort(order, function(a: Request, b: Request)
		if a.Rank ~= b.Rank then
			return a.Rank > b.Rank
		end
		-- Of equals, the newest are the ones being looked at.
		return (table.find(requests, a) :: number) > (table.find(requests, b) :: number)
	end)
	local screen = Device.Viewport:get()
	local area, count = screen.X * screen.Y * MAX_SCREENS, 0
	for _, request in order do
		local size = request.Parent.AbsoluteSize
		local fits = request.Wanted:get() and count < MAX_ACTIVE and size.X * size.Y <= area
		if fits then
			count += 1
			area -= size.X * size.Y
		end
		request.Active:set(fits)
	end
end

return function(scope: Scope.Scope, parent: GuiObject, options: Options): State.State<boolean>
	local ok, blur: any = pcall(Instance.new :: any, "UIBlur")
	if not ok then
		return State.value(false)
	end
	scope:Add(blur)

	local visible: State.Can<boolean> = if options.Visible == nil then true else options.Visible
	local wanted = State.computed(
		scope,
		{
			State.from(visible) :: any,
			Theme.BlurAllowed,
			Theme.token("Surface", "Blur"),
			Device.Transparency,
			Device.LowQuality,
		},
		function(
			isVisible: boolean,
			allowed: boolean,
			themed: boolean,
			transparency: number,
			lowQuality: boolean
		): boolean
			return isVisible and allowed and themed and transparency > 0 and not lowQuality
		end
	)
	local request: Request = {
		Parent = parent,
		Rank = options.Rank or 1,
		Wanted = wanted,
		Active = State.value(false),
	}
	table.insert(requests, request)
	scope:Add(function()
		table.remove(requests, table.find(requests, request) :: number)
		share()
	end)
	scope:Add(wanted:onChange(share))
	scope:Connect(parent:GetPropertyChangedSignal("AbsoluteSize"), function()
		if wanted:get() then
			share()
		end
	end)

	scope:Add(Theme.token("Surface", "BlurStrength"):observe(function(strength)
		-- The name does as well as the enum item, which Roblox versions without the beta lack.
		blur.Strength = strength
	end))
	scope:Add(Theme.token("Surface", "BlurTint"):observe(function(color)
		blur.Color = color
	end))
	scope:Add(request.Active:observe(function(active)
		blur.Enabled = active
	end))
	blur.Parent = parent
	share()
	return request.Active
end
