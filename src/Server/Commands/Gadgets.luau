--!strict
--- Tools that carry, freeze and blow up. The staff that calls lightning is in Lightning.

local Server = script.Parent.Parent
local Format = require(Server.Format)
local FreezeRay = require(Server.Services.FreezeRay)
local GravityGun = require(Server.Services.GravityGun)
local Registry = require(Server.Registry)
local RocketLauncher = require(Server.Services.RocketLauncher)
local ToolCommands = require(Server.Services.ToolCommands)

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

return {
	giveGravity,
	takeGravity,
	giveFreeze,
	takeFreeze,
	giveRocket,
	takeRocket,
} :: { Registry.Definition }
