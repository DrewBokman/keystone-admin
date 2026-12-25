--!strict
--[[
	A tornado for everyone in the server, in five strengths that each look different.

	The server decides who, when, how strong, the seed, the way it takes over the map, and everything that happens
	to people, which is in Services/Whirl. Each device then plays the same show by the shared clock, from
	Client/Effects/Tornado, so nothing is drawn here and whoever joins in the middle sees the right moment. Nothing on
	the map is ever changed.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Ground = require(Server.Services.Ground)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)
local Timeline = require(Server.Parent.Shared.TornadoTimeline)
local Whirl = require(Server.Services.Whirl)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context
type Tornado = {
	--- What devices get. Client/Effects/Tornado describes it.
	Params: { [string]: any },
	Whirl: Whirl.Whirl,
	Thread: thread?,
}

local EFFECT = "Tornado"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 120
--- The strongest that chat allows, where nothing asks first.
local STRONGEST_IN_CHAT = 3

--- Without a target: how far away it touches down at least, in studs and in radii of its foot, and out of its reach.
--- Where the map is too small for that, parts of it are tried.
local AHEAD, AHEAD_RADII, AHEAD_CLEAR = 90, 1.5, 20
local NEARER = { 1, 0.75, 0.5, 0.25 }
--- How far its way can turn from where it heads first, in radians, and the seconds of one bend, there and back.
local MOST_BEND = 0.6
local BEND_SECONDS = NumberRange.new(26, 40)
--- Where to go instead when there is no ground ahead, in degrees.
local WAYS_ROUND = { 0, 40, -40, 80, -80, 125, -125, 180 }
--- Up to so many of them are in front of someone.
local FRONT = 40
--- Studs that its foot goes up or down from one point of its way to the next, so that it doesn't jump onto towers.
local MOST_CLIMB = 25
--- Around each point ground is looked for in some places, this many studs away, and one of the lowest counts. So it
--- goes over the roof of a house instead of climbing on it.
local ASIDE = 16

--- What is said about one that touches down within its reach of whoever sent it.
local CLOSE = "right next to you, since the map is too small for more,"

local current: Tornado? = nil
local random = Random.new()

local STRENGTHS: { string } = {}
local SPELLINGS: { [string]: string } = {}
local WORDS: { [string]: string } = {}
for index, kind in Timeline.KINDS do
	STRENGTHS[index] = kind.Name
	SPELLINGS[tostring(index)] = kind.Name
	SPELLINGS[`ef{index}`] = kind.Name
	WORDS[kind.Name] = kind.Words
end

--- The height of the ground around a place, or nil without any.
local function findHeight(spot: Vector3): number?
	local heights: { number } = {}
	for _, offset in { Vector3.zero, Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local ground = Ground.Find(spot + offset * ASIDE)
		if ground then
			table.insert(heights, ground.Y)
		elseif offset == Vector3.zero then
			return nil
		end
	end
	table.sort(heights)
	-- Not the very lowest, which can be a hole.
	return heights[math.min(2, #heights)]
end

--[[
	The way that a tornado takes, as points on the ground for equal steps of time, for Timeline.foot. It is at a place
	at a moment, heads somewhere there, and bends slowly before and after. It keeps to where there is ground, if there
	is any.
]]
local function findWay(kind: Timeline.Kind, place: Vector3, at: number, heading: Vector3): { Vector3 }
	local count, seconds = Timeline.steps(kind)
	local rate = 2 * math.pi / random:NextNumber(BEND_SECONDS.Min, BEND_SECONDS.Max)
	local phase = random:NextNumber(0, 2 * math.pi)
	local start = math.atan2(heading.Z, heading.X)
	local function headingAt(t: number): number
		return start + MOST_BEND * (math.sin(rate * (t - at) + phase) - math.sin(phase))
	end

	--- Goes on from there to a point of its way, over all others on the way to it.
	local points: { Vector3 } = {}
	local function follow(from: number, to: number, direction: number)
		local last, time, turn = place, at, 0
		for index = from, to, direction do
			local moment = Timeline.DROP + (index - 1) * seconds
			local angle = headingAt((time + moment) / 2)
			local step = kind.Speed * (moment - time)
			local found: Vector3? = nil
			for _, degrees in WAYS_ROUND do
				local try = angle + turn + math.rad(degrees)
				local spot = last + Vector3.new(math.cos(try), 0, math.sin(try)) * step
				local height = findHeight(spot)
				if height then
					found = Vector3.new(
						spot.X,
						math.clamp(height, last.Y - MOST_CLIMB, last.Y + MOST_CLIMB),
						spot.Z
					)
					turn += math.rad(degrees)
					break
				end
			end
			last = found or last + Vector3.new(math.cos(angle + turn), 0, math.sin(angle + turn)) * step
			points[index] = last
			time = moment
		end
	end
	local first = math.clamp(math.ceil((at - Timeline.DROP) / seconds) + 1, 2, count)
	follow(first, count, 1)
	follow(first - 1, 1, -1)
	return points
end

--- Somewhere on the ground below someone, or at the height of their feet when they are over nothing.
local function groundUnder(parts: Characters.Parts): Vector3
	local position = parts.Root.Position
	local height = findHeight(position) or position.Y - 3
	return Vector3.new(position.X, height, position.Z)
end

--- Towards someone, so that they see it coming and have time to run. It gets to where they are now.
local function wayTowards(kind: Timeline.Kind, reach: number, parts: Characters.Parts): { Vector3 }
	local place = groundUnder(parts)
	-- It touches down this far away, and is still travelling.
	local at = Timeline.TOUCH + 5 + reach / kind.Speed
	-- From somewhere that is part of the map, if they aren't at its end.
	local heading = Vector3.xAxis
	for _ = 1, 8 do
		local angle = random:NextNumber(0, 2 * math.pi)
		heading = Vector3.new(math.cos(angle), 0, math.sin(angle))
		if findHeight(place - heading * kind.Speed * (at - Timeline.DROP)) then
			break
		end
	end
	return findWay(kind, place, at, heading)
end

--[[
	In front of someone, and past them. Where the map ends there, it is to one side or behind them, and on a small map
	as far away as there is ground. Returns the way, and whether it touches down in front of them, near them, or so
	close that it pulls at them at once.
]]
local function wayInFront(kind: Timeline.Kind, reach: number, parts: Characters.Parts): ({ Vector3 }, string)
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	local ground = groundUnder(parts)
	local away = math.max(AHEAD + AHEAD_RADII * kind.Foot, reach + AHEAD_CLEAR)
	local place, where = ground, CLOSE
	local function tryAt(share: number): boolean
		for _, degrees in WAYS_ROUND do
			local way = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(look)
			local spot = ground + way * away * share
			local height = findHeight(spot)
			if height then
				place, look = Vector3.new(spot.X, height, spot.Z), way
				if away * share > reach then
					where = if math.abs(degrees) <= FRONT then "in front of you" else "near you"
				end
				return true
			end
		end
		return false
	end
	for _, share in NEARER do
		if tryAt(share) then
			break
		end
	end
	-- Across their view and a little away from them.
	local side = if random:NextInteger(0, 1) == 0 then 1 else -1
	local turn = math.rad(side * random:NextNumber(55, 80))
	return findWay(kind, place, Timeline.TOUCH, CFrame.Angles(0, turn, 0):VectorToWorldSpace(look)), where
end

--- Ends it for everyone at once.
local function finish()
	local tornado = current
	if not tornado then
		return
	end
	current = nil
	tornado.Whirl.Finish()
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	if tornado.Thread and tornado.Thread ~= coroutine.running() then
		task.cancel(tornado.Thread)
	end
end

--- Looks after people as long as it lasts, and cleans up in the end.
local function play(tornado: Tornado, kind: Timeline.Kind)
	local _, _, over = Timeline.times(kind)
	while true do
		local t = Workspace:GetServerTimeNow() - tornado.Params.At
		if t >= over then
			break
		end
		-- Whatever goes wrong with one person, nobody may stay held, and there has to be a next tornado.
		local worked, problem = pcall(tornado.Whirl.Look, t)
		if not worked then
			warn(`[Keystone] The tornado ended early: {problem}`)
			break
		end
		task.wait(Whirl.TICK)
	end
	finish()
end

local function show(player: Player, tornado: Tornado)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, tornado.Params, true)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

States.DefineShow("Tornado", function()
	return current
end, finish)

return Registry.AllowUnattended({
	{
		Name = "tornado",
		Aliases = { "twister" },
		Category = "Fun",
		Description = "Sends a tornado over the map. People are only thrown around, unless deadly is on.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "strength",
				Type = "option",
				Options = STRENGTHS,
				Also = SPELLINGS,
				Words = WORDS,
				Default = "e3",
			},
			{
				Name = "target",
				Type = "player",
				Description = "Whom it comes towards. Nobody means in front of you",
				Optional = true,
			},
			{
				Name = "deadly",
				Type = "boolean",
				Description = "Defeats people it picks up who rank below you",
				Default = "no",
			},
		},
		Undo = { States = { "Tornado", "Body" }, ForEveryone = true },
		Run = function(context: Context, name: string, target: Player?, deadly: boolean)
			local strength = table.find(STRENGTHS, name) :: number
			if context.FromChat and (deadly or strength > STRONGEST_IN_CHAT) then
				context:Fail("Use the command bar for this, which asks first.", true)
			elseif current then
				context:Fail("There is a tornado already. Wait until it is over, or use stoptornado.", true)
			end
			local owner = context.Executor
			local viewer = target or Viewer.Of(owner)
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(owner, viewer), true)
			end
			local kind, force = Timeline.KINDS[strength], Whirl.FORCES[strength]
			local points, where
			if target then
				points = wayTowards(kind, force.Reach, parts :: Characters.Parts)
				where = if target == owner then "near you" else `near {target.DisplayName}`
			else
				points, where = wayInFront(kind, force.Reach, parts :: Characters.Parts)
				if viewer ~= owner then
					where = string.gsub(where, "you$", viewer.DisplayName)
				end
			end
			local at = Workspace:GetServerTimeNow()
			local tornado: Tornado = {
				Params = {
					Points = points,
					At = at,
					Strength = strength,
					Seed = random:NextInteger(1, 1000000),
				},
				Whirl = Whirl.new({
					Strength = strength,
					Points = points,
					Deadly = deadly,
					Owner = owner,
					Level = Permissions.GetRole(owner).Level,
				}),
			}
			current = tornado
			for _, player in Players:GetPlayers() do
				show(player, tornado)
			end
			-- After that, since it ends at once if its first step goes wrong.
			tornado.Thread = task.spawn(play, tornado, kind)
			return `An {name} tornado touches down {where} in {Timeline.TOUCH} seconds. {if deadly
				then "It defeats people it picks up who rank below you."
				else "Nobody gets hurt."}`
		end,
	},
	{
		Name = "stoptornado",
		Aliases = { "untornado" },
		Category = "Fun",
		Description = "Ends a tornado at once and cleans up after it.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not current then
				context:Nothing("There is no tornado to stop.")
			end
			finish()
			return "Stopped the tornado."
		end,
	},
} :: { Registry.Definition })
