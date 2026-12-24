--!strict
--[[
	The tools ;give can hand out: every Tool inside the folders of the setting ToolFolders.

	Kept up to date while the game runs. Defines the "tool" argument type, whose value is the
	original Tool. Clone it before giving it to anyone.
]]

local Arguments = require(script.Parent.Parent.Arguments)
local Folders = require(script.Parent.Parent.Folders)
local Settings = require(script.Parent.Parent.Settings)

local Tools = {}

local index: { [Tool]: boolean } = {}
--- Names as last announced, to tell whether an added tool is really a new one.
local announced = ""
local checkQueued = false
--- To the folders that are searched now.
local connections: { RBXScriptConnection } = {}

--- Every tool, sorted by name, with only one for each name.
function Tools.GetAll(): { Tool }
	local tools: { Tool } = {}
	local seen: { [string]: boolean } = {}
	for tool in index do
		local key = string.lower(tool.Name)
		if not seen[key] then
			seen[key] = true
			table.insert(tools, tool)
		end
	end
	table.sort(tools, function(a: Tool, b: Tool)
		return string.lower(a.Name) < string.lower(b.Name)
	end)
	return tools
end

function Tools.GetNames(): { string }
	local names = {}
	for _, tool in Tools.GetAll() do
		table.insert(names, tool.Name)
	end
	return names
end

--- Finds a tool by its name or a unique beginning of it.
function Tools.Find(text: string): (Tool?, string?)
	local lowered = string.lower(text)
	local found: { Tool } = {}
	for _, tool in Tools.GetAll() do
		local name = string.lower(tool.Name)
		if name == lowered then
			return tool, nil
		end
		if lowered ~= "" and string.sub(name, 1, #lowered) == lowered then
			table.insert(found, tool)
		end
	end
	if #found == 1 then
		return found[1], nil
	elseif #found > 1 then
		return nil,
			`"{text}" could be {found[1].Name} or {found[2].Name}{if #found > 2 then ", among others" else ""}. Type more of the name.`
	end
	return nil, `There is no tool called "{text}" to give.`
end

--- What a player carries, both in hand and in their backpack.
function Tools.GetCarried(player: Player): { Tool }
	local carried: { Tool } = {}
	local function collect(container: Instance?)
		for _, child in if container then container:GetChildren() else {} do
			if child:IsA("Tool") then
				table.insert(carried, child)
			end
		end
	end
	collect(player.Character)
	collect(player:FindFirstChildOfClass("Backpack"))
	return carried
end

--- Puts a copy of a tool in a player's backpack. Returns false when they have none, which is
--- the case while they load, or when the tool can't be copied.
function Tools.Give(player: Player, tool: Tool): boolean
	local backpack = player:FindFirstChildOfClass("Backpack")
	local copy = if backpack and tool.Archivable then tool:Clone() else nil
	if not copy then
		return false
	end
	copy.Parent = backpack
	return true
end

--- Announces new names once for any number of changes in the same moment.
local function queueCheck()
	if checkQueued then
		return
	end
	checkQueued = true
	task.defer(function()
		checkQueued = false
		local names = table.concat(Tools.GetNames(), "\n")
		if names ~= announced then
			announced = names
			Arguments.ListChanged:Fire("tool")
		end
	end)
end

local function add(instance: Instance)
	if instance:IsA("Tool") then
		index[instance] = true
		queueCheck()
	end
end

Arguments.Define("tool", {
	Parse = function(_, text)
		local tool, problem = Tools.Find(text)
		return tool ~= nil, tool or problem
	end,
	List = Tools.GetNames,
})

--- Finds the tools in a folder and keeps up with it. Raises for those that scripts can't look into.
local function followFolder(folder: Instance)
	for _, descendant in folder:GetDescendants() do
		add(descendant)
	end
	table.insert(connections, folder.DescendantAdded:Connect(add))
	table.insert(
		connections,
		folder.DescendantRemoving:Connect(function(descendant)
			if descendant:IsA("Tool") then
				index[descendant] = nil
				queueCheck()
			end
		end)
	)
end

--- Finds every tool again and keeps up with the folders from now on.
local function follow()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	table.clear(index)
	for _, path in Settings.ToolFolders do
		local folder = Folders.Find(path)
		if not folder then
			warn(`[Keystone] ToolFolders: "{path}" was not found.`)
		elseif not pcall(followFolder, folder) then
			-- The others still have theirs.
			warn(`[Keystone] ToolFolders: scripts can't look into "{path}".`)
		end
	end
	queueCheck()
end
follow()
Settings.Follow({ "ToolFolders" }, follow)

return Tools
