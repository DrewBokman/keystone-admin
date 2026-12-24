--!strict
--- Tells people about mistakes in code while they write it. Nothing is run.

local Players = game:GetService("Players")

local Budget = require(script.Parent.Budget)
local CodeLimits = require(script.Parent.Parent.Parent.Shared.CodeLimits)
local Runs = require(script.Parent.Runs)

export type Mistake = {
	Line: number,
	Message: string,
	--- It wasn't checked, because the last time was only a moment ago.
	Throttled: boolean?,
}

local Syntax = {}

--- Characters that one person can have checked at once, and per second. Apart from what they can run, so
--- that writing code never keeps them from running it.
local MOST, RATE = CodeLimits.MAX_CHECKED * 2, 20000
--- What a check counts as at least.
local LEAST = 2000

local budgets: { [Player]: Budget.Budget } = {}

--- The first mistake in some code, or nil. The caller must have checked that they may run code.
function Syntax.Check(player: Player, source: string): Mistake?
	if #source > CodeLimits.MAX_CHECKED then
		return nil
	end
	local budget = budgets[player] or Budget.new(MOST, RATE)
	budgets[player] = budget
	if budget:Take(math.max(LEAST, #source)) > 0 then
		return { Line = 1, Message = "", Throttled = true }
	end
	local bytecode, problem, line = Runs.Compile(source, "code")
	if bytecode then
		return nil
	end
	return { Line = line or 1, Message = problem or "It doesn't compile." }
end

Players.PlayerRemoving:Connect(function(player)
	budgets[player] = nil
end)

return Syntax
