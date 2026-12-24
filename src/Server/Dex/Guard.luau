--!strict
--[[
	What Dex refuses to change, whoever asks:

	  * Keystone itself: its folder on the server, its replicated folder, what it sent to single players, such as
	    their copy of Dex, and its commands in TextChatService
	  * players the caller can't manage, with everything inside them and their characters
	  * what people talk through, for callers who are muted themselves
	  * a few properties of players that tell who they are
	  * callbacks of the experience, which nobody could put back

	Each check raises a Refusal, whose reason is meant for the user.
]]

local Players = game:GetService("Players")

local Keystone = script.Parent.Parent.Parent
local Delivery = require(Keystone.Server.Delivery)
local Disguise = require(Keystone.Shared.Disguise)
local Moderation = require(Keystone.Server.Services.Moderation)
local Network = require(Keystone.Server.Network)
local Permissions = require(Keystone.Server.Permissions)

export type Refusal = { DexRefusal: string }

local Guard = {}

--- Copies of Dex that players have open.
local copies: { [Instance]: boolean } = {}

--- Single instances that belong to Keystone, outside of its folders.
local parts: { [Instance]: boolean } = {}

--- Changing these could give someone another person's rank, make commands pick the wrong person, or
--- remove a player without the rank check.
local LOCKED_PLAYER_PROPERTIES = { parent = true, userid = true, name = true, displayname = true }

--- Properties that can stop everything inside an instance from working, as if it was taken away.
local SANDBOX_PROPERTIES = { sandboxed = true, capabilities = true }

--- Attributes that belong to Keystone, such as those that tell the experience who is flying.
local OWN_ATTRIBUTE = "^Keystone_"

function Guard.Refuse(reason: string): never
	error({ DexRefusal = reason } :: any)
end

--- The reason if an error was raised by one of these checks.
function Guard.GetRefusal(problem: unknown): string?
	return if type(problem) == "table" then (problem :: any).DexRefusal else nil
end

--- Protects someone's copy of Dex until it is destroyed.
function Guard.ProtectCopy(copy: Instance)
	copies[copy] = true
	copy.Destroying:Once(function()
		copies[copy] = nil
	end)
end

--- Protects an instance of Keystone that isn't in one of its folders. It has to stay for good.
function Guard.ProtectPart(instance: Instance)
	parts[instance] = true
end

local function isWithin(instance: Instance, container: Instance): boolean
	return instance == container or instance:IsDescendantOf(container)
end

--- Everything that belongs to Keystone, each with all it contains.
local function getOwnRoots(): { Instance }
	local roots = { Keystone :: Instance }
	local folder = Network.GetFolder()
	if folder then
		table.insert(roots, folder)
	end
	for copy in copies do
		table.insert(roots, copy)
	end
	for _, container in Delivery.GetAll() do
		table.insert(roots, container)
	end
	return roots
end

--- Whether an instance is part of Keystone, wherever it is: on the server, replicated or a copy of Dex.
function Guard.IsOwn(instance: Instance): boolean
	if parts[instance] then
		return true
	end
	for _, root in getOwnRoots() do
		if isWithin(instance, root) then
			return true
		end
	end
	return false
end

--- Whether an instance is part of Keystone's folder on the server, whose contents stay secret.
function Guard.IsPrivate(instance: Instance): boolean
	return isWithin(instance, Keystone)
end

--- Players the caller can't manage. Characters are looked up from the player rather than the other way
--- round, since Players:GetPlayerFromCharacter can be fooled by assigning Player.Character.
local function getOutranked(caller: Player): { Player }
	local outranked = {}
	for _, player in Players:GetPlayers() do
		if not Permissions.CanManage(caller, player) then
			table.insert(outranked, player)
		end
	end
	return outranked
end

--- Whether an instance is a player, inside of them or their character, or what they chat through.
local function belongsTo(instance: Instance, player: Player): boolean
	local character = player.Character
	return isWithin(instance, player)
		or (character ~= nil and isWithin(instance, character))
		or (instance:IsA("TextSource") and instance.UserId == player.UserId)
end

