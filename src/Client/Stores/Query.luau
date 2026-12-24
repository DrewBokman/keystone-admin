--!strict
--[[
	Data from the server that a page shows, with whether it is loading and what went wrong.

		local bans = Query.new("bans")
		bans.Load({ Page = 2 })
		bans.Data:observe(function(data) ... end)

	The last answer stays while a newer one loads, so a page never goes blank in between. Only the
	latest request counts: an answer to an earlier one is ignored.
]]

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local State = require(Client.Core.State)

export type Params = { [string]: any }

export type Query = {
	--- The latest answer, or nil before the first.
	Data: State.State<any?>,
	--- Why the latest request failed, or nil.
	Problem: State.State<string?>,
	Loading: State.State<boolean>,
	--- Asks the server, with the parameters of last time unless others are given.
	Load: (params: Params?) -> (),
	--- The same after a short pause, for searching while someone types.
	LoadSoon: (params: Params) -> (),
	--- Forgets the answer, so that something else doesn't show under it.
	Clear: () -> (),
}

--- Seconds without another key press before a search is sent.
local PAUSE = 0.25

local Query = {}

--- Lives as long as the client.
function Query.new(name: string): Query
	local data = State.value(nil :: any?)
	local problem = State.value(nil :: string?)
	local loading = State.value(false)
	local last: Params = {}
	--- Counts requests, to tell the latest one apart.
	local latest = 0

	local function load(params: Params?)
		last = params or last
		latest += 1
		local own = latest
		loading:set(true)
		task.spawn(function()
			local ok, answer = Net.Query(name, last)
			if own ~= latest then
				return
			end
			State.batch(function()
				loading:set(false)
				problem:set(if ok then nil else answer)
				if ok then
					data:set(answer)
				end
			end)
		end)
	end

	return {
		Data = data,
		Problem = problem,
		Loading = loading,
		Load = load,
		LoadSoon = function(params)
			last = params
			latest += 1
			local own = latest
			loading:set(true)
			task.delay(PAUSE, function()
				if own == latest then
					load(params)
				end
			end)
		end,
		Clear = function()
			latest += 1
			State.batch(function()
				data:set(nil)
				problem:set(nil)
				loading:set(false)
			end)
		end,
	}
end

return Query
