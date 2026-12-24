--!nonstrict
-- Starts the modules in main_NewDex/Extensions. docs/ARCHITECTURE.md lists what they get.

local Windows = require(script.Parent.Windows)

local EXTENSIONS_PLACE = 4 -- Where their windows go in the launcher: after the Console

--[[
	made is what Windows.create returned, and options what it was given. One that fails is warned about and
	skipped. Returns lost(), which gives what would be lost if Dex unloaded now, a string for each, and
	confirm(), to call when the player unloads it all the same.
]]
return function(scope, folder: Instance, windows, made, options): (() -> { string }, () -> ())
	local apps, console, consoleWindow = made.Apps, made.Console, made.ConsoleWindow
	-- Each returns what would be lost, or nil
	local unloadChecks: { (isSure: boolean?) -> string? } = {}
	local function log(context: string, message: string, messageType: Enum.MessageType)
		options.Logs:Add(context, message, messageType)
	end
	for _, module in folder:GetChildren() do
		local ok, problem = pcall(function()
			require(module)({
				Scope = scope,
				API = options.API,
				--- True when there's no NewDex server; Stores.Server's Local actions can be extended
				Portable = options.Portable,
				Overlay = options.Overlay,
				Console = table.freeze({
					Window = consoleWindow,
					Content = console.Content,
					View = console.View,
					Footer = console.Footer,
					AddButton = console.AddButton,
					--- Adds a line to the "Client" or "Server" log, as an Enum.MessageType
					Log = log,
					--- The same, as Keystone's script editor calls it
					Write = log,
				}),
				--- windowOptions are the same as Workspace:AddWindow
				AddWindow = function(windowOptions)
					local window = windows:AddWindow(windowOptions)
					table.insert(apps, EXTENSIONS_PLACE, Windows.toApp(windowOptions.Title, window))
					return window
				end,
				--- check() is asked before Dex unloads, and returns what would be lost, such as unsaved work, or nil.
				--- check(true) says that the player unloads it all the same.
				AddUnloadCheck = function(check: (isSure: boolean?) -> string?)
					table.insert(unloadChecks, check)
				end,
				--- Calls listener whenever a setting was changed in the Settings window
				AddSettingsListener = function(listener: () -> ())
					table.insert(options.SettingsListeners, listener)
				end,
			})
		end)
		if not ok then
			warn(`Dex extension {module.Name} failed to load: {problem}`)
		end
	end

	return function()
		local lost = {}
		for _, check in unloadChecks do
			local ok, text = pcall(check)
			if ok and type(text) == "string" and text ~= "" then
				table.insert(lost, text)
			end
		end
		return lost
	end, function()
		for _, check in unloadChecks do
			pcall(check, true)
		end
	end
end
