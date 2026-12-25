--!strict
--[[
	Where something of Keystone goes off, for those that look after themselves, such as the bots of ;bot.

		Dangers.Note("Nuke", place, 300, 20)   -- for so many seconds, or until the same key is noted again
		local danger = Dangers.Find(place, 10) -- the nearest that reaches somebody there

	Only says where. Whoever does harm doesn't ask this, and nothing here is sent to anybody.
]]

export type Danger = {
	Place: Vector3,
	--- From there it goes on as far as this, for what runs over the map in a lane. Whoever is in its way runs to the side then.
	Long: Vector3?,
	--- Studs that it reaches.
	Radius: number,
	--- On os.clock().
	Until: number,
}

--- The most that are kept. The one that is over first makes room.
local MOST = 40

local Dangers = {}

local dangers: { [any]: Danger } = {}

--- Forgets what is over, and makes room for one more.
local function tidy(now: number)
	local count, first: any, soonest = 0, nil, math.huge
	for key, danger in dangers do
		if danger.Until <= now then
			dangers[key] = nil
		else
			count += 1
			if danger.Until < soonest then
				first, soonest = key, danger.Until
			end
		end
	end
	if count >= MOST then
		dangers[first] = nil
	end
end

--- Notes something that goes on for some seconds, instead of what was noted with the same key. A key can be anything. It is a
--- ball, or with long everything within the radius of the line from the place to there.
function Dangers.Note(key: any, place: Vector3, radius: number, seconds: number, long: Vector3?)
	local now = os.clock()
	if not dangers[key] then
		tidy(now)
	end
	dangers[key] = { Place = place, Long = long, Radius = radius, Until = now + seconds }
end

--- Whatever was noted with a key is over.
function Dangers.Forget(key: any)
	dangers[key] = nil
end

--- The point of a danger that is closest to a place.
local function closest(danger: Danger, place: Vector3): Vector3
	local long = danger.Long
	local square = if long then long:Dot(long) else 0
	if not long or square < 1 then
		return danger.Place
	end
	return danger.Place + long * math.clamp((place - danger.Place):Dot(long) / square, 0, 1)
end

--- What reaches a place, or comes nearer than so many studs to it. Of several, the one that reaches farthest beyond it. Its
--- place is where it is closest, so away from that is out of it.
function Dangers.Find(place: Vector3, margin: number): Danger?
	local now = os.clock()
	local found: Danger?, deepest = nil, -margin
	for _, danger in dangers do
		local depth = danger.Radius - (closest(danger, place) - place).Magnitude
		if danger.Until > now and depth > deepest then
			found, deepest = danger, depth
		end
	end
	if found and found.Long then
		return { Place = closest(found, place), Radius = found.Radius, Until = found.Until }
	end
	return found
end

return Dangers
