--!strict
--- Tools that carry, freeze and blow up, and those that people get around with: the portal gun, the grapple hook, the hoverboard and
--- the jetpack. The staff that calls lightning is in Lightning.

local CharacterActions = require("@Server/Services/CharacterActions")
local Format = require("@Server/Format")
local FreezeRay = require("./FreezeRay")
local Grapple = require("./Grapple")
local GravityGun = require("./GravityGun")
local Hoverboard = require("./Hoverboard")
local Jetpack = require("./Jetpack")
local Network = require("@Server/Network")
local PortalGun = require("./PortalGun")
local Registry = require("@Server/Registry")
local RocketLauncher = require("./RocketLauncher")
local ToolCommands = require("@Server/Services/ToolCommands")

--- Seconds that people stay frozen, and at most.
local FREEZE, LONGEST_FREEZE = "6", 60
--- What a rocket does where it hits: half of the usual health, like a bolt of the lightning staff. And the most, as for the
--- damage command.
local ROCKET_DAMAGE, MOST_DAMAGE = "50", 1e6

local giveGravity, takeGravity = ToolCommands.New({
	Command = GravityGun.COMMAND,
	Aliases = { "gravgun", "physgun" },
	UndoAliases = { "ungravgun", "unphysgun" },
	Noun = "gravity gun",
	Description = "Gives players a gun that carries and throws loose things and people.",
	Give = GravityGun.Give,
	Take = GravityGun.Take,
	Tells = true,
	Explain = function()
		return "Hold it, then hold the mouse or tap on something loose to carry it. "
			.. "It also carries people who rank below you."
	end,
})

local giveFreeze, takeFreeze = ToolCommands.New({
	Command = FreezeRay.COMMAND,
	Aliases = { "icegun" },
	UndoAliases = { "unicegun" },
	Noun = "freeze ray",
	Description = "Gives players a ray that freezes people in a block of ice.",
	Give = FreezeRay.Give,
	Take = FreezeRay.Take,
	Tells = true,
	Argument = {
		Name = "seconds",
		Type = "number",
		Description = "How long people stay frozen",
		Default = FREEZE,
		Min = 1,
		Max = LONGEST_FREEZE,
	},
	Explain = function(seconds)
		return `Hold it and click or tap somebody. It freezes people who rank below you for {Format.Number(
			seconds
		)} {if seconds == 1 then "second" else "seconds"}.`
	end,
})

local giveRocket, takeRocket = ToolCommands.New({
	Command = RocketLauncher.COMMAND,
	Aliases = { "rpg", "bazooka" },
	UndoAliases = { "unrpg", "unbazooka" },
	Noun = "rocket launcher",
	Description = "Gives players a launcher whose rockets hurt and push people. The map stays whole.",
	Give = RocketLauncher.Give,
	Take = RocketLauncher.Take,
	Tells = true,
	Argument = {
		Name = "damage",
		Type = "number",
		Description = "Health it takes where it hits, less around it. 0 only pushes people",
		Default = ROCKET_DAMAGE,
		Min = 0,
		Max = MOST_DAMAGE,
	},
	Explain = function(damage)
		local harm = if damage == 0
			then "Its rockets only push people who rank below you."
			else "Its rockets hurt and push people who rank below you."
		return `Hold it and click or tap where the rocket should go. {harm}`
	end,
})

local givePortal, takePortal = ToolCommands.New({
	Command = PortalGun.COMMAND,
	Aliases = { "portals" },
	UndoAliases = { "unportals" },
	Noun = "portal gun",
	Description = "Gives players a gun that opens two linked portals. People, bots, rockets and loose things go through.",
	Give = PortalGun.Give,
	Take = PortalGun.Take,
	Tells = true,
	Explain = function()
		return "Hold it and click or tap a wall, a floor or a ceiling, then another one. Taking the gun away closes its portals."
	end,
})

local giveGrapple, takeGrapple = ToolCommands.New({
	Command = Grapple.COMMAND,
	Aliases = { "grapplehook", "grapplinghook" },
	UndoAliases = { "ungrapplehook", "ungrapplinghook" },
	Noun = "grapple hook",
	Description = "Gives players a hook on a rope that they swing on. It also pulls small loose things and bots.",
	Give = Grapple.Give,
	Take = Grapple.Take,
	Tells = true,
	Explain = function()
		return "Hold it and click or tap a wall to swing. Hold the button to reel in, and jump to let go."
	end,
})

local giveBoard, takeBoard = ToolCommands.New({
	Command = Hoverboard.COMMAND,
	Aliases = { "board" },
	UndoAliases = { "unboard" },
	Noun = "hoverboard",
	Description = "Gives players a hoverboard. It rides over ground and water.",
	Give = Hoverboard.Give,
	Take = Hoverboard.Take,
	Tells = true,
	Explain = function()
		return "Take it out to ride. Jump works on it, and a second jump in the air spins."
	end,
})

local giveJetpack: Registry.Definition = {
	Name = "jetpack",
	Aliases = { "jet" },
	Category = "Fun",
	Description = "Puts a jetpack on players. They fly while they hold jump.",
	Args = {
		{ Name = "players", Type = "players", Default = "me" },
	},
	Undo = { "Effects" },
	Run = function(context: Registry.Context, players: { Player })
		local names = CharacterActions.Each(context, players, function(player)
			Jetpack.Give(player)
			if player ~= context.Executor then
				Network.Toast(player, "You got a jetpack. Hold jump in the air to fly.")
			end
		end)
		return `Gave {names} a jetpack. Hold jump in the air to fly.`
	end,
}

local takeJetpack = CharacterActions.Removal({
	Name = "unjetpack",
	Aliases = { "unjet" },
	Category = "Fun",
	Description = "Takes jetpacks away. Whoever is in the air comes down unharmed.",
	Effect = "Jetpack",
	Noun = "the jetpack",
})

return {
	giveGravity,
	takeGravity,
	giveFreeze,
	takeFreeze,
	giveRocket,
	takeRocket,
	givePortal,
	takePortal,
	giveGrapple,
	takeGrapple,
	giveJetpack,
	takeJetpack,
	giveBoard,
	takeBoard,
} :: { Registry.Definition }
