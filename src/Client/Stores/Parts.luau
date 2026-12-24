--!strict
--[[
	Modules that the server sends to this player alone, such as the panel to staff. See Server/Delivery.

	They come in containers in PlayerGui, or in Keystone's own folder when that didn't work. Their instances arrive one by
	one and in any order. Once one is complete,
	copies of its modules go to where they belong in Keystone's tree, so that script.Parent and the like lead to the
	same modules as anywhere else. Being copies, they stay when the server or the experience removes the container.

		Parts.Expect({ "PanelNode4821" })
		if not Parts.IsBusy() then ... end

	What needs modules that are still on their way has to wait until Parts.IsBusy is false. Net does that for everything
	the server sends.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Client = script.Parent.Parent
local Warn = require(Client.Core.Warn)
local Signal = require(Client.Parent.Shared.Signal)

--- Seconds to wait for a container that nothing was seen of, which can be behind a lot of other things while joining, and
--- for the next piece of one that is arriving. A slow connection may take as long as it needs: asking for it again
--- would only start it over. In Studio nothing is far away.
local ABSENT_SECONDS, STALLED_SECONDS = if RunService:IsStudio() then 10 else 30, 20
--- How often the server is asked again when it doesn't answer, and when it has no other one.
local MAX_TRIES = 3
--- Seconds before asking for one that was removed here, twice as long each time. Whatever does that may do it again.
local PAUSE_SECONDS, MAX_PAUSE_SECONDS = 1, 16

local Parts = {}

--- Fires when nothing is on its way any more.
Parts.Idle = Signal.new() :: Signal.Signal<>

--- Asks the server for a container again, with whether something on this device removed it. Returns the names of all there
--- should be, or nil when it doesn't answer. Yields. Set by Main.
Parts.OnLost = nil :: ((name: string, isRemoved: boolean) -> { string }?)?

--- What is still to be added or taken out, one after the other: a container can have modules that go into one of an
--- earlier container.
type Step = { Name: string?, Drop: { string }?, At: number? }
local queue: { Step } = {}
local isWorking = false
--- When a piece of any container arrived last.
local arrivedAt = -math.huge
--- What each container that arrived added to the tree.
local added: { [string]: { Instance } } = {}
--- Containers that were expected before, so that being told twice does nothing.
local seen: { [string]: boolean } = {}
--- Containers that the server took back, so there may be nothing to wait for.
local cancelled: { [string]: boolean } = {}
--- What was taken away again. If it comes back, it carries on, so nothing in it runs twice.
local kept: { [string]: Instance } = {}
--- Everything that ever came into PlayerGui, so that a container is known which was removed before anyone looked.
local came: { [string]: boolean } = {}
local pause = PAUSE_SECONDS

local playerGui = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui")
playerGui.ChildAdded:Connect(function(child)
	came[child.Name] = true
end)

--- Waits for a container to be complete. Otherwise returns nil and whether something on this device removed it.
--- ExpectedAt is when the server sent it: several that never come are not waited for one after the other.
local function await(name: string, expectedAt: number): (Instance?, boolean)
	local count, since = 0, math.max(expectedAt, arrivedAt)
	local isSeen = false
	while not cancelled[name] do
		local container = playerGui:FindFirstChild(name) or (Client.Parent :: Instance):FindFirstChild(name)
		if container then
			local size, new = container:GetAttribute("Size"), #container:GetDescendants()
			if type(size) == "number" and new >= size then
				return container, false
			elseif new ~= count or not isSeen then
				isSeen = true
				count, since = new, os.clock()
				arrivedAt = since
			end
		elseif isSeen or came[name] then
			return nil, true
		end
		if os.clock() - since >= (if isSeen then STALLED_SECONDS else ABSENT_SECONDS) then
			break
		end
		task.wait()
	end
	return nil, false
end

--- Copies what is in one folder to another. What is there already is only looked into.
local function merge(from: Instance, to: Instance, path: string, new: { Instance })
	for _, child in from:GetChildren() do
		local own = `{path}/{child.Name}`
		local at = to:FindFirstChild(child.Name)
		if not at then
			local copy = kept[own]
			kept[own] = nil
			if not copy then
				copy = child:Clone()
				-- Those in it are looked at on their own, since each of them may be known already.
				for _, inner in copy:GetChildren() do
					if inner:IsA("LuaSourceContainer") or inner:IsA("Folder") then
						inner:Destroy()
					end
				end
			end
			copy.Parent = to
			-- A folder stays, because modules from another container can be in it as well.
			if not copy:IsA("Folder") then
				table.insert(new, copy)
			end
			at = copy
		end
		merge(child, at :: Instance, own, new)
	end
end

local function receive(name: string, expectedAt: number)
	for try = 1, MAX_TRIES do
		local container, isRemoved = await(name, if try == 1 then expectedAt else os.clock())
		local ask = Parts.OnLost
		if container then
			local new: { Instance } = {}
			merge(container, Client.Parent :: Instance, "", new)
			added[name] = new
			return
		elseif cancelled[name] then
			return
		elseif try < MAX_TRIES and ask then
			if isRemoved then
				task.wait(pause)
				pause = math.min(2 * pause, MAX_PAUSE_SECONDS)
			end
			local names = ask(name, isRemoved)
			if names and not table.find(names, name) then
				-- It has another name now.
				Parts.Expect(names)
				return
			elseif names and isRemoved then
				-- The server doesn't send it any more, and has told why.
				break
			end
		end
	end
	Warn("A part of Keystone didn't arrive.")
end

--- Whether anything is still on its way.
function Parts.IsBusy(): boolean
	return isWorking
end

--- Takes out of the tree what containers added to it.
local function drop(names: { string })
	for _, name in names do
		-- The last ones are inside of the first ones.
		local list = added[name] or {}
		for index = #list, 1, -1 do
			local instance = list[index]
			local path = instance.Name
			local at: Instance? = instance.Parent
			while at and at ~= Client.Parent do
				path = `{at.Name}/{path}`
				at = at.Parent
			end
			kept[`/{path}`] = instance
			instance.Parent = nil
		end
		added[name] = nil
	end
end

local function work()
	while queue[1] do
		local step = table.remove(queue, 1) :: Step
		local ok, problem = pcall(function()
			if step.Drop then
				drop(step.Drop)
			else
				receive(step.Name :: string, step.At or os.clock())
			end
		end)
		if not ok then
			Warn(`A part of Keystone could not be used: {problem}`)
		end
	end
	isWorking = false
	Parts.Idle:Fire()
end

local function start()
	if queue[1] and not isWorking then
		isWorking = true
		task.spawn(work)
	end
end

--- Waits for containers in the background and adds what is in them.
function Parts.Expect(names: { string })
	for _, name in names do
		if not seen[name] then
			seen[name] = true
			table.insert(queue, { Name = name, At = os.clock() })
		end
	end
	start()
end

--- Takes what containers added out of the tree again, after those that were expected before. Whoever has required it
--- can still use it.
function Parts.Drop(names: { string })
	for _, name in names do
		cancelled[name] = true
	end
	table.insert(queue, { Drop = names })
	start()
end

return Parts
