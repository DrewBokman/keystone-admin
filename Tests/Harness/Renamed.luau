--!nocheck
--[[
	Lets specs that look at things by their readable names run with Config.Hidden, for KEYSTONE_HIDDEN=1: what they don't
	find is looked for by the name that it has in this world. When a spec asks for a module of the client that is only sent
	to single players, everyone has all of them from then on.

	The code under test never gets this. When it asks for a readable name, it finds nothing, as in a game.
]]
local Context = require("./Context")
local Instances = require("./Instances")
local Sandbox = require("./Sandbox")

local Renamed = {}

--- Whether a spec asks, and not a script of the world.
local function isFromSpec()
	for level = 3, 40 do
		local source = debug.info(level, "s")
		if not source then
			return false
		elseif source ~= "[C]" and not string.find(source, "/Tests/Harness", 1, true) then
			return string.find(source, "/Tests/", 1, true) ~= nil
		end
	end
	return false
end

--- Whether something is in the tree that everyone gets, or the tree itself.
local function isInTree(record)
	while record.parent do
		if record.parent.class.name == "ReplicatedStorage" then
			return record.attributes ~= nil and record.attributes.Order ~= nil
		end
		record = record.parent
	end
	return false
end

--- Puts all modules into the tree that are only sent to single players, as if this player had been sent them.
local function complete(from, to)
	for _, child in from.children do
		local at
		for _, other in to.children do
			at = if other.props.Name == child.props.Name and not other.side then other else at
		end
		if at then
			complete(child, at)
		else
			child.proxy:Clone().Parent = to.proxy
		end
	end
end

--- Turns it on for a world.
function Renamed.follow(world)
	local isComplete = false
	-- Many specs have staff without starting anything on their devices, which the server is right to point out.
	local isBooted, bootClient, report = {}, world.bootClient, world.report
	function world.bootClient(self, player, ...)
		isBooted[player.Name] = true
		return bootClient(self, player, ...)
	end
	function world.report(self, kind, message, ...)
		local name = string.match(tostring(message), "panel haven't started for (%S+) within")
		if not name or isBooted[name] then
			report(self, kind, message, ...)
		end
	end

	--- The name that something has here, or the same when a script of the world asks or names aren't drawn yet.
	function world.rename(name)
		local keystone = world.root
		if not (keystone.attributes and keystone.attributes.Order) or not isFromSpec() then
			return name
		end
		return Sandbox.require(world.server, keystone.proxy.Shared.Disguise).Get(name)
	end

	function world.findRenamed(record, name, findChild)
		local renamed = world.rename(name)
		if renamed == name then
			return nil
		elseif record.class.name == "ReplicatedStorage" and name == "Keystone" then
			for _, child in record.children do
				if child.class.name == "Folder" and child.attributes and child.attributes.Order then
					return child
				end
			end
		end
		local found = findChild(record, renamed)
		if not found and not isComplete and isInTree(record) then
			isComplete = true
			Context.with(world.server, function()
				local tree = world.root.proxy.Parent.Parent:GetService("ReplicatedStorage")
				for _, folder in tree:GetChildren() do
					local to = Instances.record(folder)
					if to.attributes and to.attributes.Order then
						for _, name in { "Shared", "Themes", "Client" } do
							complete(Instances.record(world.root.proxy[name]), Instances.record(folder[name]))
						end
						local features = world.root.proxy.Features:Clone()
						for _, feature in features:GetChildren() do
							local server = feature:FindFirstChild("Server")
							if server then
								server:Destroy()
							end
						end
						complete(Instances.record(features), Instances.record(folder.Features))
						features:Destroy()
					end
				end
			end)
			found = findChild(record, name)
		end
		return found
	end
end

return Renamed
