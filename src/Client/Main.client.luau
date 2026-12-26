--!strict
--- Client entry point. Connects to the server, then starts the interface.

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Client = script.Parent

-- This starts as soon as it arrives, which can be before the modules do. A require by a path doesn't wait for anything, so
-- all of them have to be there first, and .config, which says what "@Client" means.
for _, name in { ".config", "Shared", "Themes", "Client", "Features" } do
	local tree = Client.Parent:WaitForChild(name)
	while #tree:GetDescendants() < (tree:GetAttribute("Size") :: number? or 0) do
		tree.DescendantAdded:Wait()
	end
end

local Capes = require("@Features/Capes/Client/Capes")
local EffectRunner = require("./EffectRunner")
local Interface = require("@Client/Shell/Interface")
local Net = require("@Client/Stores/Net")
local Landing = require("@Client/Shake/Landing")
local Parts = require("@Client/Stores/Parts")
local Session = require("@Client/Stores/Session")
local Shake = require("./Shake")
local Sounds = require("./Sounds")
local Types = require("@Shared/Types")
local Warn = require("@Client/Core/Warn")

--- Seconds between attempts to connect.
local RETRY_SECONDS = 5

--- Yields until the server answers.
local function connect()
	while true do
		local hello, problem = Net.Hello()
		if hello then
			return hello
		end
		Warn(`Could not connect: {problem}`)
		task.wait(RETRY_SECONDS)
	end
end

--- The button that reports a player, while the game has one. It comes the same way.
local report: any = nil
--- The staff's part of the interface while the player has a role or may change the settings. The server sends it before the catalog that says so
--- and takes it away after the one that doesn't.
local staff: any = nil
--- Whether the server knows that it runs.
local isTold = false

local function follow(catalog: Types.Catalog)
	Session.SetCatalog(catalog)
	if catalog.CanReport then
		local module = Client:FindFirstChild("Report")
		if module then
			report = (require :: any)(module)
			report.Start()
		end
	elseif report then
		report.Stop()
	end
	if catalog.Role.Level > 0 or catalog.CanConfigure then
		local module = Client:FindFirstChild("Staff")
		if module then
			staff = (require :: any)(module)
			staff.Start()
			if not isTold then
				isTold = true
				Net.TellStarted()
			end
		end
	elseif staff then
		staff.Stop()
		isTold = false
	end
end

local hello = connect()
Parts.OnLost = function(name: string, isRemoved: boolean): { string }?
	local again = Net.Hello(name, isRemoved)
	return if again then again.Parts else nil
end
Session.SetCatalog(hello.Catalog)
Capes.Start()
Sounds.Start()
Landing()
Interface.Start()

Net.On("catalog", follow)
Net.On("effect", EffectRunner.Apply)
Net.On("effectData", EffectRunner.Receive)
Net.On("sound", Sounds.Receive)
Net.On("shake", Shake.Receive)
Parts.Expect(hello.Parts)
Net.WhenReady(function()
	follow(hello.Catalog)
end)
for _, effect in hello.Effects do
	Net.Deliver("effect", effect)
end
Net.Listen()
