--!nonstrict
-- Dex calls this after it makes its windows. The server only adds it for people who may run code.

local Dex = script:FindFirstAncestor("main_NewDex") :: any
local Shared = (game:GetService("ReplicatedStorage") :: any).Keystone.Shared

local Assist = require(Shared.Luau.Assist)
local CommandBar = require(script.CommandBar)
local Executor = require(script.Stores.Executor)
local ScriptEditor = require(script.ScriptEditor)
local Scripts = require(script.Stores.Scripts)
local Server = require(Dex.Stores.Server)
local State = require(Dex.Core.State)

return function(dex)
	local incoming, editorOpen = State.value(nil), State.value(false)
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
		ShowConsole = function()
			dex.Console.Window.Open:set(true)
		end,
	}

	local window = dex.AddWindow({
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
		window.Open:set(true)
		if code then
			incoming:set({ Code = code })
		end
	end)
end
