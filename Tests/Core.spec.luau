-- States, scopes, instances and lists: what every part of the interface is built on.
local Harness = require("./Harness")

local test = Harness.test

--- A client, and a function that requires modules of Client/Core.
local function start()
	local world = Harness.new({ creatorId = 1 })
	world:bootServer()
	local client = world:bootClient(world:addPlayer({ Name = "Ada", UserId = 1 }))
	world:run(1)
	return world,
		client,
		function(name)
			return client:require(world.game.ReplicatedStorage.Keystone.Client.Core[name])
		end
end

local world, client, get = start()
local Each, New, Scope, State = get("Each"), get("New"), get("Scope"), get("State")

local function expect(value, expected, what)
	if value ~= expected then
		error(`{what}: expected {expected}, got {value}`, 2)
	end
end

------------------------------------------------------------------------------------------------- state

test("a computed state follows what it is made from, once per change", function()
	local scope = Scope.new()
	local first, last, runs = State.value("Ada"), State.value("Lovelace"), 0
	local full = State.computed(scope, { first, last }, function(a, b)
		runs += 1
		return `{a} {b}`
	end)
	local length = State.computed(scope, { full, first }, function(name, a)
		return #name + #a
	end)
	expect(length:get(), 15, "length")
	runs = 0
	first:set("Augusta")
	expect(full:get(), "Augusta Lovelace", "name")
	expect(length:get(), 23, "length")
	expect(runs, 1, "times worked out")
	first:set("Augusta")
	expect(runs, 1, "times worked out after setting the same value")
	scope:Destroy()
	first:set("Ada")
	expect(full:get(), "Augusta Lovelace", "name after its scope ended")
end)

test("observers never see half of a change", function()
	local scope = Scope.new()
	local count = State.value(1)
	local double = State.computed(scope, { count }, function(n)
		return n * 2
	end)
	count:onChange(function(n)
		expect(double:get(), n * 2, "double")
	end)
	double:onChange(function(n)
		expect(count:get() * 2, n, "count")
	end)
	count:set(2)

	local told = {}
	local sum = State.computed(scope, { count, double }, function(a, b)
		return a + b
	end)
	sum:onChange(function(value)
		table.insert(told, value)
	end)
	local other = State.value(0)
	other:onChange(function()
		table.insert(told, "other")
	end)
	State.batch(function()
		count:set(3)
		other:set(1)
		count:set(4)
		expect(sum:get(), 12, "sum inside a batch")
	end)
	expect(table.concat(told, " "), "12 other", "what observers were told")
end)

test("a batch that fails still tells observers about what it did", function()
	local count, seen = State.value(1), nil
	count:onChange(function(value)
		seen = value
	end)
	local ok = pcall(State.batch, function()
		count:set(2)
		error("no")
	end)
	expect(ok, false, "ok")
	expect(seen, 2, "seen")
end)

