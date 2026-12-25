--!strict
--[[
	A flood that comes over the whole map as a wave, stands there, and runs off without a trace, for everyone in the server.

	The server says where, when and how high, and Services/Water decides what it costs people. Each device then plays the
	same show by the shared clock, from Client/Effects/Flood, and lets the water take its player along. So nothing is drawn here,
	whoever joins in the middle sees the right moment, and neither the terrain nor anything else on the map is ever changed.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)
local Timeline = require(Server.Parent.Shared.FloodTimeline)
local Viewer = require(Server.Services.Viewer)
local Water = require(Server.Services.Water)

type Context = Registry.Context
type Flood = {
	--- What devices get. Client/Effects/Flood describes it.
	Params: { [string]: any },
	Water: Water.Water,
	Thread: thread?,
}

local EFFECT = "Flood"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 120
--- Studs over the ground, and seconds for which the water is high.
local LOWEST, HIGHEST, USUAL = 6, 60, "18"
local SHORTEST, LONGEST, LASTS = 5, 60, "30"
--- The highest that can be started from the chat, where nobody is asked first.
local HIGHEST_IN_CHAT = 30
--- Studs before the middle at which the wave begins, at least and at most, and how far beyond the last person.
local REACH, BEYOND = NumberRange.new(450, 1000), 120
--- How far the way of the wave is off from straight at whoever runs it, in radians at most.
local ASIDE = 0.25

local current: Flood? = nil
local random = Random.new()

--- Ends it for everyone at once.
local function finish()
	local flood = current
	if not flood then
		return
	end
	current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	if not flood.Params.Ends then
		flood.Water:Stop()
	end
	if flood.Thread and flood.Thread ~= coroutine.running() then
		task.cancel(flood.Thread)
	end
end

--- Does what is due until it is over.
local function play(flood: Flood)
	local params = flood.Params
	local _, _, _, over = Timeline.times(params :: any)
	while true do
		local now = Workspace:GetServerTimeNow()
		if now - params.At > over or params.Ends then
			break
		end
		-- Whatever goes wrong with one person or copy, there has to be a next flood.
		local worked, problem = pcall(flood.Water.Step, flood.Water, now - params.At)
		if not worked then
			warn(`[Keystone] The flood ended early: {problem}`)
			break
		end
		task.wait(Water.TICK)
	end
	if not params.Ends then
		finish()
	end
end

local function show(player: Player, flood: Flood)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, flood.Params, true)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

States.DefineShow("Flood", function()
	return current
end, finish)

return Registry.AllowUnattended({
	{
		Name = "flood",
		Aliases = { "tsunami" },
		Category = "Fun",
		Description = "Lets a wave flood the whole map. It sweeps people away, they swim, and the water runs off again.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "height",
				Type = "number",
				Description = "Studs that the water rises over the ground",
				Default = USUAL,
				Min = LOWEST,
				Max = HIGHEST,
			},
			{
				Name = "seconds",
				Type = "number",
				Description = "How long the water stays high",
				Default = LASTS,
				Min = SHORTEST,
				Max = LONGEST,
			},
			{
				Name = "deadly",
				Type = "boolean",
				Description = "The wave, what it throws people against and drowning hurt people who rank below you",
				Default = "yes",
			},
		},
		Undo = { States = { "Flood", "Body" }, ForEveryone = true },
		Run = function(context: Context, height: number, seconds: number, deadly: boolean)
			if context.FromChat and height > HIGHEST_IN_CHAT then
				context:Fail(
					`From the chat the water can rise {HIGHEST_IN_CHAT} studs. Use the command bar for more, which asks first.`,
					true
				)
			elseif current and not current.Params.Ends then
				context:Fail("There is a flood already. Wait until it is over, or use stopflood.", true)
			end
			local owner = context.Executor
			local who = Viewer.Of(owner)
			local found = Characters.Get(who)
			if not found then
				context:Fail(Viewer.Missing(owner, who), true)
			end
			local root = (found :: Characters.Parts).Root
			local ground = Water.FindGround(root.Position)
			if not ground then
				context:Fail(
					"There is no ground around you that water could stand on. Try it where the map is.",
					true
				)
			end
			-- What is left of one that was stopped.
			finish()

			local position = Vector3.new(root.Position.X, ground :: number, root.Position.Z)
			local look = root.CFrame.LookVector
			local seed = random:NextInteger(1, 1000000)
			local params: { [string]: any } = {
				Position = position,
				-- Towards whoever runs it, so that they see it come.
				Heading = math.atan2(-look.Z, -look.X) + random:NextNumber(-ASIDE, ASIDE),
				Height = height,
				Seconds = seconds,
				Reach = math.clamp(Water.Spread(position) + BEYOND, REACH.Min, REACH.Max),
				Seed = seed,
				At = Workspace:GetServerTimeNow(),
				Deadly = deadly,
			}
			local flood: Flood = {
				Params = params,
				Water = Water.new({
					Flood = params :: any,
					Deadly = deadly,
					Owner = owner,
					Level = Permissions.GetRole(owner).Level,
				}),
			}
			current = flood
			for _, player in Players:GetPlayers() do
				show(player, flood)
			end
			-- After that, since it ends at once if its first step goes wrong.
			flood.Thread = task.spawn(play, flood)
			local arrives = math.round(Timeline.WARN + params.Reach / Timeline.speed(params :: any))
			local rest = if deadly
				then "It hurts people who rank below you."
				else "It sweeps people away, but nobody gets hurt."
			return `A wave gets here in {arrives} seconds and the water rises {math.round(height)} studs. {rest}`
		end,
	},
	{
		Name = "stopflood",
		Aliases = { "unflood" },
		Category = "Fun",
		Description = "Lets the water of a flood run off right away.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			local flood = current
			if not flood or flood.Params.Ends then
				context:Nothing("There is no flood to stop.")
			end
			local params = (flood :: Flood).Params
			-- Whoever joins now is told as well.
			params.Ends = Workspace:GetServerTimeNow()
			for _, player in Players:GetPlayers() do
				if Effects.Has(player, EFFECT) then
					Network.Push(player, "effectData", { Name = EFFECT, Data = { Ends = params.Ends } })
				end
			end
			local water = (flood :: Flood).Water
			water:Stop()
			task.delay(Timeline.STOP, function()
				if current == flood then
					finish()
				end
			end)
			return "The water runs off."
		end,
	},
} :: { Registry.Definition })
