--!strict
--[[
	Commands for whoever builds the experience.

	Give "developer.dex" only to people you would also let edit the experience in Studio. Dex keeps them
	from changing Keystone, reading its Config, passing for someone else, and touching a player of the
	same or a higher rank, their character or their chat directly. Everything else in this server is
	theirs: they can read all of ServerStorage and the server's console, change or delete the map, the
	chat channels, scripts and values such as money, delete lower ranked players, and show others text
	that Roblox hasn't filtered. That also reaches people above them indirectly, for example through
	gravity, an explosion next to them, or what everyone gets when they respawn. Limits on copying and on
	requests stop accidents, but someone who means to can still make the server lag or crash. Changes are
	kept in the command log, which only holds the newest entries, so they can push older ones out.
	Dex can't run new code or change other servers, but your own scripts may save what was changed here.

	Its Remote Spy needs "developer.remotes" as well, which "developer.*" doesn't give. It shows what the
	devices of all players send to the experience's remotes, those of higher ranks too.
]]

local Server = script.Parent.Parent
local Dex = require(Server.Dex)
local Registry = require(Server.Registry)

type Context = Registry.Context

return {
	{
		Name = "dex",
		Aliases = { "explorer", "newdex" },
		Category = "Developer",
		Description = "Opens Dex, an explorer that can view and change anything in this server.",
		Args = {},
		Undo = "nothing",
		Run = function(context: Context)
			local ok, reason = Dex.Open(context.Executor)
			if not ok then
				context:Fail(reason or "Dex couldn't be opened.")
			end
			return "Opened Dex."
		end,
	},
	{
		Name = "undex",
		Category = "Developer",
		Permission = "developer.dex",
		Description = "Closes Dex.",
		Args = {},
		Undo = "nothing",
		Run = function(context: Context)
			if not Dex.Close(context.Executor) then
				context:Fail("Dex isn't open.")
			end
			return "Closed Dex."
		end,
	},
} :: { Registry.Definition }
