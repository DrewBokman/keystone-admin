--!strict
--[[
	Runs code on the devices of players. Whoever gets code for the first time also gets LumenVM, cloned
	into their PlayerGui the way Dex is. Nobody else ever has it. Each run has a package of its own next to
	it: the runner with one piece of code. Taking that away ends the run without touching any other.

	The code is only given to the first who asks with the session of the package, and with it a key that
	reports about the run need. Other code on the device never sees either. All a device says is a claim: an
	exploiter can run something else, or nothing, and report what they like. So its reports only end up as
	text in front of whoever ran the code, and as the state of that one run.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Server = script.Parent.Parent.Parent.Parent.Parent.Server
local Budget = require("./Budget")
local Disguise = require("@Shared/Disguise")
local Execution = require("@Features/Code/Server/Code/Package/Execution")
local Guard = require("@Server/Dex/Guard")
local Network = require("@Server/Network")
local Text = require("@Features/Code/Server/Code/Package/Text")

export type Order = { Id: number, Bytecode: buffer, Name: string, Limits: any }
--- What a device says about a run, after checking its types and sizes.
export type Report = {
	State: string,
	Reason: string?,
	Steps: number,
	Lines: { Text.Line },
	Omitted: number,
	Over: boolean,
}

type Package = {
	Player: Player,
	Gui: ScreenGui,
	Session: string,
	--- Nil until the device has asked for the code.
	Key: string?,
	Order: Order,
	--- Lines and characters it may still report.
	Lines: Budget.Budget,
	Characters: Budget.Budget,
}

local Devices = {}

--- Output that a run may report at once and per second. A runner sends less, so only a changed one or code
--- that prints a lot gets here.
local LINES, LINES_RATE = Text.MAX_LINES, 100
local CHARACTERS, CHARACTERS_RATE = 200000, 50000
--- Lines of a report that are read in any case, so that an error isn't lost.
local LEAST_LINES = 3

local STATES: { [string]: boolean } =
	{ running = true, waiting = true, connected = true, finished = true, failed = true, stopped = true }
local KINDS: { [string]: boolean } = { print = true, warn = true, error = true, result = true }

--- By run.
local packages: { [number]: Package } = {}
--- What has LumenVM, by player.
local holders: { [Player]: ScreenGui } = {}
local template = script.Parent.Package :: ScreenGui

--- Called with every report about code on a player's device. Set by Runs.
Devices.OnReport = nil :: ((id: number, report: Report) -> ())?

local function hold(player: Player, playerGui: Instance)
	local holder = holders[player]
	if holder and holder.Parent == playerGui then
		return
	end
	holder = Instance.new("ScreenGui")
	holder.Name = Disguise.Get("KeystoneCode")
	holder.ResetOnSpawn = false
	for _, module in { "LumenVM", "Licence" } do
		(Server :: any).Lumen[module]:Clone().Parent = holder
	end
	Guard.ProtectCopy(holder)
	holders[player] = holder
	holder.Parent = playerGui
end

--- Sends code to a player's device. Returns false when their interface isn't there yet.
function Devices.Run(player: Player, order: Order): boolean
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui or player.Parent ~= Players then
		return false
	end
	hold(player, playerGui)

	local gui = template:Clone()
	gui.Name = Disguise.Get("KeystoneRun")
	Network.Describe(gui)
	gui:SetAttribute("Holder", (holders[player] :: Instance).Name)
	local session = HttpService:GenerateGUID(false)
	gui:SetAttribute("Session", session)
	gui:SetAttribute("Size", #gui:GetDescendants());
	(gui :: any).Runner.Enabled = true
	Guard.ProtectCopy(gui)
	packages[order.Id] = {
		Player = player,
		Gui = gui,
		Session = session,
		Key = nil,
		Order = order,
		Lines = Budget.new(LINES, LINES_RATE),
		Characters = Budget.new(CHARACTERS, CHARACTERS_RATE),
	}
	gui.Parent = playerGui
	return true
end

--- Takes the package of a run away, which ends everything it runs: Roblox stops the threads and
--- connections of a script that is destroyed.
function Devices.Remove(id: number)
	local package = packages[id]
	if package then
		packages[id] = nil
		package.Gui:Destroy()
	end
end

--- Asks a device to stop code. See Remove for one that doesn't. Returns true when the code was never sent.
function Devices.Stop(id: number, reason: string): boolean
	local package = packages[id]
	if not package or not package.Key then
		Devices.Remove(id)
		return true
	end
	Network.Push(package.Player, "codestop", { Id = id, Reason = reason })
	return false
end

function Devices.SetLimits(id: number, limits: any)
	local package = packages[id]
	if package then
		package.Order.Limits = limits
		Network.Push(package.Player, "codelimits", { Id = id, Limits = limits })
	end
end

--- Leaves out lines that are more than a run may report now. Returns how many.
local function limit(package: Package, lines: { Text.Line }): number
	local omitted = Text.Trim(lines, math.max(LEAST_LINES, math.floor(package.Lines:Left())))
	while true do
		local characters = 0
		for _, line in lines do
			characters += #line.Text
		end
		if characters <= package.Characters:Left() or #lines <= LEAST_LINES then
			package.Lines:Take(math.min(#lines, package.Lines:Left()))
			package.Characters:Take(math.min(characters, package.Characters:Left()))
			return omitted
		end
		omitted += Text.Trim(lines, math.max(LEAST_LINES, #lines // 2))
	end
end

--- Reads one report. Returns nil when it isn't one.
local function read(package: Package, entry: any): Report?
	if type(entry) ~= "table" or not STATES[entry.State] or type(entry.Lines) ~= "table" then
		return nil
	end
	local steps, omitted = entry.Steps, entry.Omitted
	if type(steps) ~= "number" or type(omitted) ~= "number" then
		return nil
	end
	local lines: { Text.Line } = {}
	for index = 1, Text.MAX_LINES do
		local line = entry.Lines[index]
		if type(line) ~= "table" or not KINDS[line.Kind] or type(line.Text) ~= "string" then
			break
		end
		table.insert(lines, {
			Kind = line.Kind,
			Text = Text.Clean(line.Text),
			Line = if type(line.Line) == "number"
					and line.Line >= 1
					and line.Line <= 1e6
				then math.floor(line.Line)
				else nil,
		})
	end
	local more = limit(package, lines)

	-- The two can't contradict each other.
	local state, isOver = entry.State, entry.Over == true
	if state == "failed" or state == "stopped" then
		isOver = true
	elseif isOver then
		state = "finished"
	end
	return {
		State = state,
		-- Anything else could be made to look like a message of Keystone.
		Reason = if type(entry.Reason) == "string" and Execution.IsLimitReason(entry.Reason)
			then entry.Reason
			else nil,
		-- Also turns nan into 0.
		Steps = if steps >= 0 and steps < 1e15 then math.floor(steps) else 0,
		Omitted = (if omitted >= 0 and omitted < 1e9 then math.floor(omitted) else 0) + more,
		Lines = lines,
		Over = isOver,
	}
end

local function find(player: Player, matches: (package: Package) -> boolean): Package?
	for _, package in packages do
		if package.Player == player and matches(package) then
			return package
		end
	end
	return nil
end

local UNKNOWN = Network.REFUSAL

local function onRequest(player: Player, action: unknown, secret: unknown, payload: unknown): any
	if type(secret) ~= "string" then
		return UNKNOWN
	elseif action == "ready" then
		local package = find(player, function(one)
			return one.Key == nil and one.Session == secret
		end)
		if not package then
			return UNKNOWN
		end
		package.Key = HttpService:GenerateGUID(false)
		return { Ok = true, Key = package.Key, Order = package.Order }
	elseif action == "report" then
		local package = find(player, function(one)
			return one.Key == secret
		end)
		local report = if package then read(package, payload) else nil
		if not package or not report then
			return UNKNOWN
		end
		if Devices.OnReport then
			Devices.OnReport(package.Order.Id, report)
		end
		return { Ok = true }
	end
	return UNKNOWN
end

function Devices.Start()
	-- For everyone who has no code, this kind of request doesn't exist.
	Network.Handle("code", onRequest, function(player)
		return holders[player] ~= nil
	end)
	Players.PlayerRemoving:Connect(function(player)
		holders[player] = nil
		for id, package in packages do
			if package.Player == player then
				packages[id] = nil
			end
		end
	end)
end

return Devices
