--!strict
--- Client entry point. Connects to the server, then starts the interface.

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Client = script.Parent
local Capes = require(Client.Capes)
local Code = require(Client.Stores.Code)
local CommandBar = require(Client.Apps.CommandBar)
local EffectRunner = require(Client.EffectRunner)
local Interface = require(Client.Shell.Interface)
local Net = require(Client.Stores.Net)
local Panel = require(Client.Apps.Panel)
local People = require(Client.Stores.People)
local Session = require(Client.Stores.Session)

--- Seconds between attempts to connect.
local RETRY_SECONDS = 5

--- Yields until the server answers.
local function connect()
	while true do
		local hello, problem = Net.Hello()
		if hello then
			return hello
		end
		warn(`[Keystone] Could not connect: {problem}`)
		task.wait(RETRY_SECONDS)
	end
end

Capes.Start()

local hello = connect()
Session.SetCatalog(hello.Catalog)
Interface.Start({ CommandBar = CommandBar, Panel = Panel })

Net.On("catalog", Session.SetCatalog)
Net.On("role", People.SetRole)
Net.On("code", Code.Receive)
Net.On("effect", EffectRunner.Apply)
Net.On("effectData", EffectRunner.Receive)
for _, effect in hello.Effects do
	EffectRunner.Apply(effect)
end
Net.Listen()
