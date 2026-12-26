--!strict
--!native
--[[
	How hurt bots are that fight, over their heads, and what each blow takes. See Server/Blows, which sends it.

		Bars      the health of the nearest ones that aren't whole
		Numbers   what a blow took, jumping off whoever was hit

	Params say which looks have a bar and in which color. News of who was hit come on the stream of bots, and may get lost: then a bar is
	right two seconds later. Where somebody is comes from the effect Horde, see Horde/Sight. All bars and labels are made when this
	starts and used again and again. In a fight nothing is made.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Bars = require("@self/Bars")
local Detail = require("@Features/Capes/Client/Capes/Detail")
local Device = require("@Client/Core/Device")
local Motion = require("@Client/Theme/Motion")
local Net = require("@Client/Stores/Net")
local Numbers = require("@self/Numbers")
local Scope = require("@Client/Core/Scope")
local Sight = require("@Features/Bots/Client/Effects/Horde/Sight")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")
local Wire = require("@Features/Bots/Shared/BlowsWire")

type Params = Wire.Params

--- By the steps of Capes/Detail, how many bars and numbers there are at most, and how many studs away they can be.
type Kind = { Bars: { number }, Numbers: { number }, Reach: number }
local COMPUTER: Kind = { Bars = { 12, 20, 30, 40, 40 }, Numbers = { 5, 8, 12, 16, 16 }, Reach = 90 }
local TOUCH: Kind = { Bars = { 6, 10, 15, 15, 15 }, Numbers = { 3, 5, 7, 7, 7 }, Reach = 60 }
--- Studs between the camera and what it looks at up to which that counts as where the player is.
local FOLLOWS = 80

--- From where distances count: whoever the camera follows, so that it can turn around them without anything changing.
local function getPlace(): Vector3?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local place, focus = camera.CFrame.Position, camera.Focus.Position
	return if (focus - place).Magnitude <= FOLLOWS then focus else place
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local kind = State.computed(scope, { Device.Input }, function(input): Kind
		return if input == "touch" then TOUCH else COMPUTER
	end)
	local bars = Bars(scope, COMPUTER.Bars[#COMPUTER.Bars])
	local numbers = Numbers(scope, COMPUTER.Numbers[#COMPUTER.Numbers])

	--- By look, the color of its bars.
	local colors: { [number]: Color3 } = {}
	local paints = (params :: any).Paints :: { Wire.Paint }
	local function paint()
		table.clear(colors)
		for _, one in paints do
			colors[one.Look] = if one.Color then Theme.visible(one.Color) else Theme.color("Danger"):get()
		end
		bars.Paint(colors)
	end
	paint()
	-- Themes can change while bars are there, also only in one of these.
	local seen = State.computed(
		scope,
		{ Theme.color("Base"), Theme.color("Text"), Theme.color("Danger") },
		function(...: Color3): { Color3 }
			return { ... }
		end
	)
	scope:Add(seen:onChange(paint))

	local tick: number? = nil
	local function read(packet: buffer)
		local sent = Wire.TickOf(packet)
		if not sent then
			return
		end
		-- What was overtaken still tells what a blow took, but not how much is left.
		local isLate = tick ~= nil and (tick - sent) % 65536 < 32768 and tick ~= sent
		if not isLate then
			tick = sent
		end
		local place = getPlace()
		Wire.Read(packet, function(blow)
			local entry = Sight.Find(blow.Id)
			if not entry or not colors[entry.Look] then
				return
			end
			if not isLate then
				bars.Note(entry, blow.Health)
			end
			if blow.Damage > 0 and place then
				local away = (Vector3.new(entry.X, entry.Y, entry.Z) - place).Magnitude
				if away <= kind:get().Reach then
					numbers.Add(entry, blow.Damage, blow.IsCritical, blow.Health <= 0, away)
					if not Motion.Reduced:get() then
						Sight.Flinch(entry)
					end
				end
			end
		end)
	end
	scope:Add(Net.OnStream(read))
	-- After bots have moved in this frame.
	scope:Connect(RunService.PostSimulation, function(delta: number)
		local now, own, step = os.clock(), kind:get(), Detail.GetStep()
		-- What hides the interface can't hide what is in the world.
		bars.Show(numbers.IsOn())
		bars.Step(now, delta, getPlace(), own.Bars[step], own.Reach)
		numbers.Step(now, own.Numbers[step], own.Reach)
	end)

	return function()
		scope:Destroy()
	end, function(data: Params)
		paints = data.Paints
		paint()
	end
end
