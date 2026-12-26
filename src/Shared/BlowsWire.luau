--!strict
--!native
--[[
	How news of blows and of a battle travel to devices, on the same stream as HordeWire: their bytes, for Services/Blows, Services/Army
	and the effects Blows and Battle. Knows nothing about instances.

		blows   u8 kind, u16 tick, then for each: u16 id of the bot in HordeWire, u8 health and whether it was critical, u8 damage
		counts  u8 kind, u8 battle, u16 how many of the first army are standing, u16 of the second one

	Health is in percent. Damage 0 only says how much health somebody has, for whoever missed the blow or came later. All of it is said
	again before long, so nothing has to be sent twice because a packet might get lost.
]]

--- One bot that was hit, or whose health is told again.
export type Blow = {
	Id: number,
	--- From 0 to 100.
	Health: number,
	--- What the blow took, up to 255. 0 for none.
	Damage: number,
	IsCritical: boolean,
}

--- In which color the bar of a bot is, by the number of its look in HordeWire. Without one it is the usual color of a theme.
export type Paint = { Look: number, Color: Color3? }

--- What the effect Blows starts with, and gets again whenever it changes.
export type Params = { Paints: { Paint } }

--- One army, as the banner shows it.
export type Side = {
	Name: string,
	Color: Color3,
	--- How many there were, and how many are standing.
	Count: number,
	Up: number,
}

--- A battle, as the effect Battle gets it.
export type Battle = {
	Id: number,
	--- Where it is, and how many studs around that people are told about it.
	Middle: Vector3,
	Reach: number,
	Sides: { Side },
	--- Whether it is over, and who has won then: 1, 2 or nobody.
	IsOver: boolean,
	Winner: number?,
}

local Wire = {
	--- What the first byte of each says. HordeWire has 1.
	BLOWS = 2,
	COUNTS = 3,
	--- Bytes before the first blow, and of each.
	HEAD = 3,
	BLOW = 4,
}

--- Writes some blows, from the first one of a list to another one.
function Wire.Blows(tick: number, list: { Blow }, count: number): buffer
	local packet = buffer.create(Wire.HEAD + count * Wire.BLOW)
	buffer.writeu8(packet, 0, Wire.BLOWS)
	buffer.writeu16(packet, 1, tick % 65536)
	local at = Wire.HEAD
	for index = 1, count do
		local blow = list[index]
		-- Somebody who is alive never has nothing.
		local health = math.clamp(math.ceil(blow.Health), 0, 100)
		buffer.writeu16(packet, at, blow.Id)
		buffer.writeu8(packet, at + 2, health + if blow.IsCritical then 128 else 0)
		buffer.writeu8(
			packet,
			at + 3,
			if blow.Damage > 0 then math.clamp(math.round(blow.Damage), 1, 255) else 0
		)
		at += Wire.BLOW
	end
	return packet
end

--- Reads the tick of such a packet, or nil when it is something else.
function Wire.TickOf(packet: buffer): number?
	if buffer.len(packet) < Wire.HEAD or buffer.readu8(packet, 0) ~= Wire.BLOWS then
		return nil
	end
	return buffer.readu16(packet, 1)
end

--- Reads every blow of it. The table that visit gets is used again for the next one.
function Wire.Read(packet: buffer, visit: (blow: Blow) -> ())
	local blow: Blow = { Id = 0, Health = 0, Damage = 0, IsCritical = false }
	for at = Wire.HEAD, buffer.len(packet) - Wire.BLOW, Wire.BLOW do
		local health = buffer.readu8(packet, at + 2)
		blow.Id = buffer.readu16(packet, at)
		blow.Health, blow.IsCritical = health % 128, health >= 128
		blow.Damage = buffer.readu8(packet, at + 3)
		visit(blow)
	end
end

--- Writes how many of both armies are standing.
function Wire.Counts(battle: number, first: number, second: number): buffer
	local packet = buffer.create(6)
	buffer.writeu8(packet, 0, Wire.COUNTS)
	buffer.writeu8(packet, 1, battle)
	buffer.writeu16(packet, 2, first)
	buffer.writeu16(packet, 4, second)
	return packet
end

--- Reads that: which battle it is about and both numbers, or nil when it is something else.
function Wire.ReadCounts(packet: buffer): (number?, number, number)
	if buffer.len(packet) ~= 6 or buffer.readu8(packet, 0) ~= Wire.COUNTS then
		return nil, 0, 0
	end
	return buffer.readu8(packet, 1), buffer.readu16(packet, 2), buffer.readu16(packet, 4)
end

return Wire
