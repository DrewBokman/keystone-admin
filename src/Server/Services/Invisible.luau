--!strict
--- Hides somebody's character from everyone, for ;invisible and for staff who come to look into a report.

local Characters = require("../Characters")
local Effects = require("../Effects")
local Permissions = require("../Permissions")
local Registry = require("../Registry")

local EFFECT, COMMAND = "Invisible", "invisible"

--- What hides an instance: a property and the value it gets.
local HIDDEN: { [string]: { Property: string, Value: any } } = {
	BasePart = { Property = "Transparency", Value = 1 },
	Decal = { Property = "Transparency", Value = 1 },
	LayerCollector = { Property = "Enabled", Value = false },
	Light = { Property = "Enabled", Value = false },
	ParticleEmitter = { Property = "Enabled", Value = false },
	Beam = { Property = "Enabled", Value = false },
	Trail = { Property = "Enabled", Value = false },
	Fire = { Property = "Enabled", Value = false },
	Smoke = { Property = "Enabled", Value = false },
	Sparkles = { Property = "Enabled", Value = false },
	ForceField = { Property = "Visible", Value = false },
}

local Invisible = {}

--- What everything was that is hidden right now, by character.
local hiding: { [Model]: { [Instance]: { Property: string, Value: any, Hidden: any } } } = {}

--- Hides everything in the character, including what is added later, such as equipped tools.
local function apply(parts: Characters.Parts): () -> ()
	local character, humanoid = parts.Character, parts.Humanoid
	local originals: { [Instance]: { Property: string, Value: any, Hidden: any } } = {}

	local function hide(instance: Instance)
		for className, change in HIDDEN do
			if instance:IsA(className) and not originals[instance] then
				local target = instance :: any
				originals[instance] =
					{ Property = change.Property, Value = target[change.Property], Hidden = change.Value }
				target[change.Property] = change.Value
			end
		end
	end
	local function show(instance: Instance)
		local original = originals[instance]
		if original then
			originals[instance] = nil
			local target = instance :: any
			-- What the experience has set since stays, also below.
			if target[original.Property] == original.Hidden then
				target[original.Property] = original.Value
			end
		end
	end

	hiding[character] = originals
	local nameDisplay = humanoid.DisplayDistanceType
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	for _, instance in character:GetDescendants() do
		hide(instance)
	end
	local added = character.DescendantAdded:Connect(hide)
	-- A tool that is put away or dropped has to be visible again.
	local removing = character.DescendantRemoving:Connect(show)

	return function()
		added:Disconnect()
		removing:Disconnect()
		hiding[character] = nil
		for instance in table.clone(originals) do
			show(instance)
		end
		if humanoid.DisplayDistanceType == Enum.HumanoidDisplayDistanceType.None then
			humanoid.DisplayDistanceType = nameDisplay
		end
	end
end

--- What properties in a character are without this, by instance. Nothing for those who aren't hidden.
function Invisible.Originals(character: Model): { [Instance]: { [string]: any } }
	local values: { [Instance]: { [string]: any } } = {}
	for instance, original in hiding[character] or {} do
		values[instance] = { [original.Property] = original.Value }
	end
	return values
end

--- Whether somebody may make themselves invisible.
function Invisible.MayUse(player: Player): boolean
	local command = Registry.Find(COMMAND)
	return command ~= nil and Permissions.Has(player, command.Permission)
end

--- Makes a player invisible until it is ended, and again after each respawn. Also works before they have a character.
function Invisible.Start(player: Player)
	Effects.Start(player, EFFECT, apply)
end

return Invisible
