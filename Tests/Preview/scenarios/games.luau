--[[
	Hide and seek, tag, a race and zombies: the invitation, the time and the scoreboard, the large words, a seeker who waits, the dark
	around somebody who is hunted, and the end.
]]

local Harness = require("../../Harness")
local session = require("../session")

local Vector2, Vector3 = Harness.types.Vector2, Harness.types.Vector3
local CFrame = Harness.types.CFrame

local function command(world, player, text)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	local result = response.Results[1]
	assert(result.Ok, `{text}: {result.Message}`)
end

--- What everybody's devices show, as the server has it.
local function viewOf(world, player)
	local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
	for _, update in Effects.GetClientEffects(player) do
		if update.Name == "Game" then
			return update.Params
		end
	end
	error("there is no game")
end

--- Moves everybody apart a step at a time, as if they ran.
local function spread(world, players, view)
	for step = 1, 4 do
		local index = 0
		for _, player in players do
			index += 1
			local root = player.Character.HumanoidRootPart
			if not root.Anchored then
				local angle, away = index * 1.3, 18 * step
				player.Character:PivotTo(
					CFrame.new(view.Middle + Vector3.new(math.cos(angle) * away, 0, math.sin(angle) * away))
				)
			end
		end
		world:run(0.1)
	end
end

local function rowOf(view, player)
	for _, row in view.Rows do
		if row.UserId == player.UserId then
			return row
		end
	end
	return nil
end

local function wait(world, view)
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 0.1)
end

--- The invitation of somebody without a role, and of whoever starts it.
local function invite(harness, capture, film)
	local world, client, players = session(harness)
	local guest = world:bootClient(players.GraceHopper)
	-- The welcome is gone by then.
	world:run(8)
	command(world, players.Builderman, "hideandseek")
	film(guest, "opening", { seconds = 0.4 })
	world:run(1)
	capture(guest, "asked")
	command(world, players.alanturing, "joingame")
	command(world, players.GraceHopper, "joingame")
	world:run(4)
	capture(guest, "joined")
	capture(client, "host")
end

local function tag(harness, capture, film, theme)
	local world, client, players = session(harness, {
		configure = function(config)
			config.Interface.Theme = theme or config.Interface.Theme
		end,
	})
	world:run(8)
	command(world, players.Builderman, "tag all 2 classic now")
	film(client, "start", { seconds = 0.6 })
	world:run(0.6)
	capture(client, "ready")
	local view = viewOf(world, players.Builderman)
	spread(world, players, view)
	wait(world, view)
	world:run(5)
	capture(client, "play")
	-- Which is how a phone gets to see the scoreboard.
	local bar = client:gui().KeystoneGame.Bar
	client:click(bar)
	world:run(1)
	capture(client, "pressed")
	client:click(bar)
	world:run(0.5)
	-- Whoever is it goes to somebody else.
	local it, other
	for _, player in players do
		if rowOf(view, player).Role == "it" then
			it = player
		else
			other = player
		end
	end
	local place = other.Character.HumanoidRootPart.Position
	it.Character:PivotTo(CFrame.new(place + Vector3.new(20, 0, 0)))
	world:run(3)
	for step = 1, 6 do
		it.Character:PivotTo(CFrame.new(place + Vector3.new(20 - 3 * step, 0, 0)))
		world:run(0.05)
	end
	world:run(0.4)
	capture(client, "tagged")
	wait(world, view)
	film(client, "end", { seconds = 1.2, every = 1 / 10 })
	world:run(1)
	capture(client, "over")
end

local function hide(harness, capture)
	local world, client, players = session(harness)
	world:run(8)
	-- Until the one whose screen this is has to search.
	local view
	for _ = 1, 40 do
		command(world, players.Builderman, "hideandseek all 1 seek now")
		world:run(1)
		view = viewOf(world, players.Builderman)
		if rowOf(view, players.Builderman).Role == "seeker" then
			break
		end
		command(world, players.Builderman, "stopgame")
		world:run(12)
	end
	world:run(4)
	capture(client, "blind")
	spread(world, players, view)
	wait(world, view)
	world:run(1)
	capture(client, "seek")
	-- Out of the field.
	for step = 1, 6 do
		players.Builderman.Character:PivotTo(CFrame.new(view.Middle + Vector3.new(36 * step, 0, 0)))
		world:run(0.1)
	end
	world:run(2)
	capture(client, "outside")
