--!strict
--[[
	Lets the capes of the cape command sway on this device.

	The server makes each cape as a folder with the tag KeystoneCape in a character. In it are the strips Cape,
	Cape2 and Cape3, each with a Motor6D called CapeJoint that hangs it on the one above, or on the torso. The
	server never moves them. Here their joints follow how fast the body moves and turns, which looks like cloth
	from a few steps away and costs three small writes. Transform doesn't replicate, so nothing is sent.
	Animations may put it back in any frame, so what was written last is written again when it is gone.

	Whoever takes the tag off a folder on this device gets that cape: it is no longer moved from here. Giving
	the tag back undoes that.
]]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Device = require(script.Parent.Core.Device)

type Cape = {
	Folder: Instance,
	--- From the shoulders down. Empty until they have arrived.
	Joints: { Motor6D },
	--- What was last written to them.
	Poses: { CFrame },
	Moves: boolean,
	--- How far it is lifted from the back and swung to the side, in radians.
	Lift: number,
	Side: number,
	--- Where it is in the ripple, so that no two capes move alike.
	Phase: number,
	Distance: number,
}

local TAG = "KeystoneCape"
local STRIPS = { "Cape", "Cape2", "Cape3" }

--- Updates per second, and seconds between two choices of which capes move.
local RATE = 30
local CHOICE = 0.5
--- Capes farther away than this hang still, and so do all but the nearest.
local RANGE = 60
local MOST, MOST_ON_LOW = 12, 4

--- Highest lift by walking or flying forwards and by falling, in radians, and the speed in studs per second
--- at which about two thirds of it are reached.
local LIFT, FALL_LIFT, SPEED = math.rad(62), math.rad(95), 24
--- How much of a turn swings it to the side, and the most.
local SWING, MOST_SWING = 0.06, math.rad(16)
--- How quickly it follows, and the ripple that runs down it.
local FOLLOW = 7
local RIPPLE, RIPPLE_SPEED = math.rad(7), 9

local Capes = {}

local capes: { [Instance]: Cape } = {}
local connection: RBXScriptConnection? = nil
local sinceUpdate, sinceChoice = 0, math.huge

--- Whether all strips and what they hang on have arrived. Looks for them when they have not.
local function isComplete(cape: Cape): boolean
	if #cape.Joints == 0 then
		local joints: { Motor6D } = {}
		for _, name in STRIPS do
			local strip = cape.Folder:FindFirstChild(name)
			local joint = strip and strip:FindFirstChild("CapeJoint")
			if not joint or not joint:IsA("Motor6D") or not joint.Part0 then
				return false
			end
			table.insert(joints, joint)
		end
		cape.Joints = joints
		cape.Poses = table.create(#joints, CFrame.identity)
	end
	return cape.Joints[1].Part0 ~= nil
end

local function rest(cape: Cape)
	cape.Moves, cape.Lift, cape.Side = false, 0, 0
	for index, joint in cape.Joints do
		joint.Transform = CFrame.identity
		cape.Poses[index] = CFrame.identity
	end
end

--- Writes the same again if something else has changed it. Whatever puts one joint back does so with all.
local function keep(cape: Cape)
	if cape.Joints[1].Transform ~= cape.Poses[1] then
		for index, joint in cape.Joints do
			joint.Transform = cape.Poses[index]
		end
	end
end

--- Picks the nearest capes to move and lets the others hang.
local function choose()
	local camera = Workspace.CurrentCamera
	local near: { Cape } = {}
	for _, cape in capes do
		cape.Distance = math.huge
		if camera and isComplete(cape) and not Device.ReducedMotion:get() then
			local torso = cape.Joints[1].Part0 :: BasePart
			cape.Distance = (torso.Position - camera.CFrame.Position).Magnitude
		end
		if cape.Distance <= RANGE then
			table.insert(near, cape)
		elseif cape.Moves then
			rest(cape)
		end
	end
	table.sort(near, function(a: Cape, b: Cape)
		return a.Distance < b.Distance
	end)
	local most = if Device.LowQuality:get() then MOST_ON_LOW else MOST
	for place, cape in near do
		if place <= most then
			cape.Moves = true
		elseif cape.Moves then
			rest(cape)
		end
	end
end

local function sway(cape: Cape, delta: number, now: number)
	local torso = cape.Joints[1].Part0
	if not torso then
		return
	end
	local speed = torso.CFrame:VectorToObjectSpace(torso.AssemblyLinearVelocity)
	local forwards, down = math.max(-speed.Z, 0), math.max(-speed.Y, 0)
	local lift = LIFT * (1 - math.exp(-forwards / SPEED))
	lift = math.max(lift, FALL_LIFT * (1 - math.exp(-down / (2 * SPEED))))
	-- The hem lags behind a turn.
	local side = math.clamp(-torso.AssemblyAngularVelocity.Y * SWING, -MOST_SWING, MOST_SWING)
	local share = 1 - math.exp(-FOLLOW * delta)
	cape.Lift += (lift - cape.Lift) * share
	cape.Side += (side - cape.Side) * share

	-- A little when standing, more in the wind of moving, and most at the hem.
	local ripple = RIPPLE * (0.15 + math.min(cape.Lift, 1))
	local at = now * RIPPLE_SPEED * (0.2 + math.min(cape.Lift, 0.8)) + cape.Phase
	local poses = cape.Poses
	poses[1] = CFrame.Angles(-cape.Lift - math.sin(at) * ripple * 0.4, 0, cape.Side)
	poses[2] = CFrame.Angles(-math.sin(at - 1.2) * ripple, 0, cape.Side * 0.5)
	poses[3] = CFrame.Angles(-math.sin(at - 2.4) * ripple * 1.4, 0, cape.Side * 0.5)
	for index, joint in cape.Joints do
		joint.Transform = poses[index]
	end
end

local function update(delta: number)
	sinceUpdate += delta
	sinceChoice += delta
	if sinceUpdate < 1 / RATE - 0.002 then
		for _, cape in capes do
			if cape.Moves then
				keep(cape)
			end
		end
		return
	end
	if sinceChoice >= CHOICE then
		sinceChoice = 0
		choose()
	end
	local now = os.clock()
	for _, cape in capes do
		if cape.Moves then
			sway(cape, sinceUpdate, now)
		end
	end
	sinceUpdate = 0
end

local function add(folder: Instance)
	capes[folder] = {
		Folder = folder,
		Joints = {},
		Poses = {},
		Moves = false,
		Lift = 0,
		Side = 0,
		Phase = math.random() * 6,
		Distance = math.huge,
	}
	sinceChoice = math.huge
	-- Before physics, which is when joints take over what was written to them.
	connection = connection or RunService.PreSimulation:Connect(update)
end

local function remove(folder: Instance)
	capes[folder] = nil
	if connection and next(capes) == nil then
		connection:Disconnect()
		connection = nil
	end
end

--- Starts looking for capes. Costs nothing while there are none.
function Capes.Start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	for _, folder in CollectionService:GetTagged(TAG) do
		add(folder)
	end
end

return Capes
