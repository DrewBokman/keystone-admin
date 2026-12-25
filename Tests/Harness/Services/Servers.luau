--!nocheck
--[[
	What the servers of one experience share besides data: who is where, and the limits of MemoryStoreService and
	MessagingService. Worlds that got the same `memory` or `bus` belong together.

	The limits are those of create.roblox.com/docs/cloud-services/memory-stores and .../cross-server-messaging:
		memory      64 KB + 1.2 KB for every user of the experience
		requests    1000 + 120 for every user, a minute, for all servers together
		messages    600 + 240 for every player of a server, a minute, for each server

	A test can look at the numbers and set more users than it has players:
		world.experience.users = 50000       users that are in no simulated server
		world.experience.units               request units spent since the start, by all servers
		world.experience:bytes()             what is in memory now
		world.loseMessages = true            or function(topic, data) → true. Messages to this server get lost
]]
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local Serializer = require("../Serializer")
local World = require("../World")

local Servers = {}

local MINUTE = 60

local Experience = {}
Experience.__index = Experience

--- By the table of memory or messages that the worlds share.
local experiences = setmetatable({}, { __mode = "k" })

function Experience:countUsers()
	local count = self.users
	for _, world in self.worlds do
		count += #world.players
	end
	return count
end

--- What an entry takes. Buffers are kept as text, which makes them a third longer.
local function weigh(value)
	local kind = Datatypes.typeof(value)
	if kind == "buffer" then
		return math.ceil(buffer.len(value) / 3) * 4 + 20
	elseif kind == "table" then
		local total = 2
		for key, entry in value do
			total += weigh(key) + weigh(entry)
		end
		return total
	end
	return Serializer.size(value)
end
Servers.weigh = weigh

function Experience:now()
	local latest = 0
	for _, world in self.worlds do
		latest = math.max(latest, world.epoch + world.scheduler.now)
	end
	return latest
end

function Experience:bytes()
	local now, total = self:now(), 0
	for _, entries in self.memory do
		for key, entry in entries do
			if entry.expires > now then
				total += #key + weigh(entry.value) + 8
			end
		end
	end
	return total
end

function Experience:memoryLimit()
	return 64 * 1024 + 1.2 * 1024 * self:countUsers()
end

--- Notes that a request was made. Returns whether there was room for it in this minute.
function Experience:spend(units, now)
	self.units += units
	local minute = math.floor(now / MINUTE)
	if self.minute ~= minute then
		self.minute, self.spent = minute, 0
	end
	self.spent += units
	return self.spent <= 1000 + 120 * self:countUsers()
end

function Servers.experienceOf(world)
	return world.experience
end

World.extend({
	setup = function(world)
		local options = world.options
		local memory = options.memory or world.memory or {}
		local bus = options.bus or world.bus or {}
		world.memory, world.bus = memory, bus
		local found = experiences[memory] or experiences[bus]
		if not found then
			found = setmetatable(
				{ worlds = {}, users = 0, units = 0, minute = 0, spent = 0, memory = memory },
				Experience
			)
		end
		experiences[memory], experiences[bus] = found, found
		world.experience = found
		table.insert(found.worlds, world)
		-- { at }, for the limit of messages
		world.published = {}
		world.loseMessages = false
		world.isClosed = false
	end,
})

--- Ends a server for the others: nobody finds it or gets into it any more, and it hears nothing.
function World:close()
	self:shutdown()
	for _, player in table.clone(self.players) do
		self:removePlayer(player.proxy)
	end
	self.isClosed = true
	table.remove(self.experience.worlds, table.find(self.experience.worlds, self))
end

--- The server of the same experience with a JobId, and who is where by user ID.
function Servers.findServer(world, jobId)
	for _, other in world.experience.worlds do
		if other.gameRecord.props.JobId == jobId then
			return other
		end
	end
	return nil
end

function Servers.findUser(world, userId)
	for _, other in world.experience.worlds do
		for _, player in other.players do
			if player.props.UserId == userId then
				return other
			end
		end
	end
	return nil
end

return Servers
