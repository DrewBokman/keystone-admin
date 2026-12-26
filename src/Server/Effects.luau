--!strict
--[[
	Lasting effects on players, such as god mode, freezing or flying.

	An effect is started and stopped by name. It is applied again after a respawn and cleaned
	up when it stops or the player leaves, so commands never track that themselves.

	An effect has a half on the server (Apply), a half on the player's device (Params, and a module
	in Client/Effects of its feature), or both. Characters are simulated by their own player's device. Noclip and
	similar movement therefore runs there, but only the server can start it: clients have no way
	to ask for an effect. Other scripts on the server ask API.HasEffect.

	The player's own device also knows which ones are active, as attributes of the Player ("Keystone_Fly") that
	it sets for itself, see Client/EffectRunner. Attributes set here would tell everyone. That only happens with
	Config.Hidden off, and never for effects that are started as hidden, such as watching players.

	Whatever lets a player move in ways that they couldn't otherwise has to say so when it is started, as
	Allows. Keystone's own anti-cheat would take it for cheating. It knows before the player's device does.
]]

local Players = game:GetService("Players")

local Allowances = require("@Features/AntiCheat/Server/AntiCheat/Movement/Allowances")
local AntiCheatTypes = require("@Features/AntiCheat/Server/AntiCheat/Types")
local Characters = require("./Characters")
local Delivery = require("./Delivery")
local Disguise = require("@Shared/Disguise")
local Flight = require("@Shared/Flight")
local Network = require("./Network")
local Signal = require("@Shared/Signal")
local Types = require("@Shared/Types")

type Cleanup = () -> ()
--- Applies the effect to a freshly spawned or current character. May return a cleanup function.
export type Apply = (parts: Characters.Parts, player: Player) -> Cleanup?
--- How an effect lets its player move beyond the usual: speed and height, staying in the air, going through walls,
--- or all of it. Teleports aren't part of it, since those go through Characters.Teleport.
export type Allows = {
	Limits: AntiCheatTypes.Limits,
	--- Seconds that it goes on after the effect, such as sliding. At least one, or three for all of it.
	Tail: number?,
}

export type Active = {
	--- The server's half.
	Apply: Apply?,
	--- The client's half: sent to it while the effect is active.
	Params: { [string]: any }?,
	Cleanup: Cleanup?,
	KeepOnRespawn: boolean,
	--- Whether nobody else should know of it, not even who has the effect when somebody asks for all of them.
	Hidden: boolean?,
	Allows: Allows?,
	--- Whether it belongs to something that ends it, see Effects.MarkPassing.
	IsPassing: boolean?,
}

--- Effects that move people, which can't be started without Allows.
local MOVING: { [string]: boolean } = {
	Blast = true,
	Bounce = true,
	Carry = true,
	Conga = true,
	Devour = true,
	Dizzy = true,
	Float = true,
	Fly = true,
	Gale = true,
	InfiniteJump = true,
	Jetpack = true,
	Launch = true,
	MoonGravity = true,
	Noclip = true,
	Portal = true,
	Ride = true,
	Slippery = true,
	Stagger = true,
	Swing = true,
	Tide = true,
	Trip = true,
	Whirl = true,
	Wind = true,
}

local Effects = {}

--- Fires when a player gets an effect and when it ends: the player, its name and whether they have it now. Starting
--- one again is both. Not for hidden ones.
Effects.Changed = Signal.new() :: Signal.Signal<Player, string, boolean>

local active: { [Player]: { [string]: Active } } = {}

--- Those that the simulation on the server has to know as well when it flies along, which it can only from an
--- attribute. See Shared/Flight.
local SIMULATED: { [string]: boolean } = { Noclip = true, Stun = true, Trip = true }

--- Sets or clears the attribute of an effect, where it has one that others can read.
local function mark(player: Player, name: string, effect: Active, isOn: boolean)
	local isSimulated = SIMULATED[name] and Flight.IsServerAuthority()
	if not effect.Hidden and (not Disguise.IsOn() or isSimulated) then
		player:SetAttribute(Disguise.Get(`Keystone_{name}`), if isOn then true else nil)
	end
end

--- Tells the player's own device. An effect without parameters has nothing to run there. It only sets the attribute
--- that isn't set here.
local function tell(player: Player, name: string, effect: Active, isOn: boolean)
	if effect.Params then
		Network.Push(player, "effect", {
			Name = name,
			Enabled = isOn,
			Params = if isOn then effect.Params else {},
		})
	elseif Disguise.IsOn() and not effect.Hidden then
		Network.Push(player, "effect", { Name = name, Enabled = isOn })
	end
end

--- What the anti-cheat knows an effect's allowance as.
local function allowanceKey(name: string): string
	return `effect {name}`
end

local function cleanUp(effect: Active)
	local cleanup = effect.Cleanup
	effect.Cleanup = nil
	if cleanup then
		-- The character may already be gone. That must not stop other cleanups.
		local ok, problem = pcall(cleanup)
		if not ok then
			warn(`[Keystone] Effect cleanup failed: {problem}`)
		end
	end
end

local function apply(player: Player, effect: Active)
	local parts = Characters.Get(player)
	if effect.Apply and parts then
		effect.Cleanup = effect.Apply(parts, player)
	end
end

function Effects.Has(player: Player, name: string): boolean
	return active[player] ~= nil and active[player][name] ~= nil
