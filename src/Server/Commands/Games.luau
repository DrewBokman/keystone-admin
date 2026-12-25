--!strict
--- Games that players of the server play together. See Services/Games.

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Bots = require(Server.Services.Bots)
local Characters = require(Server.Characters)
local Course = require(Server.Services.Games.Course)
local Format = require(Server.Format)
local Games = require(Server.Services.Games)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)
local StandIn = require(Server.StandIn)
local Types = require(Server.Parent.Shared.Types)

type Context = Registry.Context

--- Seconds between uses of what asks people to play, because everyone sees it.
local COOLDOWN = 10
--- Seconds between two times that somebody joins, and that they leave, since everybody else is told of each.
local CHANGE_COOLDOWN = 2
--- Minutes that a race lasts at most, whoever is still on the way.
local RACE_MINUTES = 10

--- Everyone can be asked, also those of a higher role: an invitation does nothing to them.
local WHO: Types.ArgSpec = {
	Name = "players",
	Type = "players",
	Scope = "any",
	Description = "Who is asked to play. Nobody has to",
	Default = "all",
}
local WHEN: Types.ArgSpec = {
	Name = "when",
	Type = "option",
	Options = { "ask", "now" },
	Description = "now takes those along at once who have a lower role than you",
	Default = "ask",
}

local function minutes(default: string): Types.ArgSpec
	return {
		Name = "minutes",
		Type = "number",
		Min = 1,
		Max = 30,
		Description = "How long it lasts once it has started",
		Default = default,
	}
end

--- Asks people to play and says so. An event has nobody behind it, so it can only ask, and nobody is taken along.
local function invite(
	context: Context,
	kind: string,
	players: { Player },
	when: string,
	seconds: number,
	extra: { Mode: string?, Laps: number?, Found: string?, Count: number? }
): string
	local asked, taken, problem = Games.Invite({
		Kind = kind,
		Mode = extra.Mode,
		Host = if StandIn.Is(context.Executor) then nil else context.Executor,
		Players = players,
		IsForAll = #players >= #Players:GetPlayers(),
		IsNow = when == "now",
		Seconds = seconds,
		Laps = extra.Laps,
		Found = extra.Found,
		Count = extra.Count,
	})
	if problem then
		context:Fail(problem, true)
	elseif asked == 0 then
		return `The game starts with {Format.Count(taken, "player")}.`
	end
	return `Asked {Format.Count(asked, "player")} to play. It starts in {Settings.Games.InviteSeconds} seconds, or as soon as everyone has answered.`
end

--- Fails while a race needs the course as it is, or before the saved one has arrived.
local function checkCourse(context: Context)
	if Games.IsRacing() then
		context:Fail("There is a race on this course. Wait until it is over.", true)
	elseif not Course.IsLoaded() then
		context:Fail("The saved course hasn't loaded yet. Try again in a moment.", true)
	end
end

--- What a course has now.
local function describeCourse(): string
	local count = #Course.Get()
	if count == 0 then
		return "The course is empty."
	elseif count == 1 then
		return "Now walk on and set the next one."
	end
	return `The course has {Format.Count(count, "point")}. "race" starts one.`
end

--- The fewest zombies that are a horde.
local FEWEST = 5

--- Those that are about whoever runs them.
local PERSONAL = { "racepoint", "joingame", "leavegame" }

