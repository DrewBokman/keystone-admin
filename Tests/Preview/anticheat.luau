--[[
	A server on which the anti-cheat has found things, for scenarios that show it:

		local place = busy(Harness, { People = "few" })
		place.world, place.client, place.players

	The incidents are made up, and go through the real Score. What a check would really find is not shown here.
]]

--- Who the client belongs to, and how much there is to see.
export type Options = {
	--- "none", "few", or how many.
	People: (string | number)?,
	--- Whether the checks know the game already. They do unless this is false.
	Learned: boolean?,
	--- Whether something waits for an answer.
	Question: boolean?,
	--- Whether a check went off for everybody. False keeps it from happening where there are many people.
	Suspended: boolean?,
	--- "owner" (default) or "moderator".
	As: string?,
	Theme: string?,
	Configure: ((config: any) -> ())?,
}

local OWNER, ADMIN, MODERATOR = 1, 7, 31

local PEOPLE = {
	{ Name = "Ada_Lovelace", UserId = ADMIN, DisplayName = "Ada" },
	{ Name = "GraceHopper", UserId = MODERATOR, DisplayName = "Grace" },
	{ Name = "alanturing", UserId = 12, DisplayName = "Alan" },
	{ Name = "xX_LongestNameXx_20", UserId = 98765432, DisplayName = "Somebody Longname" },
	{ Name = "nova_dash", UserId = 41, DisplayName = "Nova" },
	{ Name = "kiwi_builds", UserId = 42, DisplayName = "Kiwi" },
	{ Name = "RiverStone7", UserId = 43, DisplayName = "River" },
	{ Name = "patchwork_lee", UserId = 44, DisplayName = "Lee" },
}

--- No check finds something about three people, because it would be suspended for that.
--- What was found about whom: seconds before now, who, the check, its numbers, and what was done.
local STORY = {
	{ 420, "RiverStone7", "Drop", { 60, 44 } },
	{ 330, "xX_LongestNameXx_20", "Reach", { 22, 12 } },
	{ 325, "xX_LongestNameXx_20", "Reach", { 24, 12 } },
	{ 240, "alanturing", "Speed", { 27, 18 } },
	{ 200, "nova_dash", "Speed", { 29, 18 } },
	{ 180, "xX_LongestNameXx_20", "Rate", { 41, 20 } },
	{ 150, "nova_dash", "Speed", { 34, 18 }, "back" },
	{ 120, "nova_dash", "Teleport", { 61, 9 } },
	{ 110, "kiwi_builds", "Tools", { 3, 1 } },
	{ 95, "nova_dash", "Rise", { 26, 8 }, "back" },
	{ 80, "alanturing", "Rise", { 14, 8 } },
	{ 60, "nova_dash", "Reach", { 31, 12 } },
	{ 50, "nova_dash", "Reach", { 38, 12 } },
	{ 40, "alanturing", "Arguments", { 2 } },
	{ 30, "nova_dash", "Hover", { 19 }, "held" },
	{ 12, "nova_dash", "Speed", { 47, 18 }, "back" },
	{ 6, "patchwork_lee", "Tools", { 2, 1 } },
}

--- Seconds in one step while nothing is looked at.
local COARSE = 0.5

local KINDS = {
	{ "Speed", { 31, 18 } },
	{ "Reach", { 21, 12 } },
	{ "Rise", { 17, 8 } },
	{ "Rate", { 38, 20 } },
	{ "Arguments", { 1 } },
	{ "Step", { 14, 5 } },
	{ "Walls", { 4 } },
}

return function(Harness: any, given: Options?): any
	local options: Options = given or {}
	local world = Harness.new({
		creatorId = OWNER,
		configure = function(config)
			config.Interface.Blur = options.Theme ~= "Terminal"
			config.Interface.Theme = options.Theme or config.Interface.Theme
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				elseif role.Id == "moderator" then
					role.Members.Users = { MODERATOR }
				end
			end
			if options.Configure then
				options.Configure(config)
			end
		end,
	})
	world:bootServer()
	local place = { world = world, players = {} }

	--- A module of the server's anti-cheat.
	function place.module(name: string): any
		return world:require(world.root.proxy.Server.AntiCheat[name])
	end

	--- Something was found about somebody.
	function place.find(name: string, check: string, numbers: { number }, outcome: string?)
		local player = place.players[name]
		local counted = place.module("Score").Add({
			Player = player,
			Check = check,
			Strength = 1,
			Numbers = numbers,
			At = world:env().os.clock(),
		})
		if counted and outcome then
			place.module("Score").NoteOutcome(player, outcome)
		end
	end

	--- Runs a line of commands as somebody.
	function place.command(name: string, line: string)
		world:run(0.5)
		world:invokeRemote(place.players[name], world.game.ReplicatedStorage.Keystone.Request, "run", line)
	end

	place.players.Builderman = world:addPlayer({ Name = "Builderman", UserId = OWNER })
	for _, person in PEOPLE do
		place.players[person.Name] = world:addPlayer(table.clone(person))
	end
	local Learning, Checks = place.module("Learning"), place.module("Checks")
	if options.Learned ~= false or options.Question then
		world:await(function()
			return world
				:require(world.root.proxy.Server.Store)
				.Update(`anticheat/{world.game.PlaceId}`, function()
					local document = Learning.new()
					for id, check in Checks.All do
						if not check.Later and options.Learned ~= false then
							Learning.Teach(
								document,
								id,
								{ Teachers = 60, Seconds = 400000, Counts = {}, Shared = {} },
								world.game.PlaceVersion
							)
						end
					end
					if options.Question then
						document.Checks.Walls = nil
						Learning.Teach(
							document,
							"Walls",
							{ Teachers = 40, Seconds = 50000, Counts = { all = 30 }, Shared = { all = 3 } },
							world.game.PlaceVersion
						)
					end
					return document
				end)
		end)
		-- Has it read again.
		world:await(function()
			return place.module("Calibration").SetMode("Fling", "notice")
		end)
		world:await(function()
			return place.module("Calibration").SetMode("Fling", nil)
		end)
	end
	world:run(1)

	if options.Suspended then
		for name in place.players do
			place.find(name, "Step", { 14, 5 })
		end
		world:run(1)
	end
	if type(options.People) == "number" then
		if options.Suspended == false then
			-- So many people with incidents would have the checks suspended at once.
			place.module("Calibration").NoteHit = function() end
		end
		for index = 1, options.People :: number do
			local name = `Visitor_{index}`
			place.players[name] =
				world:addPlayer({ Name = name, UserId = 1000 + index, DisplayName = `Visitor {index}` })
		end
		world:run(1)
		for index = 1, options.People :: number do
			for turn = 0, index % 5 + 1 do
				local kind = KINDS[(index + turn * 3) % #KINDS + 1]
				place.find(`Visitor_{index}`, kind[1], kind[2])
			end
		end
		world:run(2)
	elseif (options.People or "few") == "few" then
		local time = STORY[1][1] :: number
		for _, event in STORY do
			world:run(math.max(time - (event[1] :: number), COARSE), COARSE)
			time = event[1] :: number
			place.find(event[2], event[3], event[4], event[5])
		end
		world:run(time, COARSE)
	end
	place.client =
		world:bootClient(place.players[if options.As == "moderator" then "GraceHopper" else "Builderman"])
	world:run(1)
	return place
end
