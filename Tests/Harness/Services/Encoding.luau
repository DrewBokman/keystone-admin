--!nocheck
-- EncodingService: base64 and Zstandard on buffers.
local serde = require("@lune/serde")

local Context = require("../Context")
local Instances = require("../Instances")

local throw = Context.throw
local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local values = {}
for index = 1, #ALPHABET do
	values[string.byte(ALPHABET, index)] = index - 1
end

local function checkBuffer(value)
	if type(value) ~= "buffer" then
		throw("Unable to cast value to buffer")
	end
end

--- Unpacks, or gives nil for what isn't Zstandard. Like the engine, it reads the size from the header first.
local function unpackBuffer(input)
	-- Every frame starts with this number.
	if buffer.len(input) < 5 or buffer.readu32(input, 0) ~= 0xFD2FB528 then
		return nil
	end
	local ok, result = pcall(serde.decompress, "zstd", input)
	if not ok then
		return nil
	end
	return if type(result) == "string" then buffer.fromstring(result) else result
end

Instances.define("methods", "EncodingService", {
	Base64Encode = function(_, _, input)
		checkBuffer(input)
		local length = buffer.len(input)
		local output = buffer.create(math.ceil(length / 3) * 4)
		for index = 0, length - 1, 3 do
			local left = length - index
			local first = buffer.readu8(input, index)
			local second = if left > 1 then buffer.readu8(input, index + 1) else 0
			local third = if left > 2 then buffer.readu8(input, index + 2) else 0
			local bits = first * 65536 + second * 256 + third
			local at = index // 3 * 4
			buffer.writeu8(output, at, string.byte(ALPHABET, bits // 262144 + 1))
			buffer.writeu8(output, at + 1, string.byte(ALPHABET, bits // 4096 % 64 + 1))
			buffer.writeu8(
				output,
				at + 2,
				if left > 1 then string.byte(ALPHABET, bits // 64 % 64 + 1) else 61
			)
			buffer.writeu8(output, at + 3, if left > 2 then string.byte(ALPHABET, bits % 64 + 1) else 61)
		end
		return output
	end,
	Base64Decode = function(_, _, input)
		checkBuffer(input)
		local text = string.gsub(buffer.tostring(input), "=+$", "")
		local output = buffer.create(#text * 3 // 4)
		local bits, count, at = 0, 0, 0
		for index = 1, #text do
			local value = values[string.byte(text, index)]
			if not value then
				throw("Base64Decode: the input isn't valid")
			end
			bits = (bits * 64 + value) % 16777216
			count += 6
			if count >= 8 then
				count -= 8
				buffer.writeu8(output, at, bits // 2 ^ count % 256)
				at += 1
			end
		end
		return output
	end,
	CompressBuffer = function(_, _, input, algorithm, level)
		checkBuffer(input)
		if level and (level < -7 or level > 22) then
			throw("CompressBuffer: the level must be between -7 and 22")
		end
		local result = serde.compress("zstd", input, math.max(1, level or 1))
		return if type(result) == "string" then buffer.fromstring(result) else result
	end,
	DecompressBuffer = function(_, _, input)
		checkBuffer(input)
		return unpackBuffer(input) or throw("DecompressBuffer: the input isn't valid")
	end,
	GetDecompressedBufferSize = function(_, _, input)
		checkBuffer(input)
		local result = unpackBuffer(input)
		return if result then buffer.len(result) else nil
	end,
})

return nil
