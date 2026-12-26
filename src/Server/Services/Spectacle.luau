--!strict
--[[
	A show in the sky that everybody sees, and of which there is one at a time. The server only sends what it is made of and when it
	began, and each device plays it by the shared clock, so whoever joins in the middle sees that moment. Its name is also the one of
	the state for Undo.

		local show = Spectacle.new("Eclipse", 4)      -- the client effect, and seconds in which it goes away when stopped
		show:Start({ Seconds = 30 }, 60, {            -- what devices get, and seconds until it is over
			Every = 0.5,
			Step = function(t, left) ... end,         -- while it lasts, with what is left of it once it has been stopped
			Done = function() ... end,                -- once, however it ends
		})
		show:Stop()                                   -- lets it go away, or false when there is none
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Network = require(Server.Network)
local States = require(Server.Services.Undo.States)
local Signal = require(Server.Parent.Shared.Signal)

export type Acts = {
	Every: number,
	Step: (t: number, left: number) -> (),
	Done: () -> (),
}
type Current = { Params: { [string]: any }, Acts: Acts, Thread: thread? }

local Spectacle = {}
Spectacle.__index = Spectacle

--- Fires when a command has set the time of day, with the hours, also when it was that time already.
Spectacle.ClockSet = Signal.new() :: Signal.Signal<number>

type Fields = { _effect: string, _stop: number, _current: Current? }
export type Spectacle = typeof(setmetatable({} :: Fields, Spectacle))

function Spectacle.new(effect: string, stop: number): Spectacle
	local self: Spectacle = setmetatable({ _effect = effect, _stop = stop } :: Fields, Spectacle)
	Players.PlayerAdded:Connect(function(player)
		self:_show(player)
	end)
	-- Undoing doesn't wait until it has gone away by itself.
	States.DefineShow(effect, function(): any
		return if self:IsOn() then self._current else nil
	end, function(): any
		self:Finish()
		return nil
	end)
	return self
end

function Spectacle._show(self: Spectacle, player: Player)
	local current = self._current
	if current then
		-- Without an attribute, since it is nothing that a player has.
		Effects.StartOnClient(player, self._effect, current.Params, true)
	end
end

--- Whether there is one that nobody has stopped.
function Spectacle.IsOn(self: Spectacle): boolean
	local current = self._current
	return current ~= nil and not current.Params.Ends
end

--- Ends it at once, for everyone.
function Spectacle.Finish(self: Spectacle)
	local current = self._current
	if not current then
		return
	end
	self._current = nil
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, self._effect)
	end
	if current.Thread and current.Thread ~= coroutine.running() then
		task.cancel(current.Thread)
	end
	current.Acts.Done()
end

--- Instead of what is left of one that was stopped. Its beginning is added to the params.
function Spectacle.Start(self: Spectacle, params: { [string]: any }, over: number, acts: Acts)
	self:Finish()
	params.At = Workspace:GetServerTimeNow()
	local current: Current = { Params = params, Acts = acts }
	self._current = current
	for _, player in Players:GetPlayers() do
		self:_show(player)
	end
	-- After that, since it ends at once if its first step goes wrong.
	current.Thread = task.spawn(function()
		while self._current == current do
			local t = Workspace:GetServerTimeNow() - params.At
			local left = if params.Ends then 1 - (params.At + t - params.Ends) / self._stop else 1
			if t > over or left <= 0 then
				break
			end
			-- Whatever goes wrong, it has to end, and there has to be a next one.
			local worked, problem = pcall(acts.Step, t, math.min(left, 1))
			if not worked then
				warn(`[Keystone] The {string.lower(self._effect)} ended early: {problem}`)
				break
			end
			task.wait(acts.Every)
		end
		if self._current == current then
			self:Finish()
		end
	end)
end

function Spectacle.Stop(self: Spectacle): boolean
	local current = self._current
	if not current or current.Params.Ends then
		return false
	end
	-- Whoever joins now is told as well.
	current.Params.Ends = Workspace:GetServerTimeNow()
	for _, player in Players:GetPlayers() do
		if Effects.Has(player, self._effect) then
			Network.Push(player, "effectData", {
				Name = self._effect,
				Data = { Ends = current.Params.Ends },
			})
		end
	end
	return true
end

return Spectacle
