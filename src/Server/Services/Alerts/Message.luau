--!strict
--[[
	Turns alerts into a message for Discord: one card each, or a list for each kind when there are many.

	Names and reasons are written by people, so nothing in them may do anything there. Markdown and links in them are taken
	apart, invisible characters are left out, and no message can mention anybody, whatever it says.
]]

local Keystone = script.Parent.Parent.Parent.Parent
local Cut = require(Keystone.Shared.Cut)
local Kinds = require(script.Parent.Kinds)

--- Somebody that an alert is about. Players fit, and so does whoever a command found by name.
export type Person = { read UserId: number, read Name: string, read DisplayName: string? }

export type Field = { Name: string, Value: string }

export type Alert = {
	Kind: string,
	--- Unix time.
	At: number,
	--- Whom it is about.
	People: { Person },
	--- Who did it.
	By: Person?,
	--- What somebody typed or the anti-cheat saw.
	Reason: string?,
	--- What else there is to know, shortly.
	Fields: { Field },
	--- Whether people and the server are linked.
	HasLinks: boolean,
}

--- What is the same for all alerts of this server. Address is a link that leads into it, if there can be one.
export type Place = { Name: string, Server: string, Address: string? }

local Message = {}

--- Limits of Discord: cards in a message, and characters in all of them together. Bytes are counted here, so there is
--- room to spare.
local MAX_CARDS = 10
local MAX_TOTAL = 5600
--- In one list, which can have 4096.
local MAX_LIST = 3600
local MAX_REASON = 400
--- In a line of a list.
local MAX_SHORT = 120
local MAX_NAME = 60
--- People that a card names, and that a line does.
local MAX_PEOPLE = 10
local MAX_IN_LINE = 3

--- Spaces that Luau doesn't know. Discord refuses a whole message when one text in it has nothing but spaces.
local SPACES: { { number } } = {
	{ 0x0085, 0x0085 },
	{ 0x00A0, 0x00A0 },
	{ 0x1680, 0x1680 },
	{ 0x2000, 0x200A },
	{ 0x2028, 0x2029 },
	{ 0x202F, 0x202F },
	{ 0x205F, 0x205F },
	{ 0x2800, 0x2800 },
	{ 0x3000, 0x3000 },
	{ 0x3164, 0x3164 },
	{ 0xFFA0, 0xFFA0 },
}
--- Characters that show nothing, or turn the text after them around.
local INVISIBLE: { { number } } = {
	{ 0x0080, 0x009F },
	{ 0x00AD, 0x00AD },
	{ 0x034F, 0x034F },
	{ 0x061C, 0x061C },
	{ 0x115F, 0x1160 },
	{ 0x17B4, 0x17B5 },
	{ 0x180B, 0x180F },
	{ 0x200B, 0x200F },
	{ 0x202A, 0x202E },
	{ 0x2060, 0x206F },
	{ 0xFEFF, 0xFEFF },
	{ 0xFFF9, 0xFFFB },
	{ 0xE0000, 0xE0FFF },
}

local function isAmong(code: number, ranges: { { number } }): boolean
	for _, range in ranges do
		if code >= range[1] and code <= range[2] then
			return true
		end
	end
	return false
end

--- How much an alert matters when there is no room for all.
function Message.WeightOf(alert: Alert): number
	return Kinds[alert.Kind].Weight
end

--- One line of plain text that isn't longer than so many bytes. Not safe for markdown yet.
local function clean(text: string, length: number): string
	-- What isn't valid would make Discord refuse the whole message.
	local valid = if utf8.len(text) then text else string.gsub(text, "[\128-\255]", "?")
	local line = string.gsub(valid, "[%c%s]+", " ")
	if string.find(line, "[\128-\255]") then
		local kept: { string } = {}
		for _, code in utf8.codes(line) do
			if isAmong(code, SPACES) then
				table.insert(kept, " ")
			elseif not isAmong(code, INVISIBLE) then
				table.insert(kept, utf8.char(code))
			end
		end
		line = string.gsub(table.concat(kept), " +", " ")
	end
	line = string.match(line, "^%s*(.-)%s*$") or ""
	return if #line > length then `{Cut(line, length)}...` else line
end

--- Text that Discord shows as it is.
function Message.Escape(text: string, length: number?): string
	local line = clean(text, length or MAX_REASON)
	line = string.gsub(line, "[\\%*_~`|<%[%]@]", "\\%0")
	-- Addresses don't become links, and names of emoji not those.
	line = string.gsub(line, ":([%w_/])", "\\:%1")
	-- Headings, lists and quotes only start at the beginning of a line.
	line = string.gsub(line, "^[>#%-%+]", "\\%0")
	return (string.gsub(line, "^(%d+)%.", "%1\\."))
end

--- A person as they are named in a card: their name, linked if that is wanted, then the username and the ID, which is what
--- Roblox names in a request to delete somebody's data.
local function nameOf(person: Person, hasLink: boolean, isShort: boolean?): string
	local shown = Message.Escape(person.DisplayName or person.Name, MAX_NAME)
	if shown == "" then
		-- Nothing in it can be seen. A link without a text would show its address.
		shown = Message.Escape(person.Name, MAX_NAME)
	end
	-- Test players in Studio have no profile.
	local name = if hasLink and person.UserId > 0
		then string.format("[%s](https://www.roblox.com/users/%.0f/profile)", shown, person.UserId)
		else shown
	if isShort then
		return name
	end
	local username = if person.DisplayName and person.DisplayName ~= person.Name
		then `\\@{Message.Escape(person.Name, MAX_NAME)}, `
		else ""
	return string.format("**%s** (%sID %.0f)", name, username, person.UserId)
