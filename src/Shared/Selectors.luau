--!strict
--[[
	Words that stand for a group of players in a player argument.

	This is only the description, used by help and autocomplete. The server decides who
	they mean in Server/Targets.luau.
]]

export type Selector = {
	--- What is typed. For parameterised selectors this is the part before the value.
	Text: string,
	Description: string,
	--- What follows Text, if anything.
	Takes: ("number" | "team" | "player" | "role" | "list")?,
	--- Can match more than one player, so it is not offered for single player arguments.
	Many: boolean,
}

local Selectors: { Selector } = {
	{ Text = "me", Description = "Yourself", Many = false },
	{ Text = "all", Description = "Everyone in the server", Many = true },
	{ Text = "others", Description = "Everyone except you", Many = true },
	{ Text = "random", Description = "One random player", Many = false },
	{ Text = "nearest", Description = "The player closest to you", Many = false },
	{ Text = "farthest", Description = "The player farthest from you", Many = false },
	{ Text = "team", Description = "Everyone on your team", Many = true },
	{ Text = "enemies", Description = "Everyone on another team", Many = true },
	{ Text = "staff", Description = "Everyone ranked above the default role", Many = true },
	{ Text = "nonstaff", Description = "Everyone with the default role", Many = true },
	{ Text = "friends", Description = "Your friends in this server", Many = true },
	{ Text = "alive", Description = "Players who are alive", Many = true },
	{ Text = "dead", Description = "Players who are dead", Many = true },
	{ Text = "%", Description = "Everyone on a team", Takes = "team", Many = true },
	{ Text = "role:", Description = "Everyone with a role", Takes = "role", Many = true },
	{
		Text = "radius:",
		Description = "Players within this many studs of you",
		Takes = "number",
		Many = true,
	},
	{ Text = "newer:", Description = "Accounts younger than this many days", Takes = "number", Many = true },
	{ Text = "#", Description = "This many random players", Takes = "number", Many = true },
	{ Text = "@", Description = "An exact username", Takes = "player", Many = false },
	{ Text = "-", Description = "Leave these players out", Takes = "list", Many = true },
}

return Selectors
