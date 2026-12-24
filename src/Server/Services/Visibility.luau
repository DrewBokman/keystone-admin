--!strict
--[[
	Who may find whom. Invisible staff stay hidden from everyone below their role: commands that
	show where somebody is leave them out, and commands that lead to them refuse. The setting
	Moderation.HideInvisibleStaff can turn this off.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Permissions = require(Server.Permissions)
local Settings = require(Server.Settings)
local Signal = require(Server.Parent.Shared.Signal)

local Visibility = {}

--- Fires when the answer of CanFind may have changed for anyone.
Visibility.Changed = Signal.new() :: Signal.Signal<>

--- Whether a player may learn where another one is.
function Visibility.CanFind(viewer: Player, target: Player): boolean
	if
		viewer == target
		or not Settings.Moderation.HideInvisibleStaff
		or not Effects.Has(target, "Invisible")
	then
		return true
	end
	-- A role that is still loading could turn out to be a higher one.
	return Permissions.IsKnown(target)
		and Permissions.GetRole(viewer).Level >= Permissions.GetRole(target).Level
end

local function onPlayer(player: Player)
	player:GetAttributeChangedSignal("Keystone_Invisible"):Connect(function()
		Visibility.Changed:Fire()
	end)
end
Players.PlayerAdded:Connect(onPlayer)
for _, player in Players:GetPlayers() do
	onPlayer(player)
end
Permissions.RoleChanged:Connect(function()
	Visibility.Changed:Fire()
end)
Settings.Follow({ "Moderation.HideInvisibleStaff" }, function()
	Visibility.Changed:Fire()
end)

return Visibility
