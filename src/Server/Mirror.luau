--!strict
--[[
	Keeps this server's copy of one key of the data store up to date, for what all servers use and any of them can change.

		local mirror = Mirror.New("warps_123", function(saved)
			...                      -- goes by what is saved, or by nil when there is nothing
		end)
		mirror.Start()               -- reads it now, and every few minutes in case a message was lost
		Bus.On("warps", mirror.Load) -- another server says that it changed
		mirror.Update(transform)     -- this server changes it

	Answers can come in another order than what they tell of happened. A read that began before something was saved here is
	thrown away, and when something else arrived while this server was saving, it reads again to know what is newest.
]]

local Store = require(script.Parent.Store)

local RETRY_SECONDS = 30
--- Seconds between two reads without any message, and by how much of that it varies.
local POLL_SECONDS = 300
local POLL_SPREAD = 0.2

export type Mirror = {
	--- Reads it again. When that is going on already, once more after that. Returns whether it worked. Yields.
	Load: () -> boolean,
	--- Changes it as Store.Update does, and goes by the result. Not when the transform returned nil, since nothing is
	--- saved then. Returns whether it worked. Yields.
	Update: (transform: (current: any) -> any, userId: number?) -> boolean,
	--- Whether it has been read or saved. Until then nobody knows what there is.
	IsLoaded: () -> boolean,
	--- Reads it now, trying again until that works, and then every few minutes. Doesn't wait for it.
	Start: () -> (),
}

local Mirror = {}

--- `use` is called with what is saved: after it was read for the first time, whenever a read found something else, and
--- after this server saved. It must not yield or change what it gets.
function Mirror.New(key: string, use: (saved: any) -> ()): Mirror
	local latest: any = nil
	local isLoaded = false
	local isLoading, isLoadWanted = false, false
	--- Whether the last read worked.
	local isReachable = false
	--- Go up when this server saved, and with everything that it goes by from then on.
	local revision, adoptions = 0, 0

	local function adopt(saved: any)
		latest, isLoaded = saved, true
		adoptions += 1
		use(saved)
	end

	local function load(): boolean
		if isLoading then
			isLoadWanted = true
			while isLoading do
				task.wait()
			end
			return isReachable
		end
		isLoading = true
		local ok: boolean, saved: any = false, nil
		repeat
			isLoadWanted = false
			local before = revision
			ok, saved = Store.Get(key)
		until not isLoadWanted and (not ok or before == revision)
		isLoading, isReachable = false, ok
		if ok and not (isLoaded and Store.IsSame(saved, latest)) then
			adopt(saved)
		end
		return ok
	end

	return {
		Load = load,
		Update = function(transform, userId)
			local before = adoptions
			local isChange = false
			local ok, saved = Store.Update(key, function(current)
				local wanted = transform(current)
				isChange = wanted ~= nil
				return wanted
			end, userId)
			if ok and isChange then
				revision += 1
				if adoptions == before then
					adopt(saved)
				else
					-- What came in meanwhile can be older than this or newer.
					load()
				end
			end
			return ok
		end,
		IsLoaded = function()
			return isLoaded
		end,
		Start = function()
			task.spawn(function()
				while not load() do
					task.wait(RETRY_SECONDS)
				end
				while true do
					task.wait(POLL_SECONDS * (1 + (math.random() * 2 - 1) * POLL_SPREAD))
					-- In a thread of its own, so that an error in it doesn't end this.
					task.spawn(load)
				end
			end)
		end,
	}
end

return Mirror
