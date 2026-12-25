--!strict
--[[
	Reads how the player wants to move, for effects that steer something themselves.

	Everything is read when asked for rather than collected from events, so no key can get
	stuck. While the player is typing, nothing counts as pressed.
]]

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local EffectRunner = require(script.Parent.EffectRunner)

--- Effects with a camera that the player flies, or that flies by itself.
local FLYING_CAMERAS = { "Freecam", "Film", "FilmShow", "Photo" }
local GAMEPAD = Enum.UserInputType.Gamepad1
--- Stick positions smaller than this are noise.
local DEAD_ZONE = 0.15

local FORWARD = { Enum.KeyCode.W, Enum.KeyCode.Up }
local BACKWARD = { Enum.KeyCode.S, Enum.KeyCode.Down }
local LEFT = { Enum.KeyCode.A }
local RIGHT = { Enum.KeyCode.D }

local MoveInput = {}

--- Roblox's own controls, which also handle touch thumbsticks. Missing in experiences that
--- replaced them.
local controls: any = nil

local function getControls(): any
	if controls then
		return controls
	end
	local scripts = Players.LocalPlayer:FindFirstChild("PlayerScripts")
	local module = scripts and scripts:FindFirstChild("PlayerModule")
	if module then
		local ok, result = pcall(function()
			return (require :: any)(module):GetControls()
		end)
		controls = if ok then result else nil
	end
	return controls
end

--- Whether a camera that flies on its own has the controls, in which case the character must not react to them.
function MoveInput.IsTaken(): boolean
	for _, name in FLYING_CAMERAS do
		if EffectRunner.Has(name) then
			return true
		end
	end
	return false
end

--- Whether the player is writing something, in which case keys mean letters.
function MoveInput.IsTyping(): boolean
	if UserInputService:GetFocusedTextBox() then
		return true
	end
	-- Roblox's own chat box doesn't show up there.
	local chat = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	return chat ~= nil and chat.IsFocused
end

--- Whether any of the keys or gamepad buttons is physically held, whatever it means at the moment.
function MoveInput.IsHeld(keys: { Enum.KeyCode }): boolean
	for _, key in keys do
		if UserInputService:IsKeyDown(key) or UserInputService:IsGamepadButtonDown(GAMEPAD, key) then
			return true
		end
	end
	return false
end

--- Whether any of the keys or gamepad buttons is held, and not to type.
function MoveInput.IsDown(keys: { Enum.KeyCode }): boolean
	return not MoveInput.IsTyping() and MoveInput.IsHeld(keys)
end

--- Like GetAxis, for when the player isn't typing.
local function readAxis(positive: { Enum.KeyCode }, negative: { Enum.KeyCode }): number
	local up = if MoveInput.IsHeld(positive) then 1 else 0
	local down = if MoveInput.IsHeld(negative) then 1 else 0
	return up - down
end

--- 1 when a key of the first list is held, -1 for the second, 0 for neither or both.
function MoveInput.GetAxis(positive: { Enum.KeyCode }, negative: { Enum.KeyCode }): number
	return if MoveInput.IsTyping() then 0 else readAxis(positive, negative)
end

--- Position of a gamepad stick. Up and right are positive.
function MoveInput.GetStick(stick: Enum.KeyCode): Vector2
	for _, input in UserInputService:GetGamepadState(GAMEPAD) do
		if input.KeyCode == stick then
			local position = Vector2.new(input.Position.X, input.Position.Y)
			return if position.Magnitude > DEAD_ZONE then position else Vector2.zero
		end
	end
	return Vector2.zero
end

--- What Roblox's input actions for walking say: right and forwards. Experiences can turn them off.
local function readMoveAction(): Vector2
	local contexts = Players.LocalPlayer:FindFirstChild("InputContexts")
	local context = contexts and contexts:FindFirstChild("CharacterContext")
	local action = context and context:FindFirstChild("MoveAction")
	if
		context
		and context:IsA("InputContext")
		and context.Enabled
		and action
		and action:IsA("InputAction")
		and action.Enabled
	then
		local state = action:GetState()
		if typeof(state) == "Vector2" then
			return state
		end
	end
	return Vector2.zero
end

--- Where a humanoid has been told to go, as seen by the camera: right and forwards.
local function readMoveDirection(humanoid: Humanoid): Vector2
	local right = Workspace.CurrentCamera.CFrame.RightVector * Vector3.new(1, 0, 1)
	if right.Magnitude < 1e-3 then
		return Vector2.zero
	end
	right = right.Unit
	local forward = Vector3.new(right.Z, 0, -right.X)
	return Vector2.new(humanoid.MoveDirection:Dot(right), humanoid.MoveDirection:Dot(forward))
end

--- Direction the player wants to go in, as the camera sees it: X is right and Z is backwards, like in a
--- CFrame. At most 1 long. The first of these that says anything wins: Roblox's input actions, where the
--- humanoid is told to go, Roblox's control scripts, and the keys themselves. Pass the humanoid to steer
--- something that carries it, so that an experience's own controls count.
function MoveInput.GetMove(humanoid: Humanoid?): Vector3
	if MoveInput.IsTyping() then
		return Vector3.zero
	end
	local flat = readMoveAction()
	if flat.Magnitude == 0 and humanoid then
		flat = readMoveDirection(humanoid)
	end
	local move = Vector3.new(flat.X, 0, -flat.Y)
	if move.Magnitude == 0 then
		local current = getControls()
		if current then
			move = current:GetMoveVector()
		end
	end
	if move.Magnitude == 0 then
		local stick = MoveInput.GetStick(Enum.KeyCode.Thumbstick1)
		local x = readAxis(RIGHT, LEFT)
		local z = readAxis(BACKWARD, FORWARD)
		move = Vector3.new(x + stick.X, 0, z - stick.Y)
	end
	return if move.Magnitude > 1 then move.Unit else move
end

return MoveInput
