--!strict
--[[
	Finds out whether something else pushed a player, and whether another player did it on purpose.

	To fling others, a cheat makes its own character spin so fast that whoever touches it is thrown away. The one
	who is thrown moves like a cheater and must not be blamed. The one who spun may be.
]]

local Workspace = game:GetService("Workspace")

--- Studs within which something could have touched them, and seconds that it may be ago. Longer than a throw
--- takes, because somebody who stood still before has credit, which hides the beginning.
local REACH = 15
local MEMORY = 1.5
--- Seconds between being close and spinning or being fast that still belong together.
local TOGETHER = 0.5
--- Turns, in radians per second, that throw others, and those that nobody has by accident. The spin command goes
--- up to 63, so this has to be more.
local SPIN = 30
local FLING_SPIN = 70
--- Seconds that a flinger has to have spun before the contact. Two who bump into each other don't.
local FLING_SECONDS = 0.5
--- Studs per second of a body or part that can throw someone.
local FAST = 60
--- Seconds after being pushed for which someone can't be the one who flings.
local PUSHED = 2
--- Studs between two bodies that may have touched, and studs that the thrown one has to have moved away since.
local TOUCH = 6
local AWAY = 4
--- How many different people somebody has to have thrown, within so many seconds, to be the one who does it. Whoever
--- was hit by something spins as well, and then others only have to run past.
local VICTIMS = 2
local VICTIM_MEMORY = 120
local MAX_PARTS = 100

--- How a body moved lately.
export type Body = {
	Character: Model,
	--- Since when it spins as fast as a flinger, or nil.
	SpinsSince: number?,
	--- When it last spun fast enough to throw others, was fast, and was pushed itself.
	SpunAt: number,
	RacedAt: number,
	PushedAt: number,
	Spin: number,
	--- Who was thrown right beside it while it spun, and when.
	Victims: { [Player]: number },
	--- Where it was, for as long as a contact is remembered. The newest last.
	Trail: { { At: number, Position: Vector3 } },
}

export type Push = { Kind: string, By: Player?, Spin: number }

local Contacts = {}

function Contacts.new(character: Model, position: Vector3): Body
	return {
		Character = character,
		SpunAt = -math.huge,
		RacedAt = -math.huge,
		PushedAt = -math.huge,
		Spin = 0,
		Victims = {},
		Trail = { { At = -math.huge, Position = position } },
	}
end

--- Takes note of how a body moves now, with where its root is. Once per sample.
function Contacts.Read(body: Body, root: BasePart, position: Vector3, now: number)
	local spin = root.AssemblyAngularVelocity.Magnitude
	body.Spin = spin
	local trail = body.Trail
	table.insert(trail, { At = now, Position = position })
	-- One from before that time stays, since somebody who is thrown is far away at the next sample.
	while trail[2] and now - trail[2].At > MEMORY do
		table.remove(trail, 1)
	end
	-- Written so that a velocity that isn't a number counts as fast.
	if not (spin < SPIN) then
		body.SpunAt = now
	end
	if not (spin < FLING_SPIN) then
		body.SpinsSince = body.SpinsSince or now
	else
		body.SpinsSince = nil
	end
	if not (root.AssemblyLinearVelocity.Magnitude < FAST) then
		body.RacedAt = now
	end
end

--- When the first body was last close to where the second one was, or nil when it wasn't lately.
local function getMeeting(a: Body, b: Body): number?
	for index = #a.Trail, 1, -1 do
		for _, other in b.Trail do
			if (a.Trail[index].Position - other.Position).Magnitude <= REACH then
				return a.Trail[index].At
			end
		end
	end
	return nil
end

--- Whether the first body was right beside the second one, and has moved away from there since.
local function wasThrown(a: Body, b: Body): boolean
	local now = a.Trail[#a.Trail].Position
	for index = #a.Trail, 1, -1 do
		for _, other in b.Trail do
			local before = (a.Trail[index].Position - other.Position).Magnitude
			if before <= TOUCH and (now - other.Position).Magnitude >= before + AWAY then
				return true
			end
		end
	end
	return false
end

--- Whether somebody has thrown several people lately, this one included.
local function hasVictims(body: Body, victim: Player, now: number): boolean
	body.Victims[victim] = now
	local victims = 0
	for player, at in body.Victims do
		if now - at > VICTIM_MEMORY then
			body.Victims[player] = nil
		else
			victims += 1
		end
	end
	return victims >= VICTIMS
end

--- What pushed a player just now, if anything did: "spin" for another body that spun and "fast" for a body or part
--- that was fast. By is who did it on purpose. Not cheap, so only ask when somebody is about to be blamed.
function Contacts.Find(bodies: { [Player]: Body }, player: Player, now: number): Push?
	local own = bodies[player]
	if not own then
		return nil
	end
	local fast = false
	for other, body in bodies do
		if other == player or now - math.max(body.SpunAt, body.RacedAt) > MEMORY then
			continue
		end
		local metAt = getMeeting(own, body)
		if not metAt then
			continue
		end
		if metAt - body.SpunAt <= TOGETHER then
			own.PushedAt = now
			local since = body.SpinsSince
			local isFlinger = since ~= nil
				and metAt - since >= FLING_SECONDS
				and now - body.PushedAt > PUSHED
				and wasThrown(own, body)
				and hasVictims(body, player, now)
			return { Kind = "spin", By = if isFlinger then other else nil, Spin = body.Spin }
		end
		fast = fast or metAt - body.RacedAt <= TOGETHER
	end
	if not fast then
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { own.Character }
		params.MaxParts = MAX_PARTS
		for _, part in Workspace:GetPartBoundsInRadius(own.Trail[1].Position, REACH, params) do
			if
				part.Anchored
				or (
					part.AssemblyLinearVelocity.Magnitude < FAST
					and part.AssemblyAngularVelocity.Magnitude < SPIN
				)
			then
				continue
			end
			-- Their own could be thrown at themselves as an excuse.
			local ok, owner = pcall(part.GetNetworkOwner, part)
			if ok and owner ~= player then
				fast = true
				break
			end
		end
	end
	if not fast then
		return nil
	end
	own.PushedAt = now
	return { Kind = "fast", Spin = 0 }
end

return Contacts
