--!strict
--[[
	What is heard of the fireworks, always after it is seen: shells that leave the ground and burst, and what
	crackles and sizzles on the way down. Client/Sounds decides how many of them play at once, and lets each arrive
	as late as its distance makes it. Without sounds nothing is missing from what is seen.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Show = require(Client.Parent.Shared.FireworksShow)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)

local Sound = {}
Sound.__index = Sound

--- Shells are large and high, so their sounds carry farther than others: loudest within the first, gone beyond
--- the second. In studs.
local NEAR, FAR = 140, 1100
--- From here on only the rumble of a burst arrives, and beyond the second nothing.
local RUMBLES, SILENT = 550, 2000
--- How many of the high notes the air has taken away where the rumble begins.
local MUFFLED = 0.7
--- Shells up to this radius burst with the smaller sound.
local BIG = 60
--- How loud a quiet show is, compared to others.
local QUIET = 0.35
--- Seconds after a burst at which its stars begin to crackle, and to sizzle.
local CRACKLES, SIZZLES = 1.2, 0.7
--- Seconds between two shells whose launch is heard: a volley leaves the ground with one thump.
local THUMP_GAP = 0.25

function Sound.new(scope: Scope.Scope, stage: Stage.Stage, isQuiet: boolean)
	scope:Add(Sounds.Preload({
		"FireworkThump",
		"FireworkWhistle",
		"FireworkBreak",
		"FireworkBreakBig",
		"FireworkBreakFar",
		"FireworkCrackle",
		"FireworkGlitter",
	}))
	return setmetatable({
		Scope = scope,
		Stage = stage,
		IsQuiet = isQuiet,
		LastThump = -math.huge,
		--- What ends those that may still play.
		Playing = {} :: { { Until: number, Stop: (seconds: number?) -> () } },
	}, Sound)
end

--- Plays something at a place. T is the time of the show.
local function play(
	self: any,
	t: number,
	name: string,
	place: Vector3,
	distance: number,
	volume: number,
	delay: number
)
	local playing = self.Playing
	for index = #playing, 1, -1 do
		if t > playing[index].Until then
			table.remove(playing, index)
		end
	end
	table.insert(playing, {
		Until = t + 12,
		Stop = Sounds.Play(name, {
			Place = place,
			Travels = true,
			Delay = delay,
			Volume = volume * if self.IsQuiet then QUIET else 1,
			Muffle = MUFFLED * math.clamp(distance / RUMBLES, 0, 1) ^ 2,
			Near = NEAR,
			Far = FAR,
		}),
	})
end

--- A shell leaves the ground. Since is how long ago that was.
function Sound.Launch(self: any, t: number, since: number, shell: Show.Shell, distance: number)
	if distance > RUMBLES then
		return
	end
	local from = self.Stage.Frame * shell.From
	if t - self.LastThump > THUMP_GAP then
		self.LastThump = t
		play(self, t, "FireworkThump", from, distance, 1, -since)
	end
	if shell.Whistles and not self.IsQuiet then
		play(self, t, "FireworkWhistle", from, distance, 1, -since)
	end
end

--- A shell bursts at a place.
function Sound.Burst(
	self: any,
	t: number,
	since: number,
	shell: Show.Shell,
	position: Vector3,
	distance: number
)
	if distance > SILENT then
		return
	elseif distance > RUMBLES then
		play(self, t, "FireworkBreakFar", position, distance, 1 - distance / SILENT, -since)
		return
	end
	local isBig = shell.Size > BIG or shell.Kind == "salute"
	play(self, t, if isBig then "FireworkBreakBig" else "FireworkBreak", position, distance, 1, -since)
	if shell.Kind == "crackle" then
		play(self, t, "FireworkCrackle", position, distance, 1, CRACKLES - since)
	elseif shell.Kind == "glitter" or shell.Kind == "brocade" then
		play(self, t, "FireworkGlitter", position, distance, 1, SIZZLES - since)
	end
end

--- Ends what still plays, within a moment.
function Sound.Destroy(self: any)
	for _, one in self.Playing do
		one.Stop()
	end
	table.clear(self.Playing)
end

return Sound
