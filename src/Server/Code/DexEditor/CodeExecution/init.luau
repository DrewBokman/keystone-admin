--!nonstrict
-- Dex calls this after it makes its windows. The server only adds it for people who may run code.

local Dex = script:FindFirstAncestor("main_NewDex") :: any
local Shared = (game:GetService("ReplicatedStorage") :: any).Keystone.Shared

local Assist = require(Shared.Luau.Assist)
local CommandBar = require(script.CommandBar)
local Layout = require(script.ScriptEditor.Layout)
local Executor = require(script.Stores.Executor)
local ScriptEditor = require(script.ScriptEditor)
local Scripts = require(script.Stores.Scripts)
local Server = require(Dex.Stores.Server)
local State = require(Dex.Core.State)

return function(dex)
	local incoming, editorOpen = State.value(nil), State.value(false)
	local window

	--- Opens the console, or brings it to the front. The first time, before it has a place of its own, it opens
	--- where it covers as little of the script editor as it can.
	local function showConsole()
		local console = dex.Console.Window
		local frame = window.Frame
		local isNew = console.LastPosition == nil and not console.Docked:get() and not console.Open:get()
		local gui = frame:FindFirstAncestorOfClass("ScreenGui")
		if isNew and gui then
			local at, screen = frame.AbsolutePosition - gui.AbsolutePosition, gui.AbsoluteSize
			local area = {
				X = at.X,
				Y = at.Y,
				Width = frame.AbsoluteSize.X,
				Height = frame.AbsoluteSize.Y,
			}
			local size = console.FloatSize
			console.LastPosition = Vector2.new(Layout.beside(area, size.X, size.Y, screen.X, screen.Y))
		end
		console.Show()
	end

	local context = {
		CodeAssist = Assist.new(function(source: string)
			local ok, result = Server.invoke("CheckSyntax", source)
			return if ok then result else nil
		end, dex.API),
		Executor = Executor.new(dex.Scope, dex.Console.Write),
		Overlay = dex.Overlay,
		Scripts = Scripts.new(),
		View = dex.Console.View,
		Open = editorOpen,
		Incoming = incoming,
		ShowConsole = showConsole,
		AddUnloadCheck = dex.AddUnloadCheck,
		AddSettingsListener = dex.AddSettingsListener,
	}

	window = dex.AddWindow({
		Title = "Script Editor",
		Size = Vector2.new(820, 520),
		Build = function(scope, content)
			ScriptEditor(scope, content, context)
		end,
	})
	dex.Scope:Add(window.Open:onChange(function(open)
		editorOpen:set(open)
	end))

	CommandBar(dex.Scope, dex.Console, context, function(code: string?)
		window.Show()
		if code then
			incoming:set({ Code = code })
		end
	end)
end
