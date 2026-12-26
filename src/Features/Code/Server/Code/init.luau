--!strict
--[[
	Running code that people type, with Lumen. docs/CODE.md explains what it can do and who may.

	Config.CodeExecution decides whether any of it exists. That is read once, when the server starts, and nothing else
	can turn it on. When it is off, or the Lumen folder is missing, the modules below this one do nothing: no command,
	query or request about code is known, and nobody is sent anything. Only Features/Data/Server/Commands uses Scripts
	even then, to delete people from what was saved earlier.

	Where it exists, the creator can turn it off in the game, and back on. Until it is known what the creator saved, it
	is off, since that may be what was saved.
]]

local Server = script.Parent.Parent.Parent.Parent.Server
local Saved = require("@Server/Saved")
local Settings = require("@Server/Settings")
local Signal = require("@Shared/Signal")

local Code = {}

--- Fires when IsOn, or where code may run, may have changed.
Code.Changed = Signal.new() :: Signal.Signal<>

local isAvailable = Settings.CodeExecution.Enabled
if isAvailable then
	local lumen = Server:FindFirstChild("Lumen")
	if not lumen or not lumen:FindFirstChild("LumenLuau") or not lumen:FindFirstChild("LumenVM") then
		warn(
			"[Keystone] Config.CodeExecution is on, but this copy of Keystone comes without Lumen, which runs "
				.. "the code. It stays off. docs/CODE.md says how to add it."
		)
		isAvailable = false
	elseif not Settings.CodeExecution.Server and not Settings.CodeExecution.Clients then
		warn("[Keystone] Config.CodeExecution is on, but both Server and Clients are off. It stays off.")
		isAvailable = false
	end
end

--- Whether Config.luau turned it on and everything for it is there. Never changes.
function Code.IsAvailable(): boolean
	return isAvailable
end

--- Whether code can be run in this server now. Which places it can run in is in the settings.
function Code.IsOn(): boolean
	local settings = Settings.CodeExecution
	return isAvailable
		and (Saved.IsKnown() or Settings.InGameSettings.IgnoreSaved)
		and settings.Enabled
		and (settings.Server or settings.Clients)
end

if isAvailable then
	Settings.Follow({ "CodeExecution" }, function()
		Code.Changed:Fire()
	end)
	-- Whether it is known what was saved.
	local wasKnown = Saved.IsKnown()
	Saved.Changed:Connect(function()
		if Saved.IsKnown() ~= wasKnown then
			wasKnown = Saved.IsKnown()
			Code.Changed:Fire()
		end
	end)
end

return Code
