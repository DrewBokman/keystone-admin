--!strict
--!native
--[[
	How samples of a player lie in a buffer: where they were, which way they faced, how fast they went and what they did.
	Server/AntiCheat/Replay writes them and Client/Effects/Replay reads them. One takes SIZE bytes, so 25 seconds
	of somebody are about 10 kilobytes.
]]

export type Sample = {
	--- Milliseconds since the start of what the sample is in.
	Time: number,
	X: number,
	Y: number,
	Z: number,
	--- Of the root part, in radians, as CFrame:ToOrientation gives them.
	Pitch: number,
	Yaw: number,
	Roll: number,
	Velocity: Vector3,
	--- An index into States.
	State: number,
	Flags: number,
	--- Milliseconds.
	Ping: number,
	--- An index into the seats of the track, or 0.
	Seat: number,
}

--- Sizes of a body, and studs from the middle of its root part to the soles.
export type Body = { Head: Vector3, Torso: Vector3, Arm: Vector3, Leg: Vector3, Hip: number }

--- What somebody sat in: its name and its box, from the middle of the character.
export type Seat = { Name: string, Size: Vector3, Offset: CFrame }

export type Person = {
	UserId: number,
	Name: string,
	DisplayName: string,
	Body: Body,
	Samples: buffer,
	Count: number,
	--- By the number in the samples, as text.
	Seats: { [string]: Seat },
}

--- "check" for something that counted against them, "unsure" for something that didn't, "back" for where the
--- anti-cheat put them and "moved" for where a command did.
export type MarkKind = "check" | "unsure" | "back" | "moved"

export type Mark = {
	--- Seconds since the start.
	At: number,
	Kind: MarkKind,
	Text: string,
	Position: Vector3?,
}

--- All of a replay, as the effect gets it.
export type Replay = {
	Id: number,
	--- Unix time of the moment that it is about, and seconds from the start to it.
	At: number,
	Moment: number,
	--- Seconds.
	Length: number,
	Main: Person,
	Others: { Person },
	Marks: { Mark },
	--- For one that was recorded in another server: whether that is the same place, so that the map here fits, the name of
	--- the place if not, whether its version is "older" or "newer" than this one, and whether going there can work.
	Elsewhere: {
		IsSamePlace: boolean,
		Place: string?,
		Version: ("older" | "newer")?,
		CanJoin: boolean,
	}?,
}

local Format = {}

--- Bytes of a sample.
Format.SIZE = 34

--- What humanoids do, as far as it looks different.
Format.States = { "Ground", "Jump", "Fall", "Climb", "Swim", "Sit", "Limp" }

--- They had a living character.
Format.ALIVE = 1
--- Something came from their device since the sample before: they are not exactly where they were.
Format.IS_NEW = 2
--- It is the first sample of a character.
Format.FIRST = 4
--- Keystone's ;invisible was on.
Format.HIDDEN = 8

--- Turns angles and speeds into 16 bits.
local ANGLE, SPEED = 10000, 20
local MOST = 32767

local STATES: { [Enum.HumanoidStateType]: number } = {
	[Enum.HumanoidStateType.Jumping] = 2,
	[Enum.HumanoidStateType.Freefall] = 3,
	[Enum.HumanoidStateType.Flying] = 3,
	[Enum.HumanoidStateType.Climbing] = 4,
	[Enum.HumanoidStateType.Swimming] = 5,
	[Enum.HumanoidStateType.Seated] = 6,
	[Enum.HumanoidStateType.FallingDown] = 7,
	[Enum.HumanoidStateType.Ragdoll] = 7,
	[Enum.HumanoidStateType.Physics] = 7,
	[Enum.HumanoidStateType.Dead] = 7,
}

--- The index of what a humanoid does.
function Format.ReadState(state: Enum.HumanoidStateType): number
	return STATES[state] or 1
end

local function short(value: number): number
	-- NaN is neither above nor below anything.
	return if value ~= value then 0 else math.clamp(math.round(value), -MOST, MOST)
end

--- Writes a sample as the one with an index from 0.
function Format.Write(
	into: buffer,
	index: number,
	time: number,
	position: Vector3,
	pitch: number,
	yaw: number,
	roll: number,
	velocity: Vector3,
	state: number,
	flags: number,
	ping: number,
	seat: number
)
	local at = index * Format.SIZE
	buffer.writeu32(into, at, time)
	buffer.writef32(into, at + 4, position.X)
	buffer.writef32(into, at + 8, position.Y)
	buffer.writef32(into, at + 12, position.Z)
	buffer.writei16(into, at + 16, short(pitch * ANGLE))
	buffer.writei16(into, at + 18, short(yaw * ANGLE))
	buffer.writei16(into, at + 20, short(roll * ANGLE))
	buffer.writei16(into, at + 22, short(velocity.X * SPEED))
	buffer.writei16(into, at + 24, short(velocity.Y * SPEED))
	buffer.writei16(into, at + 26, short(velocity.Z * SPEED))
	buffer.writeu8(into, at + 28, state)
	buffer.writeu8(into, at + 29, flags)
	buffer.writeu16(into, at + 30, math.clamp(math.round(ping), 0, 65535))
	buffer.writeu16(into, at + 32, seat)
end

--- Reads the sample with an index from 0.
function Format.Read(from: buffer, index: number): Sample
	local at = index * Format.SIZE
	return {
		Time = buffer.readu32(from, at),
		X = buffer.readf32(from, at + 4),
		Y = buffer.readf32(from, at + 8),
		Z = buffer.readf32(from, at + 12),
		Pitch = buffer.readi16(from, at + 16) / ANGLE,
		Yaw = buffer.readi16(from, at + 18) / ANGLE,
		Roll = buffer.readi16(from, at + 20) / ANGLE,
		Velocity = Vector3.new(
			buffer.readi16(from, at + 22) / SPEED,
			buffer.readi16(from, at + 24) / SPEED,
			buffer.readi16(from, at + 26) / SPEED
		),
		State = buffer.readu8(from, at + 28),
		Flags = buffer.readu8(from, at + 29),
		Ping = buffer.readu16(from, at + 30),
		Seat = buffer.readu16(from, at + 32),
	}
end

--- Moves a sample that is written already.
function Format.Move(samples: buffer, index: number, by: Vector3)
	local at = index * Format.SIZE + 4
	buffer.writef32(samples, at, buffer.readf32(samples, at) + by.X)
	buffer.writef32(samples, at + 4, buffer.readf32(samples, at + 4) + by.Y)
	buffer.writef32(samples, at + 8, buffer.readf32(samples, at + 8) + by.Z)
end

return Format