test("observers can stop, set and fail without disturbing the others", function()
	local state, calls = State.value(0), {}
	local stop
	stop = state:onChange(function()
		table.insert(calls, "once")
		stop()
	end)
	state:onChange(function(value)
		if value == 1 then
			state:set(2)
		end
	end)
	local last
	state:observe(function(value)
		last = value
	end)
	state:set(1)
	expect(last, 2, "last value seen")
	expect(#calls, 1, "calls to the one that stopped")

	state:onChange(function()
		error("broken observer")
	end)
	local after
	state:onChange(function(value)
		after = value
	end)
	client:run(function()
		state:set(3)
	end)
	expect(after, 3, "value seen by an observer after a broken one")
	assert(#world.errors > 0, "the broken one went unnoticed")
	world:clearErrors()
end)

------------------------------------------------------------------------------------------------- scope

test("a scope ends what it owns, newest first and once", function()
	local scope, order = Scope.new(), {}
	for index = 1, 3 do
		scope:Add(function()
			table.insert(order, index)
		end)
	end
	local child = scope:Child()
	child:Add(function()
		table.insert(order, "child")
	end)
	scope:Destroy()
	scope:Destroy()
	expect(table.concat(order, " "), "child 3 2 1", "order")
	expect(child:IsDestroyed(), true, "child destroyed")
	local late = false
	scope:Add(function()
		late = true
	end)
	expect(late, true, "something added afterwards ended")
end)

test("a cleared scope can be used again, and delays end with it", function()
	local scope, ran = Scope.new(), 0
	local function count()
		ran += 1
	end
	client:run(function()
		scope:Delay(0.1, count)
		scope:Delay(0.1, count)()
	end)
	world:run(0.3)
	expect(ran, 1, "delays that ran, without the cancelled one")
	client:run(function()
		scope:Delay(0.1, count)
		scope:Clear()
		scope:Delay(0.1, count)
	end)
	world:run(0.3)
	expect(ran, 2, "delays that ran after clearing")
	client:run(function()
		-- Ending the scope from inside its own thread.
		scope:Delay(0.1, function()
			scope:Destroy()
			ran += 1
		end)
	end)
	world:run(0.3)
	expect(ran, 3, "delays that ran")
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------------------- instances

test("instances follow states, and properties passed on win", function()
	local scope = Scope.new()
	local text, changes = State.value("One"), 0
	local children = { New(scope, "UICorner") }
	local label = New(scope, "TextLabel", { Text = text, Name = "Own", TextSize = 14 }, children, {
		Name = "Given",
		Changed = {
			Text = function()
				changes += 1
			end,
		},
	})
	expect(label.Name, "Given", "name")
	expect(label.BackgroundTransparency, 1, "default background")
	expect(#label:GetChildren(), 1, "children")
	text:set("Two")
	world:step()
	expect(label.Text, "Two", "text")
	expect(changes, 1, "changes seen")

	local parent = State.value(nil)
	local moving = New(scope, "Frame", { Parent = parent })
	parent:set(label)
	expect(moving.Parent, label, "parent")
	scope:Destroy()
	text:set("Three")
	expect(label.Text, "Two", "text after the scope ended")
	expect(label.Parent, nil, "parent after the scope ended")
end)

------------------------------------------------------------------------------------------------- lists

test("entries are kept by key, leave when they are ready, and can come back", function()
	local scope = Scope.new()
	local items = State.value({ { Id = "a" }, { Id = "b" } })
	local built, entries = 0, {}
	Each(scope, items, function(item)
		return item.Id
	end, function(entry)
		built += 1
		entries[entry.Item:get().Id] = entry
		return entry.Item:get().Id == "a"
	end)
	expect(built, 2, "entries made")

	local a, b = entries.a, entries.b
	items:set({ { Id = "b", New = true }, { Id = "a" } })
	expect(built, 2, "entries made after reordering")
	expect(b.Index:get(), 1, "new place")
	expect(b.Item:get().New, true, "new item")

	items:set({})
	expect(b.Scope:IsDestroyed(), true, "entry that doesn't linger destroyed")
	expect(a.Present:get(), false, "lingering entry present")
	expect(a.Scope:IsDestroyed(), false, "lingering entry destroyed")
	items:set({ { Id = "a" } })
	expect(a.Present:get(), true, "present after coming back")
	a.Remove()
	expect(a.Scope:IsDestroyed(), false, "removed while present")
	items:set({})
	a.Remove()
	expect(a.Scope:IsDestroyed(), true, "destroyed once it is ready")
	items:set({ { Id = "a" } })
	expect(built, 3, "entries made after coming back late")
	scope:Destroy()
end)

test("entries that leave keep their place among the others", function()
	local scope = Scope.new()
	local items, entries = State.value({ "a", "b", "c", "d" }), {}
	Each(scope, items, function(item)
		return item
	end, function(entry)
		entries[entry.Item:get()] = entry
		return true
	end)
	local function order()
		local names = {}
		for name in entries do
			table.insert(names, name)
		end
		table.sort(names, function(a, b)
			return entries[a].Index:get() < entries[b].Index:get()
		end)
		return table.concat(names)
	end
	items:set({ "c" })
	expect(order(), "abcd", "order")
	items:set({ "e", "c", "a" })
	expect(order(), "ecdab", "order with a new one and one that came back")
	entries.b.Remove()
	entries.b = nil
	items:set({ "c", "a" })
	expect(order(), "ecda", "order after one is gone")
	scope:Destroy()
end)

Harness.finish()
