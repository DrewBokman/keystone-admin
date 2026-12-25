--!strict
--[[
	A camera that the player flies, while their character stays where it is. ;freecam is nothing but this, and ;film and
	;photo add a lens to it, which tilts and zooms.

		local camera = FreeCamera(scope, { HasLens = true })
		camera.Roll:set(10)
		camera.Look(frame, 40)      -- goes somewhere else at once
		camera.Paused:set(true)     -- lets go of the view, for something else that moves it

	Mouse and keyboard: hold the right button to look, WASD to move, E and Q for up and down, Shift for faster, left
	Control for slower, wheel to change the speed. Gamepad: sticks to move and look, A and B for up and down, and nothing
	while a button on the screen is selected. Touch: the thumbstick moves, dragging elsewhere looks around.

	With a lens: Z and C tilt, the wheel zooms while the right button is held, two fingers zoom, and the D-pad does both.

	When its scope ends the camera is Roblox's again, with the field of view that it had.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Keep = require(script.Parent.Keep)
local MoveInput = require(Client.MoveInput)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

export type Options = {
	--- Whether it can tilt and zoom. Without it the field of view is left alone.
	HasLens: boolean?,
	--- Studs per second to begin with.
	Speed: number?,
	--- Whether the wheel always zooms, instead of changing the speed.
	WheelZooms: boolean?,
	--- Where the camera really gets to on its way between two places. Everywhere if left out.
	Limit: ((from: Vector3, to: Vector3) -> Vector3)?,
	--- Called with where a click or a short tap was on the screen, and whether something else took it already: a button,
	--- or the thumbstick.
	OnTap: ((position: Vector2, isTaken: boolean) -> ())?,
}

export type FreeCamera = {
	--- Degrees. Only used with a lens.
	Roll: State.State<number>,
	Fov: State.State<number>,
	--- While this is on, something else moves the camera, and the character is still held.
	Paused: State.State<boolean>,
	GetFrame: () -> CFrame,
	--- Goes somewhere at once, without the tilt that the frame has.
	Look: (frame: CFrame) -> (),
}

local RENDER_STEP = "KeystoneFreecam"

--- Studs per second, and what the wheel can change it to.
local SPEED = 40
local MIN_SPEED = 5
local MAX_SPEED = 400
local WHEEL_STEP = 1.2
local FAST = 3
local SLOW = 0.25
--- How quickly movement follows input. Higher is snappier.
local SMOOTHING = 8
--- Radians per pixel for the mouse and touch, and per second for a stick.
local MOUSE_SENSITIVITY = math.rad(0.35)
local TOUCH_SENSITIVITY = math.rad(0.45)
local STICK_SENSITIVITY = math.rad(140)
local MAX_PITCH = math.rad(89)
--- Part of the screen, from the left and from the bottom, that Roblox's thumbstick uses.
local THUMBSTICK_WIDTH = 0.4
local THUMBSTICK_HEIGHT = 0.67
--- Field of view that turning is as fast as without a lens at. Closer up it is slower, or nobody could aim.
local USUAL_FOV = 70
local MIN_FOV, MAX_FOV = 10, 100
--- Degrees per second of the keys, and what one step of the wheel leaves of the field of view.
local ROLL_SPEED, ZOOM_SPEED = 40, 35
local WHEEL_ZOOM = 0.93
--- Pixels that a tap may move, and seconds that it may take.
local TAP_DISTANCE, TAP_SECONDS = 10, 0.35

local UP = { Enum.KeyCode.E, Enum.KeyCode.ButtonA }
local DOWN = { Enum.KeyCode.Q, Enum.KeyCode.ButtonB }
local FASTER = { Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonR2 }
local SLOWER = { Enum.KeyCode.LeftControl, Enum.KeyCode.ButtonL2 }
local TILT_LEFT, TILT_RIGHT =
	{ Enum.KeyCode.Z, Enum.KeyCode.DPadLeft }, { Enum.KeyCode.C, Enum.KeyCode.DPadRight }
local CLOSER, WIDER = { Enum.KeyCode.DPadUp }, { Enum.KeyCode.DPadDown }

--- Keeps the character still. Roblox's controls tell it where to go every frame, before the
--- camera is updated, and the last instruction counts.
local function holdCharacter()
	local player = Players.LocalPlayer
	player:Move(Vector3.zero)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Jump = false
	end
end

--- Whether a touch began where the thumbstick is.
local function isOnThumbstick(position: Vector3, viewport: Vector2): boolean
	return position.X < viewport.X * THUMBSTICK_WIDTH and position.Y > viewport.Y * (1 - THUMBSTICK_HEIGHT)
end

return function(scope: Scope.Scope, options: Options): FreeCamera
	local start = Workspace.CurrentCamera
	local previousType, previousFrame = start.CameraType, start.CFrame
	local hasLens = options.HasLens == true
	-- Another effect can change the field of view meanwhile, and that counts in the end.
	local keep = Keep.new(scope)
	local position = start.CFrame.Position
	local pitch, yaw = start.CFrame:ToOrientation()

	local roll = State.value(0)
	local fov = State.value(math.clamp(start.FieldOfView, MIN_FOV, MAX_FOV))
	local paused = State.value(false)

	local speed = options.Speed or SPEED
	local velocity = Vector3.zero
	--- Rotation from events since the last frame.
	local turn = Vector2.zero
	local lookTouch: InputObject? = nil
	local touchPosition = Vector3.zero
	--- Touches that can still turn out to be taps.
	local touches: { [InputObject]: { From: Vector3, At: number, IsTaken: boolean } } = {}
	local pinchFov = fov:get()
	local holdsMouse = false

	local function zoomTo(value: number)
		fov:set(math.clamp(value, MIN_FOV, MAX_FOV))
	end

	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		local camera = Workspace.CurrentCamera
		if
			input.UserInputType == Enum.UserInputType.Touch
			and not processed
			and not lookTouch
			and not isOnThumbstick(input.Position, camera.ViewportSize)
		then
			lookTouch = input
			touchPosition = input.Position
		end
	end)
	scope:Connect(UserInputService.InputChanged, function(input: InputObject, processed: boolean)
		if input == lookTouch then
			local moved = input.Position - touchPosition
			touchPosition = input.Position
			turn += Vector2.new(moved.X, moved.Y) * TOUCH_SENSITIVITY
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			if hasLens and not paused:get() and (holdsMouse or options.WheelZooms) then
				zoomTo(fov:get() * WHEEL_ZOOM ^ input.Position.Z)
			else
				speed = math.clamp(speed * WHEEL_STEP ^ input.Position.Z, MIN_SPEED, MAX_SPEED)
			end
		end
	end)
	scope:Connect(UserInputService.InputEnded, function(input: InputObject)
		if input == lookTouch then
			lookTouch = nil
		end
	end)
	if options.OnTap then
		local onTap = options.OnTap
		scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
			if input.UserInputType == Enum.UserInputType.Touch then
				touches[input] = { From = input.Position, At = os.clock(), IsTaken = processed }
			elseif input.UserInputType == Enum.UserInputType.MouseButton1 and not paused:get() then
				onTap(Vector2.new(input.Position.X, input.Position.Y), processed)
			end
		end)
		scope:Connect(UserInputService.InputEnded, function(input: InputObject)
			local touch = touches[input]
			touches[input] = nil
			if
				touch
				and not paused:get()
				and os.clock() - touch.At <= TAP_SECONDS
				and (input.Position - touch.From).Magnitude <= TAP_DISTANCE
			then
				onTap(Vector2.new(input.Position.X, input.Position.Y), touch.IsTaken)
			end
		end)
	end
	if hasLens then
		scope:Connect(
			UserInputService.TouchPinch,
			function(_: any, scale: number, _: number, state: Enum.UserInputState, processed: boolean)
				if processed or paused:get() then
					return
				elseif state == Enum.UserInputState.Begin then
					pinchFov = fov:get()
				end
				-- Two fingers don't turn the view as well.
				turn = Vector2.zero
				if scale > 0.01 then
					zoomTo(pinchFov / scale)
				end
			end
		)
	end

	--- Holds the pointer in place while the right button is down and returns its movement.
	local function readMouse(): Vector2
		local pressed = not paused:get()
			and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
		if pressed ~= holdsMouse then
			holdsMouse = pressed
			UserInputService.MouseBehavior = if pressed
				then Enum.MouseBehavior.LockCurrentPosition
				else Enum.MouseBehavior.Default
		end
		return if pressed then UserInputService:GetMouseDelta() * MOUSE_SENSITIVITY else Vector2.zero
	end

	local function render(delta: number)
		holdCharacter()
		local moved = readMouse()
		if paused:get() then
			velocity, turn = Vector3.zero, Vector2.zero
			return
		end
		-- The sticks and buttons go through the buttons on the screen while one is selected.
		local isSelecting = hasLens and GuiService.SelectedObject ~= nil
		local closeness = if hasLens then math.min(1, fov:get() / USUAL_FOV) else 1

		local stick = if isSelecting
			then Vector2.zero
			else MoveInput.GetStick(Enum.KeyCode.Thumbstick2) * STICK_SENSITIVITY * delta
		local look = (turn + moved + Vector2.new(stick.X, -stick.Y)) * closeness
		turn = Vector2.zero
		yaw -= look.X
		pitch = math.clamp(pitch - look.Y, -MAX_PITCH, MAX_PITCH)
		if hasLens and not isSelecting then
			local tilt = MoveInput.GetAxis(TILT_RIGHT, TILT_LEFT)
			-- Control and Z takes something back in an editor.
			if tilt ~= 0 and not MoveInput.IsDown(SLOWER) then
				roll:set(math.clamp(roll:get() - tilt * ROLL_SPEED * delta, -180, 180))
			end
			local zoom = MoveInput.GetAxis(WIDER, CLOSER)
			if zoom ~= 0 then
				zoomTo(fov:get() + zoom * ZOOM_SPEED * delta)
			end
		end
		local rotation = CFrame.fromOrientation(pitch, yaw, 0)

		local wish = if isSelecting
			then Vector3.zero
			else MoveInput.GetMove() + Vector3.yAxis * MoveInput.GetAxis(UP, DOWN)
		local pace = speed
		if MoveInput.IsDown(FASTER) then
			pace *= FAST
		elseif MoveInput.IsDown(SLOWER) then
			pace *= SLOW
		end
		local direction = if wish.Magnitude > 1 then wish.Unit else wish
		local target = rotation:VectorToWorldSpace(direction) * pace
		velocity = velocity:Lerp(target, 1 - math.exp(-SMOOTHING * delta))
		local to = position + velocity * delta
		position = if options.Limit then options.Limit(position, to) else to

		local camera = Workspace.CurrentCamera
		-- A respawn hands the camera back to Roblox's scripts.
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		local frame = CFrame.new(position) * rotation
		if hasLens then
			frame *= CFrame.Angles(0, 0, math.rad(roll:get()))
			keep.Hold(camera, "FieldOfView", fov:get())
		end
		camera.CFrame = frame
		camera.Focus = camera.CFrame * CFrame.new(0, 0, -10)
	end
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, render)

	scope:Add(function()
		RunService:UnbindFromRenderStep(RENDER_STEP)
		if holdsMouse then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		Workspace.CurrentCamera.CameraType = previousType
		if previousType == Enum.CameraType.Scriptable then
			Workspace.CurrentCamera.CFrame = previousFrame
		end
	end)

	return {
		Roll = roll,
		Fov = fov,
		Paused = paused,
		GetFrame = function()
			return CFrame.new(position) * CFrame.fromOrientation(pitch, yaw, 0)
		end,
		Look = function(frame)
			position = frame.Position
			pitch, yaw = frame:ToOrientation()
			pitch = math.clamp(pitch, -MAX_PITCH, MAX_PITCH)
			velocity, turn = Vector3.zero, Vector2.zero
		end,
	}
end