return Registry.AllowUnattended(
	{
		{
			Name = "hideandseek",
			Aliases = { "hide", "hns" },
			Category = "Fun",
			Description = "Asks players to play hide and seek. Some of them search, the others hide first.",
			Cooldown = COOLDOWN,
			Args = {
				WHO,
				minutes("5"),
				{
					Name = "found",
					Type = "option",
					Options = { "seek", "watch" },
					Description = "What those do who are found: search as well, or only watch",
					Default = "seek",
				},
				WHEN,
			},
			Undo = { Never = "Use stopgame to end the game." },
			Run = function(
				context: Context,
				players: { Player },
				length: number,
				found: string,
				when: string
			)
				return invite(context, "hideandseek", players, when, length * 60, { Found = found })
			end,
		},
		{
			Name = "tag",
			Category = "Fun",
			Description = "Asks players to play tag. In freeze tag friends free each other, and an infection spreads.",
			Cooldown = COOLDOWN,
			Args = {
				WHO,
				minutes("3"),
				{
					Name = "mode",
					Type = "option",
					Options = { "classic", "freeze", "infection" },
					Description = "How it is played",
					Default = "classic",
				},
				WHEN,
			},
			Undo = { Never = "Use stopgame to end the game." },
			Run = function(context: Context, players: { Player }, length: number, mode: string, when: string)
				return invite(context, "tag", players, when, length * 60, { Mode = mode })
			end,
		},
		{
			Name = "race",
			Category = "Fun",
			Description = "Asks players to race along the course that was set with racepoint.",
			Cooldown = COOLDOWN,
			Args = {
				WHO,
				{
					Name = "laps",
					Type = "integer",
					Min = 1,
					Max = 20,
					Description = "One goes from the start to the last point. More go around and end at the start",
					Default = "1",
				},
				WHEN,
			},
			Undo = { Never = "Use stopgame to end the game." },
			Run = function(context: Context, players: { Player }, laps: number, when: string)
				if laps > 1 and #Course.Get() == 2 then
					context:Fail("Laps need at least three points. Set another one with racepoint.", true)
				end
				return invite(context, "race", players, when, RACE_MINUTES * 60, { Laps = laps })
			end,
		},
		{
			Name = "zombies",
			Aliases = { "zombie", "horde" },
			Category = "Fun",
			Description = "Asks players to run from a horde of zombies. Whoever is caught becomes one, and the last one alive wins.",
			Cooldown = COOLDOWN,
			Args = {
				WHO,
				{
					Name = "count",
					Type = "integer",
					Min = FEWEST,
					Max = 3000,
					Description = "The most zombies that there are at once. They count as bots, and it begins with fewer",
					Default = "100",
				},
				minutes("4"),
				WHEN,
			},
			Undo = { Never = "Use stopgame to end the game." },
			Run = function(
				context: Context,
				players: { Player },
				count: number,
				length: number,
				when: string
			)
				local most, room = Settings.Limits.Bots, Bots.Room()
				if count > most then
					context:Fail(
						`There can be at most {Format.Count(most, "bot")} in this server, and zombies are bots.`
					)
				elseif room < FEWEST then
					context:Fail(
						"There are too many bots in this server for a horde. Make room with clearbots.",
						true
					)
				end
				local answer =
					invite(context, "zombies", players, when, length * 60, { Count = math.min(count, room) })
				return if room < count
					then `{answer} There is only room for {room} zombies next to the bots that are here.`
					else answer
			end,
		},
		{
			Name = "racepoint",
			Aliases = { "checkpoint" },
			Category = "Fun",
			Description = "Sets the course for races: the start line, checkpoints and the finish, each where you stand.",
			Args = {
				{
					Name = "what",
					Type = "option",
					Options = { "add", "undo", "clear", "show", "hide" },
					Description = "undo takes the last one away, show lets you see all of them",
					Default = "add",
				},
			},
			Undo = "nothing",
			Run = function(context: Context, what: string)
				local player = context.Executor
				if what == "hide" then
					if not Course.Hide(player) then
						context:Nothing("You don't see the course right now.")
					end
					return "The course is hidden."
				elseif what == "show" then
					if #Course.Get() == 0 then
						context:Fail(`There is no course yet. "racepoint" sets its start where you stand.`)
					end
					Course.Show(player)
					return `You see the course for a minute. {describeCourse()}`
				end
				checkCourse(context)
				if what == "add" then
					local parts = Characters.Get(player)
					if not parts then
						context:Fail("You need a living character to set a point.")
					end
					local problem = Course.Add((parts :: Characters.Parts).Root.Position)
					if problem then
						context:Fail(problem)
					end
					Course.Show(player)
					local count = #Course.Get()
					return `{if count == 1 then "Set the start line." else `Set checkpoint {count - 1}.`} {describeCourse()}`
				elseif what == "undo" then
					local isDone, problem = Course.Undo()
					if problem then
						context:Fail(problem)
					elseif not isDone then
						context:Nothing("The course is empty already.")
					end
					Course.Show(player)
					return `Took the last point away. {describeCourse()}`
				end
				local isDone, problem = Course.Clear()
				if problem then
					context:Fail(problem)
				elseif not isDone then
					context:Nothing("The course is empty already.")
				end
				Course.HideAll()
				return "Cleared the course."
			end,
		},
		{
			Name = "startgame",
			Category = "Fun",
			Description = "Starts the game that people are being asked for, without waiting for the others.",
			Undo = { Never = "Use stopgame to end the game." },
			Run = function(context: Context)
				local problem = Games.StartNow()
				if problem then
					context:Fail(problem)
				end
				return "The game starts."
			end,
		},
		{
			Name = "stopgame",
			Aliases = { "endgame" },
			Category = "Fun",
			Description = "Ends the game that is on, or calls it off. Everybody goes back to where they were.",
			Undo = { Never = "A game that was ended can't go on." },
			Run = function(context: Context)
				local title = Games.Stop(Format.Sender(context.Executor))
				if not title then
					context:Nothing("There is no game to stop.")
				end
				return `Stopped: {title}.`
			end,
		},
		{
			Name = "joingame",
			Category = "General",
			Description = "Joins the game that you were asked to play, or one that is on already.",
			Cooldown = CHANGE_COOLDOWN,
			Undo = "nothing",
			Run = function(context: Context)
				local problem = Games.Join(context.Executor)
				if problem then
					context:Fail(problem, true)
				end
				return "You're in."
			end,
		},
		{
			Name = "leavegame",
			Category = "General",
			Description = "Leaves the game that you play, or says no to one that you were asked to play.",
			Cooldown = CHANGE_COOLDOWN,
			Undo = "nothing",
			Run = function(context: Context)
				local answer = Games.Leave(context.Executor)
				if not answer then
					context:Nothing("You aren't in a game.")
				end
				return answer
			end,
		},
	} :: { Registry.Definition },
	PERSONAL
)
