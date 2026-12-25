--!strict
--[[
	Runs what rolls over the whole map: floods, tsunamis and avalanches. It tells every device to play the show by the shared clock,
	also whoever joins in the middle, lets Services/Water do what happens to people meanwhile, and ends all of it.

		local busy = Surges.WhyBusy()
		Surges.Begin({ Effect = "Flood", Called = "a flood", Stop = "stopflood", Params = params, Over = 60, Water = water })
		Surges.Stop("Flood")

	There is only ever one of them. Two would carry the same people two ways at once, and one more of them is more than a phone
	can draw.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local FloodTimeline = require(Server.Parent.Shared.FloodTimeline)
local Network = require(Server.Network)
local States = require(script.Parent.Undo.States)
local Water = require(script.Parent.Water)

export type Show = {
	--- The effect of the devices, what it is called in a sentence, and the command that stops it.
	Effect: string,
	Called: string,
	Stop: string,
	--- What devices get. At is the server time at which it begins. Ends is set when somebody stops it.
	Params: { [string]: any },
	--- Seconds until nothing is left of it.
	Over: number,
	Water: Water.Water,
}
type Running = Show & { Thread: thread? }

local Surges = {}

--- The effects there are. Each is a state of its own for Undo.
local EFFECTS = { "Flood", "Tsunami", "Avalanche" }

local current: Running? = nil

local function show(player: Player, running: Running)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, running.Effect, running.Params, true)
end

--- Ends it for everyone at once.
local function finish()
	local running = current
	if not running then
		return
	end
	current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, running.Effect)
	end
	if not running.Params.Ends then
		running.Water:Stop()
	end
	if running.Thread and running.Thread ~= coroutine.running() then
		task.cancel(running.Thread)
	end
end

--- Does what is due until it is over.
local function play(running: Running)
	local params = running.Params
	while true do
		local now = Workspace:GetServerTimeNow()
		if now - params.At > running.Over or params.Ends then
			break
		end
		-- Whatever goes wrong with one person or copy, there has to be a next one.
		local worked, problem = pcall(running.Water.Step, running.Water, now - params.At)
		if not worked then
			warn(`[Keystone] {running.Effect} ended early: {problem}`)
			break
		end
		task.wait(Water.TICK)
	end
	if not params.Ends then
		finish()
	end
end

--- Why there can't be one right now, as a sentence for whoever asked, or nil. One that was stopped is as good as gone.
function Surges.WhyBusy(): string?
	local running = current
	if not running or running.Params.Ends then
		return nil
	end
	return `There is {running.Called} already. Wait until it is over, or use {running.Stop}.`
end

--- Begins one for everyone. What is left of a stopped one goes at once.
function Surges.Begin(options: Show)
	finish()
	local running: Running = options :: any
	current = running
	for _, player in Players:GetPlayers() do
		show(player, running)
	end
	-- After that, since it ends at once if its first step goes wrong.
	running.Thread = task.spawn(play, running)
end

--- Lets it fade for everyone. False when there is none of that kind.
function Surges.Stop(effect: string): boolean
	local running = current
	if not running or running.Effect ~= effect or running.Params.Ends then
		return false
	end
	local params = running.Params
	-- Whoever joins now is told as well.
	params.Ends = Workspace:GetServerTimeNow()
	for _, player in Players:GetPlayers() do
		if Effects.Has(player, effect) then
			Network.Push(player, "effectData", { Name = effect, Data = { Ends = params.Ends } })
		end
	end
	running.Water:Stop()
	task.delay(FloodTimeline.STOP, function()
		if current == running then
			finish()
		end
	end)
	return true
end

for _, effect in EFFECTS do
	States.DefineShow(effect, function()
		return if current and current.Effect == effect then current else nil
	end, finish)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

return Surges