end

local COURSE = { Vector3.new(0, 3, 0), Vector3.new(80, 3, 0), Vector3.new(80, 3, 80), Vector3.new(0, 3, 80) }

local function race(harness, capture)
	local world, client, players = session(harness)
	for _, point in COURSE do
		players.Builderman.Character:PivotTo(CFrame.new(point))
		command(world, players.Builderman, "racepoint")
	end
	world:run(8)
	command(world, players.Builderman, "race all 1 now")
	world:run(3)
	capture(client, "ready")
	local view = viewOf(world, players.Builderman)
	wait(world, view)
	world:run(0.3)
	capture(client, "go")
	for _, name in { "Ada_Lovelace", "Builderman", "alanturing" } do
		for index = 2, if name == "alanturing" then 3 else 4 do
			local from, to = COURSE[index - 1], COURSE[index]
			for step = 1, 20 do
				players[name].Character:PivotTo(CFrame.new(from:Lerp(to, step / 20)))
				world:run(0.05)
			end
			if name == "Builderman" and index == 3 then
				world:run(0.3)
				capture(client, "split")
			end
		end
	end
	world:run(1)
	capture(client, "finished")
	wait(world, view)
	world:run(2)
	capture(client, "over")
end

--- Zombies: running, the dark at each step of danger, being caught, and the list in the end.
local function zombies(harness, capture, film)
	local world, client, players = session(harness)
	world:run(8)
	command(world, players.Builderman, "zombies all 100 4 now")
	world:run(0.8)
	capture(client, "ready")
	local view = viewOf(world, players.Builderman)
	spread(world, players, view)
	wait(world, view)
	-- What the server would say, one step after another. Nobody is really there.
	local Server = world.game.ServerScriptService.Keystone.Server
	local Hunt =
		world:require(world.game.ServerScriptService.Keystone.Features.Games.Server.Games.Zombies.Hunt)
	Hunt.Think = function() end
	Hunt.Step = function() end
	local Network = world:require(Server.Network)
	local before = Network.Push
	Network.Push = function(player, kind, data)
		if kind == "effectData" and type(data.Data) == "table" and data.Data.Danger then
			return
		end
		return before(player, kind, data)
	end
	world:run(4)
	for danger = 1, 4 do
		before(players.Builderman, "effectData", { Name = "Game", Data = { Danger = danger } })
		world:run(0.9)
		capture(client, `danger{danger}`, { backdrop = "all" })
	end
	film(client, "beat", { seconds = 1, every = 1 / 12 })
	world:run(30)
	for _, name in { "alanturing", "GraceHopper" } do
		players[name].Character.Humanoid.Health = 0
		world:run(9)
	end
	players.Builderman.Character.Humanoid.Health = 0
	world:run(0.7)
	capture(client, "caught")
	world:run(10)
	rowOf(view, players.alanturing).Score = 2
	client:click(client:gui().KeystoneGame.Bar)
	world:run(1)
	capture(client, "board")
	client:click(client:gui().KeystoneGame.Bar)
	players.Ada_Lovelace.Character.Humanoid.Health = 0
	world:run(2.6)
	capture(client, "over")
end

local list = {}
for name, run in { invite = invite, tag = tag, hide = hide, race = race, zombies = zombies } do
	table.insert(list, { name = `games-{name}`, run = run })
	table.insert(
		list,
		{ name = `games-{name}-phone`, viewport = Vector2.new(844, 390), platform = "touch", run = run }
	)
	table.insert(
		list,
		{ name = `games-{name}-upright`, viewport = Vector2.new(390, 844), platform = "touch", run = run }
	)
end
--- The same with the other themes.
for _, theme in { "Paper", "Terminal" } do
	table.insert(list, {
		name = `games-tag-{string.lower(theme)}`,
		run = function(harness, capture, film)
			tag(harness, capture, film, theme)
		end,
	})
end
return list
