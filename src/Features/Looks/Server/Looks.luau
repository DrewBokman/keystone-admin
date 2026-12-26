--!strict
--[[
	Changing how a character looks, and putting everything back.

	Several effects may change the same property, such as a colour and a material that has a
	colour of its own, and scripts of the experience may change it too. Each changed property
	therefore remembers its original value and what every effect wants it to be. The latest
	effect wins, and when it ends the one before it shows again. A value that a script sets
	meanwhile becomes the new original, so nothing overwrites it in the end.
]]

local Players = game:GetService("Players")

local Bodies = require("@Server/Services/Bodies")
local Characters = require("@Server/Characters")
local Effects = require("@Server/Effects")

export type Change = { Instance: Instance, Property: string, Value: any }

--- What one effect did to one character.
export type Layer = {
	--- Effects started later have a higher order and cover earlier ones.
	Order: number,
	Changes: { Change },
	--- Destroyed when the effect ends.
	Added: { Instance },
	--- Run when the effect ends.
	Cleanups: { () -> () },
	Ended: boolean,
	--- Takes the layer back and applies the effect anew.
	Refresh: (() -> ())?,
}

type Wish = { Layer: Layer, Value: any }
type Slot = {
	Original: any,
	--- What was set last, as the engine rounded it. Anything else came from another script.
	Shown: any,
	--- The scale of the character at that time.
	Scale: number,
	Wishes: { Wish },
}

local Looks = {}

--- Every changed property of every instance.
local slots: { [Instance]: { [string]: Slot } } = {}

--- Every layer that hasn't ended.
local layers: { [Layer]: boolean } = {}

--- Work on transparency that waits until a player is visible again.
local waiting: { [Player]: { () -> () } } = {}

local lastOrder = 0

local function getSlot(instance: Instance, property: string): Slot?
	local properties = slots[instance]
	return properties and properties[property]
end

--- How much larger than normal the character is that something belongs to.
local function getScale(instance: Instance): number
	local character = instance:FindFirstAncestorOfClass("Model")
	return if character then character:GetScale() else 1
end

--- A value that has grown with the character that it belongs to: a size, or a place on a part.
local function grow(value: any, growth: number): any
	return if typeof(value) == "CFrame" then value.Rotation + value.Position * growth else value * growth
end

--- Notices a value that another script has set, or that the engine has changed together with the
--- size of the character, as it does for meshes.
local function notice(instance: Instance, property: string, slot: Slot)
	local current = (instance :: any)[property]
	if current == slot.Shown then
		return
	end
	if typeof(current) == "Vector3" or typeof(current) == "CFrame" then
		local scale = getScale(instance)
		local growth = scale / slot.Scale
		if growth ~= 1 and (current :: any):FuzzyEq(grow(slot.Shown, growth), 1e-3) then
			slot.Original = grow(slot.Original, growth)
			for _, wish in slot.Wishes do
				wish.Value = grow(wish.Value, growth)
			end
			slot.Shown, slot.Scale = current, scale
			return
		end
	end
	slot.Original = current
	slot.Shown = current
end

