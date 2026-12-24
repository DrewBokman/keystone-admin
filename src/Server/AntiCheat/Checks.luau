--!strict
--[[
	Every check: what kind of sign it is, how much it counts and how far it may go.

	Nothing in here decides about a player. Score adds up the points, Calibration knows whether a check may act
	in this place, and Actions does it.
]]

local Types = require(script.Parent.Types)

type Check = Types.Check
type CheckId = Types.CheckId
type Mode = Types.Mode

local Checks = {}

--- From harmless to strict.
Checks.Modes = { "off", "watch", "notice", "correct", "kick" } :: { Mode }

local RANKS: { [string]: number } = {}
for rank, mode in Checks.Modes do
	RANKS[mode] = rank
end

--- One of the checks on players' devices. All of them can be got around, so none goes further than a notice.
local function onDevice(name: string, weight: number, explain: string): Check
	return {
		Name = name,
		Family = "Client",
		Weight = weight,
		ArmedFromStart = false,
		Mode = "notice",
		MaxMode = "notice",
		UntilTested = "watch",
		Explain = explain,
	}
end

Checks.All = {
	Speed = {
		Name = "Too fast",
		Family = "Movement",
		Weight = 10,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "%d studs/s where %d is possible",
	},
	--- Went up like nothing that was thrown.
	Rise = {
		Name = "Flying up",
		Family = "Movement",
		Weight = 12,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "%d studs up where %d is possible",
	},
	Hover = {
		Name = "Floating",
		Family = "Movement",
		Weight = 12,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "%d studs up in the air without falling",
	},
	--- From one floor to a much higher one.
	Step = {
		Name = "Jumped floors",
		Family = "Movement",
		Weight = 10,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "%d studs higher at once, where %d is possible",
	},
	Teleport = {
		Name = "Teleport",
		Family = "Movement",
		Weight = 15,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		UntilTested = "watch",
		Explain = "%d studs away at once",
	},
	Walls = {
		Name = "Through walls",
		Family = "Movement",
		Weight = 12,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "through something %d studs thick",
	},
	Fling = {
		Name = "Throwing others",
		Family = "Movement",
		Weight = 20,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		-- Whoever is hit by something spins as well, and a push can't be told from bodies that bounce off each other.
		UntilTested = "watch",
		Explain = "spun at %d rad/s and threw somebody",
	},
	Invalid = {
		Name = "Impossible position",
		Family = "Movement",
		Weight = 30,
		ArmedFromStart = true,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "a position that can't exist",
	},
	--- Faster down than falling. Long falls on a bad connection look the same, so it only counts, for good.
	Drop = {
		Name = "Falling too fast",
		Family = "Movement",
		Weight = 0,
		ArmedFromStart = false,
		Mode = "watch",
		MaxMode = "watch",
		Explain = "%d studs down where %d is possible",
	},
	--- A distance after a pause, which an honest one looks like as well.
	Blink = {
		Name = "Jump after a pause",
		Family = "Movement",
		Weight = 0,
		ArmedFromStart = false,
		Mode = "watch",
		MaxMode = "watch",
		Explain = "%d studs away after a pause",
	},

	Reach = {
		Name = "From too far away",
		Family = "Hits",
		Weight = 8,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "%d studs away where %d is allowed",
	},

	Rate = {
		Name = "Too many requests",
		Family = "Traffic",
		Weight = 5,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "%d a second where %d are allowed",
	},
	Arguments = {
		Name = "Sent odd data",
		Family = "Traffic",
		Weight = 15,
		ArmedFromStart = true,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "the wrong kind of value as argument %d",
	},
	--- Called a remote that only the server sends through.
	Direction = {
		Name = "Called a server remote",
		Family = "Traffic",
		Weight = 25,
		ArmedFromStart = true,
		Mode = "notice",
		MaxMode = "kick",
		Explain = "one that only the server uses",
	},
	Flood = {
		Name = "Flooding",
		Family = "Traffic",
		Weight = 10,
		ArmedFromStart = true,
		Mode = "correct",
		MaxMode = "kick",
		Explain = "%d requests a second to Keystone",
	},
	ServerErrors = {
		Name = "Caused errors",
		Family = "Traffic",
		Weight = 5,
		ArmedFromStart = false,
		Mode = "notice",
		MaxMode = "notice",
		Explain = "an error with unusual values",
	},

	Tools = {
		Name = "Several tools",
		Family = "Tools",
		Weight = 5,
		ArmedFromStart = false,
		Mode = "correct",
		MaxMode = "correct",
		Explain = "%d tools at once",
	},

	Decoy = {
		Name = "Called a decoy",
		Family = "Decoys",
		Weight = 60,
		ArmedFromStart = true,
		Mode = "kick",
		MaxMode = "kick",
		Explain = "one that nothing uses",
	},

	--- From the experience's own scripts, through API.AntiCheat.Report. Its incidents bring their own Points.
	Report = {
		Name = "Reported by the game",
		Family = "Developer",
		Weight = 0,
		ArmedFromStart = true,
		Mode = "notice",
		MaxMode = "kick",
		Explain = "reported by the game",
	},

	--- Its incidents bring their own Points when more than one script is blocked.
	Blocked = {
		Name = "Blocked Keystone",
		Family = "Liveness",
		Weight = 6,
		ArmedFromStart = false,
		Mode = "notice",
		MaxMode = "notice",
		UntilTested = "watch",
		Explain = "%d of Keystone's scripts are blocked on their device",
	},
	Forged = {
		Name = "Forged answer",
		Family = "Liveness",
		Weight = 12,
		ArmedFromStart = false,
		Mode = "notice",
		MaxMode = "notice",
		UntilTested = "watch",
		Explain = "an answer of their device was changed",
	},
	Twice = {
		Name = "Answered twice",
		Family = "Liveness",
		Weight = 12,
		ArmedFromStart = false,
		Mode = "notice",
		MaxMode = "notice",
		UntilTested = "watch",
		Explain = "their device answered one question in two ways",
	},
	--- Its scripts found on their own that they are being tampered with.
	Panic = {
		Name = "Tampering",
		Family = "Liveness",
		Weight = 12,
		ArmedFromStart = false,
		Mode = "notice",
		MaxMode = "notice",
		UntilTested = "watch",
		Explain = "Keystone's scripts on their device say that they are being tampered with",
	},
	--- Also what follows a panic. More than a notice also needs Calibration.IsSilenceRare.
	Silence = {
		Name = "Silent device",
		Family = "Liveness",
		Weight = 0,
		ArmedFromStart = true,
		Mode = "kick",
		MaxMode = "kick",
		UntilTested = "notice",
		Explain = "their device hasn't answered for %d minutes",
	},

	C1 = onDevice("Replaced functions", 5, "a function of Roblox was replaced on their device"),
	C2 = onDevice("Listened in", 5, "something on their device looks at what is passed to Roblox"),
	C3 = onDevice("Messages held back", 6, "their device keeps messages to the server back, or adds some"),
	C4 = onDevice("Messages dropped", 6, "messages of the server don't reach a script on their device"),
	C5 = onDevice("Two ways, two answers", 4, "a function of Roblox gave two different answers"),
	C6 = onDevice("Two scripts, two answers", 4, "a function looks different to two scripts on their device"),
	C7 = onDevice("Swallowed errors", 3, "a function of Roblox didn't fail where it has to"),
	C8 = onDevice("Changed Keystone", 5, "one of Keystone's scripts on their device was changed"),
	C9 = onDevice("Wrong position", 3, "their device says that they are somewhere else"),
	C10 = onDevice("Outdated value", 5, "their device doesn't have what the server just changed"),
	C11 = onDevice("Enlarged players", 6, "others have a different size on their device"),
	--- Only when the server measured too much speed within a minute. Sprint scripts do the same otherwise.
	C12 = onDevice("Changed speed or jump", 3, "WalkSpeed, jump or gravity are different on their device"),
	C13 = onDevice("Effect not running", 4, "an effect of Keystone doesn't run on their device"),
	C14 = onDevice("Too many rights", 8, "a script could read what Roblox keeps from it"),

	Console = {
		Name = "Known error message",
		Family = "Console",
		Weight = 2,
		ArmedFromStart = false,
		Mode = "watch",
		MaxMode = "notice",
		UntilTested = "watch",
		Explain = "an error that only code from outside of the game causes, number %d",
	},
} :: { [CheckId]: Check }

