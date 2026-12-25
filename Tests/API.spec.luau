-- What other server scripts can use, starting with the first example in the wiki exactly as it is written there.
local fs = require("@lune/fs")

local Harness = require("./Harness")
local test = Harness.test

--- It belongs to a step of a list there, so each line begins with three spaces.
local EXAMPLE = string.match(
	fs.readFile("wiki/Adding-Commands.md"),
	"\n## Your first command\n.-\n   ```lua\n(.-)\n   ```\n"
)

local function start()
	local world = Harness.new({
		creatorId = 1,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "moderator" then
					role.Members.Users = { 2 }
				end
			end
		end,
	})
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olivia", UserId = 1 })
	local moderator = world:addPlayer({ Name = "Mia", UserId = 2 })
	local env = world:env()
	for _, player in { owner, moderator } do
		local stats = env.Instance.new("Folder")
		stats.Name = "leaderstats"
		local coins = env.Instance.new("IntValue")
		coins.Name = "Coins"
		coins.Parent = stats
		stats.Parent = player
	end
	world:run(1)
	return world, owner, moderator, world:require(world.game.ServerScriptService.Keystone.API)
end

local function run(world, api, player, line)
	return world:await(api.Run, player, line)[1]
end

test("the example in the wiki adds a command that works like any other", function()
	assert(EXAMPLE, "wiki/Adding-Commands.md has no example under Your first command")
	local world, owner, moderator, api = start()
	local client = world:bootClient(owner)
	world:run(1)
	world:execute(EXAMPLE)
	world:run(1)

	local result = run(world, api, owner, "coins olivia,mia 25")
	assert(result.Ok, result.Message)
	assert(result.Message == "Gave 25 coins to 2 players.", result.Message)
	assert(owner.leaderstats.Coins.Value == 25 and moderator.leaderstats.Coins.Value == 25)

	assert(not run(world, api, owner, "coins mia 20000").Ok, "more than the maximum")
	assert(not run(world, api, moderator, "coins mia 5").Ok, "someone without economy.coins")
	assert(moderator.leaderstats.Coins.Value == 25)

	local catalog = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Session).Catalog:get()
	local offered = false
	for _, command in catalog.Commands do
		offered = offered or command.Name == "coins"
	end
	assert(offered, "someone who was already connected isn't offered the command")
	world:assertNoErrors()
end)

test("scripts can ask for roles, permissions and effects, and add argument types", function()
	local world, owner, moderator, api = start()
	local id, level = world:await(api.GetRole, moderator)
	assert(id == "moderator" and level == 200)
	assert(world:await(api.HasPermission, moderator, "Moderation.Kick"))
	assert(not world:await(api.HasPermission, moderator, "developer.dex"))

	assert(not api.HasEffect(owner, "Fly"))
	assert(run(world, api, owner, "fly me").Ok)
	assert(api.HasEffect(owner, "Fly") and not api.HasEffect(moderator, "Fly"))

	api.AddArgumentType("fruit", {
		Parse = function(_, text)
			if text == "apple" then
				return true, "a fresh apple"
			end
			return false, `There is no fruit called "{text}".`
		end,
	})
	api.AddCommand({
		Name = "eat",
		Category = "Food",
		Description = "Eats something.",
		Args = { { Name = "fruit", Type = "fruit" } },
		Run = function(_, fruit)
			return `You ate {fruit}.`
		end,
	})
	assert(run(world, api, owner, "eat apple").Message == "You ate a fresh apple.")
	local refused = run(world, api, owner, "eat stone")
	assert(not refused.Ok and refused.Message == 'There is no fruit called "stone".', refused.Message)
	world:assertNoErrors()
end)

Harness.finish()
