--!strict
--[[
	A black hole for everyone in the server, over a place in front of somebody.

	The server says where, when and for how long, and Services/Maw does what happens to people, clones and loose things. Each
	device then plays the same one by the shared clock, from Client/Effects/Blackhole, so nothing is drawn here, and whoever
	joins in the middle sees the right moment. Nothing on the map is ever changed for good.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Dangers = require(Server.Services.Dangers)
local Effects = require(Server.Effects)
local Ground = require(Server.Services.Ground)
local Maw = require(Server.Services.Maw)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Readings = require(Server.Services.Readings)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)
local Timeline = require(Server.Parent.Shared.BlackholeTimeline)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context
type Hole = {
	--- What devices get. Client/Effects/Blackhole describes it.
	Params: { [string]: any },
	Maw: Maw.Maw,
	--- Seconds until nothing is left.
	Over: number,
	Thread: thread?,
}

local EFFECT = "Blackhole"
--- Seconds between uses, per player. There is never more than one at a time.
local COOLDOWN = 120
--- The longest that can be started from the chat, where nobody is asked first.
local LONGEST_IN_CHAT = 30
--- Studs in front of somebody at which it opens: near enough to feel it, far enough to see all of it. Where there is no
--- ground, closer.
local AHEAD, CLOSER = 66, { 1, 0.75, 0.5, 0.25, 0 }
--- Where there is something above, it is smaller and lower, down to this. Studs that are kept free above its middle.
local SCALES, FREE = { 1, 0.8, 0.6, 0.45 }, 14

--- Studs above somebody in which a ceiling means that they are indoors.
local INDOORS = 70

local current: Hole? = nil
local random = Random.new()

--- Ends it for everyone at once.
local function finish()
	local hole = current
	if not hole then
		return
	end
	current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	Dangers.Forget(EFFECT)
	hole.Maw:Finish()
	if hole.Thread and hole.Thread ~= coroutine.running() then
		task.cancel(hole.Thread)
	end
end

--- Does what is due until it is over.
local function play(hole: Hole)
	local at: number, maw = hole.Params.At, hole.Maw
	local _, flash = Timeline.times(hole.Params.Seconds)
	-- Whatever goes wrong with one thing or person, the rest has to be put back, and there has to be a next one.
	local worked, problem = pcall(function()
		task.spawn(maw.Gather, maw)
		while true do
			local t = Workspace:GetServerTimeNow() - at
			maw:Look(t)
			if t > flash then
				break
			end
			task.wait(Maw.TICK)
		end
	end)
	if not worked then
		warn(`[Keystone] The black hole pulls nobody any more: {problem}`)
	end
	maw:Finish()
	Dangers.Forget(EFFECT)
	task.wait(at + hole.Over - Workspace:GetServerTimeNow())
	finish()
end

local function show(player: Player, hole: Hole)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, hole.Params, true)
end

--- Tells every device something about it, or only that of one player.
local function tell(data: { [string]: any }, only: Player?)
	for _, player in Players:GetPlayers() do
		if Effects.Has(player, EFFECT) and (not only or player == only) then
			Network.Push(player, "effectData", { Name = EFFECT, Data = data })
		end
	end
end

