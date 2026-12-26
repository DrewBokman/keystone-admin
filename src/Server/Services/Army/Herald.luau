--!strict
--[[
	Says how a battle is going, for the banner at the top of the screen of whoever is near, see Client/Effects/Battle.

		local herald = Herald.Begin(field, sides, count)
		herald.Count(43, 51)        -- in every frame, how many are standing
		herald.Finish(1)            -- the first army has won, or nobody
		herald.Close()

	Devices know where it is and decide by themselves whether that is near enough. How many are standing goes the same way as where bots
	are: a few bytes that may get lost, five times a second while somebody falls and once a second otherwise.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent.Parent
local Audience = require(Server.Services.Audience)
local BlowsWire = require(Server.Parent.Shared.BlowsWire)
local Effects = require(Server.Effects)
local Field = require(script.Parent.Field)
local Network = require(Server.Network)
local Sender = require(Server.Services.Bots.Sender)

export type Herald = {
	Count: (first: number, second: number) -> (),
	Finish: (winner: number?) -> (),
	--- Whether somebody is told by that, because they are near enough.
	Reaches: (player: Player) -> boolean,
	Close: () -> (),
}

--- Studs around the field in which people see the banner, and in which they get the numbers for it: as far as soldiers can be seen, since
--- a camera can be nearer than its character.
local REACH, SEEN = 130, 500
--- Seconds between two times that the numbers are sent, while they change and while they don't.
local CHANGING, SAME = 0.2, 1

local Herald = {}

local params: { Battle: BlowsWire.Battle? } = {}
local audience = Audience.new("Battle", params :: any, function()
	return params.Battle ~= nil
end)
local lastId = 0

--- Tells everybody's devices that there is a battle between two armies.
function Herald.Begin(
	field: Field.Field,
	sides: { { Name: string, Color: Color3 } },
	counts: { number }
): Herald
	lastId = lastId % 255 + 1
	local shown: BlowsWire.Battle = {
		Id = lastId,
		Middle = field.Middle,
		Reach = math.max(field.Deep, field.Wide) / 2 + REACH,
		Sides = {},
		IsOver = false,
		Winner = nil,
	}
	for index, side in sides do
		shown.Sides[index] =
			{ Name = side.Name, Color = side.Color, Count = counts[index], Up = counts[index] }
	end
	-- Whoever joins later gets this table as it is by then.
	params.Battle = shown
	audience.Wake()
	audience.Send({ Battle = shown })
	local first, second = shown.Sides[1], shown.Sides[2]
	local sentAt, hasChanged = 0, true

	local function isWithin(player: Player, studs: number): boolean
		local x, z = Sender.PlaceOf(player)
		return x ~= nil and z ~= nil and (x - shown.Middle.X) ^ 2 + (z - shown.Middle.Z) ^ 2 <= studs * studs
	end

	return {
		Count = function(firstUp, secondUp)
			if firstUp ~= first.Up or secondUp ~= second.Up then
				first.Up, second.Up, hasChanged = firstUp, secondUp, true
			end
			local now = os.clock()
			if shown.IsOver or now - sentAt < (if hasChanged then CHANGING else SAME) then
				return
			end
			sentAt, hasChanged = now, false
			local packet = BlowsWire.Counts(shown.Id, firstUp, secondUp)
			for _, player in Players:GetPlayers() do
				if Effects.Has(player, "Battle") and isWithin(player, shown.Reach - REACH + SEEN) then
					Network.Stream(player, packet)
				end
			end
		end,
		Finish = function(winner)
			shown.IsOver, shown.Winner = true, winner
			audience.Send({ Battle = shown })
		end,
		Reaches = function(player)
			return Effects.Has(player, "Battle") and isWithin(player, shown.Reach)
		end,
		Close = function()
			if params.Battle == shown then
				params.Battle = nil
				audience.Send({})
			end
		end,
	}
end

return Herald
