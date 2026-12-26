--!strict
--[[
	What commands change about players and Undo puts back, apart from where they are, which is up to Body:

	  Effects      all lasting effects that others may know of. Those that only last for a moment are ended, not brought back
	  Health       of the same character
	  Tools        what they carry
	  PowerTools   tools of Keystone that somebody gave them, such as the gravity gun
	  Accessories  hats, hair and the like, of the same character
]]

local Characters = require("@Server/Characters")
local Effects = require("@Server/Effects")
local PowerTools = require("@Server/Services/PowerTools")
local States = require("@Server/Services/States")
local Tools = require("@Features/Tools/Server/Tools")

--- Effects that can't be started again where they were: they belong to one moment, or to others who take part.
local MOMENTARY: { [string]: boolean } = {
	Blast = true,
	Carry = true,
	Conga = true,
	Devour = true,
	Dizzy = true,
	Ice = true,
	Launch = true,
	Portal = true,
	Ride = true,
	Stagger = true,
	Swing = true,
	Tide = true,
	Trip = true,
	Whirl = true,
	Wind = true,
}
--- Effects that belong to something larger, which has a state of its own or can't be undone.
local ELSEWHERE: { [string]: boolean } =
	{ Fly = true, Game = true, GameHold = true, GameInvite = true, Jail = true }
--- Effects that do something right away, which is only wanted when they start for the first time.
local QUIET: { [string]: boolean } = { SpawnPoint = true }

States.Define("Effects", {
	Of = "player",
	Read = function(player: Player)
		local effects = Effects.ReadAll(player)
		for name, effect in effects do
			if effect.Hidden or ELSEWHERE[name] then
				effects[name] = nil
			end
		end
		return effects
	end,
	Put = function(player: Player, name: string, before: Effects.Active?)
		if before and (MOMENTARY[name] or before.IsPassing) then
			return Effects.Stop(player, name), nil
		elseif before and name == "Noclip" and Effects.Has(player, "Jail") then
			-- The walls of a cell have to hold.
			return false, "held"
		end
		Effects.Restore(player, name, before, QUIET[name])
		return true
	end,
})

--- Health at one moment.
export type Vitals = { Character: Model, Health: number, Most: number }

local OfPlayers = {}

--- The health of a character, for commands that take it only after a while. See Undo.Note.
function OfPlayers.ReadHealth(parts: Characters.Parts): Vitals
	return { Character = parts.Character, Health = parts.Humanoid.Health, Most = parts.Humanoid.MaxHealth }
end

States.Define("Health", {
	Of = "player",
	Loose = true,
	-- God mode sets both when it ends.
	Order = 5,
	Read = function(player: Player)
		local parts = Characters.Get(player)
		return { Health = if parts then OfPlayers.ReadHealth(parts) else nil }
	end,
	Same = function(first: Vitals, second: Vitals)
		return first.Character == second.Character
			and first.Health == second.Health
			and first.Most == second.Most
	end,
	Put = function(player: Player, _, before: Vitals?, after: Vitals?)
		local parts = Characters.Get(player)
		-- Whoever died is a matter for Body.
		if not before or not after or not parts then
			return false, nil
		elseif parts.Character ~= before.Character then
			return false, "respawned"
		end
		local humanoid = parts.Humanoid
		if before.Most ~= after.Most and humanoid.MaxHealth == after.Most then
			humanoid.MaxHealth = before.Most
		end
		-- What they lost or got meanwhile stays, as far as that is possible.
		local health = if after.Health < before.Health
			then math.max(humanoid.Health, before.Health)
			else math.min(humanoid.Health, before.Health)
		humanoid.Health = math.min(health, humanoid.MaxHealth)
		return true
	end,
})

--- Where something can be given to somebody, or nil while they load.
local function backpackOf(player: Player): Instance?
	return player:FindFirstChildOfClass("Backpack")
end

--- Destroys something that was put aside and that nobody took back.
local function discard(value: Instance?)
	if value and not value.Parent then
		value:Destroy()
	end
end

States.Define("Tools", {
	Of = "player",
	Order = 15,
	Read = function(player: Player)
		local own: { [Tool]: boolean } = {}
		for _, grant in PowerTools.ReadAll(player) do
			own[grant.Tool] = true
		end
		local carried: { [Tool]: Tool } = {}
		for _, tool in Tools.GetCarried(player) do
			if not own[tool] then
				carried[tool] = tool
			end
		end
		return carried
	end,
	Put = function(player: Player, tool: Tool, before: Tool?)
		if not before then
			tool:Destroy()
			return true
		end
		-- One that is somewhere else by now has a new owner.
		local backpack = backpackOf(player)
		return tool.Parent == nil and backpack ~= nil and pcall(function()
			tool.Parent = backpack
		end),
			nil
	end,
	Drop = discard,
})

States.Define("PowerTools", {
	Of = "player",
	Order = 15,
	Read = PowerTools.ReadAll,
	Put = function(player: Player, kind: PowerTools.Kind, before: PowerTools.Grant?)
		if not before then
			PowerTools.Take(kind, player)
			return true
		end
		local renewed = PowerTools.Renew(before)
		if not renewed then
			return false,
				`A {kind.Noun} only comes back while whoever gave it is here and may still give one.`
		end
		return true, nil, renewed
	end,
})

--- Who wore something, to tell whether they still have the same body.
local wornBy: { [Accessory]: Model } = setmetatable({}, { __mode = "k" }) :: any

States.Define("Accessories", {
	Of = "player",
	Read = function(player: Player)
		local worn: { [Accessory]: Accessory } = {}
		local parts = Characters.Get(player)
		for _, child in if parts then parts.Character:GetChildren() else {} do
			if child:IsA("Accessory") then
				worn[child] = child
				wornBy[child] = (parts :: Characters.Parts).Character
			end
		end
		return worn
	end,
	Put = function(player: Player, accessory: Accessory, before: Accessory?)
		local parts = Characters.Get(player)
		if not parts or parts.Character ~= wornBy[accessory] then
			return false, "respawned"
		elseif not before then
			accessory:Destroy()
			return true
		elseif accessory.Parent then
			return false, nil
		end
		return pcall(function()
			parts.Humanoid:AddAccessory(accessory)
		end), nil
	end,
	Drop = discard,
})

return OfPlayers
