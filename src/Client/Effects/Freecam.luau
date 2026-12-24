--!strict
--[[
	Moves the camera on its own while the character stays where it is.

	Mouse and keyboard: hold the right button to look, WASD to move, E and Q for up and down,
	Shift for faster, left Control for slower, wheel to change the speed.
	Gamepad: sticks to move and look, A and B for up and down.
	Touch: the thumbstick moves, dragging elsewhere looks around.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local MoveInput = require(Client.MoveInput)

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

local UP = { Enum.KeyCode.E, Enum.KeyCode.ButtonA }
local DOWN = { Enum.KeyCode.Q, Enum.KeyCode.ButtonB }
local FASTER = { Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonR2 }
local SLOWER = { Enum.KeyCode.LeftControl, Enum.KeyCode.ButtonL2 }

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

return function(_params: { [string]: any }): () -> ()
	local start = Workspace.CurrentCamera
	local previousType = start.CameraType
	local position = start.CFrame.Position
	local pitch, yaw = start.CFrame:ToOrientation()

	local speed = SPEED
	local velocity = Vector3.zero
	--- Rotation from events since the last frame.
	local turn = Vector2.zero
	local lookTouch: InputObject? = nil
	local touchPosition = Vector3.zero
	local holdsMouse = false

	local connections = {
		UserInputService.InputBegan:Connect(function(input, processed)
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
		end),
		UserInputService.InputChanged:Connect(function(input, processed)
			if input == lookTouch then
				local moved = input.Position - touchPosition
				touchPosition = input.Position
				turn += Vector2.new(moved.X, moved.Y) * TOUCH_SENSITIVITY
			elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
				speed = math.clamp(speed * WHEEL_STEP ^ input.Position.Z, MIN_SPEED, MAX_SPEED)
			end
		end),
		UserInputService.InputEnded:Connect(function(input)
			if input == lookTouch then
				lookTouch = nil
			end
		end),
	}

	--- Holds the pointer in place while the right button is down and returns its movement.
	local function readMouse(): Vector2
		local pressed = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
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

		local stick = MoveInput.GetStick(Enum.KeyCode.Thumbstick2) * STICK_SENSITIVITY * delta
		local look = turn + readMouse() + Vector2.new(stick.X, -stick.Y)
		turn = Vector2.zero
		yaw -= look.X
		pitch = math.clamp(pitch - look.Y, -MAX_PITCH, MAX_PITCH)
		local rotation = CFrame.fromOrientation(pitch, yaw, 0)

		local wish = MoveInput.GetMove() + Vector3.yAxis * MoveInput.GetAxis(UP, DOWN)
		local pace = speed
		if MoveInput.IsDown(FASTER) then
			pace *= FAST
		elseif MoveInput.IsDown(SLOWER) then
			pace *= SLOW
		end
		local direction = if wish.Magnitude > 1 then wish.Unit else wish
		local target = rotation:VectorToWorldSpace(direction) * pace
		velocity = velocity:Lerp(target, 1 - math.exp(-SMOOTHING * delta))
		position += velocity * delta

		local camera = Workspace.CurrentCamera
		-- A respawn hands the camera back to Roblox's scripts.
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		camera.CFrame = CFrame.new(position) * rotation
		camera.Focus = camera.CFrame * CFrame.new(0, 0, -10)
	end
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, render)

	return function()
		RunService:UnbindFromRenderStep(RENDER_STEP)
		for _, connection in connections do
			connection:Disconnect()
		end
		if holdsMouse then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		Workspace.CurrentCamera.CameraType = previousType
	end
end
