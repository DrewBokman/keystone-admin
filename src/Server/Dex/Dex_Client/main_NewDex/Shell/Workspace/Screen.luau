--!nonstrict
-- The space the Workspace has on a ScreenGui

local GuiService = game:GetService("GuiService")

local Geometry = require(script.Parent.Parent.Geometry)
local Keystone = require(script.Parent.Parent.Parent.Core.Keystone)

local Screen = {}

function Screen.size(gui: ScreenGui): Vector2
	local size = gui.AbsoluteSize
	return Vector2.new(math.max(size.X, 1), math.max(size.Y, 1))
end

--- The parts of the top of the screen that Roblox's and Keystone's buttons cover, see Geometry.topbarBlocked
function Screen.blocked(gui: ScreenGui): { Geometry.Box }
	local ok, free = pcall(function()
		return GuiService.TopbarInset
	end)
	local blocked = if ok and typeof(free) == "Rect"
		then Geometry.topbarBlocked(free.Min, free.Max, Screen.size(gui).X)
		else {}
	-- Keystone's lie above Dex's windows, next to Roblox's
	local launcher = Keystone.launcher()
	if launcher then
		local corner = launcher.AbsolutePosition - gui.AbsolutePosition
		table.insert(blocked, {
			Position = Vector2.new(corner.X, 0),
			Size = Vector2.new(launcher.AbsoluteSize.X, corner.Y + launcher.AbsoluteSize.Y),
		})
	end
	return blocked
end

return Screen
