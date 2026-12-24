--!strict
--[[
	Looks after people who are in the air because something of Keystone put them there, until they stand again.

	Until then they have a force field that can't be seen, because a game can have fall damage of its own. Whoever has nothing
	below them is put back to where it began.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Lift = require(script.Parent.Lift)
local Readings = require(script.Parent.Readings)

--- Seconds between looks.
local TICK = 0.1
--- Studs over the ground at which somebody has landed, and below their start at which they are lost.
local LANDED, LOST = 1.5, 10
--- Seconds that the force field lasts after landing, and at most.
local PROTECTION, LONGEST = 1, 6

local Landing = {}

--- A force field that nobody sees.
function Landing.Shield(parts: Characters.Parts): ForceField
	local shield = Instance.new("ForceField")
	shield.Name = Disguise.Get("KeystoneLanding")
	shield.Visible = false
	shield.Parent = parts.Character
	return shield
end

--- Watches somebody come down, and takes the force field away then. Start is where they are put back to.
function Landing.Watch(player: Player, character: Model, start: CFrame, shield: ForceField)
	task.spawn(function()
		local began = os.clock()
		local landedAt: number? = nil
		while true do
			task.wait(TICK)
			local parts = if player.Parent == Players then Characters.Get(player) else nil
			-- Somebody who has another character, or is carried again, is nobody's concern here any more.
			if not parts or parts.Character ~= character or not Lift.IsFree(player) then
				break
			end
			if not landedAt then
				local height = Readings.HeightOverGround(parts, Readings.SolidParams())
				if height and height <= LANDED then
					landedAt = os.clock()
				elseif not height and parts.Root.Position.Y < start.Y - LOST then
					Characters.Teleport(player, start)
					landedAt = os.clock()
				end
			end
			if os.clock() > (landedAt or math.huge) + PROTECTION or os.clock() > began + LONGEST then
				break
			end
		end
		shield:Destroy()
	end)
end

return Landing