--- Whether a check has been tried in Roblox with two devices. Only set one to true after the live test that
--- its UntilTested waits for has passed.
Checks.LiveTested = {} :: { [CheckId]: boolean }
for id in Checks.All do
	Checks.LiveTested[id] = false
end

--- The check that somebody means, whatever the case of the letters.
function Checks.Find(name: string): CheckId?
	local wanted = string.lower(name)
	for id in Checks.All do
		if string.lower(id) == wanted then
			return id
		end
	end
	return nil
end

--- A mode by what somebody typed or configured, or nil when there is no such mode.
function Checks.ParseMode(value: unknown): Mode?
	return if type(value) == "string" and RANKS[value] then value :: any else nil
end

--- Whether a mode goes as far as another one, or further.
function Checks.IsAtLeast(mode: Mode, wanted: Mode): boolean
	return RANKS[mode] >= RANKS[wanted]
end

--- The strictest mode that a check may have now.
function Checks.GetLimit(id: CheckId): Mode
	local check = Checks.All[id]
	local limit = check.UntilTested
	if limit and not Checks.LiveTested[id] and RANKS[limit] < RANKS[check.MaxMode] then
		return limit
	end
	return check.MaxMode
end

--- The mode, or the strictest one that the check may have now when that is less.
function Checks.Clamp(id: CheckId, mode: Mode): Mode
	local limit = Checks.GetLimit(id)
	return if RANKS[mode] > RANKS[limit] then limit else mode
end

--- An incident in words for staff, such as "31 studs/s where 18 is possible". A developer's report is its name and
--- its numbers: "sold an item twice (4, 250)".
function Checks.Describe(incident: Types.Incident): string
	if incident.Label then
		local numbers: { string } = {}
		for index, number in incident.Numbers do
			numbers[index] = string.format("%.14g", number)
		end
		return if #numbers > 0 then `{incident.Label} ({table.concat(numbers, ", ")})` else incident.Label
	end
	local index = 0
	-- Not string.format: it raises when a number is missing, and what it makes of NaN is anybody's guess.
	return (
		string.gsub(Checks.All[incident.Check].Explain, "%%d", function()
			index += 1
			local number = incident.Numbers[index]
			if not number or number ~= number or math.abs(number) == math.huge then
				return "?"
			end
			return string.format("%.0f", number)
		end)
	)
end

return Checks
