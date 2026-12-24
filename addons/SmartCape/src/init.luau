--!strict
--[[
	SmartCape, an add-on for Keystone: capes that move like cloth, with bones, and stay out of the body.

	Put it into a folder called Addons in the Keystone folder. The cape command stays as it is, and players who
	leave or respawn are handled by Keystone. This only adds a client script that takes over the capes it sees,
	and a mesh for them. Without the add-on, or with Enabled off in Settings, neither exists.
]]

local Mesh = require(script.Mesh)
local Settings = require(script.Settings)

local SmartCape = {}

--- A setting, or something else in its place, with a warning, when it can't be used.
local function read<T>(name: string, value: any, what: string, instead: T, isGood: ((value: T) -> boolean)?): T
	if typeof(value) == typeof(instead) and (not isGood or isGood(value)) then
		return value
	end
	local found = if typeof(value) == "table" then "a table" else tostring(value)
	warn(`[SmartCape] {name} in Settings has to be {what}, not {found}. Using {instead}.`)
	return instead
end

local function isWhole(value: number): boolean
	return value >= 0 and value % 1 == 0
end

local function isPositive(value: number): boolean
	return value >= 0
end

--- Called by Keystone once, with what it is about to send to players.
function SmartCape.Start(replicated: Instance)
	-- Whoever wrote something else than true most likely wanted it off.
	if not read("Enabled", Settings.Enabled, "true or false", false) then
		return
	end
	local collides = read("Collisions", Settings.Collisions, "true or false", true)
	local most = read("MostCapes", Settings.MostCapes, "a number from 0", 40, isPositive)
	local id = read("Mesh", Settings.Mesh, "the whole number of an asset, or 0", 0, isWhole)
	local folder = Instance.new("Folder")
	folder.Name = "SmartCape"
	folder:SetAttribute("Collisions", collides)
	folder:SetAttribute("MostCapes", most)
	script.Shape:Clone().Parent = folder
	local client = script.Client:Clone()
	-- Lets it wait until all of it has arrived.
	client:SetAttribute("Size", #client:GetDescendants())
	client.Parent = folder
	folder.Parent = replicated

	-- Takes a moment. Until then capes move without it.
	task.spawn(function()
		local mesh, problem = Mesh.Get(id)
		if problem then
			local instead = if mesh
				then "The server made one instead."
				else "Capes are plain strips that move like cloth."
			warn(`[SmartCape] {problem}. {instead} See the add-on's README.`)
		end
		if mesh then
			mesh.Parent = folder
		end
	end)
end

return SmartCape