end

--- Stops an effect. Returns whether it was active.
function Effects.Stop(player: Player, name: string): boolean
	local effects = active[player]
	local effect = effects and effects[name]
	if not effect then
		return false
	end
	effects[name] = nil
	cleanUp(effect)
	mark(player, name, effect, false)
	if effect.Allows then
		Allowances.Revoke(player, allowanceKey(name), effect.Allows.Tail)
	end
	tell(player, name, effect, false)
	if not effect.Hidden then
		Effects.Changed:Fire(player, name, false)
	end
	return true
end

local function start(player: Player, name: string, effect: Active, isQuiet: boolean?): boolean
	if MOVING[name] and not effect.Allows then
		error(`The effect {name} moves players, so it has to be started with what it allows.`, 3)
	end
	if player.Parent ~= Players then
		return false
	end
	Effects.Stop(player, name)
	active[player] = active[player] or {}
	active[player][name] = effect
	if effect.Allows then
		Allowances.Allow(player, allowanceKey(name), effect.Allows.Limits, name)
	end
	mark(player, name, effect, true)
	if not isQuiet then
		apply(player, effect)
	end
	if effect.Params then
		Delivery.GiveEffect(player, name)
	end
	tell(player, name, effect, true)
	if not effect.Hidden then
		Effects.Changed:Fire(player, name, true)
	end
	return true
end

--- Every effect that a player has, by name. The same one stays the same table until it is stopped or started again. Look
--- at them only, and give them to Effects.Restore.
function Effects.ReadAll(player: Player): { [string]: Active }
	return table.clone(active[player] or {})
end

--- Says that an effect that was just started belongs to something larger that ends it, such as a game. Whoever undoes what
--- took its place later doesn't bring it back, since nothing would end it then.
function Effects.MarkPassing(player: Player, name: string)
	local effect = active[player] and active[player][name]
	if effect then
		effect.IsPassing = true
	end
end

--- Gives a player the effect again that they had before, as Effects.ReadAll returned it, or none at all if they had none.
--- With isQuiet the server's half isn't applied before they respawn, for one that only does something then.
function Effects.Restore(player: Player, name: string, effect: Active?, isQuiet: boolean?): boolean
	if not effect then
		return Effects.Stop(player, name)
	end
	return start(player, name, effect, isQuiet)
end

--- Starts an effect that the server applies. Replaces an active one with the same name.
--- By default it comes back after a respawn. Allows is for those that move people.
function Effects.Start(
	player: Player,
	name: string,
	applyEffect: Apply,
	keepOnRespawn: boolean?,
	allows: Allows?
): boolean
	return start(
		player,
		name,
		{ Apply = applyEffect, KeepOnRespawn = keepOnRespawn ~= false, Allows = allows }
	)
end

--- Starts an effect that runs on the player's device, which is a module with that name in Client/Effects of a feature.
--- The client keeps it through respawns until it is told to stop. Nobody else is told of a hidden one. Allows is for
--- those that move people.
function Effects.StartOnClient(
	player: Player,
	name: string,
	params: { [string]: any }?,
	hidden: boolean?,
	allows: Allows?
): boolean
	return start(
		player,
		name,
		{ Params = params or {}, KeepOnRespawn = true, Hidden = hidden, Allows = allows }
	)
end

--- Starts an effect with both halves. The server applies its own first and again after every
--- respawn, while the client keeps running with the same parameters. Allows is for those that move people.
function Effects.StartOnBoth(
	player: Player,
	name: string,
	applyEffect: Apply,
	params: { [string]: any },
	allows: Allows?
): boolean
	return start(
		player,
		name,
		{ Apply = applyEffect, Params = params, KeepOnRespawn = true, Allows = allows }
	)
end

--- Changes what an effect allows while it is running, such as a new speed. Returns false when it isn't.
function Effects.SetAllows(player: Player, name: string, allows: Allows): boolean
	local effect = active[player] and active[player][name]
	if not effect then
		return false
	end
	effect.Allows = allows
	Allowances.Allow(player, allowanceKey(name), allows.Limits, name)
	return true
end

--- Names of the effects a player has, without hidden ones, in no particular order.
function Effects.GetNames(player: Player): { string }
	local names = {}
	for name, effect in active[player] or {} do
		if not effect.Hidden then
			table.insert(names, name)
		end
	end
	return names
end

--- What a client that has just connected has to know and to resume.
function Effects.GetClientEffects(player: Player): { Types.EffectUpdate }
	local list = {}
	for name, effect in active[player] or {} do
		if effect.Params or (Disguise.IsOn() and not effect.Hidden) then
			table.insert(list, { Name = name, Enabled = true, Params = effect.Params })
		end
	end
	return list
end

--- Watches players for respawns and leaving. Called once at startup.
function Effects.Watch()
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			character:WaitForChild("HumanoidRootPart", 10)
			character:WaitForChild("Humanoid", 10)
			if player.Character ~= character then
				return
			end
			for name, effect in table.clone(active[player] or {}) do
				if not effect.KeepOnRespawn then
					Effects.Stop(player, name)
				elseif effect.Apply then
					cleanUp(effect)
					apply(player, effect)
				end
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		for _, effect in active[player] or {} do
			cleanUp(effect)
		end
		active[player] = nil
	end)
end

return Effects
