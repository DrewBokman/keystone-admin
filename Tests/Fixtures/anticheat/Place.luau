--!nocheck
--[[
	A place with Keystone in it, for specs of the anti-cheat.

		local Place = require("./Fixtures/anticheat/Place")

		local place = Place.new()                      -- takes what Harness.new takes, and boots the server
		local bob = place:join("Bob")
		place:arm("Speed")                             -- or place:arm() for every check
		place:follow(bob, Tracks.truth(10, "speed", 2))
		assert(place:count("Speed", bob) > 0)

	There is no physics here. Movement arrives as it would from a device that nobody can trust: the test says where
	the character is. So nothing that passes with this shows that it works in Roblox.
]]
local Harness = require("../../Harness")

local Vector3 = Harness.types.Vector3

local Place = {}
Place.__index = Place

function Place.new(options)
	local world = Harness.new(options):bootServer()
	world.hasBareDevices = true
	local self = setmetatable({
		world = world,
		-- Every incident that a check handed in, whether or not it counted.
		incidents = {},
	}, Place)

	local Score = self:module("AntiCheat.Score")
	local add = Score.Add
	Score.Add = function(incident)
		table.insert(self.incidents, incident)
		return add(incident)
	end
	return self
end

--- A module of the server, by its path in src/Server: place:module("AntiCheat.Movement").
function Place:module(path)
	local module = self.world.root.proxy.Server
	for _, name in path:split(".") do
		module = module[name]
	end
	return self.world:require(module)
end

--- Lets checks act without learning first, or all of them when none is named. What they may do is still up to
--- their mode. Works for code that calls Calibration.IsArmed by that name.
function Place:arm(...)
	local Calibration = self:module("AntiCheat.Calibration")
	local armed = table.pack(...)
	local isArmed = Calibration.IsArmed
	Calibration.IsArmed = function(check)
		return armed.n == 0 or table.find(armed, check) ~= nil or isArmed(check)
	end
end

--- Lets a player join, and waits until their character is there.
function Place:join(name, options)
	options = options or {}
	options.Name = name
	local player = self.world:addPlayer(options)
	self.world:run(0.1)
	return player
end

local function rootOf(player)
	return player.Character.HumanoidRootPart
end

--- Moves a player along a track of Tracks.truth, frame by frame, starting where they are or at an origin.
function Place:follow(player, track, origin)
	origin = origin or rootOf(player).Position
	for index, x in track.X do
		self.world:moveCharacter(player, origin + Vector3.new(x, track.Y[index], 0)):step()
	end
end

--- Moves a player as the server sees them over a bad connection: the samples of Tracks.network.
function Place:play(player, samples, origin)
	origin = origin or rootOf(player).Position
	local time = 0
	for _, sample in samples do
		self.world:moveCharacter(player, origin + Vector3.new(sample.x, sample.y, 0))
		self.world:run(sample.t - time)
		time = sample.t
	end
end

--- How many incidents there were, of one check, and about one player when it is given.
function Place:count(check, player)
	local count = 0
	for _, incident in self.incidents do
		if (not check or incident.Check == check) and (not player or incident.Player == player) then
			count += 1
		end
	end
	return count
end

return Place
