--!strict
--[[
	Keys that people give a command line, alone or together with Ctrl, Alt and Shift: "K" or "Ctrl+Shift+K". The last
	part is the name of an Enum.KeyCode.
]]

local Keys = require(script.Parent.Parent.Keys)

export type Hotkey = { Key: string, Ctrl: boolean, Alt: boolean, Shift: boolean }

local Hotkey = {}

local MODIFIERS = { "Ctrl", "Alt", "Shift" }

--- Reads a text in any case and order. Returns nil when it isn't a key.
function Hotkey.Parse(text: string): Hotkey?
	if #text > 60 then
		return nil
	end
	local pieces = string.split(text, "+")
	local held: { [string]: boolean } = {}
	for index = 1, #pieces - 1 do
		local word = string.lower(pieces[index])
		local found: string? = nil
		for _, name in MODIFIERS do
			if string.lower(name) == word then
				found = name
			end
		end
		if not found or held[found] then
			return nil
		end
		held[found] = true
	end
	local last = pieces[#pieces]
	if not string.find(last, "^%w+$") then
		return nil
	end
	local key: Enum.KeyCode? = Enum.KeyCode:FromName(last)
	if not key then
		local lowered = string.lower(last)
		for _, item in Enum.KeyCode:GetEnumItems() do
			if string.lower(item.Name) == lowered then
				key = item
				break
			end
		end
	end
	if not key or key == Enum.KeyCode.None then
		return nil
	end
	return {
		Key = key.Name,
		Ctrl = held.Ctrl == true,
		Alt = held.Alt == true,
		Shift = held.Shift == true,
	}
end

--- Writes one always the same way.
function Hotkey.Format(hotkey: Hotkey): string
	local pieces: { string } = {}
	for _, name in MODIFIERS do
		if (hotkey :: any)[name] then
			table.insert(pieces, name)
		end
	end
	table.insert(pieces, hotkey.Key)
	return table.concat(pieces, "+")
end

--- Whether any of Ctrl, Alt and Shift is held with it.
function Hotkey.HasModifier(hotkey: Hotkey): boolean
	return hotkey.Ctrl or hotkey.Alt or hotkey.Shift
end

--- Why a key can't be used, as the end of a sentence, or nil. Own are the keys that Keystone uses itself, with what
--- they do, by the name of the key.
function Hotkey.WhyNot(hotkey: Hotkey, own: { [string]: string }): string?
	local use = own[hotkey.Key]
	-- These also work while Ctrl and the like are held, so the key would do both.
	if use then
		return `{hotkey.Key} {use}`
	end
	return Keys.WhyNot(hotkey.Key)
end

return Hotkey
