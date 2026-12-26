--!strict
--!native
--!optimize 2
--[[
	How bots travel from the server to devices: their bytes, for Services/Bots and Client/Effects/Horde. Knows nothing about
	instances.

	A packet has a head of 4 bytes and then chunks. A chunk has the bots of one tile, a square of 32 studs, and is the same
	for everybody it is sent to, so the server writes it once.

		packet  u8 kind, u8 epoch, u16 tick
		chunk   i16 tile x, i16 tile z, i16 base in whole studs, u8 ticks until the next one, u8 number of bots
		bot     u16 id, u8 x, u8 z, u8 upper halves of both, i16 height, u8 facing, i8 yaw or lean, u8 pose and pitch, u8 look

	The root of a body is Wire.RootOver above the height that is sent, in every pose. So that height is the one of its feet while it
	stands, and of its back while it lies. A tick is a tenth of a second and starts over after 65535, see Wire.IsNewer.
]]

--- What is known of a bot on both sides. Yaw and Pitch are where it looks, in radians from where it faces. One that is
--- thrown or lies has how far it leans in Yaw instead.
export type Shown = {
	Id: number,
	X: number,
	Y: number,
	Z: number,
	Facing: number,
	Yaw: number,
	Pitch: number,
	Pose: number,
	Look: number,
}

--- What bots of one kind look like, sent once. Never has a UserId in it.
export type Look = {
	--- 1 to 255.
	Index: number,
	--- Name of its model in the folder Bodies. The model can arrive after this.
	Body: string,
	IsR15: boolean,
	Scale: number,
	--- Studs from its root to the ground while it stands.
	Foot: number,
	Tag: string,
	--- Animation ids by what they are for, such as idle, walk and run.
	Set: { [string]: { string } },
	--- How they move if not like people: "undead" or "soldier". Devices have that in Client/Effects/Horde/Gaits, and use none of the
	--- animations.
	Gait: string?,
}

--- What the effect Horde starts with.
export type Params = {
	Epoch: number,
	--- Name of the folder with the models, in the folder that everybody gets.
	Bodies: string,
	Looks: { Look },
}

local Wire = {
	KIND = 1,
	--- Studs of a side of a tile, and ticks in a second.
	TILE = 32,
	RATE = 10,
	--- Studs around somebody within which they get all bots.
	REACH = 500,
	--- The most bytes of a packet. Roblox drops more than 1000, and some of those are its own.
	MOST = 900,
	HEAD = 4,
	CHUNK = 8,
	BOT = 11,
	--- The most bots of a chunk. A tile with more has several.
	CROWD = 80,
	MOST_YAW = 1.65,
	MOST_PITCH = 0.41,
	--- Studs from the root to the ground while a body lies on it.
	LYING = 0.6,
	Pose = table.freeze({
		Stands = 0,
		Walks = 1,
		Jumps = 2,
		Falls = 3,
		Climbs = 4,
		Sits = 5,
		Thrown = 6,
		Lies = 7,
		wave = 8,
		point = 9,
		cheer = 10,
		laugh = 11,
		dance = 12,
		dance2 = 13,
		dance3 = 14,
		Broken = 15,
	}),
}

local PI2 = 2 * math.pi
local THROWN, LIES = Wire.Pose.Thrown, Wire.Pose.Lies

--- Studs from the height that is sent for a body to its root, by how far it leans back. Foot is what that is while it stands.
function Wire.RootOver(foot: number, scale: number, lean: number): number
	local lying = Wire.LYING * scale
	return lying + (foot - lying) * math.abs(math.cos(lean))
end

--- Whether a tick comes after another one.
function Wire.IsNewer(tick: number, than: number): boolean
	local ahead = (tick - than) % 65536
	return ahead > 0 and ahead < 32768
end

