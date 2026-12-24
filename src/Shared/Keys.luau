--!strict
--- Which keys of a keyboard can be given something to do, by the names of Enum.KeyCode.

local Flight = require(script.Parent.Flight)

local Keys = {}

--- Gamepads, mice and other devices come after the keys, and keys without a name of their own in between.
local LAST_KEY = 322
local FIRST_WORLD_KEY, LAST_WORLD_KEY = 160, 255

local MOVES = "moves the character"
local TYPES = "is needed for typing"
local HELD = "is held together with other keys"
local ROBLOX = "already does something in Roblox"

--- Keys that would break something, and what they do already.
local TAKEN: { [string]: string } = {
	W = MOVES,
	A = MOVES,
	S = MOVES,
	D = MOVES,
	Up = MOVES,
	Down = MOVES,
	Left = MOVES,
	Right = MOVES,
	Space = MOVES,
	Return = TYPES,
	KeypadEnter = TYPES,
	Tab = TYPES,
	Backspace = TYPES,
	Delete = TYPES,
	CapsLock = TYPES,
	LeftShift = HELD,
	RightShift = HELD,
	LeftControl = HELD,
	RightControl = HELD,
	LeftAlt = HELD,
	RightAlt = HELD,
	LeftMeta = HELD,
	RightMeta = HELD,
	LeftSuper = HELD,
	RightSuper = HELD,
	Escape = ROBLOX,
	Slash = ROBLOX,
	F9 = ROBLOX,
	F11 = ROBLOX,
}

local DIGITS: { [string]: boolean } = {}
for _, name in { "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" } do
	DIGITS[name] = true
end

--- Why a key can't be used, as the end of a sentence, or nil when it can. Flight needs some keys for itself.
function Keys.WhyNot(name: string, isFlight: boolean?): string?
	local key = if string.find(name, "^%w+$") then Enum.KeyCode:FromName(name) else nil
	if not key or key == Enum.KeyCode.None then
		return `there is no key called "{name}"`
	elseif isFlight and table.find(Flight.RESERVED_KEYS, key) then
		return `{name} already does something else in flight`
	elseif TAKEN[key.Name] then
		return `{name} {TAKEN[key.Name]}`
	elseif key.Value > LAST_KEY or (key.Value >= FIRST_WORLD_KEY and key.Value <= LAST_WORLD_KEY) then
		return `{name} isn't a key that every keyboard has`
	end
	return nil
end

--- Something to know about a key that can be used, or nil.
function Keys.GetCaution(name: string): string?
	return if DIGITS[name] then "Also picks a tool in the backpack." else nil
end

return Keys
