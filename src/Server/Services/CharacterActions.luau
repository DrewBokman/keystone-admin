--!strict
--- What commands that act on characters share, so that all of them answer the same way.

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Format = require(Server.Format)
local Registry = require(Server.Registry)

local CharacterActions = {}

--- Names of effects that have a command to end them, by the category of that command.
local removable: { [string]: { string } } = {}

--- The lasting effects that commands of a category can end.
function CharacterActions.EffectsIn(category: string): { string }
	return removable[category] or {}
end

local function describeMissing(missing: { Player }): string
	local verb = if #missing == 1 then "doesn't" else "don't"
	return `{Format.Players(missing)} {verb} have a living character right now.`
end

--- Fails when none of the players has a living character. For checking that before something that
--- can't be undone. Each does it too.
function CharacterActions.Require(context: Registry.Context, players: { Player })
	for _, player in players do
		if Characters.Get(player) then
			return
		end
	end
	context:Fail(describeMissing(players))
end

--- Runs an action on everyone who has a living character. Fails when nobody does, and tells
--- the executor who was left out when only some do. Returns the affected players for the
--- reply, e.g. "Bob and Ann". The action must not yield.
function CharacterActions.Each(
	context: Registry.Context,
	players: { Player },
	action: (player: Player, parts: Characters.Parts) -> ()
): string
	local reached: { Player } = {}
	local missing: { Player } = {}
	for _, player in players do
		local parts = Characters.Get(player)
		if parts then
			action(player, parts)
			table.insert(reached, player)
		else
			table.insert(missing, player)
		end
	end

	if #missing > 0 then
		local note = describeMissing(missing)
		if #reached == 0 then
			context:Fail(note)
		end
		context:Reply(note, "warning")
	end
	return Format.Players(reached)
end

--- Leaves out invisible players, for what stays visible where someone is, and tells the executor. Fails when nobody is left.
function CharacterActions.OnlyVisible(context: Registry.Context, players: { Player }): { Player }
	local visible: { Player }, hidden: { Player } = {}, {}
	for _, player in players do
		table.insert(if Effects.Has(player, "Invisible") then hidden else visible, player)
	end
	if #hidden > 0 then
		local verb = if #hidden == 1 then "is" else "are"
		local reason = `{Format.Players(hidden)} {verb} invisible, and this would show where.`
		if #visible == 0 then
			context:Fail(reason)
		end
		context:Reply(reason, "warning")
	end
	return visible
end

type Removal = {
	Name: string,
	Aliases: { string }?,
	Category: string,
	Description: string,
	--- The effect it stops.
	Effect: string,
	--- Another one that means the same to whoever ends it, and is stopped along with it.
	Also: string?,
	--- What the effect is called in replies, without an article, e.g. "god mode".
	Noun: string,
	--- What it changes, when that is more than effects. See Services/Undo.
	Undo: Registry.Undo?,
}

--- The command that ends a lasting effect, e.g. "ungod" for "god".
function CharacterActions.Removal(removal: Removal): Registry.Definition
	local effects = removable[removal.Category] or {}
	removable[removal.Category] = effects
	table.insert(effects, removal.Effect)
	if removal.Also then
		table.insert(effects, removal.Also)
	end
	return {
		Name = removal.Name,
		Aliases = removal.Aliases,
		Category = removal.Category,
		Description = removal.Description,
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = removal.Undo or { "Effects" },
		Run = function(context: Registry.Context, players: { Player })
			local stopped: { Player } = {}
			for _, player in players do
				local also = removal.Also
				local hadOther = also ~= nil and Effects.Stop(player, also)
				if Effects.Stop(player, removal.Effect) or hadOther then
					table.insert(stopped, player)
				end
			end
			if #stopped == 0 then
				context:Nothing(`There is no {removal.Noun} to remove from {Format.Players(players)}.`)
			end
			return `Removed {removal.Noun} from {Format.Players(stopped)}.`
		end,
	}
end

return CharacterActions
