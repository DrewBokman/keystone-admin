--!strict
--[[
	Flying. Params: Id, which tells this flight from others on the same character.

	Based on the flight of Adonis: MIT licence, Copyright (c) 2016-2026 Sceleratis
	(https://github.com/Sceleratis), Epix Incorporated, and the Adonis Community. Keystone/Licences has the
	full text.

	The server makes the rig and the input for it, and decides about speed and noclip. Shared/Flight does
	the flying. This is the player's half: it says where they want to go and look, adds the button that
	touch screens need, tells them how to switch flight off and on, and remembers which it was when they get
	another character.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Flight = require(Client.Parent.Shared.Flight)
local LocalCharacter = require(Client.LocalCharacter)
local MoveInput = require(Client.MoveInput)
local Toasts = require(Client.Stores.Toasts)
local Warn = require(Client.Core.Warn)

local TOGGLE_ACTION = Disguise.Get("KeystoneFlightToggle")
local TOGGLE_TITLE = "Flight"
--- Buttons go in the lower right corner, next to the one for jumping. The usual places overlap that one.
local TOGGLE_POSITION = UDim2.fromScale(0.64, 0.1)

--- Tells the player how to stop and start, for what they are playing with.
local function explain(context: InputContext)
	local input = Device.Input:get()
	local how
	if input == "touch" then
		how = `Tap {TOGGLE_TITLE} to stop and start. The jump button goes up.`
	elseif input == "gamepad" then
		how = "Press the left stick to stop and start."
	else
		local toggle = context:FindFirstChild("Toggle") :: InputAction
		local binding = toggle:FindFirstChild("Keyboard") :: InputBinding
		how = `Press {binding.KeyCode.Name} to stop and start.`
	end
	Toasts.Show({ Kind = "info", Text = `You can fly. {how}` })
end

--- Tells the input actions what the player wants, every frame until the returned function is called.
local function steer(flight: Flight.Flight): () -> ()
	local context, humanoid = flight.Context, flight.Humanoid

	local function getAction(name: string): InputAction
		return context:FindFirstChild(name) :: InputAction
	end
	local function getBinding(action: string): InputBinding
		return getAction(action):FindFirstChild("Client") :: InputBinding
	end
	-- All of them now, because the experience may have removed them by the time the flight ends.
	local move, look = getBinding("Move"), getBinding("Look")
	local touchClimb, touchToggle = getBinding("TouchVertical"), getBinding("TouchToggle")
	local ignoreClimb, ignoreToggle = getBinding("IgnoreVertical"), getBinding("IgnoreToggle")

	--- Every key and button of an action.
	local function getKeys(action: InputAction): { Enum.KeyCode }
		local keys = {}
		for _, binding in action:GetChildren() do
			if binding:IsA("InputBinding") then
				for _, key in { binding.KeyCode, binding.Up, binding.Down } do
					if key ~= Enum.KeyCode.None then
						table.insert(keys, key)
					end
				end
			end
		end
		return keys
	end

	--- Keeps an action from counting while the player is typing or using freecam. An action can miss that
	--- its key was let go of meanwhile. It is ignored until that has been sorted out by pressing it again.
	local function guard(action: InputAction, ignore: InputBinding): (blocked: boolean) -> ()
		local ignored = false
		return function(blocked: boolean)
			if not blocked and ignored then
				local state: any = action:GetState()
				blocked = state ~= false and state ~= 0 and not MoveInput.IsHeld(getKeys(action))
			end
			ignored = blocked
			ignore:Fire(blocked)
		end
	end
	local guardClimb = guard(getAction("Vertical"), ignoreClimb)
	local guardToggle = guard(getAction("Toggle"), ignoreToggle)

	local hasTouch = UserInputService.TouchEnabled
	local pumping = RunService.PreSimulation:Connect(function()
		local isTaken = MoveInput.IsTaken()
		local blocked = isTaken or MoveInput.IsTyping()
		guardClimb(blocked)
		guardToggle(blocked)

		local wish = if isTaken then Vector3.zero else MoveInput.GetMove(humanoid)
		move:Fire(Vector2.new(wish.X, -wish.Z))
		-- The character keeps facing the same way while the camera flies on its own.
		local camera = Workspace.CurrentCamera
		if camera and not isTaken then
			look:Fire(camera.CFrame.LookVector)
		end
		-- The jump button has no key, only this result.
		if hasTouch then
			touchClimb:Fire(if humanoid.Jump and not blocked then 1 else 0)
		end
	end)

	if hasTouch then
		ContextActionService:BindAction(TOGGLE_ACTION, function(_, state: Enum.UserInputState)
			if state == Enum.UserInputState.Begin then
				touchToggle:Fire(not MoveInput.IsTaken())
			elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				touchToggle:Fire(false)
			end
			return Enum.ContextActionResult.Sink
		end, true)
		ContextActionService:SetTitle(TOGGLE_ACTION, TOGGLE_TITLE)
		ContextActionService:SetPosition(TOGGLE_ACTION, TOGGLE_POSITION)
	end

	return function()
		pumping:Disconnect()
		if hasTouch then
			ContextActionService:UnbindAction(TOGGLE_ACTION)
		end
		-- Roblox warns when input disappears that is still in use.
		move:Fire(Vector2.zero)
		look:Fire(Vector3.zero)
		touchClimb:Fire(0)
		touchToggle:Fire(false)
		ignoreClimb:Fire(false)
		ignoreToggle:Fire(false)
	end
end

return function(params: { [string]: any }): () -> ()
	local isOn = true
	local isExplained = false
	return LocalCharacter.Watch(function(parts)
		local player = Players.LocalPlayer
		local stopped = false
		local flight: Flight.Flight? = nil

		task.spawn(function()
			local rig, context = Flight.Await(player, parts.Root, params.Id)
			if stopped then
				return
			elseif not rig or not context then
				Warn("Can't fly, because a part of the flight didn't arrive.")
				return
			end
			local current =
				Flight.Run(player, parts.Character, parts.Humanoid, parts.Root, rig, context, isOn)
			current.OnDestroy = steer(current)
			flight = current
			if not isExplained then
				isExplained = true
				explain(context)
			end
		end)

		return function()
			stopped = true
			if flight then
				isOn = flight.On
				flight:Destroy()
			end
		end
	end)
end
