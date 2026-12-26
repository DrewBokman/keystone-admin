--!strict
--[[
	Keystone as a Wally package. In a Script in ServerScriptService:

		local ServerScriptService = game:GetService("ServerScriptService")
		require(ServerScriptService.ServerPackages.Keystone).Start({ Config = script.Config })

	Start puts Keystone together in ServerScriptService and starts it. Everything of your own stays outside of the package, since
	Wally replaces what is inside with every install.
]]

local ServerScriptService = game:GetService("ServerScriptService")

export type Options = {
	--- Your settings: a ModuleScript like Config in here, which is used without one.
	Config: ModuleScript?,
	--- Folders with your own themes and add-ons.
	Themes: Instance?,
	Addons: Instance?,
}

local Package = {}

local started: Instance? = nil

--- Moves everything from one tree into another. Folders that both have become one.
local function moveInto(from: Instance, to: Instance)
	for _, child in from:GetChildren() do
		local same = to:FindFirstChild(child.Name)
		if same then
			moveInto(child, same)
		else
			child.Parent = to
		end
	end
end

--- Starts Keystone and returns its folder, which has the module API. Only the first call does anything.
function Package.Start(options: Options?): Instance
	if started then
		return started
	end
	local own: Options = options or {}
	local config = own.Config
	if config and not (typeof(config) == "Instance" and config:IsA("ModuleScript")) then
		error("[Keystone] Config has to be the ModuleScript with your settings, not what it returns.", 2)
	elseif ServerScriptService:FindFirstChild("Keystone") then
		error(
			"[Keystone] ServerScriptService already has something called Keystone. Is it installed twice?",
			2
		)
	end

	local keystone: Folder = (script :: any).Keystone
	started = keystone
	-- A package can only be so large, so the rest is in another one.
	moveInto((require :: any)((script :: any).Parent.KeystoneClient), keystone)
	if config then
		local usual = keystone:FindFirstChild("Config")
		if usual then
			usual:Destroy()
		end
		local copy = config:Clone()
		copy.Name = "Config"
		copy.Parent = keystone
	end
	if own.Themes then
		moveInto(own.Themes:Clone(), (keystone :: any).Themes)
	end
	if own.Addons then
		local addons = own.Addons:Clone()
		addons.Name = "Addons"
		addons.Parent = keystone
	end
	keystone.Parent = ServerScriptService;
	-- It only works in ServerScriptService, so it waits until it is there.
	(keystone :: any).Loader.Disabled = false
	return keystone
end

return Package
