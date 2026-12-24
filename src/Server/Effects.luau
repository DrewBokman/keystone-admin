--!strict
--[[
	Lasting effects on players, such as god mode, freezing or flying.

	An effect is started and stopped by name. It is applied again after a respawn and cleaned
	up when it stops or the player leaves, so commands never track that themselves.

	An effect has a half on the server (Apply), a half on the player's device (Params, and a module
	in Client/Effects), or both. Characters are simulated by their own player's device. Noclip and
	similar movement therefore runs there, but only the server can start it: clients have no way
	to ask for an effect, and each active one is an attribute on the Player ("Keystone_Fly") that
	an anti-cheat can check on the server. Attributes can be read by everyone, so effects that others
	shouldn't know of, such as watching players, are started as hidden and have none.

	Whatever lets a player move in ways that they couldn't otherwise has to say so when it is started, as
	Allows. Keystone's own anti-cheat would take it for cheating. It knows before the player's device does.
]]

local Players = game:GetService("Players")

local Allowances = require(script.Parent.AntiCheat.Movement.Allowances)
local AntiCheatTypes = require(script.Parent.AntiCheat.Types)
local Characters = require(script.Parent.Characters)
local Network = require(script.Parent.Network)
local Signal = require(script.Parent.Parent.Shared.Signal)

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

type Active = {
	--- The server's half.
	Apply: Apply?,
	--- The client's half: sent to it while the effect is active.
	Params: { [string]: any }?,
	Cleanup: Cleanup?,
	KeepOnRespawn: boolean,
	--- Whether it has no attribute, because nobody else should know of it.
	Hidden: boolean?,
	Allows: Allows?,
}

--- Effects that move people, which can't be started without Allows.
local MOVING: { [string]: boolean } = {
	Blast = true,
	Bounce = true,
	Conga = true,
	Dizzy = true,
	Float = true,
	Fly = true,
	InfiniteJump = true,
	Launch = true,
	MoonGravity = true,
	Noclip = true,
	Slippery = true,
	Trip = true,
	Whirl = true,
	Wind = true,
}

local Effects = {}

--- Fires when a player gets an effect and when it ends: the player, its name and whether they have it now. Starting
--- one again is both. Not for hidden ones.
Effects.Changed = Signal.new() :: Signal.Signal<Player, string, boolean>

local active: { [Player]: { [string]: Active } } = {}

local function attributeName(name: string): string
	return `Keystone_{name}`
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
	if not effect.Hidden then
		player:SetAttribute(attributeName(name), nil)
	end
	if effect.Allows then
		Allowances.Revoke(player, allowanceKey(name), effect.Allows.Tail)
	end
	if effect.Params then
		Network.Push(player, "effect", { Name = name, Enabled = false, Params = {} })
	end
	if not effect.Hidden then
		Effects.Changed:Fire(player, name, false)
	end
	return true
end

local function start(player: Player, name: string, effect: Active): boolean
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
	if not effect.Hidden then
		player:SetAttribute(attributeName(name), true)
	end
	apply(player, effect)
	if effect.Params then
		Network.Push(player, "effect", { Name = name, Enabled = true, Params = effect.Params })
	end
	if not effect.Hidden then
		Effects.Changed:Fire(player, name, true)
	end
	return true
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

--- Starts an effect that runs on the player's device, implemented in Client/Effects/<name>.luau.
--- The client keeps it through respawns until it is told to stop. A hidden one has no attribute. Allows is
--- for those that move people.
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

--- Client effects to resume, for a client that has just connected.
function Effects.GetClientEffects(player: Player): { { Name: string, Enabled: boolean, Params: any } }
	local list = {}
	for name, effect in active[player] or {} do
		if effect.Params then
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
