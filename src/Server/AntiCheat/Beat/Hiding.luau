--!strict
--[[
	Whether the scripts on players' devices leave PlayerGui.

	A script that starts on a device takes itself out of the DataModel and puts its remotes into ReplicatedStorage. So
	what empties PlayerGui doesn't reach it, and what lists PlayerGui doesn't see it. Nothing is changed for the server or
	anyone else, where its container stays in PlayerGui. This hides it from a simple look only: tools that list what is
	outside of the DataModel still find it. What counts is that the server notices when it doesn't answer.

	Whether Roblox lets each of them go on that way can only be seen in a real game. So when one doesn't, the next copy
	for that slot is told to stay, for as long as the player is in this server. That happens once and counts for nothing.
	A copy that never even said that it leaves was most likely removed before it could, so one more may try, once as well.
	Everything after it has the usual rules, so whoever makes a script stop only gets back to these. When it happens to
	several players, and to no fewer than those for whom it works, nobody else's leaves any more.
]]

local Types = require(script.Parent.Parent.Types)

type Slot = Types.Slot

local Hiding = {}

--- Set this to false to have all scripts stay in PlayerGui.
Hiding.IsOn = true

--- Players for whom it has to fail until the server stops trying.
local MAX_FAILED = 3

--- By script and user ID, whether it works outside of PlayerGui.
local results: { [Slot]: { [number]: boolean } } = {}

--- Whether a new copy of a script may leave PlayerGui on somebody's device.
function Hiding.May(userId: number, slot: Slot): boolean
	local failed, fine = 0, 0
	for _, isFine in results[slot] or {} do
		if isFine then
			fine += 1
		else
			failed += 1
		end
	end
	local hasFailed = results[slot] ~= nil and results[slot][userId] == false
	return Hiding.IsOn and not hasFailed and (failed < MAX_FAILED or failed < fine)
end

--- Notes that a script answers from outside of PlayerGui.
function Hiding.NoteFine(userId: number, slot: Slot)
	results[slot] = results[slot] or {}
	if results[slot][userId] == nil then
		results[slot][userId] = true
	end
end

--- Notes that a script stopped outside of PlayerGui, although the next one started in there.
function Hiding.NoteFailed(userId: number, slot: Slot)
	results[slot] = results[slot] or {}
	results[slot][userId] = false
end

return Hiding
