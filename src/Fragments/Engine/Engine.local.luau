--!strict
--[[
	Engine, the third of four scripts that show the server that Keystone still runs on this device. It is in an Actor,
	so it has a Luau state of its own: what somebody replaces for all other scripts isn't replaced here. See Link for
	the rest.
]]

-- <beat>
-- From scripts/blocks/Beat.luau. Change it there and run scripts/fragments.luau.
type Check = {
	--- Returns a whole number below 2^32, or nil when it can't tell right now. Those with a Method also return whether
	--- something is wrong.
	Run: (parameter: number, subject: string?) -> ...any,
	--- Runs the check on something that was made to be found, and returns whether it was. A check that misses it, or
	--- fails, isn't used.
	Plant: (() -> boolean)?,
	--- What kind of thing it looks at, for those that count for a panic: see METHODS.
	Method: number?,
}

--- Has to be the same as in Features/AntiCheat/Server/AntiCheat/Beat/Plan.
local VERSION = 1
local CHALLENGE, ANSWER, SECRET, COUNTED, AGAIN, READY, PANIC, LEAVING, STOP = 1, 2, 3, 4, 5, 6, 7, 8, 9
--- Added to what READY says when the script has left PlayerGui.
local IS_AWAY = 128
--- Instead of the slot of the script before, when nothing of it was seen. And instead of a result.
local HOLE, UNKNOWN = 255, 0xFFFFFFFF
--- Bits of an entry's flags. Above FIRST_METHOD is one for each kind of check that failed twice in a row here.
local SAW_PREVIOUS, SIBLING_GONE, KEYSTONE_GONE, FIRST_METHOD, STOPPED = 1, 2, 4, 8, 128
--- Kinds of checks that don't depend on each other. Everything they look at is made by this device: nothing that other
--- players or the experience's server do can reach them.
local METHODS = { Shape = 1, Trap = 2, Route = 3, Error = 4 }
--- Seconds to wait for the script before, for each place in the order, and for all of them.
local STEP_SECONDS, ALL_SECONDS = 0.7, 3
local MIN_FRAMES = 5
local TRIES = 3
--- Seconds without any message after which a script that left PlayerGui ends, and how often it looks. A device that
--- sleeps doesn't count them. The server asks at least twice a minute.
local QUIET_SECONDS, LOOK_SECONDS = 300, 5

local info: (callback: any, options: string) -> ...any = debug.info :: any

local container: Instance = script
while not container:IsA("ScreenGui") do
	container = container.Parent or script
	if container == script then
		task.wait()
	end
end
-- This starts as soon as it arrives, which can be before what is next to it.
while #container:GetDescendants() < (container:GetAttribute("Size") :: number? or math.huge) do
	task.wait()
end
local channel = container:FindFirstChildOfClass("RemoteEvent") :: RemoteEvent
local quick = container:FindFirstChildOfClass("UnreliableRemoteEvent") :: UnreliableRemoteEvent
local playerGui = container.Parent
local storage = game:GetService("ReplicatedStorage")
--- What is in the container: this script, or the Actor that it is in. Nothing else holds on to an Actor that left the
--- DataModel.
local top: Instance = script
while top.Parent and top.Parent ~= container do
	top = top.Parent
end

--- Whether this script leaves PlayerGui. The server says when it has to stay, because that didn't work here.
local isAway = container:GetAttribute("Stay") ~= true
--- Where the others on this device find what this script posts, and where the server sets attributes for it: the
--- container, or the channel once the container is gone.
local board: Instance = if isAway then channel else container
--- What was sent and received through the channel.
local sent, received = 0, 0
--- Drawn by the server for this copy, and thrown away in a panic.
local secret: { number }? = nil
--- The last beat that was answered, and the entry for it in words: the beat, the slot with flags, slot before and
--- number of results in one, the results, and the tag.
local latest = 0
local entry: { number }? = nil
--- The beat whose entry the server asked this script for.
local asked = 0
local isStopped = false
local connections: { RBXScriptConnection } = {}
local checks: { [number]: Check } = {}
--- How often each check failed in a row, once it had passed on this device.
local streaks: { [number]: number } = {}