end

--- One alert as a card. Links says whether the place of the server is linked too.
local function card(alert: Alert, place: Place): any
	local kind = Kinds[alert.Kind]
	local lines: { string } = {}
	for index, person in alert.People do
		if index > MAX_PEOPLE then
			table.insert(lines, `and {#alert.People - MAX_PEOPLE} more`)
			break
		end
		table.insert(lines, nameOf(person, alert.HasLinks))
	end
	if alert.HasLinks and kind.HasServer and place.Address then
		table.insert(lines, `[Join this server]({place.Address})`)
	end
	local fields: { any } = {}
	--- Without those that have nothing in them, for which Discord would refuse the whole message.
	local function add(name: string, value: string, isInline: boolean)
		if value ~= "" then
			table.insert(fields, { name = name, value = value, inline = isInline })
		end
	end
	add(kind.ReasonName or "Reason", Message.Escape(alert.Reason or ""), false)
	for _, field in alert.Fields do
		add(field.Name, Message.Escape(field.Value), true)
	end
	if alert.By then
		add("By", nameOf(alert.By, alert.HasLinks, true), true)
	end
	return {
		title = kind.Title,
		description = if #lines > 0 then table.concat(lines, "\n") else nil,
		color = kind.Color,
		fields = if #fields > 0 then fields else nil,
		footer = { text = `{clean(place.Name, MAX_NAME)}, server {place.Server}` },
		timestamp = DateTime.fromUnixTimestamp(alert.At):ToIsoDate(),
	}
end

--- One alert as a line of a list.
local function line(alert: Alert): string
	local names: { string } = {}
	for index, person in alert.People do
		if index > MAX_IN_LINE then
			table.insert(names, `{#alert.People - MAX_IN_LINE} more`)
			break
		end
		table.insert(names, nameOf(person, false))
	end
	local parts = { string.format("<t:%d:t>", alert.At) }
	if #names > 0 then
		table.insert(parts, table.concat(names, ", "))
	end
	if alert.By then
		table.insert(parts, `by {nameOf(alert.By, false, true)}`)
	end
	local text = table.concat(parts, " ")
	for _, field in alert.Fields do
		text ..= `, {string.lower(field.Name)}: {Message.Escape(field.Value, MAX_SHORT)}`
	end
	local reason = Message.Escape(alert.Reason or "", MAX_SHORT)
	return if reason ~= "" then `{text}\n> {reason}` else text
end

--- Characters that count towards the limit of a message.
local function measure(embed: any): number
	local total = #embed.title + #(embed.description or "") + #embed.footer.text
	for _, field in embed.fields or {} do
		total += #field.name + #field.value
	end
	return total
end

--- The message for the first of some alerts, and how many of them are in it, which is at least one. LeftOut is how many
--- got lost before.
function Message.Build(alerts: { Alert }, place: Place, leftOut: number): ({ [string]: any }, number)
	local embeds: { any } = {}
	local taken, total = 0, 0
	if #alerts <= MAX_CARDS then
		for _, alert in alerts do
			local embed = card(alert, place)
			total += measure(embed)
			table.insert(embeds, embed)
		end
		taken = #alerts
	end
	if taken == 0 or (total > MAX_TOTAL and #alerts > 1) then
		-- Too much for cards: a list for each kind.
		embeds, taken, total = {}, 0, 0
		local lists: { [string]: { Lines: { string }, Size: number, Embed: any } } = {}
		for _, alert in alerts do
			local kind = Kinds[alert.Kind]
			local text = line(alert)
			local list = lists[alert.Kind]
			local isNew = list == nil
			local own = list
				or {
					Lines = {},
					Size = 0,
					Embed = {
						title = kind.Title,
						color = kind.Color,
						footer = { text = `{clean(place.Name, MAX_NAME)}, server {place.Server}` },
					},
				}
			local more = #text + 1 + (if isNew then measure(own.Embed) else 0)
			local isFull = total + more > MAX_TOTAL
				or own.Size + #text > MAX_LIST
				or (isNew and #embeds >= MAX_CARDS)
			if isFull and taken > 0 then
				break
			end
			lists[alert.Kind] = own
			if isNew then
				table.insert(embeds, own.Embed)
			end
			table.insert(own.Lines, text)
			own.Size += #text + 1
			total += more
			taken += 1
		end
		for _, list in lists do
			list.Embed.description = table.concat(list.Lines, "\n")
			list.Embed.title = `{list.Embed.title}: {#list.Lines}`
		end
	end
	return {
		content = if leftOut > 0
			then `{leftOut} {if leftOut == 1 then "alert was" else "alerts were"} left out before this, because there were too many or Discord couldn't be reached.`
			else nil,
		embeds = embeds,
		allowed_mentions = { parse = {} },
	},
		taken
end

--- What the button on the settings page sends.
function Message.Test(by: Person, place: Place): { [string]: any }
	return {
		embeds = {
			{
				title = "It works",
				description = "Alerts from your game arrive here.",
				color = 0x46A758,
				fields = { { name = "Tested by", value = nameOf(by, false, true), inline = true } },
				footer = { text = `{clean(place.Name, MAX_NAME)}, server {place.Server}` },
				timestamp = DateTime.now():ToIsoDate(),
			},
		},
		allowed_mentions = { parse = {} },
	}
end

return Message
