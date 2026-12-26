--[[
	Two armies: how many are standing at the top of the screen, while they fight and once one has won. What is in the world, such as the
	bars over soldiers, isn't painted here.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

--- With a game that goes on, whose bar is at the top as well.
local function runInGame(harness, capture)
	local world, client, players = session(harness, {})
	world:run(8)
	for _, line in { "tag all 3 classic now", "army red blue 30" } do
		local response =
			world:invokeRemote(players.Builderman, world.game.ReplicatedStorage.Keystone.Request, "run", line)
		assert(response.Results[1].Ok, response.Results[1].Message)
	end
	world:run(12)
	capture(client, "fight")
end

local function run(theme, line)
	return function(harness, capture, film)
		local world, client, players = session(harness, {
			configure = function(config)
				config.Interface.Theme = theme or config.Interface.Theme
			end,
		})
		world:run(8)
		local response =
			world:invokeRemote(players.Builderman, world.game.ReplicatedStorage.Keystone.Request, "run", line)
		assert(response.Results[1].Ok, response.Results[1].Message)
		film(client, "opening", { seconds = 0.4 })
		world:run(1)
		capture(client, "ready", { crop = "Battle", scale = 3, backdrop = "all" })
		local Army = world:require(world.game.ServerScriptService.Keystone.Features.Bots.Server.Army)
		local battle = Army.Look()
		for _ = 1, 300 do
			world:run(0.1)
			if #battle.Up[1] < 20 or #battle.Up[2] < 20 then
				break
			end
		end
		capture(client, "fight")
		capture(client, "fight-close", { crop = "Battle", scale = 3, backdrop = "all" })
		film(client, "falling", { seconds = 1, every = 1 / 12 })
		for _ = 1, 700 do
			if battle.Phase ~= "fights" then
				break
			end
			world:run(0.1)
		end
		film(client, "winning", { seconds = 0.6 })
		world:run(1.5)
		capture(client, "won")
		capture(client, "won-close", { crop = "Battle", scale = 3, backdrop = "all" })
	end
end

local list = {
	{ name = "battle", run = run(nil, "army red blue 30") },
	{
		name = "battle-phone",
		viewport = Vector2.new(844, 390),
		platform = "touch",
		run = run(nil, "army red blue 30"),
	},
	{
		name = "battle-upright",
		viewport = Vector2.new(390, 844),
		platform = "touch",
		run = run(nil, "army yellow #101010 30"),
	},
}
table.insert(list, { name = "battle-game", run = runInGame })
table.insert(list, {
	name = "battle-game-phone",
	viewport = Vector2.new(844, 390),
	platform = "touch",
	run = runInGame,
})
for _, theme in { "Paper", "Terminal" } do
	table.insert(list, {
		name = `battle-{string.lower(theme)}`,
		run = run(theme, "army black white 30"),
	})
end
return list
