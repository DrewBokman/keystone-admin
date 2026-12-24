--[[
	A server with a few people on it, for scenarios that show the real client:

		local world, client, players = session(Harness)

	The client belongs to the owner of the game, so nothing is hidden from it.
]]

local PEOPLE = {
	{ Name = "Ada_Lovelace", UserId = 7, DisplayName = "Ada" },
	{ Name = "alanturing", UserId = 12, DisplayName = "Alan" },
	{ Name = "GraceHopper", UserId = 31, DisplayName = "Grace" },
	{ Name = "xX_LongestNameXx_20", UserId = 98765432, DisplayName = "Somebody Longname" },
}

--- `options` goes to Harness.new. Returns the world, the owner's client, and all players by name.
return function(Harness: any, options: { [string]: any }?): (any, any, { [string]: any })
	local merged = table.clone(options or {})
	merged.creatorId = 1
	local world = Harness.new(merged)
	world:bootServer()
	local owner = world:addPlayer({ Name = "Builderman", UserId = 1 })
	local players = { Builderman = owner }
	for _, person in PEOPLE do
		players[person.Name] = world:addPlayer(table.clone(person))
	end
	local client = world:bootClient(owner)
	world:run(1)
	return world, client, players
end
