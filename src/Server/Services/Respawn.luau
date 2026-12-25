--!strict
--- Gives players new characters.

local Players = game:GetService("Players")

local Respawn = {}

--- Players whose character is being replaced right now.
local loading: { [Player]: boolean } = {}

--- Whether somebody's character is being replaced right now.
function Respawn.IsLoading(player: Player): boolean
	return loading[player] == true
end

--- Gives a player a new character. Yields. Returns false if one was already on its way or it failed.
function Respawn.Load(player: Player): boolean
	if loading[player] then
		return false
	end
	loading[player] = true
	local ok, problem = pcall(player.LoadCharacterAsync, player)
	loading[player] = nil
	if not ok and player.Parent == Players then
		warn(`[Keystone] Could not respawn {player.Name}: {problem}`)
	end
	return ok
end

return Respawn
