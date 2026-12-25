--!strict
--[[
	Makes players stumble, for ;trip and earthquakes. Their own device does it, since it simulates the character.

	  Fall      they fall over, and get up after a moment. The effect "Trip"
	  Stagger   a jerk to the side that they keep standing through. The effect "Stagger"

	Both are told to the anti-cheat as Allows. Check first whether somebody may be touched.
]]

local Server = script.Parent.Parent
local Effects = require(Server.Effects)

--- Seconds until somebody who fell gets up, and that a jerk takes.
local FALL, JERK = 2.5, 0.4
--- Studs per second that the anti-cheat leaves at least to somebody who tumbles, and seconds until they have stopped sliding.
local FALLING, SLIDES = 40, 5
--- Studs per second that either can be faster than running and the push together.
local MORE = 4

local Stumble = {
	--- Seconds that somebody lies there.
	SECONDS = FALL,
}

--- The latest of each kind for each player.
local latest: { [string]: { [Player]: {} } } = {
	Trip = setmetatable({}, { __mode = "k" }) :: any,
	Stagger = setmetatable({}, { __mode = "k" }) :: any,
}

local function start(player: Player, name: string, seconds: number, push: Vector3?, allows: Effects.Allows)
	local mine = {}
	local others = latest[name]
	others[player] = mine
	Effects.StartOnClient(player, name, if push then { Push = push } else nil, nil, allows)
	task.delay(seconds, function()
		if others[player] == mine then
			others[player] = nil
			Effects.Stop(player, name)
		end
	end)
end

--- Makes a player fall over. Falling again meanwhile starts over. Push is which way, in studs per second, or forwards.
--- Whoever runs falls faster.
function Stumble.Fall(player: Player, push: Vector3?, walkSpeed: number?)
	local speed = (if push then push.Magnitude else 0) + (walkSpeed or 0) + MORE
	start(player, "Trip", FALL, push, {
		Limits = { Speed = math.max(speed, FALLING), FreeAir = true },
		Tail = SLIDES,
	})
end

--- Jerks a player to the side, at so many studs per second.
function Stumble.Stagger(player: Player, push: Vector3, walkSpeed: number)
	start(player, "Stagger", JERK, push, { Limits = { Speed = push.Magnitude + walkSpeed + MORE }, Tail = 1 })
end

--- Lets everybody up who fell or staggers.
function Stumble.Stop(player: Player)
	for name, others in latest do
		if others[player] then
			others[player] = nil
			Effects.Stop(player, name)
		end
	end
end

return Stumble
