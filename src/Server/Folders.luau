--!strict
--- Finds folders by the paths that people write in settings, such as "ReplicatedStorage.Items.Swords".

local Folders = {}

--- What is at a path, or nil. The first part is a service.
function Folders.Find(path: string): Instance?
	-- Some services can't be touched by scripts, which raises.
	local ok, found = pcall(function(): Instance?
		local current: Instance? = nil
		for position, name in string.split(path, ".") do
			if position == 1 then
				local isService, service = pcall(game.GetService, game, name)
				current = if isService then service else game:FindFirstChild(name)
			elseif current then
				current = current:FindFirstChild(name)
			end
		end
		return current
	end)
	return if ok then found else nil
end

return Folders
