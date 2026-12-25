--!strict
--[[
	Flights of the camera and photo mode. What happens on devices is in Client/Effects/Film, FilmShow and Photo, and who
	may do what in Services/Filming and Services/Photos.
]]

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Filming = require(Server.Services.Filming)
local Films = require(Server.Services.Films)
local Format = require(Server.Format)
local Games = require(Server.Services.Games)
local Network = require(Server.Network)
local Photos = require(Server.Services.Photos)
local Registry = require(Server.Registry)
local Settings = require(Server.Settings)
local Visibility = require(Server.Services.Visibility)

type Context = Registry.Context

--- What everybody may do, for when photo mode is open to all.
local EVERYBODY = "general.photo"

--- "12 seconds"
local function describeLength(seconds: number): string
	local whole = math.max(1, math.round(seconds))
	return if whole == 1 then "1 second" else `{whole} seconds`
end

local photo: Registry.Definition = {
	Name = "photo",
	Aliases = { "photomode" },
	Category = "Camera",
	Permission = Photos.STAFF,
	Description = "Stops the moment on your screen, so you can fly around it, choose a look and take a picture.",
	Undo = "nothing",
	Run = function(context: Context)
		local problem, isSafe = Photos.Open(context.Executor)
		if problem then
			context:Fail(problem)
		end
		return if isSafe
			then "Photo mode is on. The game goes on without you, but your character is safe. Use unphoto to stop."
			else "Photo mode is on. The game goes on, and your character is NOT safe. Use unphoto to stop."
	end,
}
local unphoto: Registry.Definition = {
	Name = "unphoto",
	Aliases = { "unphotomode" },
	Category = "Camera",
	Permission = Photos.STAFF,
	Description = "Leaves photo mode and puts everything back.",
	Undo = "nothing",
	Run = function(context: Context)
		if not Photos.Close(context.Executor) then
			context:Nothing("Photo mode isn't on.")
		end
		return "Photo mode is off."
	end,
}

--- Lets everybody or only staff take photos, as the settings say.
local function open()
	local permission = if Settings.Photo.ForEveryone then EVERYBODY else Photos.STAFF
	photo.Permission, unphoto.Permission = permission, permission
end
open()
Settings.Follow({ "Photo.ForEveryone" }, function()
	open()
	Registry.Update()
end)

return {
	{
		Name = "film",
		Aliases = { "cinematic", "cinema" },
		Category = "Camera",
		Description = "Makes a flight of the camera: set a few points, and it goes smoothly through them. Only you see it.",
		Args = {
			{ Name = "film", Type = "film", Optional = true, Description = "A saved one to open" },
		},
		Undo = "nothing",
		Run = function(context: Context, entry: Films.Saved?)
			Filming.Open(context.Executor, entry)
			return if entry
				then `Opened {Films.Label(context.Executor, entry)}. Use unfilm to stop.`
				else "Fly around and set points. Use unfilm to stop."
		end,
	},
	{
		Name = "unfilm",
		Aliases = { "uncinematic" },
		Category = "Camera",
		Description = "Closes the film that you are making. Its points are still there the next time.",
		Undo = "nothing",
		Run = function(context: Context)
			if not Filming.Close(context.Executor) then
				context:Nothing("You aren't making a film.")
			end
			return "The camera is back on your character."
		end,
	},
	{
		Name = "films",
		Category = "Camera",
		Description = "Lists every saved film of this place.",
		Undo = "nothing",
		Run = function(context: Context)
			Films.Check(context.Executor)
			local rows = {}
			for _, name in Films.GetNames(context.Executor) do
				local entry = Films.Find(name)
				if entry then
					table.insert(rows, {
						Label = name,
						Detail = `{#entry.Film.Points} points, {describeLength(Filming.GetLength(entry.Film))}`,
					})
				end
			end
			Network.ShowList(context.Executor, {
				Title = "Films",
				Rows = rows,
				Empty = "There are no films yet. Use film to make one, and save it there.",
			})
			return nil
		end,
	},
	{
		Name = "removefilm",
		Aliases = { "delfilm" },
		Category = "Camera",
		Description = "Deletes a saved film. Whoever may use this may also save films.",
		Args = {
			{ Name = "film", Type = "film" },
		},
		Undo = { "Films" },
		Run = function(context: Context, entry: Films.Saved)
			local ok, problem = Films.Remove(entry)
			if not ok then
				context:Fail(problem :: string)
			end
			return `Deleted the film {Films.Label(context.Executor, entry)}.`
		end,
	},
	{
		Name = "playfilm",
		Aliases = { "showfilm" },
		Category = "Camera",
		-- It takes over the screen of others for a while.
		Permission = "fun.playfilm",
		Description = "Shows a saved film to players. They stand still and are safe meanwhile, and can skip it.",
		Args = {
			{ Name = "film", Type = "film" },
			{ Name = "players", Type = "players", Default = "me" },
			{
				Name = "about",
				Type = "player",
				Scope = "any",
				Optional = true,
				Description = "Whom the camera follows, if the film follows somebody. Otherwise everyone sees themselves",
			},
		},
		Cooldown = 3,
		AsksForGroups = true,
		Undo = { Never = "Use stopfilm to end the film." },
		Run = function(context: Context, entry: Films.Saved, players: { Player }, about: Player?)
			local problem = Filming.WhyNot(entry.Film)
			if problem then
				context:Fail(problem)
			end
			local follows = entry.Film.Aim or entry.Film.Along
			if about and not follows then
				context:Fail("This film doesn't follow anybody, so leave out the last player.")
			elseif about and not Visibility.CanFind(context.Executor, about) then
				context:Fail(`The camera can't follow {about.DisplayName} right now.`)
			end
			local shown: { Player }, busy: { Player } = {}, {}
			for _, player in players do
				local target = about or player
				if
					Games.IsPlaying(player)
					or not Characters.Get(player)
					or (follows and not (Visibility.CanFind(player, target) and Characters.Get(target)))
				then
					table.insert(busy, player)
				else
					Filming.Show(player, entry, about)
					table.insert(shown, player)
				end
			end
			if #shown == 0 then
				context:Nothing(
					"Nobody could be shown the film: they are playing a game, or have no character right now."
				)
			end
			local left = if #busy > 0
				then ` Left out {Format.Players(busy)}: in a game, without a character, or not able to see that player.`
				else ""
			return `Showing {Films.Label(context.Executor, entry)} to {Format.Players(shown)}. It takes {describeLength(
				Filming.GetLength(entry.Film)
			)}, and stopfilm ends it.{left}`
		end,
	},
	{
		Name = "stopfilm",
		Aliases = { "unplayfilm" },
		Category = "Camera",
		Permission = "fun.playfilm",
		Description = "Ends the film that players are shown.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { Never = "A film that was ended can't go on." },
		Run = function(context: Context, players: { Player })
			local stopped = {}
			for _, player in players do
				if Filming.StopShow(player) then
					table.insert(stopped, player)
				end
			end
			if #stopped == 0 then
				context:Nothing("None of them is being shown a film.")
			end
			return `Ended the film for {Format.Players(stopped)}.`
		end,
	},
	photo,
	unphoto,
} :: { Registry.Definition }
