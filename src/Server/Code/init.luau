--!strict
--[[
	Running code that people type, with Lumen. docs/CODE.md explains what it can do and who may.

	Config.CodeExecution decides whether any of it exists. It is read once, when the server starts, and
	nothing else can turn it on. When it is off, or the Lumen folder is missing, the modules below this one
	do nothing: no command, query or request about code is known, and nobody is sent anything. Only
	Commands/Data uses Scripts even then, to delete people from what was saved earlier.
]]

local Server = script.Parent
local Settings = require(Server.Settings)

local Code = {}

local isOn = Settings.CodeExecution.Enabled
if isOn then
	local lumen = Server:FindFirstChild("Lumen")
	if not lumen or not lumen:FindFirstChild("LumenLuau") or not lumen:FindFirstChild("LumenVM") then
		warn(
			"[Keystone] Config.CodeExecution is on, but this copy of Keystone comes without Lumen, which runs "
				.. "the code. It stays off. docs/CODE.md says how to add it."
		)
		isOn = false
	elseif not Settings.CodeExecution.Server and not Settings.CodeExecution.Clients then
		warn("[Keystone] Config.CodeExecution is on, but both Server and Clients are off. It stays off.")
		isOn = false
	end
end

--- Whether code can be run in this server. Never changes.
function Code.IsOn(): boolean
	return isOn
end

return Code
