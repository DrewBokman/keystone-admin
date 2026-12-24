--!strict
--[[
	Which theme each player sees: their own choice if they made one and may, or the one from the settings.

	Knows themes by their file names only. What is in them is for clients to check. Defines the
	"theme" argument type.
]]

local Arguments = require(script.Parent.Parent.Arguments)
local Choice = require(script.Parent.Choice)
local Settings = require(script.Parent.Parent.Settings)

local names = Settings.Interface.Themes

local function isAllowed(): boolean
	return Settings.Interface.AllowThemeChoice
end

local choice = Choice.New("theme", names, isAllowed)

local Themes = {}

--- Fires with a player whose theme changed, also when their saved choice has loaded.
Themes.Changed = choice.Changed
--- Change what a player sees, or delete what is saved of it. See Choice.
Themes.Set, Themes.Erase = choice.Set, choice.Erase

--- File name of the theme a player sees.
function Themes.Get(player: Player): string
	local own = if isAllowed() then choice.Get(player) else nil
	return own or Settings.Interface.Theme
end

--- Loads the choice of everyone who joins, while people may have one.
function Themes.Start()
	choice.Start()
	Settings.Follow({ "Interface.AllowThemeChoice" }, choice.LoadAll)
end

Arguments.Define("theme", {
	Parse = function(_, text)
		local lowered = string.lower(text)
		local partial: { string } = {}
		for _, name in names do
			if string.lower(name) == lowered then
				return true, name
			elseif lowered ~= "" and string.sub(string.lower(name), 1, #lowered) == lowered then
				table.insert(partial, name)
			end
		end
		if #partial == 1 then
			return true, partial[1]
		end
		return false, `There is no theme called "{text}". Choose from {table.concat(names, ", ")}.`
	end,
	List = function()
		return names
	end,
})

return Themes
