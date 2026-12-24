--!strict
--- Client entry point. Connects to the server, then starts the interface.

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Client = script.Parent

-- This starts as soon as it arrives, which can be before the modules do.
for _, name in { "Shared", "Themes", "Client" } do
	local tree = Client.Parent:WaitForChild(name)
	while #tree:GetDescendants() < (tree:GetAttribute("Size") :: number? or 0) do
		tree.DescendantAdded:Wait()
	end
end

local AntiCheat = require(Client.Stores.AntiCheat)
local Capes = require(Client.Capes)
local Code = require(Client.Stores.Code)
local CommandBar = require(Client.Apps.CommandBar)
local EffectRunner = require(Client.EffectRunner)
local GameSettings = require(Client.Stores.GameSettings)
local Interface = require(Client.Shell.Interface)
local Net = require(Client.Stores.Net)
local Panel = require(Client.Apps.Panel)
local People = require(Client.Stores.People)
local Session = require(Client.Stores.Session)
local Sounds = require(Client.Sounds)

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

local hello = connect()
Session.SetCatalog(hello.Catalog)
Capes.Start()
Sounds.Start()
Interface.Start({ CommandBar = CommandBar, Panel = Panel })

Net.On("catalog", Session.SetCatalog)
Net.On("role", People.SetRole)
Net.On("code", Code.Receive)
Net.On("anticheat", AntiCheat.Receive)
Net.On("settings", GameSettings.Receive)
Net.On("effect", EffectRunner.Apply)
Net.On("effectData", EffectRunner.Receive)
Net.On("sound", Sounds.Receive)
for _, effect in hello.Effects do
	EffectRunner.Apply(effect)
end
Net.Listen()
