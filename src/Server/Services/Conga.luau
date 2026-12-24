--!strict
--[[
	Conga lines: people walk behind a leader, where the leader walked.

	They are told where to walk, a little at a time, and use their own legs and speed. Jumping gets
	them out, and so does falling too far behind, sitting down or anything that holds or carries
	them. Nobody is walked off an edge. Being in a line is the effect "Conga".
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Lift = require(script.Parent.Lift)
local Readings = require(script.Parent.Readings)

type Line = {
	Leader: Player,
	--- From the front to the back.
	Followers: { Player },
	--- Where the leader walked, oldest first.
	Trail: { Vector3 },
	EndsAt: number,
}

type Follower = {
	Line: Line,
	--- Where they were last told to go, and when.
	Target: Vector3?,
	ToldAt: number,
}

local EFFECT = "Conga"
--- Seconds between steps.
local TICK = 0.2
--- Studs between people.
local SPACING = 4
--- Studs between remembered points of the trail.
local STEP = 1
--- A leader who gets this far in one step was taken elsewhere, and the line starts over there.
local LEAP = 30
--- Studs from their place in the line at which someone is left behind.
local TOO_FAR = 60
--- Studs from their place that are close enough to stand still.
local CLOSE = 1.5
--- Going up faster than this, in studs per second, is a jump. Walking up a slope is slower.
local JUMP_SPEED = 25
--- For how many steps ahead there has to be ground, and how far down it may be, in studs. More
--- than one step, because word takes a moment to reach the player's device.
local STEPS_AHEAD = 2
local MAX_DROP = 12
--- A humanoid gives up on its way after 8 seconds unless it is told again.
local REMIND_SECONDS = 4
--- For the anti-cheat: nobody who is led along decides where they walk.
local ALLOWS: Effects.Allows = { Limits = { Any = true } }

local Conga = {}

--- Studs from the leader's place at which someone can still walk there.
Conga.REACH = 40
--- Longest that a line lasts, in seconds.
Conga.MAX_SECONDS = 120

local lines: { [Player]: Line } = {}
local followers: { [Player]: Follower } = {}

--- Puts the trail straight behind the leader, for a leader who hasn't walked yet.
local function startTrail(line: Line, root: BasePart)
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	local back = if look.Magnitude > 0.01 then -look.Unit else Vector3.zAxis
	line.Trail = {}
	for distance = #line.Followers * SPACING, 0, -STEP do
		table.insert(line.Trail, root.Position + back * distance)
	end
end

--- Adds where the leader is now, unless they are in the air.
local function extendTrail(line: Line, parts: Characters.Parts, params: RaycastParams)
	local position = parts.Root.Position
	local last = line.Trail[#line.Trail]
	local distance = (position - last).Magnitude
	if distance > LEAP then
		startTrail(line, parts.Root)
	elseif distance >= STEP and Workspace:Raycast(position, Vector3.new(0, -MAX_DROP, 0), params) then
		table.insert(line.Trail, position)
		-- Whatever is behind the last follower isn't needed any more.
		while #line.Trail > (#line.Followers + 1) * SPACING / STEP do
			table.remove(line.Trail, 1)
		end
	end
end

--- The point of the trail that is some studs behind the leader.
local function findPlace(trail: { Vector3 }, distance: number): Vector3
	for index = #trail, 2, -1 do
		local piece = trail[index - 1] - trail[index]
		if piece.Magnitude >= distance then
			return trail[index] + piece.Unit * distance
		end
		distance -= piece.Magnitude
	end
	return trail[1]
end

--- Whether there is ground all along the next few studs of a way.
local function isSafe(position: Vector3, way: Vector3, speed: number, params: RaycastParams): boolean
	for index = 1, STEPS_AHEAD do
		local ahead = position + way.Unit * math.min(speed * TICK * index, way.Magnitude)
		if not Workspace:Raycast(ahead, Vector3.new(0, -MAX_DROP, 0), params) then
			return false
		end
	end
	return true
end

--- Moves one follower on. Returns false when they are no longer part of the line.
local function lead(player: Player, place: Vector3, params: RaycastParams): boolean
	local follower = followers[player]
	local parts = Characters.Get(player)
	if not follower or not parts or not Lift.IsFree(player) or parts.Humanoid.SeatPart then
		return false
	end
	local position = parts.Root.Position
	local way = (place - position) * Vector3.new(1, 0, 1)
	if (place - position).Magnitude > TOO_FAR or parts.Root.AssemblyLinearVelocity.Y > JUMP_SPEED then
		return false
	end

	local target: Vector3? = nil
	if way.Magnitude > CLOSE and isSafe(position, way, parts.Humanoid.WalkSpeed, params) then
		target = place
	end
	if not target then
		-- Only stops someone who was sent there, so that they can walk about in between.
		if follower.Target then
			follower.Target = nil
			parts.Humanoid:MoveTo(position)
		end
		return true
	end
	local previous = follower.Target
	local isNew = not previous or (previous - target).Magnitude > STEP / 2
	if isNew or os.clock() - follower.ToldAt > REMIND_SECONDS then
		follower.Target, follower.ToldAt = target, os.clock()
		parts.Humanoid:MoveTo(target)
	end
	return true
end

--- Moves a line on. Returns false when it is over.
local function step(line: Line): boolean
	local leader = Characters.Get(line.Leader)
	if not leader or #line.Followers == 0 or os.clock() > line.EndsAt then
		return false
	end
	local params = Readings.SolidParams()
	extendTrail(line, leader, params)
	for index, player in table.clone(line.Followers) do
		if not lead(player, findPlace(line.Trail, index * SPACING), params) then
			Effects.Stop(player, EFFECT)
		end
	end
	return #line.Followers > 0
end

--- Ends the line behind a leader. Returns who was in it, or nil when there is none.
function Conga.End(leader: Player): { Player }?
	local line = lines[leader]
	if not line then
		return nil
	end
	lines[leader] = nil
	local members = table.clone(line.Followers)
	for _, player in members do
		Effects.Stop(player, EFFECT)
	end
	return members
end

--- Takes someone out of the line they are in. Returns false when they aren't in one.
function Conga.Leave(player: Player): boolean
	return Effects.Stop(player, EFFECT)
end

local function join(player: Player, line: Line)
	Effects.Start(player, EFFECT, function(parts)
		followers[player] = { Line = line, Target = nil, ToldAt = 0 }
		table.insert(line.Followers, player)
		local jumped = parts.Humanoid.StateChanged:Connect(function(_, state)
			if state == Enum.HumanoidStateType.Jumping then
				Effects.Stop(player, EFFECT)
			end
		end)
		return function()
			jumped:Disconnect()
			local wasSent = followers[player] ~= nil and followers[player].Target ~= nil
			followers[player] = nil
			local place = table.find(line.Followers, player)
			if place then
				table.remove(line.Followers, place)
			end
			if wasSent and parts.Root.Parent then
				parts.Humanoid:MoveTo(parts.Root.Position)
			end
		end
	end, false, ALLOWS)
end

--- Lines people up behind a leader. They leave the line they were in, the leader too, and the
--- leader's earlier line ends. The leader needs a living character.
function Conga.Start(leader: Player, members: { Player })
	local parts = Characters.Get(leader)
	if not parts then
		return
	end
	Conga.End(leader)
	Conga.Leave(leader)

	local line: Line =
		{ Leader = leader, Followers = {}, Trail = {}, EndsAt = os.clock() + Conga.MAX_SECONDS }
	lines[leader] = line
	for _, player in members do
		join(player, line)
	end
	startTrail(line, parts.Root)
	task.spawn(function()
		while lines[leader] == line do
			if not step(line) then
				if lines[leader] == line then
					Conga.End(leader)
				end
				return
			end
			task.wait(TICK)
		end
	end)
end

return Conga
