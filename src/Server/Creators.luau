--!strict
--[[
	Who may see and change the settings of the experience: whoever it belongs to, and the people that Config.luau names
	for it.

	This never depends on a role, because roles can be given away in the game and this can't. It doesn't depend on
	anything that is saved either, so nobody can give it to themselves, take it from the creator, or lose it by a
	mistake on the page.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Permissions = require(script.Parent.Permissions)
local Settings = require(script.Parent.Settings)
local Signal = require(script.Parent.Parent.Shared.Signal)
local Store = require(script.Parent.Store)

--- "unknown" while Roblox hasn't said what somebody is in the group that the experience belongs to.
export type Answer = "yes" | "no" | "unknown"

local OWNER_RANK = 255

local Creators = {}

--- Fires with a player whose answer is another one than before.
Creators.Changed = Signal.new() :: Signal.Signal<Player>

local known: { [Player]: Answer } = {}

--- Whether a player may change the settings now. Doesn't yield. Only "yes" allows anything.
function Creators.Get(player: Player): Answer
	local settings = Settings.InGameSettings
	if not settings.Enabled or player.Parent ~= Players then
		return "no"
	elseif settings.Users[player.UserId] then
		return "yes"
	elseif RunService:IsStudio() and Settings.StudioIsOwner and not Store.IsPersistent() then
		-- Nothing that they change outlives the test.
		return "yes"
	elseif game.CreatorType ~= Enum.CreatorType.Group then
		return if player.UserId == game.CreatorId and player.UserId > 0 then "yes" else "no"
	elseif player.UserId <= 0 then
		return "no"
	end
	local rank = Permissions.GetRank(player, game.CreatorId)
	if not rank then
		return "unknown"
	end
	return if rank == OWNER_RANK then "yes" else "no"
end

--- Whether Config.luau names somebody for this who isn't the creator.
function Creators.IsNamed(player: Player): boolean
	if not Settings.InGameSettings.Users[player.UserId] then
		return false
	elseif game.CreatorType == Enum.CreatorType.Group then
		return Permissions.GetRank(player, game.CreatorId) ~= OWNER_RANK
	end
	return player.UserId ~= game.CreatorId
end

--- Creators.Get, but asks Roblox again if that is what it depends on. Also returns a sentence when the answer is no. Yields.
function Creators.Check(player: Player): (boolean, string?)
	local settings = Settings.InGameSettings
	local dependsOnGroup = game.CreatorType == Enum.CreatorType.Group and not settings.Users[player.UserId]
	if dependsOnGroup and Creators.Get(player) ~= "no" and not Permissions.Refresh(player) then
		return false, "Whether this experience is yours couldn't be checked. Try again in a moment."
	end
	return Creators.Get(player) == "yes", "You can't change these settings any more."
end

local function look(player: Player)
	local answer = Creators.Get(player)
	if known[player] ~= answer then
		known[player] = answer
		Creators.Changed:Fire(player)
	end
end

--- Starts watching for changes. Permissions looks up ranks when somebody joins, and every few minutes.
function Creators.Start()
	Permissions.RanksChanged:Connect(look)
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			known[player] = nil
		end)
	end)
end

return Creators
