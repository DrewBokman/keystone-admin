--!nocheck
--[[
	Devices that run the scripts of the anti-cheat, for specs of what they say and of what the server makes of it.

		local Clients = require("./Fixtures/anticheat/Clients")

		local game = Clients.new()
		local bob = game:join("Bob")          -- a player whose device runs everything
		game:run(60)                          -- everyone walks now and then, so that silence would count
		game:run(60, { still = true })        -- nobody does anything
		game:block(bob, "Link")               -- the script never runs again, however often it is sent
		assert(game:count("Blocked", bob) > 0)

	There is no Roblox here. A hook is a function that the harness puts in the place of another, and says nothing about
	whether the real ones can be seen the same way.
]]
local Harness = require("../../Harness")
local Instances = require("../../Harness/Instances")
local Signal = require("../../Harness/Signal")
local Place = require("./Place")

local Vector3 = Harness.types.Vector3

local Clients = {}
Clients.__index = Clients

--- Places next to each other at the spawn.
local PLACES = 5

Clients.Slots = { Link = 1, Body = 2, Engine = 3, Face = 4 }

--- Takes what Harness.new takes. live has everything on that waits for a test in Roblox, so that it can act. With stay
--- the scripts don't leave PlayerGui.
function Clients.new(options)
	options = table.clone(options or {})
	options.hidden = if options.hidden == nil then true else options.hidden
	local place = Place.new(options)
	local self = setmetatable({
		place = place,
		world = place.world,
		players = {},
		clients = {},
		-- Names of scripts that are kept from running, by player.
		blocked = {},
		-- What staff were told: { Player, Text }.
		notices = {},
		kicks = {},
	}, Clients)
	self.Beat = place:module("AntiCheat.Beat")
	local Checks = place:module("AntiCheat.Checks")
	for id in Checks.LiveTested do
		Checks.LiveTested[id] = options.live == true
	end
	place:module("AntiCheat.Beat.Hiding").IsOn = not options.stay
	local Notices = place:module("AntiCheat.Notices")
	local tellNow = Notices.TellNow
	Notices.TellNow = function(player, text)
		table.insert(self.notices, { Player = player, Text = text })
		return tellNow(player, text)
	end
	return self
end

--- Lets a player join. Takes what World:addPlayer takes, and boot = false for somebody whose device runs nothing.
function Clients:join(name, options)
	local player = self.place:join(name, options)
	table.insert(self.players, player)
	self.blocked[player] = {}
	if #self.players > PLACES then
		-- Otherwise they stand in somebody else, who then carries them around.
		local root = player.Character.HumanoidRootPart
		local row = (#self.players - 1) // PLACES
		self.world:moveCharacter(player, root.Position + Vector3.new(0, 0, 10 * row))
	end
	if not options or options.boot ~= false then
		self.clients[player] = self.world:bootClient(player)
	end
	return player
end

--- The container of a script that somebody was sent, or nil. On their device the script and the remotes aren't in it any
--- more, unless they had to stay.
function Clients:find(player, script)
	local Disguise = self.world:require(self.world.root.proxy.Shared.Disguise)
	local gui = player:FindFirstChildOfClass("PlayerGui")
	for _, container in gui:GetChildren() do
		if container:FindFirstChild(Disguise.Get(`Keystone{script}`)) then
			return container
		end
	end
	return nil
end

--- Keeps a script from running on somebody's device, now and whenever it is sent again.
function Clients:block(player, ...)
	for _, name in { ... } do
		self.blocked[player][name] = true
	end
	self:enforce()
end

--- Does to scripts that are blocked what a tool on the device does: everything of them ends, and only there. Again
--- and again, because a copy that was sent anew listens only after a moment.
function Clients:enforce()
	for player, names in self.blocked do
		for name in names do
			local container = player.Parent and self:find(player, name)
			local client = self.clients[player]
			if container and client then
				self:cut(client, container)
			end
		end
	end
end

--- Has a tool on the device destroy the channel of a script, wherever it is.
function Clients:remove(player, name)
	local channel = self:find(player, name):FindFirstChildOfClass("RemoteEvent")
	self.clients[player]:run(function()
		channel:Destroy()
	end)
end

--- Disconnects everything that a script listens to on a device.
function Clients:cut(client, container)
	for class, name in { RemoteEvent = "OnClientEvent", UnreliableRemoteEvent = "OnClientEvent" } do
		local remote = container:FindFirstChildOfClass(class)
		if remote then
			Signal.disconnectAll(Instances.signal(Instances.record(remote), name), client.side)
		end
	end
end

--- Lets some more players join whose devices answer, so that silence of somebody else means something.
function Clients:joinOthers(count)
	for index = 1, count do
		self:join(`Other{index}`)
	end
end

--- As if so many visits of this version of the place had shown whether devices fall silent here.
function Clients:noteSessions(count, silent)
	local Calibration = self.place:module("AntiCheat.Calibration")
	for index = 1, count do
		Calibration.NoteSession(index <= (silent or 0))
	end
end

--- The containers of the scripts that somebody has, by name of the script.
function Clients:containers(player)
	local list = {}
	for name in Clients.Slots do
		list[name] = self:find(player, name)
	end
	return list
end

--- Lets time pass, in which everyone walks a little every second. With game.step set, a frame takes that long, for tests
--- in which nothing depends on it but the time they take.
function Clients:run(seconds, options)
	local isStill = options and options.still
	for second = 1, seconds do
		for _, player in self.players do
			local root = player.Parent
				and player.Character
				and player.Character:FindFirstChild("HumanoidRootPart")
			if root and not isStill then
				local step = if second % 2 == 0 then 6 else -6
				self.world:moveCharacter(player, root.Position + Vector3.new(step, 0, 0))
			end
		end
		for _ = 1, 2 do
			self:enforce()
			self.world:run(0.5, self.step)
		end
	end
end

--- How many incidents of a check there were.
function Clients:count(check, player)
	return self.place:count(check, player)
end

--- Fails unless nothing at all was found about somebody, or anybody.
function Clients:assertClean(player)
	for _, incident in self.place.incidents do
		if not player or incident.Player == player then
			error(
				`{incident.Player.Name} was blamed for {incident.Check} ({table.concat(incident.Numbers, ", ")})`,
				2
			)
		end
	end
	for _, notice in self.notices do
		assert(player and notice.Player ~= player, `staff were told that {notice.Player.Name} {notice.Text}`)
	end
	self.world:assertNoErrors()
end

return Clients
