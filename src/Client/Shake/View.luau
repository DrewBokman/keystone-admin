--!strict
--[[
	Moves the camera for as long as a picture is painted, and puts it back right after that. So everything that reads it finds
	it steady: the camera scripts, tools that aim, clicks, a replay, and the game's own scripts.

		RenderStepped, PreRender   everybody reads and moves the camera
		                           Show moves it, after all of them
		                           the picture is painted
		PreAnimation               Rest puts it back

	Nothing is connected while nothing shakes.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Mix = require(script.Parent.Mix)

--- Pictures in a row that were painted before a deferred function ran, after which it is no longer deferred.
local LATE = 3

local View = {}

--- Studs per degree when two views are compared.
local WEIGHT = 0.1

--- The camera that is moved right now, where it was and where that put it.
local moved: { Camera: Camera, Steady: CFrame, Shaken: CFrame }? = nil
local connections: { RBXScriptConnection } = {}
--- The name that puts it back before anybody else in a frame, in case the step after the picture was left out.
local BINDING = "KeystoneShakeRest"
--- Whether a function is waiting to move the camera, and how often it came too late.
local isWaiting, late = false, 0

local function difference(a: CFrame, b: CFrame): number
	local change = a:ToObjectSpace(b)
	local _, angle = change:ToAxisAngle()
	return change.Position.Magnitude + math.deg(math.abs(angle)) * WEIGHT
end

--- Puts the camera back. Where something else has moved it meanwhile, only the shaking is taken out of that. If it was put
--- somewhere without the shaking, it stays there.
function View.Rest()
	isWaiting = false
	local was = moved
	if not was then
		return
	end
	moved = nil
	local camera, now = was.Camera, was.Camera.CFrame
	if now == was.Shaken then
		camera.CFrame = was.Steady
	elseif difference(was.Shaken, now) < difference(was.Steady, now) then
		camera.CFrame = now * was.Shaken:Inverse() * was.Steady
	end
end

local function show(motion: Mix.Motion)
	View.Rest()
	local camera = Workspace.CurrentCamera
	if not camera or motion == Mix.STILL then
		return
	end
	local steady = camera.CFrame
	camera.CFrame = steady
		* CFrame.new(motion.Shift)
		* CFrame.fromOrientation(math.rad(motion.Turn.X), math.rad(motion.Turn.Y), math.rad(motion.Turn.Z))
	-- The camera may keep it with fewer digits.
	moved = { Camera = camera, Steady = steady, Shaken = camera.CFrame }
end

function View.IsRunning(): boolean
	return #connections > 0
end

--- Asks for the movement before each picture, until Stop. Ask gets the seconds since the last one.
function View.Start(ask: (dt: number) -> Mix.Motion)
	if #connections > 0 then
		return
	end
	RunService:BindToRenderStep(BINDING, Enum.RenderPriority.First.Value, View.Rest)
	table.insert(
		connections,
		RunService.PreRender:Connect(function(dt: number)
			local motion = ask(dt)
			if not View.IsRunning() then
				return
			elseif late >= LATE then
				show(motion)
				return
			end
			isWaiting = true
			-- After everything else that is connected to this moment.
			task.defer(function()
				if isWaiting then
					isWaiting = false
					late = 0
					show(motion)
				end
			end)
		end)
	)
	table.insert(
		connections,
		RunService.PreAnimation:Connect(function()
			if isWaiting then
				late += 1
			end
			View.Rest()
		end)
	)
end

--- Puts the camera back and lets go of everything.
function View.Stop()
	View.Rest()
	if #connections > 0 then
		RunService:UnbindFromRenderStep(BINDING)
	end
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
end

return View
