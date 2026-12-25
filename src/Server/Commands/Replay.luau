--!strict
--[[
	Playing back what players did in the last seconds. The recording is in AntiCheat/Replay, and what staff see on their
	device in Client/Effects/Replay.
]]

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Registry = require(Server.Registry)
local Replay = require(Server.AntiCheat.Replay)

type Context = Registry.Context

local CATEGORY = "Anti-cheat"
--- Seconds between two for one viewer, since each is a lot to send.
local COOLDOWN = 1

return {
	{
		Name = "replay",
		Category = CATEGORY,
		Permission = Replay.VIEW,
		Description = "Plays back the last 20 seconds of a player as a ghost, also of one in another server, or the "
			.. "newest replay of one who left. Only you see it.",
		Args = {
			{ Name = "player", Type = "user" },
		},
		Cooldown = COOLDOWN,
		IsOn = Replay.IsOn,
		Undo = "nothing",
		Run = function(context: Context, user: Arguments.User): string?
			local player = user.Player
			if player then
				local id = Replay.Ask(context.Executor, player)
				if not id or not Replay.Play(context.Executor, id) then
					context:Fail(
						`Nothing of {player.DisplayName} is recorded yet. Try again in a few seconds.`
					)
				end
				return `Playing the last seconds of {player.DisplayName}. Use unreplay to stop.`
			end
			local viewer = context.Executor
			-- The server that they are in sends one as fresh as if they were here. Otherwise the newest that there is.
			local id, problem = Replay.AskElsewhere(viewer, user.UserId)
			if id and Replay.Play(viewer, id) then
				return `Playing the last seconds of {user.Name}, who is in another server. Use unreplay to stop.`
			end
			Replay.LoadElsewhere(user.UserId)
			local newest = Replay.List(viewer, user.UserId)[1]
			local isReady, reason = false, nil :: string?
			if newest then
				isReady, reason = Replay.Prepare(viewer, newest.Id)
			end
			if not newest or not isReady or not Replay.Play(viewer, newest.Id) then
				context:Fail(problem or reason or `{user.Name} isn't here, and no replay of them is kept.`)
			end
			if problem then
				context:Reply(`{problem} This is an older one.`, "info")
			end
			return `Playing the last replay of {user.Name}. Use unreplay to stop.`
		end,
	},
	{
		Name = "rewatch",
		Category = CATEGORY,
		Permission = Replay.VIEW,
		Description = "Plays a replay that was kept, by its number. They are on the anti-cheat page of each player.",
		Args = {
			{ Name = "number", Type = "integer", Description = "Which replay", Min = 1 },
		},
		Cooldown = COOLDOWN,
		IsOn = Replay.IsOn,
		Undo = "nothing",
		Run = function(context: Context, id: number): string?
			local isReady, problem = Replay.Prepare(context.Executor, id)
			if not isReady or not Replay.Play(context.Executor, id) then
				context:Fail(
					problem
						or "There is no such replay you can watch. Old ones are dropped when new ones come."
				)
			end
			return "Playing the replay. Use unreplay to stop."
		end,
	},
	{
		Name = "unreplay",
		Category = CATEGORY,
		Permission = Replay.VIEW,
		Description = "Closes the replay that you are watching.",
		IsOn = Replay.IsOn,
		Undo = "nothing",
		Run = function(context: Context): string?
			if not Replay.Stop(context.Executor) then
				context:Nothing("You aren't watching a replay.")
			end
			return "Closed the replay."
		end,
	},
} :: { Registry.Definition }
