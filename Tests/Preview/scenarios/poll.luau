--[[
	The poll window: as a player sees it, as staff see it while votes come in, and the result.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local function command(world, player, text)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	local result = response.Results[1]
	assert(result.Ok, result.Message)
end

local function play(harness, capture)
	-- Staff see how it stands, others don't.
	for shot, viewer in { player = "GraceHopper", staff = "Builderman" } do
		local world, client, players = session(harness)
		if viewer ~= "Builderman" then
			client = world:bootClient(players[viewer])
			world:run(1)
		end
		command(
			world,
			players.Builderman,
			"poll Which map should we play next? | Desert | Forest with the long river | Harbour | Any of them"
		)
		command(world, players.GraceHopper, "vote 2")
		command(world, players.alanturing, "vote 2")
		command(world, players.Ada_Lovelace, "vote 1")
		world:run(1.5)
		capture(client, shot)
		if viewer ~= "Builderman" then
			command(world, players.Builderman, "endpoll")
			world:run(1)
			capture(client, "result")
		end
	end
end

return {
	{ name = "poll", run = play },
	{ name = "poll-phone", viewport = Vector2.new(844, 390), platform = "touch", run = play },
	{ name = "poll-upright", viewport = Vector2.new(390, 844), platform = "touch", run = play },
}
