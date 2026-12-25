--!strict
--[[
	Characters of which nothing can be seen, such as those of staff who hide.

		Unseen.Is(character)
		keep.Hold(sign, "Enabled", false, Unseen.Settle(sign, "Enabled", false))

	Names and signs that are held out of sight here stay so in the end if their player has hidden meanwhile. The server
	turns them off then, too, and nothing tells this device, since they are off already.
]]

local Players = game:GetService("Players")

local Keep = require(script.Parent.Keep)

local Unseen = {}

--- The parts that say whether somebody can be seen.
local PARTS = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" }

function Unseen.Is(character: Instance): boolean
	for _, name in PARTS do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") and part.Transparency < 1 then
			return false
		end
	end
	return true
end

--- The player whom something in the world belongs to, by the character that it is in.
function Unseen.GetPlayer(item: Instance): Player?
	local character = item:FindFirstAncestorOfClass("Model")
	while character do
		local player = Players:GetPlayerFromCharacter(character)
		if player then
			return player
		end
		character = character:FindFirstAncestorOfClass("Model")
	end
	return nil
end

--- For Keep.Hold: what a property of something in a character is in the end. Out of sight is the value for that. If it
--- stays so, it is as it was once they can be seen again.
function Unseen.Settle(item: Instance, property: string, outOfSight: any): ((real: any) -> any)?
	local player = Unseen.GetPlayer(item)
	local character = player and player.Character
	if not character then
		return nil
	end
	-- What shows somebody although they can't be seen, such as a name without a body, is meant to.
	local wasUnseen, before = Unseen.Is(character), Keep.GetReal(item, property)
	return function(real)
		if not character.Parent or not Unseen.Is(character) or (wasUnseen and real == before) then
			return real
		end
		local target = item :: any
		local connections: { RBXScriptConnection } = {}
		for _, name in PARTS do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				-- They end with the character at the latest.
				local changed = part:GetPropertyChangedSignal("Transparency"):Connect(function()
					if Unseen.Is(character) then
						return
					end
					for _, connection in connections do
						connection:Disconnect()
					end
					if target[property] == outOfSight then
						target[property] = real
					end
				end)
				table.insert(connections, changed)
			end
		end
		return outOfSight
	end
end

return Unseen
