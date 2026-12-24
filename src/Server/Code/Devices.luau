--!strict
--[[
	Runs code on the devices of players. Whoever gets code for the first time also gets the package: the
	runner with LumenVM, cloned into their PlayerGui the way Dex is. Nobody else ever has it.

	Code goes out as bytecode through Keystone's Push remote. A device answers with the kind "code" of the
	Request remote, about code that was sent to it and nothing else. All it says is a claim: an exploiter
	can run something else, or nothing, and report what they like. So its answers only end up as text in
	front of whoever ran the code, and as the state of that one run.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Guard = require(Server.Dex.Guard)
local Network = require(Server.Network)
local Text = require(script.Parent.Package.Text)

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

type Device = { Package: ScreenGui, Session: string, IsReady: boolean, Orders: { Order } }

local Devices = {}

--- Reports in one message and lines in one report that are read.
local MAX_REPORTS = 50
local MAX_LINES = 100
local MAX_REASON = 300

local STATES: { [string]: boolean } =
	{ running = true, waiting = true, connected = true, finished = true, failed = true, stopped = true }
local KINDS: { [string]: boolean } = { print = true, warn = true, error = true, result = true }

local devices: { [Player]: Device } = {}
local template = script.Parent.Package :: ScreenGui

--- Called with every report about code on a player's device. Set by Runs.
Devices.OnReport = nil :: ((player: Player, id: number, report: Report) -> ())?

local function deliver(player: Player, playerGui: Instance): Device
	local package = template:Clone()
	package.Name = "KeystoneCode"
	for _, module in { "LumenVM", "Licence" } do
		(Server :: any).Lumen[module]:Clone().Parent = package
	end
	local session = HttpService:GenerateGUID(false)
	package:SetAttribute("Session", session)
	package:SetAttribute("Size", #package:GetDescendants());
	(package :: any).Runner.Enabled = true
	Guard.ProtectCopy(package)
	local device: Device = { Package = package, Session = session, IsReady = false, Orders = {} }
	devices[player] = device
	package.Parent = playerGui
	return device
end

--- Sends code to a player's device. Returns false when their interface isn't there yet.
function Devices.Run(player: Player, order: Order): boolean
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui or player.Parent ~= Players then
		return false
	end
	local device = devices[player]
	if not device or device.Package.Parent ~= playerGui then
		device = deliver(player, playerGui)
	end
	if device.IsReady then
		Network.Push(player, "coderun", order)
	else
		table.insert(device.Orders, order)
	end
	return true
end

--- Asks a device to stop code. See Remove for one that doesn't. Returns true when the code was never sent.
function Devices.Stop(player: Player, id: number, reason: string): boolean
	local device = devices[player]
	if device then
		for index, order in device.Orders do
			if order.Id == id then
				table.remove(device.Orders, index)
				return true
			end
		end
	end
	Network.Push(player, "codestop", { Id = id, Reason = reason })
	return false
end

function Devices.SetLimits(player: Player, id: number, limits: any)
	Network.Push(player, "codelimits", { Id = id, Limits = limits })
end

--- Takes the package away, which ends everything it runs there: Roblox stops the threads and
--- connections of a script that is destroyed.
function Devices.Remove(player: Player)
	local device = devices[player]
	if device then
		devices[player] = nil
		device.Package:Destroy()
	end
end

--- Reads one report. Returns nil when it isn't one.
local function read(entry: any): Report?
	if type(entry) ~= "table" or not STATES[entry.State] or type(entry.Lines) ~= "table" then
		return nil
	end
	local steps, omitted = entry.Steps, entry.Omitted
	if type(steps) ~= "number" or type(omitted) ~= "number" then
		return nil
	end
	local lines: { Text.Line } = {}
	for index = 1, MAX_LINES do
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
	return {
		State = entry.State,
		Reason = if type(entry.Reason) == "string"
			then string.sub(Text.Clean(entry.Reason), 1, MAX_REASON)
			else nil,
		-- Also turns nan into 0.
		Steps = if steps >= 0 and steps < 1e15 then math.floor(steps) else 0,
		Omitted = if omitted >= 0 and omitted < 1e9 then math.floor(omitted) else 0,
		Lines = lines,
		Over = entry.Over == true,
	}
end

local function onRequest(player: Player, action: unknown, payload: unknown): any
	local device = devices[player]
	if not device then
		return { Ok = false, Message = "Unknown request." }
	elseif action == "ready" then
		if payload ~= device.Session or device.IsReady then
			return { Ok = false, Message = "Unknown request." }
		end
		device.IsReady = true
		local orders = device.Orders
		device.Orders = {}
		return { Ok = true, Orders = orders }
	elseif action == "report" and type(payload) == "table" then
		for index = 1, MAX_REPORTS do
			local entry = (payload :: any)[index]
			local report = read(entry)
			if not report then
				break
			end
			local onReport = Devices.OnReport
			if onReport and type(entry.Id) == "number" then
				onReport(player, entry.Id, report)
			end
		end
		return { Ok = true }
	end
	return { Ok = false, Message = "Unknown request." }
end

function Devices.Start()
	Network.Handle("code", onRequest)
	Players.PlayerRemoving:Connect(function(player)
		devices[player] = nil
	end)
end

return Devices
