--!strict
--[[
	Remotes that nothing uses. Whoever calls one is calling everything they find.

	Nothing on the client refers to them, and their names are as plain as they are true: they are remotes. One call
	is enough for a kick, so anyone who could have done it without cheating only gets a line in the log.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent
local Actions = require(script.Parent.Actions)
local Calibration = require(script.Parent.Calibration)
local Crowd = require(script.Parent.Crowd)
local Disguise = require(Server.Parent.Shared.Disguise)
local Network = require(Server.Network)
local Notices = require(script.Parent.Notices)
local Score = require(script.Parent.Score)
local Traffic = require(script.Parent.Traffic)

local Decoys = {}

local NAMES = { "Channel", "Relay" }

--- Seconds until the kick, drawn anew each time, so that nobody can tell what it was for.
local MIN_DELAY = 20
local MAX_DELAY = 60
--- Calls in the first seconds after somebody received a container don't count.
local GRACE = 10
--- Seconds after which somebody who called one no longer makes it look like a script of the experience, and in which
--- somebody who left before their kick still gets it when they are back.
local CROWD_SECONDS = 3600
local OWED_SECONDS = 3600
--- Seconds between two lines in the log about calls that don't count.
local NOTE_INTERVAL = 60

local random = Random.new()
--- When each player joined, by os.clock, as far as this module saw it.
local joined: { [Player]: number } = {}
--- When each container got its decoys.
local filled: { [Instance]: number } = {}
--- Players who will be kicked.
local pending: { [Player]: boolean } = {}
--- Those of them who are only waiting for it, and by user ID when somebody left who was.
local waiting: { [Player]: boolean } = {}
local owed: { [number]: number } = {}
local lastNotes: { [Player]: number } = {}
--- Several who call them mean that a script of the experience does.
local callers = Crowd.new(CROWD_SECONDS)

--- Whether a player only just received a container.
local function isEarly(player: Player, container: Instance): boolean
	return os.clock() - math.max(filled[container] or 0, joined[player] or 0) < GRACE
end

--- Why a call says nothing about whether the player cheats, or nil when it does. Without a container for a call from
--- before they left and came back.
local function getExcuse(player: Player, container: Instance?): string?
	if RunService:IsStudio() then
		return "in Studio"
	elseif Traffic.MayUseDex(player) then
		return "may use Dex, which can call anything"
	elseif callers:IsFull() then
		return "several others did as well, so it is probably one of the experience's scripts"
	elseif container and isEarly(player, container) then
		return "had only just received it"
	end
	return nil
end

--- Only a line in the log, and not for every call.
local function note(player: Player, excuse: string)
	if os.clock() - (lastNotes[player] or -math.huge) >= NOTE_INTERVAL then
		lastNotes[player] = os.clock()
		Notices.Note(player, "Decoy", `called something that nothing uses. Doesn't count: {excuse}.`)
	end
end

--- Kicks somebody after a while, if nothing has changed by then.
local function kickLater(player: Player, container: Instance?)
	pending[player], waiting[player] = true, true
	task.delay(random:NextNumber(MIN_DELAY, MAX_DELAY), function()
		pending[player], waiting[player] = nil, nil
		if player.Parent ~= Players then
			return
		end
		local late = getExcuse(player, container)
		if late then
			note(player, late)
		elseif Calibration.Allows("Decoy", "kick") and not Score.IsExempt(player) then
			Actions.Kick(player, "K-11")
		end
	end)
end

--- Whether somebody who just joined left before their kick.
local function takeOwed(player: Player): boolean
	local at = owed[player.UserId]
	for userId, since in owed do
		if userId == player.UserId or os.clock() - since > OWED_SECONDS then
			owed[userId] = nil
		end
	end
	return at ~= nil and os.clock() - at <= OWED_SECONDS
end

local function onCall(player: Player, container: Instance)
	if player.Parent ~= Players then
		return
	end
	-- People with Dex don't make it look like a script of the experience. Nor does somebody whose call doesn't count
	-- because it came early, or a few who do that on purpose would excuse everyone else.
	if not Traffic.MayUseDex(player) and not isEarly(player, container) then
		callers:Add(player)
	end
	local excuse = getExcuse(player, container)
	if excuse then
		note(player, excuse)
		return
	elseif pending[player] then
		return
	end
	pending[player] = true
	if
		not Score.Add({ Player = player, Check = "Decoy", Strength = 1, Numbers = {}, At = os.clock() })
		or not Calibration.Allows("Decoy", "kick")
	then
		-- Once in a while is enough for the score, however many calls there are.
		task.delay(NOTE_INTERVAL, function()
			pending[player] = nil
		end)
		return
	end

	kickLater(player, container)
end

local function fill(container: Instance)
	if filled[container] then
		return
	end
	filled[container] = os.clock()
	container.Destroying:Once(function()
		filled[container] = nil
	end)
	for _, name in NAMES do
		local remote = Instance.new("RemoteEvent")
		remote.Name = Disguise.Get(name)
		remote.OnServerEvent:Connect(function(player)
			onCall(player, container)
		end)
		remote.Parent = container
	end
end

--- Puts two unused remotes into a container that a player receives, once for each container.
function Decoys.Give(_player: Player, container: Instance)
	fill(container)
end

--- Puts two next to the remotes that everyone shares, for as long as players have no containers of their own.
function Decoys.Start()
	Players.PlayerAdded:Connect(function(player)
		joined[player] = os.clock()
		if takeOwed(player) then
			kickLater(player)
		end
	end)
	for _, player in Players:GetPlayers() do
		joined[player] = os.clock()
	end
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			if waiting[player] then
				owed[player.UserId] = os.clock()
			end
			joined[player] = nil
			pending[player], waiting[player] = nil, nil
			lastNotes[player] = nil
		end)
	end)

	local folder = Network.GetFolder()
	if folder then
		fill(folder)
	end
end

return Decoys
