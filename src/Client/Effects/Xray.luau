--!strict
--[[
	Makes the map see-through on this device. Params: Transparency.

	It only uses LocalTransparencyModifier, which exists for this: it adds to the transparency of a
	part, which stays untouched and can go on changing. Characters are left alone.

	Large maps are handled a bit per frame, both when it starts and when it ends. Starting again in
	between carries on from where things are.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

--- Seconds of each frame that may go into it.
local BUDGET = 0.002
--- Instances handled between two looks at the clock.
local BATCH = 50

--- A modifier that was changed: what it was, and what it was set to.
type Change = { Original: number, Written: number }

--- By part, and by decal: those are as solid as their part and have a modifier of their own.
local changes: { [Instance]: Change } = {}
--- Parts of the tree that are still to be walked through.
local branches: { Instance } = {}
--- Instances that were added since.
local arrivals: { Instance } = {}
--- What modifiers are being set to, or nil while everything goes back.
local wanted: number? = nil

local working: RBXScriptConnection? = nil
local arriving: RBXScriptConnection? = nil
local leaving: RBXScriptConnection? = nil

local function restore(instance: Instance)
	local change = changes[instance]
	if change then
		changes[instance] = nil
		-- Anything else means that the game has set its own since.
		local target = instance :: any
		if math.abs(target.LocalTransparencyModifier - change.Written) < 0.001 then
			target.LocalTransparencyModifier = change.Original
		end
	end
end

local function fade(instance: Instance, value: number)
	local isPart = instance:IsA("BasePart") and not instance:IsA("Terrain")
	if not isPart and not instance:IsA("Decal") then
		return
	end
	restore(instance)
	local target = instance :: any
	local original: number = target.LocalTransparencyModifier
	-- Something the game hides stays hidden.
	local written = math.max(original, value)
	target.LocalTransparencyModifier = written
	changes[instance] = { Original = original, Written = written }
end

local function isCharacter(instance: Instance): boolean
	return instance:IsA("Model") and instance:FindFirstChildOfClass("Humanoid") ~= nil
end

--- Whether an instance belongs to someone, including what they wear and hold.
local function isInCharacter(instance: Instance): boolean
	local model = instance:FindFirstAncestorOfClass("Model")
	while model do
		if isCharacter(model) then
			return true
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return false
end

local function visit(value: number)
	local arrival = table.remove(arrivals)
	if arrival then
		if arrival:IsA("Humanoid") and arrival.Parent then
			-- The body can arrive first, and then didn't look like one.
			for _, instance in arrival.Parent:GetDescendants() do
				restore(instance)
			end
		elseif arrival:IsDescendantOf(Workspace) and not isInCharacter(arrival) then
			fade(arrival, value)
		end
		return
	end
	local branch = table.remove(branches)
	if branch and not isCharacter(branch) and branch:IsDescendantOf(Workspace) then
		fade(branch, value)
		for _, child in branch:GetChildren() do
			table.insert(branches, child)
		end
	end
end

local function finish()
	if working then
		working:Disconnect()
		working = nil
	end
	if not wanted and leaving then
		leaving:Disconnect()
		leaving = nil
	end
end

--- Puts things back until a frame's time is used up. Returns whether that was all.
local function restoreSome(started: number): boolean
	local handled = 0
	-- In one go through the table. Finding its first entry anew each time would pass over all that were removed.
	for instance in changes do
		restore(instance)
		handled += 1
		if handled % BATCH == 0 and os.clock() - started > BUDGET then
			return false
		end
	end
	return true
end

--- Does as much as fits in a frame.
local function work()
	local started = os.clock()
	local value = wanted
	if not value then
		if restoreSome(started) then
			finish()
		end
		return
	end
	repeat
		for _ = 1, BATCH do
			if #arrivals == 0 and #branches == 0 then
				finish()
				return
			end
			visit(value)
		end
	until os.clock() - started > BUDGET
end

local function resume()
	if not working then
		working = RunService.Heartbeat:Connect(work)
	end
end

return function(params: { [string]: any }): () -> ()
	wanted = params.Transparency
	branches = Workspace:GetChildren()
	arrivals = {}
	arriving = Workspace.DescendantAdded:Connect(function(instance)
		table.insert(arrivals, instance)
		resume()
	end)
	if not leaving then
		-- What is streamed out or destroyed isn't kept in memory, and is itself again if it returns.
		leaving = Workspace.DescendantRemoving:Connect(restore)
	end
	resume()

	return function()
		wanted = nil
		branches, arrivals = {}, {}
		if arriving then
			arriving:Disconnect()
			arriving = nil
		end
		resume()
		work()
	end
end
