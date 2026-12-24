--!strict
--[[
	Runs code on the device of a player. The server puts this package into their PlayerGui when someone
	runs code there for the first time, see Server/Code/Devices.

	It only takes code from Keystone's Push remote, which nobody but the server can send with. What it
	sends back is only shown to whoever ran the code.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local package = script.Parent :: Instance

--- Seconds between two looks at what is running here.
local INTERVAL = 0.25
--- Seconds between two reports about code without any news except its steps.
local STEPS_INTERVAL = 1

type Order = { Id: number, Bytecode: buffer, Name: string, Limits: any }

-- This starts as soon as it arrives, which can be before the modules do.
while #package:GetDescendants() < (package:GetAttribute("Size") :: number? or 0) do
	package.DescendantAdded:Wait()
end

local Execution = require(package:FindFirstChild("Execution") :: ModuleScript) :: any
local LumenVM = require(package:FindFirstChild("LumenVM") :: ModuleScript) :: any

local keystone = ReplicatedStorage:WaitForChild("Keystone")
local push = keystone:WaitForChild("Push") :: RemoteEvent
local request = keystone:WaitForChild("Request") :: RemoteFunction

local player = Players.LocalPlayer
local executions: { [number]: any } = {}
--- The state that was last reported, and when.
local reported: { [number]: { State: string, At: number } } = {}
local isLooping = false

--- One report about everything that has news. Returns whether anything is left to watch.
local function report(): boolean
	local entries = {}
	for id, execution in executions do
		local state = execution:Look()
		local lines, omitted = execution:Take()
		local last = reported[id]
		local isNew = not last or last.State ~= state or #lines > 0
		if isNew or os.clock() - last.At >= STEPS_INTERVAL then
			reported[id] = { State = state, At = os.clock() }
			table.insert(entries, {
				Id = id,
				State = state,
				Reason = execution.Reason,
				Steps = execution:Steps(),
				Lines = lines,
				Omitted = omitted,
				Over = execution:IsOver(),
			})
		end
		if execution:IsOver() then
			executions[id], reported[id] = nil, nil
		end
	end
	if #entries > 0 then
		task.spawn(pcall, request.InvokeServer, request, "code", "report", entries)
	end
	return next(executions) ~= nil
end

local function watch()
	if isLooping then
		return
	end
	isLooping = true
	task.spawn(function()
		while report() do
			task.wait(INTERVAL)
		end
		isLooping = false
	end)
end

local function start(order: Order)
	if executions[order.Id] then
		return
	end
	local execution, problem = Execution.new({
		Lumen = LumenVM,
		Bytecode = buffer.tostring(order.Bytecode),
		Name = order.Name,
		Limits = order.Limits,
		Globals = { player = player, character = player.Character },
	})
	if execution then
		executions[order.Id] = execution
		execution:Start()
		watch()
	else
		request:InvokeServer("code", "report", {
			{
				Id = order.Id,
				State = "failed",
				Steps = 0,
				Lines = { { Kind = "error", Text = tostring(problem) } },
				Omitted = 0,
				Over = true,
			},
		})
	end
end

push.OnClientEvent:Connect(function(kind: string, payload: any)
	if kind == "coderun" then
		start(payload)
	elseif kind == "codestop" then
		local execution = executions[payload.Id]
		if execution then
			execution:Stop(payload.Reason)
			watch()
		end
	elseif kind == "codelimits" then
		local execution = executions[payload.Id]
		if execution then
			execution:SetLimits(payload.Limits)
		end
	end
end)

-- Everything that was sent before this was listening.
local ok, orders = pcall(request.InvokeServer, request, "code", "ready", package:GetAttribute("Session"))
if ok and type(orders) == "table" and orders.Ok then
	for _, order in orders.Orders do
		task.spawn(start, order)
	end
end
