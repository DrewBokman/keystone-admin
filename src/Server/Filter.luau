--!strict
--[[
	Text filtering. Roblox requires text one player wrote to be filtered before another sees
	it, so every command that shows typed text to others goes through here.
]]

local TextService = game:GetService("TextService")

local Filter = {}

--- Filters text for everyone. Returns nil when filtering failed, in which case it must not be shown.
function Filter.ForBroadcast(author: Player, text: string): string?
	local ok, result = pcall(function()
		return TextService:FilterStringAsync(text, author.UserId):GetNonChatStringForBroadcastAsync()
	end)
	return if ok then result else nil
end

--- Filters text for one reader. Returns nil when filtering failed.
function Filter.ForUser(author: Player, text: string, readerId: number): string?
	local ok, result = pcall(function()
		return TextService:FilterStringAsync(text, author.UserId):GetNonChatStringForUserAsync(readerId)
	end)
	return if ok then result else nil
end

return Filter
