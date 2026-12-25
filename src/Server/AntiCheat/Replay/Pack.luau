--!strict
--!native
--[[
	Makes a replay small enough for the memory that servers share, and reads it again.

		local text = Pack.Write(replay)      yields between people, so that no frame has to do all of it
		local replay = Pack.Read(text)       nil when it is damaged, or isn't one

	Every number of a sample is written as the difference to what the samples before make likely, in as few bytes as it
	needs, and all numbers of one kind together. Then Roblox compresses the rest. Places are rounded to 1/128 of a stud, so
	they are off by 1/256 at most, and angles by 1/2000 of a radian. Everything else is exact: times, speeds, what
	arrived and what didn't, the ping. So a pause or a leap in a replay from another server is the same as in the original.

	What is read comes from outside, like a message: lengths, counts and ranges are checked, and nothing that fails gets
	any further. A number can't be NaN, since they are all whole numbers in there.
]]

local EncodingService = game:GetService("EncodingService")
local HttpService = game:GetService("HttpService")

local Keystone = script.Parent.Parent.Parent.Parent
local Format = require(Keystone.Shared.ReplayFormat)

--- What the header says that this is.
local VERSION = 1
--- Steps in a stud and in a radian. The format has 10000 for angles.
local STUD, ANGLE = 128, 10
--- Studs from the middle of the world that a place can have. Further out nothing is drawn right anyway.
local FAR = 1e9
--- Most that is taken: bytes after unpacking and of the header, samples of one person, people, marks, seats of one.
local MAX_BYTES, MAX_HEADER = 160000, 30000
local MAX_SAMPLES = 400
local MAX_PEOPLE = 9
local MAX_MARKS = 60
local MAX_SEATS = 24
--- Seconds of a whole replay, and characters of a text on it.
local MAX_LENGTH = 60
local MAX_TEXT = 200
--- Stands for a role that wasn't known yet, which is higher than all others.
local UNKNOWN_LEVEL = 1e9
--- Bytes that a number can take, and how hard to compress.
local MOST_BYTES = 9
local LEVEL = 3

local MARKS: { [string]: boolean } = { check = true, unsure = true, back = true, moved = true }

export type Person = {
	UserId: number,
	Name: string,
	DisplayName: string,
	Level: number,
	WasHidden: boolean,
	Body: Format.Body,
	Samples: buffer,
	Count: number,
	Seats: { [string]: Format.Seat },
}

export type Replay = {
	--- Unix time and seconds from the start of the moment that it is about, and seconds of all of it.
	At: number,
	Moment: number,
	Length: number,
	Main: Person,
	--- The nearest first, since the last ones are left out when it gets too large.
	Others: { Person },
	Marks: { Format.Mark },
}

local Pack = {}

------------------------------------------------------------------------------------------- numbers

--- How a column of numbers goes on: "same" writes each less the one before, "even" less what it would be if it went on as
--- it did, which is what places do while somebody walks.
type Way = "same" | "even"
type Column = {
	Way: Way,
	Read: (from: buffer, at: number) -> number,
	Write: (into: buffer, at: number, value: number) -> (),
	Least: number,
	Most: number,
}

local function place(offset: number): Column
	return {
		Way = "even",
		Read = function(from, at)
			return math.round(math.clamp(buffer.readf32(from, at + offset), -FAR, FAR) * STUD)
		end,
		Write = function(into, at, value)
			buffer.writef32(into, at + offset, value / STUD)
		end,
		Least = -FAR * STUD,
		Most = FAR * STUD,
	}
end

local function angle(offset: number): Column
	return {
		Way = "same",
		Read = function(from, at)
			return math.round(buffer.readi16(from, at + offset) / ANGLE)
		end,
		Write = function(into, at, value)
			buffer.writei16(into, at + offset, value * ANGLE)
		end,
		Least = -3276,
		Most = 3276,
	}
end

local function whole(offset: number, way: Way, read: any, write: any, least: number, most: number): Column
	return {
		Way = way,
		Read = function(from, at)
			return read(from, at + offset)
		end,
		Write = function(into, at, value)
			write(into, at + offset, value)
		end,
		Least = least,
		Most = most,
	}
end

