--!strict
--[[
	The simple way to show capes: the three strips that the server made follow how fast the body moves and
	turns. That looks like cloth from a few steps away and costs three small writes. How many do so, how often and up
	to what distance follows the detail that this device can have, see Detail.luau.

	Animations may put joints back in any frame, so what was written last is written again when it is gone.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Body = require(script.Parent.Body)
local Detail = require(script.Parent.Detail)
local Device = require(script.Parent.Parent.Core.Device)
local Levels = require(script.Parent.Levels)

type Cape = {
	--- Nothing until all of the cape has arrived.
	Body: Body.Body?,
	--- What was last written to the joints.
	Poses: { CFrame },
	--- Whether it follows the body. Otherwise it sinks down, and then it hangs as the server made it.
	Moves: boolean,
	Hangs: boolean,
	--- What Moves was before the last choice.
	Before: boolean,
	--- How much of STIR it has now. Goes up and down with Moves.
	Stir: number,
	IsOwn: boolean,
	--- How much of FOLLOW counts. Starts anew when Moves changes, so that it neither drops nor jumps up.
	Ease: number,
	--- Seconds since it was last updated.
	Elapsed: number,
	--- How far it is lifted from the back and swung to the side, in radians.
	Lift: number,
	Side: number,
	--- Where it is in the ripple, in radians. No two capes start at the same place, so that they don't move alike.
	Phase: number,
	--- The turns of the joints that it started from, and how much of them is left, from 1 to 0.
	First: { CFrame },
	Left: number,
	Distance: number,
}

--- Seconds between two choices of which capes move.
local CHOICE = 0.5
--- One that moves counts as this much closer than it is, so that two at the edge don't take turns.
local CLOSER = 0.9
--- Least updates per second for the player's own cape and for one that sinks down.
local LEAST_RATE = 30

--- How far the hem of a cape as the server makes it is from straight down, in radians.
local LEAN = math.rad(7)
--- Highest lift by walking or flying forwards and by falling, in radians, and the speed in studs per second
--- at which about two thirds of it are reached.
local LIFT, FALL_LIFT, SPEED = math.rad(62), math.rad(95), 24
--- How much of a turn swings it to the side, and the most.
local SWING, MOST_SWING = 0.06, math.rad(16)
--- How far the hem goes aside for that, because every strip adds to it.
local HEM_SIDE = 1.5
--- How quickly it follows, and how quickly it leaves the turns that it started from.
local FOLLOW, SETTLE = 7, 3.5
--- The least of Ease, and seconds until it is 1.
local LEAST_EASE, EASE = 0.1, 0.5
--- The ripple that runs down it, and how much of it there is while its wearer stands still.
local RIPPLE, RIPPLE_SPEED = math.rad(7), 9
local STIR = 0.15
--- A cape that sinks down hangs once it is closer than this, in radians.
local CLOSE = math.rad(0.5)
--- So little left of the turns that a cape started from doesn't show.
local GONE = 0.01

local Simple = {}

local capes: { [Instance]: Cape } = {}
local connection: RBXScriptConnection? = nil
local sinceChoice = math.huge
local load = Levels.NewLoad()
local details = Detail.Get()

local function write(cape: Cape, body: Body.Body)
	for index, joint in body.Joints do
		joint.Transform = cape.Poses[index]
	end
end

--- Picks the player's own cape and the nearest others to move, and lets the rest sink down.
local function choose()
	local wanted = Detail.Get()
	if wanted ~= details then
		Levels.Change(load, details, wanted)
		details = wanted
	end
	local own = Players.LocalPlayer.Character
	local camera = Workspace.CurrentCamera
	local near: { Cape } = {}
	for folder, cape in capes do
		cape.Body = Body.Find(folder)
		cape.IsOwn = cape.Body ~= nil and cape.Body.Character == own
		cape.Before = cape.Moves
		cape.Moves = false
		if camera and cape.Body and not Device.ReducedMotion:get() then
			cape.Distance = (cape.Body.Torso.Position - camera.CFrame.Position).Magnitude
				* if cape.Before then CLOSER else 1
			if cape.IsOwn or cape.Distance <= details.Sway.Range then
				table.insert(near, cape)
			end
		end
	end
	table.sort(near, function(a: Cape, b: Cape)
		if a.IsOwn ~= b.IsOwn then
			return a.IsOwn
		end
		return a.Distance < b.Distance
	end)
	local most = math.max(math.floor(details.Sway.Most * load.Share), 1)
	for place = 1, math.min(#near, most) do
		near[place].Moves, near[place].Hangs = true, false
	end
	for _, cape in capes do
		if cape.Moves ~= cape.Before then
			cape.Ease = LEAST_EASE
		end
	end
end

local function sway(cape: Cape, body: Body.Body, delta: number)
	local torso, poses = body.Torso, cape.Poses
	local lift, side = 0, 0
	if cape.Moves then
		local speed = torso.CFrame:VectorToObjectSpace(torso.AssemblyLinearVelocity)
		local forwards, down = math.max(-speed.Z, 0), math.max(-speed.Y, 0)
		lift = LIFT * (1 - math.exp(-forwards / SPEED))
		lift = math.max(lift, FALL_LIFT * (1 - math.exp(-down / (2 * SPEED))))
		-- The hem lags behind a turn.
		side = math.clamp(-torso.AssemblyAngularVelocity.Y * SWING, -MOST_SWING, MOST_SWING)
	elseif
		math.abs(cape.Lift) < CLOSE
		and math.abs(cape.Side) < CLOSE
		and cape.Stir < GONE
		and cape.Left < GONE
	then
		cape.Hangs, cape.Lift, cape.Side, cape.Stir = true, 0, 0, 0
		for index in poses do
			poses[index] = CFrame.identity
		end
		write(cape, body)
		return
	end
	cape.Ease = math.min(cape.Ease + delta / EASE, 1)
	local share = 1 - math.exp(-FOLLOW * cape.Ease * delta)
	cape.Lift += (lift - cape.Lift) * share
	cape.Side += (side - cape.Side) * share
	cape.Stir += ((if cape.Moves then STIR else 0) - cape.Stir) * share
	cape.Left *= math.exp(-SETTLE * delta)

	-- A little when standing, more in the wind of moving, and most at the hem.
	local ripple = RIPPLE * (math.clamp(cape.Lift, 0, 1) + cape.Stir)
	cape.Phase += delta * RIPPLE_SPEED * (0.2 + math.clamp(cape.Lift, 0, 0.8))
	local at = cape.Phase
	poses[1] = CFrame.Angles(-cape.Lift - math.sin(at) * ripple * 0.4, 0, cape.Side)
	poses[2] = CFrame.Angles(-math.sin(at - 1.2) * ripple, 0, cape.Side * 0.5)
	poses[3] = CFrame.Angles(-math.sin(at - 2.4) * ripple * 1.4, 0, cape.Side * 0.5)
	if cape.Left > GONE then
		for index, first in cape.First do
			poses[index] = poses[index]:Lerp(first, cape.Left)
		end
	end
	write(cape, body)
end

local function update(delta: number)
	local began = os.clock()
	Detail.Note(delta)
	sinceChoice += delta
	if sinceChoice >= CHOICE then
		sinceChoice = 0
		choose()
	end
	for _, cape in capes do
		local body = cape.Body
		if not body or cape.Hangs then
			cape.Elapsed = 0
			continue
		end
		cape.Elapsed += delta
		local rate = details.Sway.Rate
		if cape.IsOwn or not cape.Moves then
			rate = math.max(rate, LEAST_RATE)
		end
		if cape.Elapsed >= 1 / rate - 0.002 then
			sway(cape, body, cape.Elapsed)
			cape.Elapsed = 0
		elseif body.Joints[1].Transform ~= cape.Poses[1] then
			-- Whatever puts one joint back does so with all.
			write(cape, body)
		end
	end
	Levels.Measure(load, details, os.clock() - began, delta)
end

--- Moves a cape from now on. Turns are those of its joints, or nil for how the server made it.
function Simple.Add(folder: Instance, turns: { CFrame }?)
	local body = Body.Find(folder)
	local first = turns or { CFrame.identity, CFrame.identity, CFrame.identity }
	local lift, side = 0, 0
	if body and turns then
		local hem = Body.GetLine(body, turns)[#turns]
		lift = math.atan2(hem.z, -hem.y) - LEAN
		side = math.asin(hem.x / vector.magnitude(hem)) / HEM_SIDE
	end
	local cape: Cape = {
		Body = body,
		Poses = table.clone(first),
		Moves = false,
		Before = false,
		Hangs = turns == nil,
		Stir = 0,
		IsOwn = false,
		Ease = 1,
		Elapsed = 0,
		Lift = lift,
		Side = side,
		Phase = math.random() * 6,
		First = first,
		Left = 1,
		Distance = 0,
	}
	capes[folder] = cape
	if body and turns then
		write(cape, body)
	end
	sinceChoice = math.huge
	-- Before physics, which is when joints take over what was written to them.
	connection = connection or RunService.PreSimulation:Connect(update)
end

--- Leaves a cape as the server made it. Returns the turns that show it as it was.
function Simple.Remove(folder: Instance): { CFrame }?
	local cape = capes[folder]
	capes[folder] = nil
	if connection and next(capes) == nil then
		connection:Disconnect()
		connection = nil
	end
	if cape.Body then
		for _, joint in cape.Body.Joints do
			joint.Transform = CFrame.identity
		end
	end
	return cape.Poses
end

return Simple
