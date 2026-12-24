--!nocheck
--[[
	Devices that somebody else controls, for specs of what they can get away with. The attacker has read the source.

		local Emulator = require("./Fixtures/anticheat/Emulator")

		local eve = game:join("Eve", { boot = false })       -- a device that runs none of Keystone
		local device = Emulator.new(game, eve, function(self, beat)
			self:answer(beat, Emulator.honest(self))         -- or whatever the attacker thinks of
		end)
		Emulator.run(game, 300, { device })

	It speaks the protocol of the scripts with the keys that the server sends, so there is nothing that it can't fake.
	There is no Roblox here.
]]

local Emulator = {}
Emulator.__index = Emulator

Emulator.CHALLENGE, Emulator.ANSWER, Emulator.SECRET, Emulator.AGAIN, Emulator.READY, Emulator.PANIC =
	1, 2, 3, 5, 6, 7
Emulator.UNKNOWN = 0xFFFFFFFF
Emulator.SCRIPTS = { "Link", "Body", "Engine", "Face" }

function Emulator.status(game, player)
	return game.Beat.GetState(player).Status
end

function Emulator.describe(game, player)
	local state = game.Beat.GetState(player)
	return `{state.Status} [{table.concat(state.Slots, " | ")}]`
end

--- "Blocked 2, Silence 1" for one player.
function Emulator.incidents(game, player)
	local counts, list = {}, {}
	for _, incident in game.place.incidents do
		if incident.Player == player then
			counts[incident.Check] = (counts[incident.Check] or 0) + 1
		end
	end
	-- Movement in here is too crude to say anything.
	counts.Hover, counts.Speed, counts.Rise = nil, nil, nil
	for check, count in counts do
		table.insert(list, `{check} {count}`)
	end
	table.sort(list)
	return if #list > 0 then table.concat(list, ", ") else "nothing"
end

function Emulator.notices(game, player)
	local list = {}
	for _, notice in game.notices do
		if notice.Player == player then
			table.insert(list, notice.Text)
		end
	end
	return list
end

--- Whether anything about their device was found or told to staff. Movement in here is too crude to count.
function Emulator.isNoticed(game, player)
	local Checks = game.place:module("AntiCheat.Checks")
	for _, incident in game.place.incidents do
		local family = Checks.All[incident.Check].Family
		if
			incident.Player == player and (family == "Client" or family == "Liveness" or family == "Console")
		then
			return true
		end
	end
	for _, text in Emulator.notices(game, player) do
		if string.find(text, "device", 1, true) then
			return true
		end
	end
	return false
end

--- A device without any of Keystone's scripts that speaks their protocol. policy(emulator, ask) returns the entries to
--- send, or nil for silence. ask: { Beat, Position, Order, Deliverer, Nonce, Questions, Slot, Copy }.
function Emulator.new(game, player, policy)
	return setmetatable({
		game = game,
		player = player,
		policy = policy,
		at = 0,
		copies = {},
		-- Challenges by beat, then slot.
		beats = {},
		sent = 0,
	}, Emulator)
end

local function parse(message)
	local count = buffer.readu8(message, 6)
	local order, questions = {}, {}
	for index = 1, count do
		order[index] = buffer.readu8(message, 7 + index)
	end
	for index = 1, buffer.readu8(message, 16 + count) do
		local at = 12 + count + 5 * index
		questions[index] = { Check = buffer.readu8(message, at), Parameter = buffer.readu32(message, at + 1) }
	end
	local position = buffer.readu8(message, 5)
	return {
		Beat = buffer.readu32(message, 1),
		Position = position,
		Order = order,
		Slot = order[position],
		Deliverer = buffer.readu8(message, 7),
		Nonce = { buffer.readu32(message, 8 + count), buffer.readu32(message, 12 + count) },
		Questions = questions,
	}
end

function Emulator.ready(slot)
	local message = buffer.create(4)
	buffer.writeu8(message, 0, Emulator.READY)
	buffer.writeu8(message, 1, 1)
	buffer.writeu8(message, 2, slot)
	return message
end

