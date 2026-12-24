--!strict
--[[
	Names for what players can see of Keystone. With Config.Hidden they say nothing: "KeystoneTitle" is something like
	PanelNode482113, another one in every server. Without it everything keeps its readable name.

		label.Name = Disguise.Get("KeystoneTitle")

	Both sides get the same name for the same text, because it is worked out from one number that the server draws. It
	keeps scripts from finding things by a name they know. It is no secret: whoever reads this file and that number
	knows all names, so nothing may depend on them staying unknown.
]]

local RunService = game:GetService("RunService")

local root = script.Parent.Parent :: Instance

--- Where the number is, on the folder that this module is in a tree of.
local ATTRIBUTE = "Order"
--- Two of these and a number make a name. The number is long enough that two names are never the same in practice.
local WORDS = {
	"Area",
	"Base",
	"Block",
	"Case",
	"Edge",
	"Field",
	"Frame",
	"Group",
	"Item",
	"Layer",
	"Line",
	"Node",
	"Page",
	"Panel",
	"Part",
	"Point",
	"Row",
	"Set",
	"Slot",
	"Strip",
	"Tile",
	"Unit",
	"View",
	"Zone",
}
--- Mixes numbers below 2^31 without leaving what a number can hold exactly.
local FACTOR, MODULUS = 48271, 2147483647

local Disguise = {}

--- The number for this server, or nil when nothing is to be disguised. The server draws it when the first module needs
--- a name, which can be before Keystone starts: scripts of the experience may use its API earlier.
local function readNumber(): number?
	local own = root:GetAttribute(ATTRIBUTE)
	if type(own) == "number" then
		return own
	elseif not RunService:IsServer() then
		return nil
	end
	local config = (require :: any)((root :: any).Config)
	if config.Hidden == false then
		return nil
	end
	local drawn = Random.new():NextInteger(1, MODULUS - 1)
	root:SetAttribute(ATTRIBUTE, drawn)
	return drawn
end

local number = readNumber()
local names: { [string]: string } = {}
local given: { [string]: boolean } = {}
local random = Random.new()
--- How many names Draw has made.
local drawn = 0

--- Whether names are disguised at all.
function Disguise.IsOn(): boolean
	return number ~= nil
end

--- The name that something has in this server.
function Disguise.Get(readable: string): string
	if not number then
		return readable
	end
	local known = names[readable]
	if known then
		return known
	end
	local mixed = number :: number
	for index = 1, #readable do
		mixed = (mixed * FACTOR + string.byte(readable, index)) % MODULUS
	end
	local function draw(count: number): number
		mixed = mixed * FACTOR % MODULUS
		return mixed % count
	end
	local name = `{WORDS[draw(#WORDS) + 1]}{WORDS[draw(#WORDS) + 1]}{draw(900000) + 100000}`
	names[readable] = name
	given[name] = true
	return name
end

--- A new name each time, for what has to be told apart from others of its kind. It isn't worked out from the text, so
--- only who made it knows it.
function Disguise.Draw(readable: string): string
	drawn += 1
	if not number then
		return `{readable}{drawn}`
	end
	local function word(): string
		return WORDS[random:NextInteger(1, #WORDS)]
	end
	return `{word()}{word()}{random:NextInteger(100000, 999999)}`
end

--- Whether this side has given something that name.
function Disguise.IsOwn(name: string): boolean
	return given[name] == true
end

--- Makes the names in a tree that is sent to players the same as here.
function Disguise.Share(tree: Instance)
	tree:SetAttribute(ATTRIBUTE, number)
end

return Disguise
