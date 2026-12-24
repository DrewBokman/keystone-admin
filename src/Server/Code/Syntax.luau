--!strict
--- Tells people about mistakes in code while they write it. Nothing is run.

local Players = game:GetService("Players")

local Runs = require(script.Parent.Runs)

export type Mistake = {
	Line: number,
	Message: string,
	--- It wasn't checked, because the last time was only a moment ago.
	Throttled: boolean?,
}

local Syntax = {}

--- Compiling longer code would hold up the server every time someone stops typing.
Syntax.MAX_LENGTH = 30000

--- Seconds between two checks for one player.
local INTERVAL = 0.2

local lastChecks: { [Player]: number } = {}

--- The first mistake in some code, or nil. The caller must have checked that they may run code.
function Syntax.Check(player: Player, source: string): Mistake?
	if #source > Syntax.MAX_LENGTH then
		return nil
	end
	local now = os.clock()
	if now - (lastChecks[player] or -math.huge) < INTERVAL then
		return { Line = 1, Message = "", Throttled = true }
	end
	lastChecks[player] = now
	local bytecode, problem, line = Runs.Compile(source, "code")
	if bytecode then
		return nil
	end
	return { Line = line or 1, Message = problem or "It doesn't compile." }
end

Players.PlayerRemoving:Connect(function(player)
	lastChecks[player] = nil
end)

return Syntax