--- In the order of ReplayFormat.
local COLUMNS: { Column } = {
	whole(0, "even", buffer.readu32, buffer.writeu32, 0, MAX_LENGTH * 1000),
	place(4),
	place(8),
	place(12),
	angle(16),
	angle(18),
	angle(20),
	whole(22, "same", buffer.readi16, buffer.writei16, -32767, 32767),
	whole(24, "same", buffer.readi16, buffer.writei16, -32767, 32767),
	whole(26, "same", buffer.readi16, buffer.writei16, -32767, 32767),
	whole(28, "same", buffer.readu8, buffer.writeu8, 0, #Format.States),
	whole(29, "same", buffer.readu8, buffer.writeu8, 0, 15),
	whole(30, "same", buffer.readu16, buffer.writeu16, 0, 65535),
	whole(32, "same", buffer.readu16, buffer.writeu16, 0, 65535),
}

--- Writes all samples of somebody, and returns how many bytes that took.
local function writeSamples(into: buffer, start: number, samples: buffer, count: number): number
	local at = start
	for _, column in COLUMNS do
		local last, step = 0, 0
		for index = 0, count - 1 do
			local value = column.Read(samples, index * Format.SIZE)
			local rest = value - last - step
			-- Small ones take few bytes, whether they are above or below zero.
			local left = if rest >= 0 then rest * 2 else -rest * 2 - 1
			while left >= 128 do
				buffer.writeu8(into, at, left % 128 + 128)
				left //= 128
				at += 1
			end
			buffer.writeu8(into, at, left)
			at += 1
			step = if column.Way == "even" and index > 0 then value - last else 0
			last = value
		end
	end
	return at - start
end

--- Reads them again. Returns the samples and where the next ones start, or nil when something in there can't be.
local function readSamples(from: buffer, start: number, count: number): (buffer?, number)
	local samples = buffer.create(count * Format.SIZE)
	local at, size = start, buffer.len(from)
	for _, column in COLUMNS do
		local last, step = 0, 0
		for index = 0, count - 1 do
			local left, factor = 0, 1
			local length = 0
			while true do
				if at >= size or length >= MOST_BYTES then
					return nil, at
				end
				local byte = buffer.readu8(from, at)
				at += 1
				length += 1
				left += byte % 128 * factor
				if byte < 128 then
					break
				end
				factor *= 128
			end
			local value = (if left % 2 == 0 then left / 2 else -(left + 1) / 2) + last + step
			if value < column.Least or value > column.Most then
				return nil, at
			end
			column.Write(samples, index * Format.SIZE, value)
			step = if column.Way == "even" and index > 0 then value - last else 0
			last = value
		end
	end
	return samples, at
end

------------------------------------------------------------------------------------------- the rest

--- Rounded to a hundredth, which is enough for sizes.
local function short(value: number): number
	return if value ~= value then 0 else math.round(math.clamp(value, -FAR, FAR) * 100) / 100
end

local function fromVector(value: Vector3): { number }
	return { short(value.X), short(value.Y), short(value.Z) }
end

--- Cut to what Read takes. Names of seats can be as long as somebody made them.
local function cut(text: string): string
	local clean = string.gsub(text, "%c", " ")
	if not utf8.len(clean) then
		return "?"
	end
	local last = utf8.offset(clean, MAX_TEXT // 4 + 1)
	return if last and #clean > MAX_TEXT then string.sub(clean, 1, last - 1) else clean
end

local function describePerson(person: Person): { [string]: any }
	local seats = {}
	for number, seat in person.Seats do
		if #seats < MAX_SEATS then
			local pitch, yaw, roll = seat.Offset:ToOrientation()
			table.insert(seats, {
				Number = number,
				Name = cut(seat.Name),
				Size = fromVector(seat.Size),
				Offset = fromVector(seat.Offset.Position),
				Turn = { short(pitch), short(yaw), short(roll) },
			})
		end
	end
	local body = person.Body
	return {
		UserId = person.UserId,
		Name = person.Name,
		DisplayName = person.DisplayName,
		Level = math.min(person.Level, UNKNOWN_LEVEL),
		WasHidden = person.WasHidden,
		Body = {
			Head = fromVector(body.Head),
			Torso = fromVector(body.Torso),
			Arm = fromVector(body.Arm),
			Leg = fromVector(body.Leg),
			Hip = short(body.Hip),
		},
		Count = math.min(person.Count, MAX_SAMPLES),
		Seats = seats,
	}
end

--- Puts a header and packed samples together, compressed and as text, since that is what memory takes for sure. The second
--- result is false when it is more than Read takes, however small it got.
local function seal(header: any, parts: { buffer }): (string, boolean)
	local text = HttpService:JSONEncode(header)
	local size = 4 + #text
	for _, part in parts do
		size += buffer.len(part)
	end
	local all = buffer.create(size)
	buffer.writeu32(all, 0, #text)
	buffer.writestring(all, 4, text)
	local at = 4 + #text
	for _, part in parts do
		buffer.copy(all, at, part)
		at += buffer.len(part)
	end
	local small = EncodingService:CompressBuffer(all, Enum.CompressionAlgorithm.Zstd, LEVEL)
	return buffer.tostring(EncodingService:Base64Encode(small)), size <= MAX_BYTES and #text <= MAX_HEADER
end

--- Packs a replay into so many characters at most: the one whom it is about, all marks, and then of the others as many as
--- fit. Nil when even the first doesn't. The second result is how many others are on it. Yields.
function Pack.Write(replay: Replay, most: number): (string?, number)
	local people: { Person } = { replay.Main }
	table.move(replay.Others, 1, math.min(#replay.Others, MAX_PEOPLE - 1), 2, people)
	local described, parts = {}, {}
	local scratch = buffer.create(MAX_SAMPLES * #COLUMNS * MOST_BYTES)
	for index, person in people do
		if index > 1 then
			task.wait()
		end
		local header = describePerson(person)
		local length = writeSamples(scratch, 0, person.Samples, header.Count)
		local part = buffer.create(length)
		buffer.copy(part, 0, scratch, 0, length)
		table.insert(described, header)
		table.insert(parts, part)
	end
	local marks = {}
	for index = math.max(1, #replay.Marks - MAX_MARKS + 1), #replay.Marks do
		local mark = replay.Marks[index]
		table.insert(marks, {
			At = short(mark.At),
			Kind = mark.Kind,
			Text = cut(mark.Text),
			Position = if mark.Position then fromVector(mark.Position) else nil,
		})
	end
	local count = #people
	while count >= 1 do
		task.wait()
		local text, isReadable = seal({
			Version = VERSION,
			At = replay.At,
			Moment = short(replay.Moment),
			Length = short(replay.Length),
			Marks = marks,
			People = table.move(described, 1, count, 1, {}),
		}, table.move(parts, 1, count, 1, {} :: { buffer }))
		if isReadable and #text <= most then
			return text, count - 1
		end
		-- About as many less as it is too large, so that few tries are enough.
		count = if count == 1
			then 0
			else math.clamp(math.floor(count * math.min(1, most / #text)), 1, count - 1)
	end
	return nil, 0
end

------------------------------------------------------------------------------------------ reading

local function readNumber(value: any, least: number, most: number): number?
	return if type(value) == "number" and value >= least and value <= most then value else nil
end

local function readText(value: any, longest: number): string?
	return if type(value) == "string"
			and #value <= longest
			and utf8.len(value)
			and not string.find(value, "%c")
		then value
		else nil
end

local function readVector(value: any, most: number): Vector3?
	if type(value) ~= "table" then
		return nil
	end
	local x, y, z =
		readNumber(value[1], -most, most),
		readNumber(value[2], -most, most),
		readNumber(value[3], -most, most)
	return if x and y and z then Vector3.new(x, y, z) else nil
end

local function readBody(value: any): Format.Body?
	if type(value) ~= "table" then
		return nil
	end
	local head, torso = readVector(value.Head, 200), readVector(value.Torso, 200)
	local arm, leg, hip =
		readVector(value.Arm, 200), readVector(value.Leg, 200), readNumber(value.Hip, 0.1, 200)
	return if head
			and torso
			and arm
			and leg
			and hip
		then { Head = head, Torso = torso, Arm = arm, Leg = leg, Hip = hip }
		else nil
end

local function readPerson(value: any): Person?
	if type(value) ~= "table" then
		return nil
	end
	local userId, level = readNumber(value.UserId, 1, 2 ^ 53), readNumber(value.Level, 0, UNKNOWN_LEVEL)
	local name, displayName = readText(value.Name, 80), readText(value.DisplayName, 80)
	local body, count = readBody(value.Body), readNumber(value.Count, 1, MAX_SAMPLES)
	if not (userId and level and name and displayName and body and count) or count % 1 ~= 0 then
		return nil
	end
	local seats: { [string]: Format.Seat } = {}
	local amount = 0
	for _, raw in if type(value.Seats) == "table" then value.Seats else {} do
		if type(raw) ~= "table" or amount >= MAX_SEATS then
			continue
		end
		local number, seatName = readText(raw.Number, 5), readText(raw.Name, MAX_TEXT)
		local size, offset = readVector(raw.Size, 1000), readVector(raw.Offset, 1000)
		local turn = readVector(raw.Turn, 10)
		if number and seatName and size and offset and turn then
			amount += 1
			seats[number] = {
				Name = seatName,
				Size = size,
				Offset = CFrame.new(offset) * CFrame.fromOrientation(turn.X, turn.Y, turn.Z),
			}
		end
	end
	return {
		UserId = userId,
		Name = name,
		DisplayName = displayName,
		Level = if level == UNKNOWN_LEVEL then math.huge else level,
		-- When in doubt somebody was invisible.
		WasHidden = value.WasHidden ~= false,
		Body = body,
		Samples = buffer.create(0),
		Count = count,
		Seats = seats,
	}
end

--- Undoes what seal did. Nil when that isn't possible.
local function open(text: string): (any, buffer?, number)
	local all: buffer? = nil
	local ok = pcall(function()
		local small = EncodingService:Base64Decode(buffer.fromstring(text))
		local size = EncodingService:GetDecompressedBufferSize(small, Enum.CompressionAlgorithm.Zstd)
		-- Asked first: a few bytes can be made to unpack to a lot of memory.
		if size and size <= MAX_BYTES then
			all = EncodingService:DecompressBuffer(small, Enum.CompressionAlgorithm.Zstd)
		end
	end)
	if not ok or not all or buffer.len(all) < 4 then
		return nil, nil, 0
	end
	local length = buffer.readu32(all, 0)
	if length > MAX_HEADER or length > buffer.len(all) - 4 then
		return nil, nil, 0
	end
	local read, header = pcall(HttpService.JSONDecode, HttpService, buffer.readstring(all, 4, length))
	return if read and type(header) == "table" then header else nil, all, 4 + length
end

--- Reads a packed replay. Nil when anything about it isn't as it should be. Yields between people.
function Pack.Read(text: string): Replay?
	local header, all, at = open(text)
	if not header or not all or header.Version ~= VERSION or type(header.People) ~= "table" then
		return nil
	end
	local moment, length = readNumber(header.Moment, 0, MAX_LENGTH), readNumber(header.Length, 0, MAX_LENGTH)
	local time = readNumber(header.At, 0, 2 ^ 53)
	if not moment or not length or not time then
		return nil
	end
	local people: { Person } = {}
	for index, raw in header.People do
		if type(index) ~= "number" or index > MAX_PEOPLE then
			return nil
		elseif index > 1 then
			task.wait()
		end
		local person = readPerson(raw)
		if not person then
			return nil
		end
		local samples, after = readSamples(all, at, person.Count)
		if not samples then
			return nil
		end
		-- In order, or the player would look for a moment that isn't there.
		local last = 0
		for sample = 0, person.Count - 1 do
			local now = buffer.readu32(samples, sample * Format.SIZE)
			if now < last then
				return nil
			end
			last = now
		end
		person.Samples = samples
		at = after
		table.insert(people, person)
	end
	if not people[1] then
		return nil
	end
	local marks: { Format.Mark } = {}
	for _, raw in if type(header.Marks) == "table" then header.Marks else {} do
		if type(raw) == "table" and #marks < MAX_MARKS and MARKS[raw.Kind] then
			local moved, said = readNumber(raw.At, -MAX_LENGTH, MAX_LENGTH), readText(raw.Text, MAX_TEXT)
			if moved and said then
				table.insert(
					marks,
					{ At = moved, Kind = raw.Kind, Text = said, Position = readVector(raw.Position, FAR) }
				)
			end
		end
	end
	local main = table.remove(people, 1) :: Person
	return { At = time, Moment = moment, Length = length, Main = main, Others = people, Marks = marks }
end

return Pack
