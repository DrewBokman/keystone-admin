--!strict
--[[
	How many reports somebody can still send: three at once, then one every two minutes, and one about the same player
	every ten minutes.

	It counts for the person and not for the server, so what is used goes along through shared memory, and joining another
	server doesn't start over. Without that memory each server counts for itself.
]]

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local MAP = "KeystoneReporters"
--- Reports that one player can send at once, and seconds until they can send one more.
local BURST = 3
local REGAIN_SECONDS = 120
--- Seconds until somebody can report the same player again. Longer than it takes to get all others back, so memory
--- holds it for that long.
local SAME_SECONDS = 600
--- Players somebody reported that are taken from memory.
local MAX_SAME = 20

export type Budget = {
	Tokens: number,
	--- By os.clock, like the times in Same, which are by user ID.
	Updated: number,
	Same: { [number]: number },
	--- While something of them is being sent.
	IsBusy: boolean,
}

local Budgets = {}

Budgets.REGAIN_SECONDS = REGAIN_SECONDS
Budgets.SAME_SECONDS = SAME_SECONDS

local map: MemoryStoreHashMap? = nil
local budgets: { [number]: Budget } = {}
--- Of whom it is known what they used in other servers, and whose own use the others know.
local loaded: { [number]: boolean } = {}
local isSaved: { [number]: boolean } = {}

--- What somebody may still send now, with what they got back since.
function Budgets.Get(userId: number): Budget
	local now = os.clock()
	local budget = budgets[userId]
	if not budget then
		budget = { Tokens = BURST, Updated = now, Same = {}, IsBusy = false }
		budgets[userId] = budget
	end
	budget.Tokens = math.min(BURST, budget.Tokens + (now - budget.Updated) / REGAIN_SECONDS)
	budget.Updated = now
	for target, at in budget.Same do
		if now - at >= SAME_SECONDS then
			budget.Same[target] = nil :: any
		end
	end
	return budget
end

--- Finds out once what somebody used in other servers. Yields the first time.
function Budgets.Load(userId: number)
	local store = map
	if not store or loaded[userId] then
		return
	end
	loaded[userId] = true
	local ok, raw = pcall(store.GetAsync, store, tostring(userId))
	if not ok or type(raw) ~= "table" then
		return
	end
	local budget = Budgets.Get(userId)
	local tokens, at = raw.Tokens, raw.At
	if type(tokens) == "number" and type(at) == "number" and tokens == tokens and at == at then
		local since = math.max(0, os.time() - at)
		budget.Tokens = math.clamp(tokens + since / REGAIN_SECONDS, 0, budget.Tokens)
	end
	local count = 0
	for target, moment in if type(raw.Same) == "table" then raw.Same else {} do
		local targetId = tonumber(target)
		if targetId and type(moment) == "number" and moment == moment and count < MAX_SAME then
			count += 1
			local since = math.max(0, os.time() - moment)
			if since < SAME_SECONDS then
				budget.Same[targetId] = os.clock() - since
			end
		end
	end
end

--- Takes one report about a target. Do that before anything yields, so that requests sent together can't share it.
function Budgets.Take(budget: Budget, target: number)
	budget.Tokens -= 1
	budget.Same[target] = os.clock()
end

--- Gives it back when nothing was sent after all.
function Budgets.GiveBack(budget: Budget, target: number)
	budget.Tokens = math.min(BURST, budget.Tokens + 1)
	budget.Same[target] = nil
end

--- Tells the other servers what somebody used. Yields.
function Budgets.Save(userId: number)
	local store = map
	if not store then
		return
	end
	isSaved[userId] = nil
	local budget = Budgets.Get(userId)
	local same = {}
	for target, at in budget.Same do
		same[tostring(target)] = os.time() - math.floor(os.clock() - at)
	end
	local entry = { Tokens = math.floor(budget.Tokens * 100) / 100, At = os.time(), Same = same }
	isSaved[userId] = pcall(store.SetAsync, store, tostring(userId), entry, SAME_SECONDS)
end

--- Forgets what others know as well when somebody left, and what is full again.
function Budgets.Leave(userId: number)
	if map and isSaved[userId] then
		-- They may use more of it elsewhere before they are back.
		budgets[userId] = nil
	end
	loaded[userId], isSaved[userId] = nil, nil
	for other in budgets do
		local budget = Budgets.Get(other)
		if
			not Players:GetPlayerByUserId(other)
			and budget.Tokens >= BURST
			and next(budget.Same) == nil
			and not budget.IsBusy
		then
			budgets[other] = nil
		end
	end
end

--- Deletes what is known about somebody, here and in memory. Returns whether that worked. Yields.
--- That others reported them stays in the memory of those until it runs out after SAME_SECONDS, since nothing tells who.
function Budgets.Erase(userId: number): boolean
	budgets[userId] = nil
	for _, budget in budgets do
		budget.Same[userId] = nil :: any
	end
	local store = map
	return store == nil or pcall(store.RemoveAsync, store, tostring(userId))
end

--- Called once.
function Budgets.Start()
	if game.GameId ~= 0 and not RunService:IsStudio() then
		map = MemoryStoreService:GetHashMap(MAP)
	end
end

return Budgets
