--!strict
--[[
	Puts the feet of a bot on the ground as it is on this device. The server has slopes and stairs only roughly.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Act = require(script.Parent.Act)
local Book = require(script.Parent.Book)
local Wire = require(Client.Parent.Shared.HordeWire)

--- How far from where the server has it the ground can be, in studs, and how quickly it gets there: with a soft start, or each
--- step of stairs would be a jerk.
local NEAR_GROUND, SETTLES = 1.5, 18
--- Studs that nobody sees.
local NOTHING = 0.001

local POSE = Wire.Pose
--- Poses in which it has its feet on the ground.
local ON_GROUND: { [number]: boolean } = { [POSE.Stands] = true, [POSE.Walks] = true }
for pose in Act.GESTURES do
	ON_GROUND[pose] = true
end

local Ground = {
	--- What rays for the ground pass through. Whoever starts this keeps it up to date.
	Rays = RaycastParams.new(),
}
Ground.Rays.RespectCanCollide = true

--- Moves it closer to the ground, and returns whether that changed anything. Every is how many seconds pass between two looks at
--- it. Nil is for one that is too far away for that. It only looks once it stands, and goes back to where the server has it as
--- soon as it moves.
function Ground.Step(entry: Book.Entry, scale: number, now: number, every: number?): boolean
	-- Also while news of it are still taken in that say nothing else, or its feet would go down for that and up again.
	local stands = entry.IsStill or entry.Pose ~= POSE.Walks and not entry.IsArriving
	if not every and not stands and entry.Ground == 0 then
		-- Most of a crowd: nothing to do.
		entry.GroundSeen, entry.GroundGoal, entry.GroundPull, entry.GroundAt = now, 0, 0, 0
		return false
	end
	local isNew = entry.GroundSeen == 0
	local delta = math.min(now - entry.GroundSeen, 0.25)
	entry.GroundSeen = now
	if not ON_GROUND[entry.Pose] or not every and not stands then
		entry.GroundGoal, entry.GroundAt = 0, 0
	elseif
		now - entry.GroundAt >= (every or 0)
		and (every or entry.GroundAt <= entry.Since)
		and not (entry.IsStill and entry.GroundAt > entry.Since + 1)
	then
		entry.GroundAt = now
		local reach = NEAR_GROUND * scale
		local hit = Workspace:Raycast(
			Vector3.new(entry.X, entry.Y + reach, entry.Z),
			Vector3.new(0, -2 * reach, 0),
			Ground.Rays
		)
		entry.GroundGoal = if hit then hit.Position.Y - entry.Y else 0
	end
	local before = entry.Ground
	local share = if isNew then 1 else 1 - math.exp(-SETTLES * delta)
	entry.GroundPull += (entry.GroundGoal - entry.GroundPull) * share
	entry.Ground += (entry.GroundPull - entry.Ground) * share
	if entry.GroundGoal == 0 and math.abs(entry.Ground) + math.abs(entry.GroundPull) < NOTHING then
		entry.Ground, entry.GroundPull = 0, 0
	end
	return math.abs(entry.Ground - before) > NOTHING
end

return Ground
