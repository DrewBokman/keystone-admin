--!strict
--[[
	The holder's half of a grapple hook. It asks the server to shoot where they aim, and while the hook holds, it swings their
	character on the rope, see Shared/Grapple. The server decides what a hook holds on to, and cuts the rope when it can't be held any
	more, see Server/Grapple. Client/Effects/Ropes draws it for everybody.

	A click shoots, and holding it reels in: a short click swings, a long one pulls them there. Clicking again somewhere else shoots
	anew, and jump lets go. On a touch screen a tap shoots, and buttons do the rest.

	Params: Cooldown, the seconds until the next shot.

	The server sends Over, the ID of a hook that doesn't hold any more.
]]

local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Aim = require("@Client/Effects/Wield/Aim")
local Air = require("@Features/Gadgets/Client/Effects/Ride/Air")
local Body = require("@Features/Gadgets/Client/Effects/Ride/Body")
local Device = require("@Client/Core/Device")
local Disguise = require("@Shared/Disguise")
local Dock = require("@Features/Gadgets/Client/Effects/Ride/Dock")
local Follow = require("@Client/Effects/Wield/Follow")
local KeyHint = require("@Client/Components/KeyHint")
local LocalCharacter = require("@Client/LocalCharacter")
local MoveInput = require("@Client/MoveInput")
local Net = require("@Client/Stores/Net")
local Own = require("@Features/Gadgets/Client/Effects/Ride/Own")
local Scope = require("@Client/Core/Scope")
local Sounds = require("@Client/Sounds")
local State = require("@Client/Core/State")
local Swinging = require("@Features/Gadgets/Shared/Grapple")
local Toasts = require("@Client/Stores/Toasts")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")
local Turn = require("@Features/Gadgets/Client/Effects/Ride/Turn")
local Wish = require("@Features/Gadgets/Client/Effects/Ride/Wish")

--- What they hang on.
type Hanging = { Hook: ToolShows.Hook, Rope: Swinging.Rope?, Scope: Scope.Scope }

