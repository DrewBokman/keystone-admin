--!strict
--[[
	Counts what players send to Keystone's own remotes, and finds floods and calls in the wrong direction.

	Uses Network.Observe, since Network can't use this module: the score behind it needs Network to tell staff.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Dex = require(Server.Dex)
local Disguise = require(Server.Parent.Shared.Disguise)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Score = require(script.Parent.Score)

local Traffic = {}

local DEX_PERMISSION = "developer.dex"

--- This many calls in every one of so many seconds in a row are a flood. Keystone's interface makes a few.
local FLOOD_CALLS = 100
local FLOOD_SECONDS = 5
--- Seconds in which calls in the wrong direction are one incident.
local DIRECTION_INTERVAL = 10

type Record = {
	--- How often each kind was counted.
	Counts: { [string]: number },
	--- The second that calls are being counted for, by os.clock, and how many it has.
	Second: number,
	Calls: number,
	--- Seconds in a row that had too many, and all calls in them.
	Busy: number,
	BusyCalls: number,
	--- When the last incident of a call in the wrong direction was.
	Backwards: number,
	--- Whether they had Dex open in this server.
	HadDex: boolean,
}

local records: { [Player]: Record } = {}

--- Nil for players who left.
local function getRecord(player: Player): Record?
	local record = records[player]
	if not record and player.Parent == Players then
		record = {
			Counts = {},
			Second = 0,
			Calls = 0,
			Busy = 0,
			BusyCalls = 0,
			Backwards = -math.huge,
			HadDex = false,
		}
		records[player] = record
	end
	return record
end

--- Counts one thing that a player sent or was sent.
function Traffic.Count(player: Player, kind: string)
	local record = getRecord(player)
	if record then
		record.Counts[kind] = (record.Counts[kind] or 0) + 1
	end
end

--- How often each kind was counted for a player since they joined.
function Traffic.Expected(player: Player): { [string]: number }
	local record = records[player]
	return if record then table.clone(record.Counts) else {}
end

--- Whether a player has or had Dex open in this server, or may open it. Dex can call any remote, so what they call
--- says nothing. A request for Dex alone is no sign of it, since anyone can send one.
function Traffic.MayUseDex(player: Player): boolean
	local record = records[player]
	return (record ~= nil and record.HadDex)
		or Dex.IsOpen(player)
		-- Nobody knows yet, so they might.
		or not Permissions.IsKnown(player)
		or Permissions.Has(player, DEX_PERMISSION)
end

--- Counts a call towards a flood. Each second is judged once the next call after it comes.
local function noteCall(player: Player, record: Record)
	local second = math.floor(os.clock())
	if second ~= record.Second then
		if record.Calls > FLOOD_CALLS then
			record.Busy += 1
			record.BusyCalls += record.Calls
		else
			record.Busy, record.BusyCalls = 0, 0
		end
		if record.Busy >= FLOOD_SECONDS then
			Score.Add({
				Player = player,
				Check = "Flood",
				Strength = 1,
				Numbers = { record.BusyCalls / record.Busy },
				At = os.clock(),
			})
			record.Busy, record.BusyCalls = 0, 0
		elseif second ~= record.Second + 1 then
			record.Busy, record.BusyCalls = 0, 0
		end
		record.Second, record.Calls = second, 0
	end
	record.Calls += 1
end

local function onRequest(player: Player, kind: string)
	local record = getRecord(player)
	if not record then
		return
	end
	Traffic.Count(player, kind)
	if kind == "dex" and (record.HadDex or Dex.IsOpen(player)) then
		-- It asks a lot, and Network has an allowance of its own for that.
		record.HadDex = true
		return
	end
	noteCall(player, record)
end

--- Something came in through a remote that only sends. No script of Keystone does that.
local function onBackwards(player: Player)
	local record = getRecord(player)
	if not record then
		return
	end
	noteCall(player, record)
	if os.clock() - record.Backwards >= DIRECTION_INTERVAL and not Traffic.MayUseDex(player) then
		record.Backwards = os.clock()
		Score.Add({ Player = player, Check = "Direction", Strength = 1, Numbers = {}, At = os.clock() })
	end
end

--- Starts watching the remotes. Network.GetFolder has them by then.
function Traffic.Start()
	Network.Observe(onRequest)
	local folder = Network.GetFolder()
	local push = if folder then folder:FindFirstChild(Disguise.Get("Push")) else nil
	if push and push:IsA("RemoteEvent") then
		push.OnServerEvent:Connect(onBackwards)
	end
	local stream = if folder then folder:FindFirstChild(Disguise.Get("Stream")) else nil
	if stream and stream:IsA("UnreliableRemoteEvent") then
		stream.OnServerEvent:Connect(onBackwards)
	end
	Players.PlayerRemoving:Connect(function(player)
		-- What they sent last still arrives.
		task.defer(function()
			records[player] = nil
		end)
	end)
end

return Traffic