--- Writes some bots of one tile, from one place of a list to another, at most CROWD. Every is how many ticks pass until the
--- next chunk of that tile.
function Wire.Chunk(
	tileX: number,
	tileZ: number,
	every: number,
	list: { Shown },
	first: number,
	last: number
): buffer
	local out = buffer.create(Wire.CHUNK + (last - first + 1) * Wire.BOT)
	local originX, originZ = tileX * Wire.TILE, tileZ * Wire.TILE
	local base = math.clamp(math.floor(list[first].Y), -32768, 32767)
	buffer.writei16(out, 0, tileX)
	buffer.writei16(out, 2, tileZ)
	buffer.writei16(out, 4, base)
	buffer.writeu8(out, 6, every)
	buffer.writeu8(out, 7, last - first + 1)
	local at = Wire.CHUNK
	for index = first, last do
		local bot = list[index]
		-- It may have gone a little beyond the tile since it was put there.
		local x = math.clamp((bot.X - originX) * 128, 0, 4095) // 1
		local z = math.clamp((bot.Z - originZ) * 128, 0, 4095) // 1
		local pose = bot.Pose
		local isLeaning = pose == THROWN or pose == LIES
		buffer.writeu16(out, at, bot.Id)
		buffer.writeu8(out, at + 2, x % 256)
		buffer.writeu8(out, at + 3, z % 256)
		buffer.writeu8(out, at + 4, x // 256 + z // 256 * 16)
		buffer.writei16(out, at + 5, math.clamp((bot.Y - base) * 16 + 0.5, -32768, 32767) // 1)
		buffer.writeu8(out, at + 7, (bot.Facing / PI2 * 256 + 0.5) // 1 % 256)
		if isLeaning then
			buffer.writeu8(out, at + 8, (bot.Yaw / PI2 * 256 + 0.5) // 1 % 256)
		else
			local yaw = math.clamp(bot.Yaw / Wire.MOST_YAW, -1, 1)
			buffer.writeu8(out, at + 8, (yaw * 127 + 0.5) // 1 % 256)
		end
		local pitch = if isLeaning then 0 else math.clamp(bot.Pitch / Wire.MOST_PITCH, -1, 1)
		buffer.writeu8(out, at + 9, pose + ((pitch * 7 + 7.5) // 1) * 16)
		buffer.writeu8(out, at + 10, bot.Look)
		at += Wire.BOT
	end
	return out
end

--- Puts chunks into as few packets as there are, in their order. A chunk goes on in the next packet when one is full.
function Wire.Pack(epoch: number, tick: number, chunks: { buffer }): { buffer }
	local packets: { buffer } = {}
	local scratch, at = buffer.create(Wire.MOST), Wire.HEAD
	local function finish()
		if at > Wire.HEAD then
			local packet = buffer.create(at)
			buffer.copy(packet, 0, scratch, 0, at)
			buffer.writeu8(packet, 0, Wire.KIND)
			buffer.writeu8(packet, 1, epoch)
			buffer.writeu16(packet, 2, tick % 65536)
			table.insert(packets, packet)
			at = Wire.HEAD
		end
	end
	for _, chunk in chunks do
		local from, length = Wire.CHUNK, buffer.len(chunk)
		while from < length do
			local room = (Wire.MOST - at - Wire.CHUNK) // Wire.BOT
			if room < 1 then
				finish()
				room = (Wire.MOST - at - Wire.CHUNK) // Wire.BOT
			end
			local count = math.min(room, (length - from) // Wire.BOT)
			buffer.copy(scratch, at, chunk, 0, Wire.CHUNK)
			buffer.writeu8(scratch, at + 7, count)
			buffer.copy(scratch, at + Wire.CHUNK, chunk, from, count * Wire.BOT)
			at += Wire.CHUNK + count * Wire.BOT
			from += count * Wire.BOT
		end
	end
	finish()
	return packets
end

--- Reads the head of a packet: its epoch and its tick, or nil when it isn't one.
function Wire.Head(packet: buffer): (number?, number)
	if buffer.len(packet) < Wire.HEAD or buffer.readu8(packet, 0) ~= Wire.KIND then
		return nil, 0
	end
	return buffer.readu8(packet, 1), buffer.readu16(packet, 2)
end

--- Reads every bot of a packet. The table that visit gets is used again for the next one.
function Wire.Read(packet: buffer, visit: (bot: Shown, every: number) -> ())
	local length = buffer.len(packet)
	local bot: Shown = { Id = 0, X = 0, Y = 0, Z = 0, Facing = 0, Yaw = 0, Pitch = 0, Pose = 0, Look = 0 }
	local at = Wire.HEAD
	while at + Wire.CHUNK <= length do
		local originX = buffer.readi16(packet, at) * Wire.TILE
		local originZ = buffer.readi16(packet, at + 2) * Wire.TILE
		local base = buffer.readi16(packet, at + 4)
		local every, count = buffer.readu8(packet, at + 6), buffer.readu8(packet, at + 7)
		at += Wire.CHUNK
		if at + count * Wire.BOT > length then
			return
		end
		for _ = 1, count do
			local halves, last = buffer.readu8(packet, at + 4), buffer.readu8(packet, at + 9)
			local pose = last % 16
			bot.Id = buffer.readu16(packet, at)
			bot.X = originX + (buffer.readu8(packet, at + 2) + halves % 16 * 256 + 0.5) / 128
			bot.Z = originZ + (buffer.readu8(packet, at + 3) + halves // 16 * 256 + 0.5) / 128
			bot.Y = base + buffer.readi16(packet, at + 5) / 16
			bot.Facing = buffer.readu8(packet, at + 7) / 256 * PI2
			if pose == THROWN or pose == LIES then
				bot.Yaw = buffer.readi8(packet, at + 8) / 256 * PI2
			else
				bot.Yaw = buffer.readi8(packet, at + 8) / 127 * Wire.MOST_YAW
			end
			bot.Pitch = (last // 16 - 7) / 7 * Wire.MOST_PITCH
			bot.Pose = pose
			bot.Look = buffer.readu8(packet, at + 10)
			visit(bot, every)
			at += Wire.BOT
		end
	end
end

return Wire