--- Over which place on the ground it opens, in front of somebody, and how large it can be there.
local function choose(parts: Characters.Parts): (Vector3, number)
	local position = parts.Root.Position
	local look = parts.Root.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Someone who lies on their back looks at the sky.
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	local params = Readings.SolidParams()
	local best, room = position - Vector3.new(0, 3, 0), SCALES[#SCALES]
	local isFound = false
	-- Below a roof it is about the floor, not about what is on top of the roof.
	local isInside = Workspace:Raycast(position, Vector3.new(0, INDOORS, 0), params) ~= nil
	for _, share in CLOSER do
		local spot = position + look * share * AHEAD
		local floor = if isInside
			then Workspace:Raycast(spot + Vector3.new(0, 4, 0), Vector3.new(0, -30, 0), params)
			else nil
		local place = if isInside then floor and floor.Position else Ground.Find(spot)
		if not place then
			continue
		elseif not isFound then
			best, isFound = place, true
		end
		for _, scale in SCALES do
			local up = Vector3.new(0, Timeline.HEIGHT * scale + FREE * scale, 0)
			if scale > room and not Workspace:Raycast(place + Vector3.new(0, 1, 0), up, params) then
				best, room = place, scale
			end
		end
		if room == SCALES[1] then
			break
		end
	end
	return best, room
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

States.DefineShow("Blackhole", function()
	return current
end, finish)

return Registry.AllowUnattended({
	{
		Name = "blackhole",
		Aliases = { "hole" },
		Category = "Fun",
		Description = "Opens a black hole that pulls in loose things and people below your role. They come back at a spawn.",
		Dangerous = true,
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "target",
				Type = "player",
				Description = "In front of whom it opens. Nobody means in front of you. Name yourself to be pulled in as well",
				Optional = true,
			},
			{
				Name = "seconds",
				Type = "number",
				Min = Timeline.SECONDS.Min,
				Max = Timeline.SECONDS.Max,
				Description = "How long it pulls",
				Default = Timeline.USUAL,
			},
		},
		Undo = { States = { "Blackhole", "Body" }, ForEveryone = true },
		Run = function(context: Context, target: Player?, seconds: number)
			if context.FromChat and seconds > LONGEST_IN_CHAT then
				context:Fail("Use the command bar for this, which asks first.", true)
			elseif current and not current.Params.Ends then
				context:Fail(
					"There is a black hole already. Wait until it is gone, or use stopblackhole.",
					true
				)
			end
			local owner = context.Executor
			local viewer = target or Viewer.Of(owner)
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(owner, viewer), true)
			end
			local position, scale = choose(parts :: Characters.Parts)
			-- One that was stopped may still fade.
			finish()
			local seed = random:NextInteger(1, 1000000)
			local at = Workspace:GetServerTimeNow()
			local _, flash, over = Timeline.times(seconds)
			local hole: Hole = {
				Params = { Position = position, At = at, Seconds = seconds, Scale = scale, Seed = seed },
				Maw = Maw.new({
					Owner = owner,
					Level = Permissions.GetRole(owner).Level,
					TakesOwner = target == owner,
					Position = position,
					Scale = scale,
					Seconds = seconds,
					Seed = seed,
					OnEaten = function(character, player)
						-- Nobody gets to know where somebody invisible is.
						local isHidden = player ~= nil and Effects.Has(player, "Invisible")
						tell(
							{ Eaten = character, At = Workspace:GetServerTimeNow() },
							if isHidden then player else nil
						)
					end,
				}),
				Over = over,
			}
			current = hole
			Dangers.Note(EFFECT, position, Maw.REACH * scale, flash)
			for _, player in Players:GetPlayers() do
				show(player, hole)
			end
			hole.Thread = task.spawn(play, hole)
			local where = if viewer == owner then "in front of you" else `in front of {viewer.DisplayName}`
			local who = if target == owner
				then "It pulls in you and everybody below your role."
				else "It pulls in everybody below your role."
			return `A black hole opens {where} and stays for {seconds} seconds. {who}`
		end,
	},
	{
		Name = "stopblackhole",
		Aliases = { "unblackhole", "stophole" },
		Category = "Fun",
		Description = "Lets a black hole fade right now. Everybody and everything that it took comes back.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			local hole = current
			if not hole or hole.Params.Ends then
				context:Nothing("There is no black hole to stop.")
			end
			local stopped = hole :: Hole
			local params = stopped.Params
			-- Whoever joins now is told as well.
			params.Ends = Workspace:GetServerTimeNow()
			if stopped.Thread then
				task.cancel(stopped.Thread)
			end
			stopped.Maw:Finish()
			Dangers.Forget(EFFECT)
			tell({ Ends = params.Ends })
			stopped.Thread = task.delay(Timeline.STOP, finish)
			return "Stopped the black hole."
		end,
	},
} :: { Registry.Definition })