--- Sets a property to what the latest effect wants, or to the original without any.
local function show(instance: Instance, property: string, slot: Slot)
	local top = slot.Wishes[#slot.Wishes]
	local value = if top then top.Value else slot.Original
	-- Whatever this belongs to may be destroyed by now, which must not stop the others.
	pcall(function()
		(instance :: any)[property] = value
	end)
	slot.Shown = (instance :: any)[property]
	slot.Scale = getScale(instance)
	if not top then
		local properties = slots[instance]
		properties[property] = nil
		if next(properties) == nil then
			slots[instance] = nil
		end
	end
end

--- Shows all that a layer has changed. BodyColors come first: Roblox colors the parts of the body after them at once, which have
--- colors of their own when a script of the experience or an effect has given them any.
local function showAll(changes: { Change })
	for _, isColors in { true, false } do
		for _, change in changes do
			if change.Instance:IsA("BodyColors") == isColors then
				show(change.Instance, change.Property, getSlot(change.Instance, change.Property) :: Slot)
			end
		end
	end
end

--- The value a property has without any effect.
function Looks.Original(instance: Instance, property: string): any
	local slot = getSlot(instance, property)
	if not slot then
		return (instance :: any)[property]
	end
	notice(instance, property, slot)
	return slot.Original
end

--- Changes properties for as long as the layer lasts. Values are remembered before any of them
--- changes, because some changes, such as those of BodyColors, cause others.
function Looks.Change(layer: Layer, changes: { Change })
	for _, change in changes do
		local properties = slots[change.Instance] or {}
		slots[change.Instance] = properties
		local slot = properties[change.Property]
		if slot then
			notice(change.Instance, change.Property, slot)
		else
			local current = (change.Instance :: any)[change.Property]
			slot = { Original = current, Shown = current, Scale = 1, Wishes = {} }
			properties[change.Property] = slot
		end
		local wishes = (slot :: Slot).Wishes
		local place = #wishes + 1
		while place > 1 and wishes[place - 1].Layer.Order > layer.Order do
			place -= 1
		end
		table.insert(wishes, place, { Layer = layer, Value = change.Value })
		table.insert(layer.Changes, change)
	end
	showAll(changes)
end

--- Takes back every change of a layer and removes what it added.
function Looks.End(layer: Layer)
	layer.Ended = true
	layers[layer] = nil
	local changes = layer.Changes
	layer.Changes = {}
	for _, change in changes do
		local slot = getSlot(change.Instance, change.Property) :: Slot
		notice(change.Instance, change.Property, slot)
		for index, wish in slot.Wishes do
			if wish.Layer == layer then
				table.remove(slot.Wishes, index)
				break
			end
		end
	end
	showAll(changes)
	for _, instance in layer.Added do
		instance:Destroy()
	end
	layer.Added = {}
	for _, cleanup in layer.Cleanups do
		cleanup()
	end
	layer.Cleanups = {}
end

local function newLayer(order: number): Layer
	local layer: Layer = { Order = order, Changes = {}, Added = {}, Cleanups = {}, Ended = false }
	layers[layer] = true
	return layer
end

local function runWaiting(player: Player)
	local tasks = waiting[player]
	waiting[player] = nil
	for _, action in tasks or {} do
		action()
	end
end

--- Runs an action now, or once the player is no longer invisible. Being invisible remembers how
--- transparent everything was, so changing it meanwhile would either show the character or be
--- undone. Actions keep their order.
local function whenVisible(player: Player, action: () -> ())
	local tasks = waiting[player]
	if tasks then
		table.insert(tasks, action)
		return
	elseif not Effects.Has(player, "Invisible") or player.Parent ~= Players then
		action()
		return
	end

	waiting[player] = { action }
end

Effects.Changed:Connect(function(player, name)
	if name == "Invisible" and waiting[player] then
		-- Starting it again ends it first, which is no moment to show anything.
		task.defer(function()
			if not Effects.Has(player, "Invisible") then
				runWaiting(player)
			end
		end)
	end
end)

--- Makes parts and decals at least this transparent for as long as a layer lasts.
function Looks.Fade(player: Player, layer: Layer, instances: { Instance }, transparency: number)
	local faded = newLayer(layer.Order)
	local function fade()
		local changes: { Change } = {}
		for _, instance in instances do
			if Looks.Original(instance, "Transparency") < transparency then
				table.insert(
					changes,
					{ Instance = instance, Property = "Transparency", Value = transparency }
				)
			end
		end
		Looks.Change(faded, changes)
	end
	-- A layer of its own, because it outlasts the other one while the player is invisible.
	table.insert(layer.Cleanups, function()
		local tasks = waiting[player]
		local place = tasks and table.find(tasks, fade)
		if place then
			-- It never came to that. Keeping it would keep the old character too.
			table.remove(tasks, place)
		else
			whenVisible(player, function()
				Looks.End(faded)
			end)
		end
	end)
	whenVisible(player, fade)
end

--- Applies an effect anew soon, because something changed that it was fitted to.
function Looks.Refit(layer: Layer)
	-- Several parts and properties change together, and the first of these ends the layer.
	task.defer(function()
		if not layer.Ended and layer.Refresh then
			layer.Refresh()
		end
	end)
end

--- Applies an effect anew when a property changes that it was fitted to, such as the size of a head.
function Looks.Follow(layer: Layer, instance: Instance, property: string)
	local changed = instance:GetPropertyChangedSignal(property):Connect(function()
		if instance:IsDescendantOf(game) then
			Looks.Refit(layer)
		end
	end)
	table.insert(layer.Cleanups, function()
		changed:Disconnect()
	end)
end

--- Starts an effect on how a character looks. It gets a layer for its changes, which end with
--- it. It is applied again after a respawn, and after the avatar changes, since that replaces
--- body parts and accessories.
function Looks.Start(
	player: Player,
	name: string,
	apply: (parts: Characters.Parts, layer: Layer, player: Player) -> ()
): boolean
	lastOrder += 1
	local order = lastOrder
	return Effects.Start(player, name, function(parts)
		local layer: Layer
		local refresh: () -> ()
		local function begin()
			layer = newLayer(order)
			layer.Refresh = refresh
			apply(parts, layer, player)
		end
		function refresh()
			Looks.End(layer)
			begin()
		end
		begin()
		local dressed = parts.Humanoid.ApplyDescriptionFinished:Connect(refresh)
		local dressedByUs = Bodies.Dressed:Connect(function(humanoid)
			if humanoid == parts.Humanoid and not layer.Ended then
				refresh()
			end
		end)
		return function()
			dressed:Disconnect()
			dressedByUs:Disconnect()
			Looks.End(layer)
		end
	end)
end

--- Whether an instance was taken out of a character by a change, e.g. its surface.
function Looks.TakenFrom(character: Model): { Instance }
	local taken: { Instance } = {}
	for instance, properties in slots do
		local parent = properties.Parent
		if parent and parent.Original and parent.Original:IsDescendantOf(character) then
			table.insert(taken, instance)
		end
	end
	return taken
end

-- So that copies of somebody look like them, and not like what they are turned into.
Bodies.Explain(function(character, worn)
	for layer in layers do
		for _, instance in layer.Added do
			worn.Added[instance] = true
		end
	end
	for instance, properties in slots do
		for property, slot in properties do
			local isHere = instance:IsDescendantOf(character)
			if not isHere then
				local parent = properties.Parent and properties.Parent.Original
				isHere = parent ~= nil and parent:IsDescendantOf(character)
			end
			if not isHere then
				break
			end
			local values = worn.Originals[instance] or {}
			worn.Originals[instance] = values
			-- Something that covers everything, such as being invisible, has seen what was shown here.
			local current = if values[property] ~= nil then values[property] else (instance :: any)[property]
			if current == slot.Shown then
				values[property] = slot.Original
			elseif values[property] == nil then
				values[property] = Looks.Original(instance, property)
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	-- Deferred, so that effects have ended by then.
	task.defer(runWaiting, player)
end)

return Looks