local LEVEL = Vector3.new(1, 0, 1)
local JUMP = { Enum.KeyCode.Space, Enum.KeyCode.ButtonA }
local REEL_IN, LET_OUT = Disguise.Get("KeystoneReelIn"), Disguise.Get("KeystoneLetOut")
--- Above what the experience and Roblox do with the same keys, but only while they hang on it.
local PRIORITY = Enum.ContextActionPriority.High.Value + 10
--- Seconds within which a click is a short one, and until the next try after a shot that was refused.
local CLICK, AGAIN = 0.2, 0.25
--- Studs over the ground in which they stand, and studs per second upwards that aren't standing.
local STANDS, RISES = 0.5, 4
--- Radians that a body leans at most towards the rope, and into a fall.
local LEANS, FALLS = 0.75, 0.3
--- Seconds that a fall takes at most after they let go.
local LONGEST = 8
--- Studs of rope for one click of the drum.
local CLICKS = 4

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local aim = Aim(scope)
	local air = Air(scope)
	local hanging: Hanging? = nil
	--- When they let go, while they still fly from it.
	local fallsSince: number? = nil
	--- What reels: the button that shoots, the key and buttons for in and out.
	local isHeld, keyIn, keyOut = false, false, false
	local touchIn, touchOut = State.value(false), State.value(false)
	local isHanging = State.value(false)
	--- The last hook that the server took back, before its answer to the shot was here.
	local lost: number? = nil
	local isAsking, readyAt = false, 0
	--- When the hook that they hang on was shot.
	local startedAt = 0
	local hasExplained = false
	scope:Add(Sounds.Preload({ "HookReels", "AirRushes" }))

	local function forget()
		local now = hanging
		hanging = nil
		Own.Rope = nil
		isHanging:set(false)
		if now then
			now.Scope:Destroy()
		end
	end
	--- Lets go here at once, and then on the server.
	local function drop()
		if hanging then
			forget()
			local camera = Workspace.CurrentCamera
			local eye = if camera then camera.CFrame else CFrame.identity
			task.spawn(
				Net.UseTool,
				"hook",
				{ Do = "drop", Origin = eye.Position, Direction = eye.LookVector }
			)
		end
	end

	local function listen(own: Scope.Scope)
		local function bind(action: string, run: (isDown: boolean) -> (), ...: Enum.KeyCode)
			ContextActionService:BindActionAtPriority(action, function(_, state: Enum.UserInputState)
				if MoveInput.IsTyping() then
					return Enum.ContextActionResult.Pass
				end
				run(state == Enum.UserInputState.Begin)
				return Enum.ContextActionResult.Sink
			end, false, PRIORITY, ...)
			own:Add(function()
				ContextActionService:UnbindAction(action)
			end)
		end
		bind(REEL_IN, function(isDown)
			keyIn = isDown
		end, Enum.KeyCode.E, Enum.KeyCode.DPadUp)
		bind(LET_OUT, function(isDown)
			keyOut = isDown
		end, Enum.KeyCode.Q, Enum.KeyCode.DPadDown)
		own:Add(function()
			keyIn, keyOut = false, false
		end)
	end

	local function shoot(held: Scope.Scope)
		local ray = aim()
		if not ray or isAsking or os.clock() < readyAt then
			return
		end
		readyAt = os.clock() + params.Cooldown
		isAsking, lost = true, nil
		local isDone, message, answer = Net.UseTool("hook", {
			Do = "shoot",
			Origin = ray.Origin,
			Direction = ray.Direction,
		})
		isAsking = false
		if scope:IsDestroyed() then
			return
		elseif not isDone then
			readyAt = os.clock() + AGAIN
			if message then
				Toasts.Show({ Kind = "warning", Text = message }, nil, { Key = "tool" })
			end
			return
		end
		-- The server has let go of the one before.
		forget()
		local hook: ToolShows.Hook? = answer and answer.Hook
		if hook and hook.Id ~= lost and not held:IsDestroyed() then
			local own = Scope.new()
			hanging = { Hook = hook, Rope = nil, Scope = own }
			startedAt = os.clock()
			isHanging:set(true)
			listen(own)
		end
	end

	local function readReel(): number
		local touch = Device.Input:get() == "touch"
		local isIn = keyIn or (isHeld and not touch) or touchIn:get()
		local isOut = keyOut or touchOut:get()
		return if isIn then 1 elseif isOut then -1 else 0
	end

	scope:Add(LocalCharacter.Watch(function(own): () -> ()
		local mine = Scope.new()
		local humanoid, root = own.Humanoid, own.Root
		local body = Body(mine, own, "KeystoneGrapple", { Swinging.EFFECT })
		local turn = Turn.new(root.CFrame)
		local wasJump, clicked = false, 0

		local function rest()
			body.Rest()
			fallsSince = nil
			if Own.EndFling == rest then
				Own.EndFling = nil
			end
			air.Set(0, Vector3.zero)
		end
		--- Flies on without the rope, until they land or a jetpack takes them.
		local function fall()
			fallsSince = os.clock()
			Own.EndFling = rest
		end
		--- Which way they look: with the camera, where they steer, or along their way. Swinging back doesn't turn them around.
		local function facingOf(velocity: Vector3): Vector3
			local locked, wish = Turn.Locked(), Wish(humanoid)
			if locked then
				return locked
			elseif wish.Magnitude > 0.1 then
				return wish
			end
			local flat = velocity * LEVEL
			local isAhead = flat:Dot(root.CFrame.LookVector) > 0
			return if flat.Magnitude > 6 and isAhead then flat else Vector3.zero
		end
		local function take(velocity: Vector3, lean: Vector3, dt: number)
			if not body.IsTaken() then
				turn = Turn.new(root.CFrame)
			end
			body.Move(velocity, turn.Step(facingOf(velocity), lean, dt))
			air.Set((velocity.Magnitude - 40) / 50, velocity)
		end

		local function swing(rope: Swinging.Rope, isJump: boolean, dt: number)
			local place, velocity = root.Position, root.AssemblyLinearVelocity
			local reel = readReel()
			local ground = body.Ground(STANDS + 1)
			local stands = ground ~= nil and ground.Height < STANDS and velocity.Y < RISES
			if isJump and not stands then
				-- One more push upwards, and all of their speed.
				take(Swinging.Leave(velocity, true), Vector3.zero, dt)
				drop()
				fall()
				return
			end
			local isSlack = (rope.Place - place).Magnitude < rope.Length - 0.5
			if reel <= 0 and (stands or (isSlack and not body.IsTaken())) then
				if body.IsTaken() then
					rest()
				end
				if not Swinging.Follow(rope, place) then
					drop()
				end
			else
				local before = rope.Length
				local new = Swinging.Step(rope, place, velocity, Wish(humanoid), reel, Workspace.Gravity, dt)
				local way = rope.Place - place
				-- The head goes towards the rope, as far as that pulls.
				take(new, way.Unit * LEVEL * LEANS * rope.Tight, dt)
				clicked += math.abs(before - rope.Length)
				if clicked > CLICKS then
					clicked = 0
					Sounds.Play("HookReels")
				end
			end
			Own.Rope = { Length = rope.Length, Tight = rope.Tight, Reel = reel }
		end

		mine:Connect(RunService.PreSimulation, function(delta: number)
			local dt = math.min(delta, 0.1)
			local isDown = not MoveInput.IsTaken() and (humanoid.Jump or MoveInput.IsDown(JUMP))
			local isJump = isDown and not wasJump
			wasJump = isDown
			local now = hanging
			if body.IsKept() then
				if now then
					drop()
				end
				if body.IsTaken() then
					rest()
				end
				return
			end
			if now and Own.PassedAt > startedAt then
				-- The rope doesn't go through with them.
				drop()
				fall()
				now = nil
			end
			if now and Workspace:GetServerTimeNow() >= now.Hook.Lands then
				local rope = now.Rope or Swinging.new(now.Hook.Place, root.Position)
				now.Rope = rope
				swing(rope, isJump, dt)
				return
			end
			local since = fallsSince
			if since then
				local velocity = root.AssemblyLinearVelocity
				local ground = body.Ground(STANDS)
				if (ground and velocity.Y < RISES) or os.clock() - since > LONGEST then
					rest()
				else
					local new = Swinging.Fall(velocity, Wish(humanoid), Workspace.Gravity, dt)
					take(new, new * LEVEL / Swinging.SPEED * FALLS, dt)
				end
			elseif body.IsTaken() then
				-- The server has cut it, or they put it away: they fly on.
				fall()
			end
		end)
		return function()
			forget()
			rest()
			mine:Destroy()
		end
	end))

	local function explain()
		if hasExplained then
			return
		end
		hasExplained = true
		local input = Device.Input:get()
		local how = if input == "touch"
			then "Tap a wall to shoot the hook. Jump lets go."
			elseif
				input == "gamepad"
			then "Pull the right trigger to shoot, hold it to reel in. Jump lets go."
			else "Click to shoot the hook, hold to reel in. Jump lets go."
		Toasts.Show({ Kind = "info", Text = how }, nil, { Key = "tool" })
	end

	Follow(scope, "KeystoneHook", function(held, tool)
		explain()
		local pressedAt = 0
		held:Connect(tool.Activated, function()
			isHeld, pressedAt = true, os.clock()
			local isTouch = Device.Input:get() == "touch"
			if not hanging or isTouch then
				-- The touch behind it may only be told right after.
				task.defer(shoot, held)
			end
		end)
		held:Connect(tool.Deactivated, function()
			local wasHanging = hanging ~= nil
			isHeld = false
			-- A short click while they hang somewhere means another place.
			if
				wasHanging
				and hanging
				and hanging.Rope
				and Device.Input:get() ~= "touch"
				and os.clock() - pressedAt < CLICK
				and Workspace:GetServerTimeNow() > hanging.Hook.At + 2 * CLICK
			then
				shoot(held)
			end
		end)
		held:Add(function()
			-- The server notices by itself that it was put away.
			isHeld = false
			forget()
		end)
		Dock.Bar(held, {
			HasButtons = true,
			Name = "Rope",
			Order = 2,
			IsShown = isHanging,
			Content = {
				KeyHint(held, {
					Key = Dock.Key(held, "Hold", "RT"),
					Label = "Reel in",
					Props = { LayoutOrder = 1 },
				}) :: Instance,
				KeyHint(held, {
					Key = Dock.Key(held, "Q", "D-pad down"),
					Label = "Let out",
					Props = { LayoutOrder = 2 },
				}) :: Instance,
				KeyHint(held, {
					Key = Dock.Key(held, "Space", "A"),
					Label = "Let go",
					Props = { LayoutOrder = 3 },
				}) :: Instance,
				Dock.Hold(held, "Reel in", 4, touchIn, "primary"),
				Dock.Hold(held, "Let out", 5, touchOut),
			},
		})
	end)

	return function()
		scope:Destroy()
		forget()
	end, function(data)
		lost = data.Over
		if hanging and hanging.Hook.Id == data.Over then
			forget()
		end
	end
end