--- Checks that the caller may change an instance or put something into it.
function Guard.Change(caller: Player, instance: Instance)
	if instance == game then
		Guard.Refuse("The game itself can't be changed.")
	end
	if Guard.IsOwn(instance) then
		Guard.Refuse(`{instance.Name} is part of Keystone, so Dex can't change it.`)
	elseif
		(instance:IsA("TextSource") or instance:IsA("AudioDeviceInput")) and Moderation.IsMuted(caller)
	then
		-- Otherwise they could turn their own voice on again, or make themselves another one.
		Guard.Refuse(`{instance.Name} can't be changed while you are muted.`)
	end
	for _, player in getOutranked(caller) do
		if belongsTo(instance, player) then
			Guard.Refuse(`{instance.Name} belongs to {player.DisplayName}, whose role is not below yours.`)
		end
	end
end

--- Checks that the caller may take an instance, with all it contains, away from where it is.
function Guard.Remove(caller: Player, instance: Instance)
	Guard.Change(caller, instance)
	for _, root in getOwnRoots() do
		-- What was sent to a player isn't needed any more once it arrived, so it may leave with a PlayerGui.
		if root:IsDescendantOf(instance) and not Delivery.IsOwn(root) then
			Guard.Refuse(`{instance.Name} contains a part of Keystone, so Dex can't do that to it.`)
		end
	end
	for _, player in getOutranked(caller) do
		local character = player.Character
		if player:IsDescendantOf(instance) or (character and character:IsDescendantOf(instance)) then
			Guard.Refuse(
				`{instance.Name} contains the character of {player.DisplayName}, whose role is not below yours.`
			)
		end
	end
end

--- Checks that an instance may be copied. A copy of Keystone could end up where clients can read it.
function Guard.Copy(instance: Instance)
	if instance == game or instance:IsA("Player") then
		Guard.Refuse(`{instance.Name} can't be copied.`)
	elseif parts[instance] then
		Guard.Refuse(`{instance.Name} is part of Keystone, so Dex can't copy it.`)
	end
	for _, root in getOwnRoots() do
		if isWithin(instance, root) or root:IsDescendantOf(instance) then
			Guard.Refuse(`{instance.Name} is or contains a part of Keystone, so Dex can't copy it.`)
		end
	end
end

--- Checks that the caller may change a property, or clear it when the value is nil.
function Guard.SetProperty(caller: Player, instance: Instance, property: string, value: any)
	Guard.Change(caller, instance)
	-- Roblox might only read a name up to a zero, so "Parent\0" could be the parent.
	if string.find(property, "%c") then
		Guard.Refuse("There is no such property.")
	end
	-- Some properties can also be reached by an older name in lower case.
	local name = string.lower(property)
	local isPlayer = instance:IsA("Player")
	if isPlayer and LOCKED_PLAYER_PROPERTIES[name] then
		Guard.Refuse(`The {property} of a player can't be changed.`)
	end
	if name == "parent" then
		if typeof(value) ~= "Instance" then
			Guard.Refuse("Delete the instance instead of clearing its parent.")
		end
		Guard.Remove(caller, instance)
		Guard.Change(caller, value)
	elseif SANDBOX_PROPERTIES[name] then
		Guard.Remove(caller, instance)
	elseif isPlayer and name == "character" and typeof(value) == "Instance" then
		-- A player's character is destroyed when they respawn.
		Guard.Remove(caller, value)
	elseif typeof(value) == "Instance" then
		-- Otherwise someone's character could be moved by welding a part to it.
		Guard.Change(caller, value)
	elseif value == nil and not pcall(function()
		return (instance :: any)[property]
	end) then
		-- Callbacks such as ProcessReceipt can't be read, and nobody could set them again.
		Guard.Refuse(`{property} can't be cleared.`)
	end
end

--- Checks that the caller may change an attribute.
function Guard.SetAttribute(caller: Player, instance: Instance, name: string)
	Guard.Change(caller, instance)
	if string.find(name, OWN_ATTRIBUTE) or Disguise.IsOwn(name) then
		Guard.Refuse(`{name} is set by Keystone, so Dex can't change it.`)
	end
end

--- Checks that the caller may remove someone from the game.
function Guard.RemovePlayer(caller: Player, player: Player)
	if player == caller then
		Guard.Refuse("You can't delete yourself.")
	elseif not Permissions.CanManage(caller, player) then
		Guard.Refuse(`You can't delete {player.DisplayName}, whose role is not below yours.`)
	end
end

return Guard
