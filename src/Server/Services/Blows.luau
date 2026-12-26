--!strict
--!native
--[[
	Tells devices how hurt bots are, for the health bars and numbers of Client/Effects/Blows. For whoever leads a troop of them, such as
	the armies and the zombies:

		local feed = Blows.Open()
		feed.Add(look, side.Color)                    -- bars over those with this look, in this color
		feed.Note(bot, damage, health, isCritical)    -- from Troop.Hurt, or for a blow of its own
		feed.Close()                                  -- all bars go

	A blow is four bytes. Ten times a second each player gets those that hit somebody near them, all in one packet that may get lost, and
	in it a few of those who are hurt already, again and again: so whoever joins, comes closer or missed something has it right within
	about two seconds. In a crowd the distance shrinks until it fits, see MOST. Nobody has more than about 40 bars on the screen anyway.
	When nobody is hurt nothing is sent.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent
local Audience = require(Server.Services.Audience)
local BlowsWire = require(Server.Parent.Shared.BlowsWire)
local Bots = require(Server.Services.Bots)
local Effects = require(Server.Effects)
local Network = require(Server.Network)
local Sender = require(Server.Services.Bots.Sender)

type Bot = Bots.Member
type Look = typeof(assert(Bots.MakeLook(nil, "", function() end)))

export type Feed = {
	--- Shows bars over all bots with a look, in a color, or in the usual one of the theme.
	Add: (look: Look, color: Color3?) -> (),
	--- One of them was hit. Health is what is left of it, in percent, and 0 when it is beaten.
	Note: (bot: Bot, damage: number, health: number, isCritical: boolean?) -> (),
	Close: () -> (),
}

--- What was opened, with the colors of its bars.
type Own = { Paints: { BlowsWire.Paint } }

--- Somebody who isn't whole. IsBeaten is for whoever still sits there. Told is how many times it was said that nothing is to be shown
--- of them any more.
type Hurt = { Bot: Bot, Own: Own, Place: number, IsBeaten: boolean, Told: number }

type Told = BlowsWire.Blow & { X: number, Z: number }

local Blows = {
	--- The most in one packet: less than 2 KB a second for one player.
	MOST = 45,
	--- Packets and bytes that have been sent in all.
	Packets = 0,
	Bytes = 0,
}

--- Seconds between two packets, and packets in which everybody who is hurt is told again once.
local TICK, ROUND = 0.1, 20
--- Studs around somebody in which they are told, at least and at most, and how that changes in one packet with too many and with few.
local LEAST_REACH, MOST_REACH, SHRINKS, GROWS = 25, 130, 0.88, 1.03
--- How many times it is said that somebody has all of their health back or is beaten.
local REPEATS = 3

local open: { [Own]: boolean } = {}
--- What devices start with. Always up to date.
local params: BlowsWire.Params = { Paints = {} }
local audience = Audience.new("Blows", params :: any, function()
	return next(open) ~= nil
end)

--- What has happened since the last packet, and those who are hurt, as a list and by who they are.
local news: { Told } = {}
local hurt: { Hurt }, byBot: { [Bot]: Hurt } = {}, {}
--- Who of them is told again next.
local cursor = 0
local reaches: { [Player]: number } = {}
local stepping: RBXScriptConnection? = nil
local tick, sentAt = 0, 0

local function forget(one: Hurt)
	local last = hurt[#hurt]
	hurt[one.Place], last.Place = last, one.Place
	hurt[#hurt] = nil
	byBot[one.Bot] = nil
end

--- What is to be said about somebody who is hurt, or nil when they are gone.
local function describe(one: Hurt): Told?
	local shown = Bots.ShownOf(one.Bot)
	if not shown then
		return nil
	end
	return {
		Id = shown.Id,
		Health = if one.IsBeaten then 0 else Bots.HealthOf(one.Bot),
		Damage = 0,
		IsCritical = false,
		X = shown.X,
		Z = shown.Z,
	}
end

--- Those who are told again in this packet.
local function repeatSome(): { Told }
	local list: { Told } = {}
	for _ = 1, math.ceil(#hurt / ROUND) do
		cursor = if cursor >= #hurt then 1 else cursor + 1
		local one = hurt[cursor]
		if not one then
			break
		end
		local told = describe(one)
		if told then
			table.insert(list, told)
			one.Told = if told.Health <= 0 or told.Health >= 100 then one.Told + 1 else 0
		end
		if not told or one.Told >= REPEATS then
			forget(one)
		end
	end
	return list
end

--- Sends one player what is near them.
local function serve(player: Player, again: { Told })
	local x, z = Sender.PlaceOf(player)
	if not x or not z then
		return
	end
	local reach = reaches[player] or MOST_REACH
	local within = reach * reach
	local list: { BlowsWire.Blow }, count, isFull = {}, 0, false
	for _, from in { news, again } do
		for _, told in from do
			local offX, offZ = told.X - x, told.Z - z
			if offX * offX + offZ * offZ > within then
				continue
			elseif count == Blows.MOST then
				isFull = true
				break
			end
			count += 1
			list[count] = told
		end
	end
	reaches[player] = math.clamp(reach * (if isFull then SHRINKS else GROWS), LEAST_REACH, MOST_REACH)
	if count > 0 then
		local packet = BlowsWire.Blows(tick, list, count)
		Blows.Packets += 1
		Blows.Bytes += buffer.len(packet)
		Network.Stream(player, packet)
	end
end

local function step()
	local now = os.clock()
	if now - sentAt < TICK - 0.001 then
		return
	end
	sentAt = now
	tick += 1
	local again = repeatSome()
	if #news > 0 or #again > 0 then
		for _, player in Players:GetPlayers() do
			if Effects.Has(player, "Blows") then
				serve(player, again)
			end
		end
		table.clear(news)
	end
end

--- Tells devices which bots have bars, and sees to it that this runs only while there are any.
local function update()
	params.Paints = {}
	for own in open do
		table.move(own.Paints, 1, #own.Paints, #params.Paints + 1, params.Paints)
	end
	audience.Send({ Paints = params.Paints })
	if next(open) and not stepping then
		stepping = RunService.Heartbeat:Connect(step)
	elseif not next(open) and stepping then
		stepping:Disconnect()
		stepping = nil
		table.clear(news)
		table.clear(reaches)
	end
end

--- Begins to show how hurt some bots are. Nobody has a bar until Add.
function Blows.Open(): Feed
	local own: Own = { Paints = {} }
	open[own] = true
	audience.Wake()
	update()
	return {
		Add = function(look: Look, color: Color3?)
			if open[own] then
				table.insert(own.Paints, { Look = look.Shown.Index, Color = color })
				update()
			end
		end,
		Note = function(bot: Bot, damage: number, health: number, isCritical: boolean?)
			local shown = Bots.ShownOf(bot)
			if not open[own] or not shown then
				return
			end
			local one = byBot[bot]
			if not one then
				one = { Bot = bot, Own = own, Place = #hurt + 1, IsBeaten = false, Told = 0 }
				table.insert(hurt, one)
				byBot[bot] = one
			end
			one.IsBeaten, one.Told = health <= 0, 0
			table.insert(news, {
				Id = shown.Id,
				Health = health,
				Damage = damage,
				IsCritical = isCritical == true,
				X = shown.X,
				Z = shown.Z,
			})
		end,
		Close = function()
			if not open[own] then
				return
			end
			open[own] = nil
			for index = #hurt, 1, -1 do
				if hurt[index].Own == own then
					forget(hurt[index])
				end
			end
			update()
		end,
	}
end

--- How many are hurt and told about, for tests.
function Blows.Count(): number
	return #hurt
end

Players.PlayerRemoving:Connect(function(player)
	reaches[player] = nil
end)

return Blows