--- HalfSipHash-2-4 with 64 bits, of which this is the first half. The length is a multiple of four.
local function hash(k0: number, k1: number, message: buffer, length: number): number
	local bxor, rotate = bit32.bxor, bit32.lrotate
	local v0, v1, v2, v3 = k0, bxor(k1, 0xee), bxor(0x6c796765, k0), bxor(0x74656462, k1)
	for offset = 0, length + 4, 4 do
		local word, rounds = 0, 2
		if offset < length then
			word = buffer.readu32(message, offset)
		elseif offset == length then
			word = bit32.lshift(length % 256, 24)
		else
			v2 = bxor(v2, 0xee)
			rounds = 4
		end
		v3 = bxor(v3, word)
		for _ = 1, rounds do
			v0 = bit32.bor(v0 + v1, 0)
			v1 = bxor(rotate(v1, 5), v0)
			v0 = rotate(v0, 16)
			v2 = bit32.bor(v2 + v3, 0)
			v3 = bxor(rotate(v3, 8), v2)
			v0 = bit32.bor(v0 + v3, 0)
			v3 = bxor(rotate(v3, 7), v0)
			v2 = bit32.bor(v2 + v1, 0)
			v1 = bxor(rotate(v1, 13), v2)
			v2 = rotate(v2, 16)
		end
		v0 = bxor(v0, word)
	end
	return bxor(v1, v3)
end

local function send(message: buffer)
	sent += 1
	channel:FireServer(message)
end

if isAway then
	-- The server gives it a while from now on, and sends one that stays when it hears no more. This isn't counted, since
	-- it could get lost when the channel moves right after it.
	local message = buffer.create(1)
	buffer.writeu8(message, 0, LEAVING)
	channel:FireServer(message)
	-- Remotes do nothing outside of the DataModel, so they stay in it. A script goes on without it.
	channel.Parent, quick.Parent = storage, storage
	container.Parent = nil
	top.Parent = nil
end

