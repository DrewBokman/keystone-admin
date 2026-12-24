--!strict
--[[
	The holder's half of a gravity gun: it asks to grab what they point at, says where they aim while they carry it, and throws
	it or lets go. What can be carried and where that is, is decided on the server, see Server/Services/GravityGun.
	Client/Effects/Tether draws it.

	With a mouse or a gamepad the button is held. On a touch screen a tap grabs, because fingers have to move the camera, and
	the buttons of Wield/CarryBar do the rest.

	Params: Farthest, the studs at which something can be carried at most.

	The server sends Id and maybe a Message when it lets go of something by itself.
]]

local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local Aim = require(script.Parent.Wield.Aim)
local CarryBar = require(script.Parent.Wield.CarryBar)
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Follow = require(script.Parent.Wield.Follow)
local MoveInput = require(Client.MoveInput)
local Net = require(Client.Stores.Net)
local Scope = require(Client.Core.Scope)
local Toasts = require(Client.Stores.Toasts)
local Zoom = require(script.Parent.Wield.Zoom)

--- Seconds between telling where they aim, when that changed and when it didn't, and how many of those can be on their way.
local OFTEN, ALWAYS, MOST_WAITING = 1 / 12, 0.6, 4
--- Studs per notch of the wheel, and per second with a button held.
local NOTCH, GLIDE = 3, 26
--- Changes of the direction, and of the camera in studs, that are worth telling.
local TURNED, MOVED = 0.002, 0.1

local THROW, FARTHER, NEARER =
	Disguise.Get("KeystoneThrow"), Disguise.Get("KeystoneFarther"), Disguise.Get("KeystoneNearer")
--- Above what the experience and Roblox do with the same keys, but only while something is carried.
local PRIORITY = Enum.ContextActionPriority.High.Value + 10

