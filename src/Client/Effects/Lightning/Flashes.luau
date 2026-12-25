--!strict
--[[
	Keeps everything that flashes on this device within the limit for the eyes together, not only each show for itself:
	never more than three rises of light in any second, which is what WCAG 2.3.1 allows.

	A bolt that somebody calls is planned by the server and can't wait, so it goes first. It reserves its time as soon as
	this device hears of it, and the storm leaves out what would flash then. What the storm has shown a moment ago
	still counts, so each stroke of such a bolt also has to be allowed here. All times are the server's.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Motion = require(Client.Theme.Motion)

--- Effects that have flashes of their own, each within the limit, but not together with lightning.
local FLASHING: { [string]: boolean } = { Nuke = true, Fireworks = true, Disco = true }
--- Rises of light in so many seconds.
local MOST, WINDOW = 3, 1
--- Seconds after which a reserved time is forgotten, when the next one is reserved.
local FORGOTTEN = 10

type Period = { From: number, To: number }

local Flashes = {}

--- Every rise that is seen here or about to be, in order, for as long as it counts.
local rises: { number } = {}
local reserved: { Period } = {}
--- When the last of the other shows ended.
local ended = -math.huge

EffectRunner.Changing:Connect(function(name)
	if FLASHING[name] and EffectRunner.IsRunning(name) then
		ended = os.clock()
	end
end)

--- Whether lightning may not flash at all: with reduced motion, and while another show does, or did in the last so
--- many seconds.
function Flashes.IsCalm(since: number?): boolean
	for name in FLASHING do
		if EffectRunner.IsRunning(name) then
			return true
		end
	end
	return Motion.Reduced:get() or (since ~= nil and os.clock() - ended < since)
end

--- Notes a rise of light that is seen now or will be. Whoever can still leave it out uses Claim.
function Flashes.Note(at: number)
	-- One that is far ahead must not push out what was seen a moment ago.
	local since = math.min(at, Workspace:GetServerTimeNow()) - 3 * WINDOW
	while rises[1] and rises[1] < since do
		table.remove(rises, 1)
	end
	local index = #rises + 1
	while index > 1 and rises[index - 1] > at do
		index -= 1
	end
	table.insert(rises, index, at)
end

--- Whether there may be another rise of light at a moment. If so it is noted.
function Flashes.Claim(at: number): boolean
	local near = { at }
	for _, rise in rises do
		if math.abs(rise - at) <= WINDOW then
			table.insert(near, rise)
		end
	end
	table.sort(near)
	for index = MOST + 1, #near do
		if near[index] - near[index - MOST] <= WINDOW then
			return false
		end
	end
	Flashes.Note(at)
	return true
end

--- Keeps the storm dark around strokes at these moments.
function Flashes.Reserve(from: number, to: number)
	-- Without a storm nobody asks, so what is over is forgotten here.
	while reserved[1] and reserved[1].To < from - FORGOTTEN do
		table.remove(reserved, 1)
	end
	table.insert(reserved, { From = from - WINDOW, To = to + WINDOW })
end

--- Whether a moment is reserved.
function Flashes.IsTaken(at: number): boolean
	for _, period in reserved do
		if at >= period.From and at <= period.To then
			return true
		end
	end
	return false
end

return Flashes
