--!strict
--[[
	Weather for everyone, until clearweather.

	Each device draws the weather around its own camera, so it costs the same with any number of
	players and stays out of buildings. Client/Effects/Weather decides what it looks like. It only adds to the
	picture and changes nothing in Lighting, so it goes together with the time, fog and light that
	other commands set, and restorelighting leaves it alone.

	A storm also has lightning, drawn by Client/Effects/Lightning. Devices work out each flash from a seed and the shared
	clock, so the server only says once when the storm began and where its middle is, and again when everyone has
	gone somewhere else. Lightning is only light: it hurts nobody and touches nothing.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local LightningTimeline = require(Server.Parent.Shared.LightningTimeline)
local Network = require(Server.Network)
local Registry = require(Server.Registry)

type Context = Registry.Context

local EFFECT = "Weather"
local LIGHTNING = "Lightning"
--- Studs around somebody in which others are in the same place, for the middle of a storm. It moves when nobody is
--- within as many of it any more, which is looked at every so many seconds.
local TOGETHER = 800
local LOOK_SECONDS = 12
--- Middles that are remembered. Only flashes that can still be seen or heard need an earlier one.
local MIDDLES = 3

type Storm = { Seed: number, At: number, Middles: { LightningTimeline.Middle } }

--- One of those in Client/Effects/Weather/Kinds.luau, or nil without weather.
local current: string? = nil
local storm: Storm? = nil
local seeds = Random.new()

--- The middle of most people, or nil if nobody is anywhere. Whether somebody is near the place that was the middle
--- until now comes second.
local function findMiddle(old: Vector3?): (Vector3?, boolean)
	local places: { Vector3 } = {}
	local isNear = false
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(places, root.Position)
			isNear = isNear or (old ~= nil and (root.Position - old).Magnitude < TOGETHER)
		end
	end
	local best: Vector3?, most = nil, 0
	for _, place in places do
		local sum, count = Vector3.zero, 0
		for _, other in places do
			if (other - place).Magnitude < TOGETHER then
				sum += other
				count += 1
			end
		end
		if count > most then
			best, most = sum / count, count
		end
	end
	return best, isNear
end

--- Follows people who all go somewhere else, until the storm is over.
local function follow(mine: Storm)
	while true do
		task.wait(LOOK_SECONDS)
		if storm ~= mine then
			return
		end
		local middles = mine.Middles
		local place, isNear = findMiddle(middles[#middles].Place)
		if not place or isNear then
			continue
		end
		-- From a moment on that is still to come, so nothing that is seen moves.
		table.insert(middles, { From = Workspace:GetServerTimeNow() - mine.At + 1, Place = place })
		if #middles > MIDDLES then
			table.remove(middles, 1)
		end
		for _, player in Players:GetPlayers() do
			if Effects.Has(player, LIGHTNING) then
				Network.Push(player, "effectData", { Name = LIGHTNING, Data = middles })
			end
		end
	end
end

local function show(player: Player, kind: string)
	-- Without attributes, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, { Kind = kind }, true)
	if storm then
		Effects.StartOnClient(player, LIGHTNING, storm :: any, true)
	else
		Effects.Stop(player, LIGHTNING)
	end
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

--- A command that changes the weather.
local function change(name: string, kind: string, description: string, reply: string): Registry.Definition
	return {
		Name = name,
		Category = "World",
		Description = description,
		Run = function(context: Context)
			if current == kind then
				context:Nothing(
					`There is {if name == "storm" then "a storm" else name} already. Use clearweather to end it.`
				)
			end
			current, storm = kind, nil
			if kind == "Storm" then
				local place = findMiddle()
				local mine: Storm = {
					Seed = seeds:NextInteger(1, 2 ^ 30),
					At = Workspace:GetServerTimeNow(),
					Middles = { { From = 0, Place = place or Vector3.zero } },
				}
				storm = mine
				task.spawn(follow, mine)
			end
			for _, player in Players:GetPlayers() do
				show(player, kind)
			end
			return reply
		end,
	}
end

return Registry.AllowUnattended({
	change("rain", "Rain", "Makes it rain for everyone, until clearweather.", "It is raining."),
	change("snow", "Snow", "Makes it snow for everyone, until clearweather.", "It is snowing."),
	change(
		"storm",
		"Storm",
		"Brings heavy rain with wind, lightning and thunder, until clearweather.",
		"A storm has come up."
	),
	{
		Name = "clearweather",
		Category = "World",
		Description = "Ends rain, snow and storms.",
		Run = function(context: Context)
			if not current then
				context:Nothing("There is no rain, snow or storm.")
			end
			current, storm = nil, nil
			for _, player in Players:GetPlayers() do
				Effects.Stop(player, EFFECT)
				Effects.Stop(player, LIGHTNING)
			end
			return "The weather has cleared up."
		end,
	},
} :: { Registry.Definition })
