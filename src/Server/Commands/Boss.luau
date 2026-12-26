--!strict
--- A giant with somebody's avatar whom everybody fights together. See Services/Boss.

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Arguments = require(Server.Arguments)
local Boss = require(Server.Services.Boss)
local Characters = require(Server.Characters)
local CharacterActions = require(Server.Services.CharacterActions)
local Format = require(Server.Format)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context

--- Seconds between two of them from the same person.
local COOLDOWN = 60

States.DefineShow("Boss", Boss.Get, Boss.Clear)

return Registry.AllowUnattended({
	{
		Name = "boss",
		Aliases = { "bossfight" },
		Category = "Fun",
		Description = "Starts a fight against a giant that looks like somebody. Everybody gets a blaster and nobody loses real health.",
		Cooldown = COOLDOWN,
		Args = {
			{
				Name = "user",
				Type = "user",
				Description = "Whom the giant looks like. They don't have to be here",
			},
			{
				Name = "difficulty",
				Type = "integer",
				Min = 1,
				Max = 5,
				Description = "How fast and hard it hits, and how much it takes",
				Default = "3",
			},
			{
				Name = "players",
				Type = "players",
				Scope = "any",
				Description = "Who fights. Whoever doesn't rank below you is asked first",
				Default = "all",
			},
		},
		Undo = { States = { "Boss", "Body" }, ForEveryone = true },
		Run = function(context: Context, user: Arguments.User, difficulty: number, players: { Player })
			local owner = context.Executor
			if user.Player then
				CharacterActions.OnlyVisible(context, { user.Player })
			end
			local viewer = Viewer.Of(owner)
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(owner, viewer), true)
			end
			local name = if user.Player then user.Player.DisplayName else user.Name
			local problem, tall = Boss.Start({
				Owner = owner,
				UserId = user.UserId,
				Name = name,
				Player = user.Player,
				Difficulty = difficulty,
				Players = players,
				IsForAll = #players >= #Players:GetPlayers(),
				Root = (parts :: Characters.Parts).Root.CFrame,
			})
			if problem then
				context:Fail(problem, true)
			end
			local where = if viewer == owner then "in front of you" else `in front of {viewer.DisplayName}`
			return `A giant {name} comes {where}, {math.round(tall)} studs tall, against {Format.Count(
				Boss.CountFighters(),
				"player"
			)}.`
		end,
	},
	{
		Name = "stopboss",
		Aliases = { "unboss", "endboss" },
		Category = "Fun",
		Description = "Ends a boss fight. The giant leaves, and blasters are taken back.",
		Undo = { Never = "A fight that was ended can't go on." },
		Run = function(context: Context)
			if not Boss.Stop() then
				context:Nothing("There is no boss to stop.")
			end
			return "The giant leaves."
		end,
	},
} :: { Registry.Definition })
