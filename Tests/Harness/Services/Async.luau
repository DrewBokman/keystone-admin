--!nocheck
-- Things every web-backed service shares: latency, failure injection and paged results.
local Context = require("../Context")
local Instances = require("../Instances")
local World = require("../World")

World.extend({
	setup = function(world)
		-- Virtual seconds that a web call takes.
		world.latency = world.options.latency or 0.05
		-- Calls that should fail: world.failing["Players.BanAsync"] = true, or a message instead of true.
		world.failing = {}
	end,
})

--- Takes the time of a web call, then fails if the test asked for that.
function World:async(name: string)
	self.scheduler:wait(self.latency)
	local failure = self.failing[name] or self.failing[name:match("^%w+")]
	if failure then
		Context.throw(
			if type(failure) == "string" then failure else `HTTP 500 (Internal Server Error) in {name}`
		)
	end
end

--- Creates a Pages object over a list.
function World:pages(className: string, items: { any }, pageSize: number)
	local record = Instances.create(self, className)
	record.items = items
	record.pageSize = pageSize
	record.page = 1
	record.props.IsFinished = #items <= pageSize
	return record.proxy
end

local function advance(record, world)
	if record.props.IsFinished then
		Context.throw("No pages to advance to")
	end
	world:async("Pages.AdvanceToNextPageAsync")
	record.page += 1
	record.props.IsFinished = record.page * record.pageSize >= #record.items
end
Instances.define("methods", "Pages", {
	GetCurrentPage = function(record)
		local first = (record.page - 1) * record.pageSize + 1
		return table.move(record.items, first, math.min(#record.items, first + record.pageSize - 1), 1, {})
	end,
	AdvanceToNextPageAsync = advance,
})

return nil