--- What is carried, how far away it is to be, and how near it can get, which depends on how large it is.
type Carried = { Id: number, Distance: number, Nearest: number, Scope: Scope.Scope }

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local aim = Aim(scope)
	local carried: Carried? = nil
	--- While the server is asked for something, and whether they let go meanwhile.
	local isAsking, hasLetGo = false, false
	--- What the server let go of before its answer to the request for it was here.
	local lost: number? = nil
	local hasExplained = false

	local function tell(message: string?)
		if message then
			Toasts.Show({ Kind = "warning", Text = message }, nil, { Key = "tool" })
		end
	end
	local function ask(what: string, ray: Ray, distance: number?): (boolean, string?, any)
		return Net.UseTool(
			"grab",
			{ Do = what, Origin = ray.Origin, Direction = ray.Direction, Distance = distance }
		)
	end
	local function forget()
		local now = carried
		carried = nil
		if now then
			now.Scope:Destroy()
		end
	end
	--- Ends it here at once, and then on the server.
	local function finish(what: "throw" | "drop")
		local ray = aim(true)
		if carried and ray then
			forget()
			ask(what, ray)
		end
	end

	--- Tells the server where they aim, for as long as something is carried.
	local function steer(now: Carried)
		local waiting, lastAt = 0, 0
		local last: Ray? = nil
		local lastDistance = now.Distance
		now.Scope:Connect(RunService.Heartbeat, function()
			local ray, since = aim(true), os.clock() - lastAt
			if not ray or since < OFTEN or waiting >= MOST_WAITING then
				return
			end
			local isSame = last ~= nil
				and (last.Direction - ray.Direction).Magnitude < TURNED
				and (last.Origin - ray.Origin).Magnitude < MOVED
				and lastDistance == now.Distance
			if isSame and since < ALWAYS then
				return
			end
			last, lastDistance, lastAt = ray, now.Distance, os.clock()
			waiting += 1
			task.spawn(function()
				ask("move", ray, now.Distance)
				waiting -= 1
			end)
		end)
	end

	--- Everything that changes the distance, and the key to throw.
	local function listen(now: Carried)
		local function change(studs: number)
			now.Distance = math.clamp(now.Distance + studs, now.Nearest, params.Farthest)
		end
		now.Scope:Add(Zoom())
		now.Scope:Connect(UserInputService.InputChanged, function(input: InputObject, isProcessed: boolean)
			-- Not over a list that scrolls.
			if input.UserInputType == Enum.UserInputType.MouseWheel and not isProcessed then
				change(input.Position.Z * NOTCH)
			end
		end)
		local pinched = 1
		now.Scope:Connect(
			UserInputService.TouchPinch,
			function(_, scale: number, _, state: Enum.UserInputState, isProcessed: boolean)
				if state == Enum.UserInputState.Begin then
					pinched = scale
				elseif not isProcessed and scale > 0 and pinched > 0 then
					change(now.Distance * (scale / pinched - 1))
					pinched = scale
				end
			end
		)
		local glide = 0
		now.Scope:Connect(RunService.Heartbeat, function(delta: number)
			if glide ~= 0 then
				change(glide * GLIDE * delta)
			end
		end)
		local function bind(action: string, run: (isDown: boolean) -> (), ...: Enum.KeyCode)
			ContextActionService:BindActionAtPriority(action, function(_, state: Enum.UserInputState)
				if MoveInput.IsTyping() then
					return Enum.ContextActionResult.Pass
				end
				run(state == Enum.UserInputState.Begin)
				return Enum.ContextActionResult.Sink
			end, false, PRIORITY, ...)
			now.Scope:Add(function()
				ContextActionService:UnbindAction(action)
			end)
		end
		bind(THROW, function(isDown)
			if isDown then
				task.spawn(finish, "throw")
			end
		end, Enum.KeyCode.F, Enum.KeyCode.ButtonX)
		bind(FARTHER, function(isDown)
			glide = if isDown then 1 else 0
		end, Enum.KeyCode.DPadUp)
		bind(NEARER, function(isDown)
			glide = if isDown then -1 else 0
		end, Enum.KeyCode.DPadDown)
	end

	local function grab(held: Scope.Scope)
		if isAsking or carried then
			return
		end
		local ray = aim()
		if not ray then
			return
		end
		isAsking, hasLetGo, lost = true, false, nil
		local isDone, message, answer = ask("grab", ray)
		isAsking = false
		if not isDone then
			tell(message)
			return
		elseif lost == answer.Id then
			return
		end
		local now: Carried = {
			Id = answer.Id,
			Distance = answer.Distance,
			Nearest = answer.Nearest,
			Scope = Scope.new(),
		}
		carried = now
		if hasLetGo or held:IsDestroyed() then
			finish("drop")
			return
		end
		listen(now)
		steer(now)
		CarryBar(now.Scope, {
			Name = answer.Name,
			OnThrow = function()
				finish("throw")
			end,
			OnDrop = function()
				finish("drop")
			end,
		})
	end

	--- Says once what to do with it.
	local function explain()
		if hasExplained then
			return
		end
		hasExplained = true
		local input = Device.Input:get()
		local how = if input == "touch"
			then "Tap something loose"
			elseif input == "gamepad" then "Aim at something loose and hold the right trigger"
			else "Hold the mouse on something loose"
		Toasts.Show({ Kind = "info", Text = `{how} to carry it.` }, nil, { Key = "tool" })
	end

	Follow(scope, "KeystoneClaw", function(held, tool)
		explain()
		held:Connect(tool.Activated, function()
			-- The touch behind it may only be told right after.
			task.defer(grab, held)
		end)
		held:Connect(tool.Deactivated, function()
			if Device.Input:get() == "touch" then
				return
			end
			hasLetGo = true
			if carried then
				finish("drop")
			end
		end)
		held:Add(function()
			-- The server notices by itself that it was put away.
			forget()
		end)
	end)

	return function()
		scope:Destroy()
		forget()
	end, function(data)
		if carried and carried.Id == data.Id then
			forget()
			tell(data.Message)
		elseif isAsking then
			lost = data.Id
			tell(data.Message)
		end
	end
end