--- Sends entries to the server.
local function deliver(beat: number, entries: { { number } })
	local size = 6
	for _, words in entries do
		size += 4 * (#words - 1)
	end
	local message = buffer.create(size)
	buffer.writeu8(message, 0, ANSWER)
	buffer.writeu8(message, 1, VERSION)
	buffer.writeu32(message, 2, beat)
	local offset = 6
	for _, words in entries do
		for index = 2, #words do
			buffer.writeu32(message, offset, words[index])
			offset += 4
		end
	end
	send(message)
end

--- The board of another script. The server says what each one is called.
local function findSibling(name: string): Instance?
	return storage:FindFirstChild(name) or (playerGui and playerGui:FindFirstChild(name))
end

--- What another script posted for a beat, or for any when there is none given. Nil while it hasn't.
local function readEntry(name: string, beat: number?): { number }?
	local sibling = findSibling(name)
	local text = sibling and sibling:GetAttribute("Entry")
	if type(text) ~= "string" or #text % 8 ~= 0 or #text > 64 then
		return nil
	end
	local words = {}
	for word in string.gmatch(text, "%x%x%x%x%x%x%x%x") do
		table.insert(words, tonumber(word, 16) :: number)
	end
	local isWanted = beat == nil or words[1] == beat
	return if isWanted and #words >= 3 and #words == 3 + words[2] // 2 ^ 24 then words else nil
end

--- Whether one of the scripts said that it is being tampered with. Its last entry stays, so that keeping its message
--- from arriving doesn't keep it a secret.
local function hasStopped(names: { string }): boolean
	for _, name in names do
		local last = readEntry(name)
		if last and last[2] // 256 % 256 >= STOPPED then
			return true
		end
	end
	return false
end

--- Whether another script is there and may run. Nobody sees one that left PlayerGui, but it needs its channel.
local function isThere(name: string): boolean
	local sibling = findSibling(name)
	if sibling and sibling:IsA("RemoteEvent") then
		return true
	end
	local other = sibling and sibling:FindFirstChildWhichIsA("LocalScript", true)
	return other ~= nil and other.Enabled
end

--- Whether what everybody has of Keystone is there. The container knows what it is called.
local function hasKeystone(): boolean
	local home = storage:FindFirstChild(tostring(container:GetAttribute("Home")))
	return home ~= nil
		and home:FindFirstChildOfClass("RemoteFunction") ~= nil
		and home:FindFirstChildOfClass("RemoteEvent") ~= nil
end

--- The flags for all kinds of checks that failed twice in a row here.
local function getFailing(): number
	local flags = 0
	for id, count in streaks do
		local method = checks[id].Method
		if count >= 2 and method then
			flags = bit32.bor(flags, bit32.lshift(FIRST_METHOD, method - 1))
		end
	end
	return flags
end

local function ask(id: number, parameter: number, subject: string?): number
	local check = checks[id]
	if not check then
		return UNKNOWN
	end
	local ok, result, isWrong = pcall(check.Run, parameter, subject)
	if not ok or not result then
		return UNKNOWN
	elseif not isWrong then
		streaks[id] = 0
	elseif streaks[id] then
		streaks[id] += 1
	end
	return result
end

--- Says that this script is being tampered with, and stops for good. The server decides what that means. Nothing else
--- happens on the device.
local function panic(flags: number)
	isStopped = true
	secret, entry = nil, nil
	local message = buffer.create(2)
	buffer.writeu8(message, 0, PANIC)
	buffer.writeu8(message, 1, flags)
	send(message)
	quick:FireServer(message)
end

--- Ends this script, because there is another one for it or nothing to talk through any more.
local function quit()
	isStopped = true
	secret, entry = nil, nil
	for _, connection in connections do
		connection:Disconnect()
	end
	if isAway then
		-- Nothing else takes them away from there.
		channel:Destroy()
		quick:Destroy()
		-- With everything that the rest of this script still listens to. The Actor may not have it any more.
		script:Destroy()
		top:Destroy()
	end
end

--- Answers one question of the server: the results of some checks, tied to what the script before this one answered.
local function answer(message: buffer, names: { string }, subject: string?)
	local key = secret
	local beat = buffer.readu32(message, 1)
	-- It comes twice, in case one of them is held up.
	if isStopped or not key or beat <= latest then
		return
	end
	latest, entry = beat, nil
	local startedAt = os.clock()
	local position, count = buffer.readu8(message, 5), buffer.readu8(message, 6)
	local deliverer = buffer.readu8(message, 7)
	local offset = 8 + count

	-- After a pause of the device several of these come at once and run at the same time. Only the newest may go on, or
	-- an older one would end up in its place.
	local function isOutdated(): boolean
		return isStopped or beat ~= latest
	end

	local results = {}
	for index = 1, buffer.readu8(message, offset + 8) do
		-- One in each frame.
		task.wait()
		if isOutdated() then
			return
		end
		local at = offset + 4 + 5 * index
		results[index] = ask(buffer.readu8(message, at), buffer.readu32(message, at + 1), subject)
	end

	local previous, link, flags = HOLE, 0, getFailing()
	local failing = flags
	if position > 1 then
		local name = names[position - 1]
		local before = readEntry(name, beat)
		local frames = 0
		while
			not before and (frames < MIN_FRAMES or os.clock() - startedAt < STEP_SECONDS * (position - 1))
		do
			frames += 1
			task.wait()
			before = readEntry(name, beat)
		end
		if isOutdated() then
			return
		end
		if before then
			previous = buffer.readu8(message, 8 + position - 2)
			link = before[#before]
			flags += SAW_PREVIOUS
			local others = before[2] // 256 % 256
			failing = bit32.bor(failing, others - others % FIRST_METHOD)
		end
		if not isThere(name) then
			flags += SIBLING_GONE
		end
	end
	if not hasKeystone() then
		flags += KEYSTONE_GONE
	end
	-- Two kinds of checks, at least one of them here. That another one stopped is passed on, but is no reason by itself.
	local kinds = bit32.band(failing, STOPPED - FIRST_METHOD) // FIRST_METHOD
	local hasFailed = bit32.band(flags, STOPPED - FIRST_METHOD) ~= 0
	local isPanic = hasFailed and bit32.band(kinds, kinds - 1) ~= 0
	if isPanic or failing >= STOPPED or hasStopped(names) then
		flags += STOPPED
	end

	-- 1 u8, slot u8, position u8, slot before u8, beat u32, nonce, tag before u32, flags u8, count u8, 0 u16, results
	local slot = buffer.readu8(message, 7 + position)
	local length = 24 + 4 * #results
	local covered = buffer.create(length)
	buffer.writeu8(covered, 0, 1)
	buffer.writeu8(covered, 1, slot)
	buffer.writeu8(covered, 2, position)
	buffer.writeu8(covered, 3, previous)
	buffer.writeu32(covered, 4, beat)
	buffer.copy(covered, 8, message, offset, 8)
	buffer.writeu32(covered, 16, link)
	buffer.writeu8(covered, 20, flags)
	buffer.writeu8(covered, 21, #results)
	local words = { beat, slot + flags * 2 ^ 8 + previous * 2 ^ 16 + #results * 2 ^ 24 }
	for index, result in results do
		buffer.writeu32(covered, 20 + 4 * index, result)
		table.insert(words, result)
	end
	table.insert(words, hash(key[1], key[2], covered, length))

	local text = ""
	for _, word in words do
		text ..= string.format("%08x", word)
	end
	board:SetAttribute("Entry", text)
	entry = words
	if isPanic then
		panic(flags)
		return
	elseif position == deliverer then
		local entries: { { number } } = {}
		repeat
			table.clear(entries)
			for index, name in names do
				table.insert(entries, if index == position then words else readEntry(name, beat) :: any)
			end
			local isLate = os.clock() - startedAt >= ALL_SECONDS
			if #entries < count and not isLate then
				task.wait()
				if isOutdated() then
					return
				end
			end
		until #entries >= count or isLate
		deliver(beat, entries)
	elseif asked == beat then
		deliver(beat, { words })
	end
end

local function onMessage(message: buffer, names: { string }, subject: string?)
	if buffer.readu8(message, 0) == CHALLENGE then
		answer(message, names, subject)
	end
end

--- Checks that every script has. The functions and connections of this one are still those that it made, and what it
--- sends and gets arrives.
local function isOwn(callback: (...any) -> ...any, connection: RBXScriptConnection): boolean
	return info(callback, "s") == info(hash, "s") and connection.Connected
end
checks[3] = {
	Run = function()
		return sent
	end,
}
checks[4] = {
	Run = function()
		return received
	end,
}
checks[8] = {
	Method = METHODS.Shape,
	Run = function()
		for _, connection in connections do
			if not isOwn(onMessage, connection) or not isOwn(answer, connection) then
				return 1, true
			end
		end
		return 0, false
	end,
	Plant = function()
		local connection = container.Destroying:Connect(function() end)
		local isFine = isOwn(onMessage, connection) and not isOwn(print, connection)
		connection:Disconnect()
		return isFine and not isOwn(onMessage, connection)
	end,
}

--- Starts answering, once every check has shown that it finds what it should. onReady gets what the server adds to the
--- secret.
local function start(slot: number, onReady: ((extra: { string }) -> ())?)
	for id, check in checks do
		local isUsable = true
		for _ = 1, TRIES do
			if check.Plant then
				local ok, isFound = pcall(check.Plant)
				isUsable = isUsable and ok and isFound == true
				task.wait()
			end
		end
		if not isUsable then
			checks[id] = nil
		end
	end
	-- A bit for each kind of check that already finds something now, twice in a row.
	local odd = 0
	for id, check in checks do
		if check.Method then
			-- Only what was fine here once can be a reason for a panic later. Otherwise a new version of Roblox, or
			-- something that is odd on this device, would be one. The server knows whether an earlier copy of this
			-- script found it as well.
			local ok, _, isWrong = pcall(check.Run, 0, nil)
			if ok and isWrong then
				task.wait()
				ok, _, isWrong = pcall(check.Run, 0, nil)
			end
			streaks[id] = if ok and not isWrong then 0 else nil :: any
			if ok and isWrong then
				odd = bit32.bor(odd, bit32.lshift(1, check.Method - 1))
			end
		end
	end

	local isQuiet = false
	table.insert(
		connections,
		channel.OnClientEvent:Connect(function(message: buffer, extra: any, subject: string?)
			isQuiet = false
			received += 1
			local kind = buffer.readu8(message, 0)
			if kind == SECRET and not secret and not isStopped then
				secret = { buffer.readu32(message, 1), buffer.readu32(message, 5) }
				if onReady then
					onReady(extra)
				end
			elseif kind == AGAIN then
				asked = buffer.readu32(message, 1)
				if entry and latest == asked then
					deliver(asked, { entry })
				end
			elseif kind == STOP then
				quit()
			elseif kind ~= COUNTED then
				onMessage(message, extra, subject)
			end
		end)
	)
	table.insert(connections, quick.OnClientEvent:Connect(onMessage))
	if isAway then
		-- One that stays goes with its container.
		table.insert(connections, channel.Destroying:Connect(quit))
		table.insert(
			connections,
			channel.AncestryChanged:Connect(function()
				if not channel:IsDescendantOf(game) then
					quit()
				end
			end)
		)
	end
	local message = buffer.create(4)
	buffer.writeu8(message, 0, READY)
	buffer.writeu8(message, 1, VERSION)
	buffer.writeu8(message, 2, slot)
	buffer.writeu8(message, 3, odd + (if isAway then IS_AWAY else 0))
	send(message)

	-- In case it isn't told that there is another one, and its channel stays although the server has destroyed it.
	local quiet = 0
	while isAway and not isStopped do
		isQuiet = true
		local passed = math.min(task.wait(LOOK_SECONDS), 2 * LOOK_SECONDS)
		quiet = if isQuiet then quiet + passed else 0
		if quiet >= QUIET_SECONDS then
			quit()
		end
	end
end
-- </beat>

-- <functions>
-- From scripts/blocks/Functions.luau. Change it there and run scripts/fragments.luau.
--- Functions of Roblox and Luau that somebody would put something of their own in front of, always in the same order.
--- The first ones are methods.
local METHOD_COUNT = 5
local covered: { any } = {
	container.IsA,
	container.GetAttribute,
	container.FindFirstChild,
	channel.FireServer,
	(game :: any).GetService,
	debug.info,
	pcall,
	getmetatable,
	typeof,
	task.spawn,
	string.format,
	buffer.readu32,
}

--- Adds up a bit for each function that isn't as it should be.
local function count(list: { any }, isFine: (callback: any) -> boolean): (number, boolean)
	local result = 0
	for index, callback in list do
		if not isFine(callback) then
			result += 2 ^ (index - 1)
		end
	end
	return result, result ~= 0
end

local methods = table.move(covered, 1, METHOD_COUNT, 1, {})

--- Whether something is written in C, as all of Roblox and Luau is. What a script puts in front of it usually isn't.
local function isNative(callback: any): boolean
	local source, line = info(callback, "sl")
	return source == "[C]" and line == -1
end
checks[1] = {
	Method = METHODS.Shape,
	Run = function()
		return count(covered, isNative)
	end,
	Plant = function()
		return not isNative(function(...)
			return pcall(...)
		end)
	end,
}

--- Whether a method takes something that isn't an instance without looking at what is in it. One that decides what to do
--- by the name of what it is called on has to look.
local function isBlind(callback: any): boolean
	local isTouched = false
	local bait = newproxy(true)
	local metatable: any = getmetatable(bait)
	for _, name in { "__index", "__newindex", "__namecall", "__call", "__len", "__tostring" } do
		metatable[name] = function()
			isTouched = true
			return nil
		end
	end
	pcall(callback, bait, "Size")
	return not isTouched
end
checks[2] = {
	Method = METHODS.Trap,
	Run = function()
		return count(methods, isBlind)
	end,
	Plant = function()
		return not isBlind(function(self: any, ...: any)
			return if self.Name == "Entry" then nil else container.IsA(self, ...)
		end)
	end,
}

--- One number for what all functions look like. It is the same in every Luau state of a device.
checks[6] = {
	Run = function(parameter: number): number
		local result = parameter
		for _, callback in covered do
			local source, line, arity, isVariadic = info(callback, "sla")
			local shape = #source + line + arity * 4 + (if isVariadic then 64 else 0)
			result = bit32.bxor(bit32.lrotate(result, 5), shape)
		end
		return result
	end,
}
-- </functions>

--- Works something out in several ways, whose answers have to be the same.
local function compare(library: { byteswap: (n: number) -> number }, value: number): (number, boolean)
	local direct = bit32.byteswap(value)
	local isSame = library.byteswap(value) == direct
		and value % 256 * 2 ^ 24 + value // 256 % 256 * 2 ^ 16 + value // 2 ^ 16 % 256 * 256 + value // 2 ^ 24 == direct
		and container:GetAttribute("Size") == container:GetAttributes().Size
		and game:GetService("Players") == game:FindFirstChildOfClass("Players")
	return if isSame then direct else bit32.bnot(direct), not isSame
end
checks[5] = {
	Method = METHODS.Route,
	Run = function(parameter: number): (number, boolean)
		return compare(bit32, parameter)
	end,
	Plant = function(): boolean
		local _, isWrong = compare({
			byteswap = function(value: number): number
				return value
			end,
		}, 1)
		return isWrong
	end,
}

--- Whether a method refuses to be called on something that isn't an instance.
local function isRefusing(callback: any): boolean
	return not pcall(callback, 1, "Size")
end
checks[7] = {
	Method = METHODS.Error,
	Run = function()
		return count(methods, isRefusing)
	end,
	Plant = function(): boolean
		return not isRefusing(function(...)
			pcall(container.IsA, ...)
		end)
	end,
}

--- Whether this script can read what Roblox keeps from scripts of an experience. Studio's own tools can, so the server
--- doesn't ask there.
local function canRead(instance: any, name: string): boolean
	return (pcall(function()
		return instance[name]
	end))
end
checks[14] = {
	Run = function(): number
		return (if canRead(container, "RobloxLocked") then 1 else 0)
			+ (if canRead(container, "UniqueId") then 2 else 0)
	end,
	Plant = function(): boolean
		return canRead(container, "Name")
	end,
}

start(3)