function Emulator.encode(beat, entries)
	local size = 6
	for _, entry in entries do
		size += 8 + 4 * #entry.Results
	end
	local message = buffer.create(size)
	buffer.writeu8(message, 0, Emulator.ANSWER)
	buffer.writeu8(message, 1, 1)
	buffer.writeu32(message, 2, beat)
	local offset = 6
	for _, entry in entries do
		buffer.writeu8(message, offset, entry.Slot)
		buffer.writeu8(message, offset + 1, entry.Flags)
		buffer.writeu8(message, offset + 2, entry.Previous)
		buffer.writeu8(message, offset + 3, #entry.Results)
		for index, result in entry.Results do
			buffer.writeu32(message, offset + 4 * index, result)
		end
		buffer.writeu32(message, offset + 4 + 4 * #entry.Results, entry.Tag)
		offset += 8 + 4 * #entry.Results
	end
	return message
end

--- Entries for all slots of a beat with the right tags, with results(slot, question, copy) as the answers.
function Emulator.entries(game, asks, results)
	local Hash = game.place:module("AntiCheat.Beat.Hash")
	local first = asks[next(asks)]
	local list, last = {}, nil
	for position, slot in first.Order do
		local ask = asks[slot]
		if not ask or not ask.Copy.Key then
			last = nil
			continue
		end
		local entry = {
			Slot = slot,
			Flags = if last then 1 else 0,
			Previous = if last then last.Slot else 255,
			Results = {},
			Tag = 0,
		}
		for index, question in ask.Questions do
			entry.Results[index] = results(slot, question, ask.Copy)
		end
		entry.Results = if results(slot, nil, ask.Copy) == "none" then {} else entry.Results
		entry.Tag =
			Hash.GetTag(ask.Copy.Key, first.Beat, ask.Nonce, position, if last then last.Tag else 0, entry)
		table.insert(list, entry)
		last = entry
	end
	return list
end

function Emulator:send(copy, message)
	if copy.Channel.Parent then
		copy.Sent += 1
		self.sent += 1
		self.game.world:fireRemote(self.player, copy.Channel, message)
	end
end

--- Any copy that is there now.
function Emulator:any()
	for _, copy in self.copies do
		if copy.Gui.Parent and copy.Channel.Parent and copy.Key then
			return copy
		end
	end
	return nil
end

--- Looks for new containers and at what came since the last time.
function Emulator:step()
	local gui = self.player:FindFirstChildOfClass("PlayerGui")
	for _, container in if gui then gui:GetChildren() else {} do
		local channel = container:FindFirstChildOfClass("RemoteEvent")
		if
			channel
			and container:FindFirstChildOfClass("UnreliableRemoteEvent")
			and not self.copies[container.Name]
		then
			local copy = { Gui = container, Channel = channel, Sent = 0, Received = 0 }
			self.copies[container.Name] = copy
			if not self.isMute then
				self:send(copy, Emulator.ready(1))
			end
		end
	end
	local traffic = self.game.world.traffic
	while self.at < #traffic do
		self.at += 1
		local entry = traffic[self.at]
		local message = entry.arguments[1]
		if entry.player ~= self.player.Name or entry.direction ~= "client" or typeof(message) ~= "buffer" then
			continue
		end
		local copy
		for name, other in self.copies do
			if string.find(entry.remote, `.{name}.`, 1, true) then
				copy = other
			end
		end
		if not copy then
			continue
		end
		local isReliable = string.find(entry.remote, `.{copy.Channel.Name}$`) ~= nil
		copy.Received += if isReliable then 1 else 0
		local kind = buffer.readu8(message, 0)
		if kind == Emulator.SECRET then
			copy.Key = { buffer.readu32(message, 1), buffer.readu32(message, 5) }
		elseif kind == Emulator.CHALLENGE and isReliable then
			local ask = parse(message)
			ask.Copy = copy
			self.beats[ask.Beat] = self.beats[ask.Beat] or {}
			self.beats[ask.Beat][ask.Slot] = ask
			self.newest = ask.Beat
		end
	end
	if self.newest and self.newest ~= self.done then
		self.done = self.newest
		self.policy(self, self.newest, self.beats[self.newest])
	end
end

--- Answers a beat in full, with the right tags.
function Emulator:answer(beat, results)
	local asks = self.beats[beat]
	local copy = asks[next(asks)].Copy
	self:send(copy, Emulator.encode(beat, Emulator.entries(self.game, asks, results)))
end

--- Lets time pass with everyone walking, and does what the emulators do. each is called with every second.
function Emulator.run(game, seconds, emulators, each)
	for second = 1, seconds do
		game:run(1)
		for _, emulator in emulators do
			if emulator.player.Parent then
				emulator:step()
			end
		end
		if each then
			each(second)
		end
	end
end

--- What a device that is fine would answer, as far as the attacker can know it: everything but the position.
function Emulator.honest(emulator)
	return function(_, question, copy)
		if not question then
			return nil
		end
		local check = question.Check
		if check == 3 then
			return copy.Sent
		elseif check == 4 then
			return copy.Received
		elseif check == 5 then
			return bit32.byteswap(question.Parameter)
		elseif check == 10 then
			return copy.Gui:GetAttribute("Value") or Emulator.UNKNOWN
		elseif check == 6 then
			return question.Parameter
		elseif check == 9 or check == 11 or check == 12 or check == 13 then
			return Emulator.UNKNOWN
		end
		return 0
	end
end

return Emulator
