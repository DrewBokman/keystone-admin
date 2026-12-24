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
]]

local Players = game:GetService("Players")

local Characters = require(script.Parent.Characters)
local Network = require(script.Parent.Network)

type Cleanup = () -> ()
--- Applies the effect to a freshly spawned or current character. May return a cleanup function.
export type Apply = (parts: Characters.Parts, player: Player) -> Cleanup?

type Active = {
	--- The server's half.
	Apply: Apply?,
	--- The client's half: sent to it while the effect is active.
	Params: { [string]: any }?,
	Cleanup: Cleanup?,
	KeepOnRespawn: boolean,
	--- Whether it has no attribute, because nobody else should know of it.
	Hidden: boolean?,
}

local Effects = {}

local active: { [Player]: { [string]: Active } } = {}

local function attributeName(name: string): string
	return `Keystone_{name}`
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
	if effect.Params then
		Network.Push(player, "effect", { Name = name, Enabled = false, Params = {} })
	end
	return true
end

local function start(player: Player, name: string, effect: Active): boolean
	if player.Parent ~= Players then
		return false
	end
	Effects.Stop(player, name)
	active[player] = active[player] or {}
	active[player][name] = effect
	if not effect.Hidden then
		player:SetAttribute(attributeName(name), true)
	end
	apply(player, effect)
	if effect.Params then
		Network.Push(player, "effect", { Name = name, Enabled = true, Params = effect.Params })
	end
	return true
end

--- Starts an effect that the server applies. Replaces an active one with the same name.
--- By default it comes back after a respawn.
function Effects.Start(player: Player, name: string, applyEffect: Apply, keepOnRespawn: boolean?): boolean
	return start(player, name, { Apply = applyEffect, KeepOnRespawn = keepOnRespawn ~= false })
end

--- Starts an effect that runs on the player's device, implemented in Client/Effects/<name>.luau.
--- The client keeps it through respawns until it is told to stop. A hidden one has no attribute.
function Effects.StartOnClient(
	player: Player,
	name: string,
	params: { [string]: any }?,
	hidden: boolean?
): boolean
	return start(player, name, { Params = params or {}, KeepOnRespawn = true, Hidden = hidden })
end

--- Starts an effect with both halves. The server applies its own first and again after every
--- respawn, while the client keeps running with the same parameters.
function Effects.StartOnBoth(
	player: Player,
	name: string,
	applyEffect: Apply,
	params: { [string]: any }
): boolean
	return start(player, name, { Apply = applyEffect, Params = params, KeepOnRespawn = true })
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
