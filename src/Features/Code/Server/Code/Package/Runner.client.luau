--!strict
--[[
	Runs one piece of code on the device of a player. The server puts this package into their PlayerGui for
	every run, see Server/Code/Devices, and takes it away when the run is over.

	The code comes as the answer to a request that only works once, so that other code on the device isn't
	told what it is. The same answer has the key that reports about this run need. What they say is only
	shown to whoever ran the code.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local package = script.Parent :: Instance

--- Seconds between two looks at the code.
local INTERVAL = 0.25
--- Seconds between two reports without any news except the steps.
local STEPS_INTERVAL = 1
--- Seconds to wait after the server didn't take a report, and how often to ask for the code.
local RETRY = 1
local MAX_TRIES = 10

type Order = { Id: number, Bytecode: buffer, Name: string, Limits: any }

-- This starts as soon as it arrives, which can be before the modules do.
while #package:GetDescendants() < (package:GetAttribute("Size") :: number? or 0) do
	package.DescendantAdded:Wait()
end
local session = package:GetAttribute("Session")
package:SetAttribute("Session", nil)

local Execution = require(package:FindFirstChild("Execution") :: ModuleScript) :: any
local Text = require(package:FindFirstChild("Text") :: ModuleScript) :: any
local holder = (package.Parent :: Instance):WaitForChild(package:GetAttribute("Holder") :: string)
local LumenVM = require(holder:WaitForChild("LumenVM") :: ModuleScript) :: any

local keystone = ReplicatedStorage:WaitForChild(package:GetAttribute("Home") :: string)
local push = keystone:WaitForChild(package:GetAttribute("Push") :: string) :: RemoteEvent
local request = keystone:WaitForChild(package:GetAttribute("Request") :: string) :: RemoteFunction

local player = Players.LocalPlayer
local execution: any = nil
local order: Order
--- What the server said about runs before this one had its code.
local early: { [number]: { Stop: string?, Limits: any } } = {}

push.OnClientEvent:Connect(function(kind: string, payload: any)
	if kind ~= "codestop" and kind ~= "codelimits" then
		return
	elseif not order then
		early[payload.Id] = early[payload.Id] or {}
		early[payload.Id].Stop = payload.Reason or early[payload.Id].Stop
		early[payload.Id].Limits = payload.Limits or early[payload.Id].Limits
	elseif payload.Id == order.Id and execution then
		if kind == "codestop" then
			execution:Stop(payload.Reason)
		else
			execution:SetLimits(payload.Limits)
		end
	end
end)

--- Whether something is in a container that Keystone put into PlayerGui. They all have the number of what is in them.
local function isDelivered(instance: Instance): boolean
	local gui = instance:FindFirstAncestorOfClass("ScreenGui")
	return gui ~= nil and gui.Parent == package.Parent and gui:GetAttribute("Size") ~= nil
end

--- Keystone's own modules, and those of other runs, are nothing for code. A path would be read from this script, and
--- lead to them.
local function requireFor(module: any): any
	if type(module) == "string" then
		error("Code can't require a path. Give it the ModuleScript", 2)
	elseif typeof(module) == "Instance" then
		local instance = module :: Instance
		local isOwn = instance:IsDescendantOf(keystone)
			or instance:IsDescendantOf(holder)
			or isDelivered(instance)
		if isOwn then
			error("Code can't use Keystone's modules", 2)
		end
	end
	return (require :: any)(module)
end

local function send(...: any): any
	local ok, answer = pcall(request.InvokeServer, request, "code", ...)
	return if ok and type(answer) == "table" and answer.Ok then answer else nil
end

local answer: any = nil
for _ = 1, MAX_TRIES do
	answer = send("ready", session)
	if answer then
		break
	end
	task.wait(RETRY)
end
if not answer then
	return
end
order = answer.Order
local key: string = answer.Key

local made, problem = Execution.new({
	Lumen = LumenVM,
	Bytecode = buffer.tostring(order.Bytecode),
	Name = order.Name,
	Limits = order.Limits,
	Globals = { player = player, character = player.Character, require = requireFor },
})
if not made then
	send("report", key, {
		State = "failed",
		Steps = 0,
		Lines = { { Kind = "error", Text = tostring(problem) } },
		Omitted = 0,
		Over = true,
	})
	return
end
execution = made
-- Whichever of the two the server's Destroy arrives as.
package.Destroying:Connect(function()
	execution:Stop("It was taken away.")
end)
package.AncestryChanged:Connect(function()
	if not package:IsDescendantOf(game) then
		execution:Stop("It was taken away.")
	end
end)
local before = early[order.Id]
if before and before.Limits then
	execution:SetLimits(before.Limits)
end
if before and before.Stop then
	execution:Stop(before.Stop)
end
execution:Start()

--- Output that the server doesn't have yet, and how much before it was left out.
local lines: { any } = {}
local omitted = 0
local lastState = ""
local lastSent = -math.huge
while true do
	local state = execution:Look()
	local isOver = execution:IsOver()
	local new, missed = execution:Take()
	table.move(new, 1, #new, #lines + 1, lines)
	omitted += missed + Text.Trim(lines, Text.MAX_LINES)
	if isOver or state ~= lastState or #lines > 0 or os.clock() - lastSent >= STEPS_INTERVAL then
		local sent, count = table.clone(lines), omitted
		local isTaken = send("report", key, {
			State = state,
			Reason = execution.Reason,
			Steps = execution:Steps(),
			Lines = sent,
			Omitted = count,
			Over = isOver,
		}) ~= nil
		if isTaken then
			lines, omitted, lastState, lastSent = {}, 0, state, os.clock()
			if isOver then
				break
			end
		else
			task.wait(RETRY)
		end
	end
	task.wait(INTERVAL)
end
