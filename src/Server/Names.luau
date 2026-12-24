--!strict
--[[
	Usernames of people who may not be here. Saved data only has the user IDs of staff, because names
	change and have to be deletable.
]]

local Players = game:GetService("Players")

local Names = {}

--- Stands for the anti-cheat in the place of a user ID.
Names.ANTI_CHEAT = -1

local known: { [number]: string } = { [Names.ANTI_CHEAT] = "Anti-cheat" }

--- Usernames by user ID, for as many IDs as you like. 0 is someone who was erased. Never fails: without an
--- answer from Roblox the ID stands in for the name. Yields.
function Names.Of(userIds: { number }): { [number]: string }
	local found: { [number]: string } = { [0] = "Someone" }
	local running = 0
	for _, userId in userIds do
		if found[userId] then
			continue
		end
		local player = Players:GetPlayerByUserId(userId)
		if player then
			known[userId] = player.Name
		end
		found[userId] = known[userId] or `User {userId}`
		if not known[userId] and userId > 0 then
			running += 1
			task.spawn(function()
				local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
				if ok then
					known[userId] = name
					found[userId] = name
				end
				running -= 1
			end)
		end
	end
	while running > 0 do
		task.wait()
	end
	return found
end

--- Reads the user ID of a staff member from saved data. 0 when it was erased or is missing.
function Names.ReadId(value: any): number
	return if type(value) == "number" then value else 0
end

return Names
