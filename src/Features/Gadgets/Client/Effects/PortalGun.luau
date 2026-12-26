--!strict
--[[
	The holder's half of a portal gun. It tells the server where they aim and which of the two portals to open, and shows which one is
	next. After each shot that is the other one. Where one can be is decided there, see Server/Portals.
	Client/Effects/Portals draws them, and takes this player through.

	Params: Cooldown, the seconds until the next shot.

	The server sends a Message when the portals had to close.
]]

local ContextActionService = game:GetService("ContextActionService")

local Aim = require("@Client/Effects/Wield/Aim")
local Device = require("@Client/Core/Device")
local Disguise = require("@Shared/Disguise")
local Dock = require("@Features/Gadgets/Client/Effects/Ride/Dock")
local Follow = require("@Client/Effects/Wield/Follow")
local KeyHint = require("@Client/Components/KeyHint")
local Label = require("@Client/Components/Label")
local Look = require("@Features/Gadgets/Client/Effects/Portals/Look")
local MoveInput = require("@Client/MoveInput")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Next = require("@Features/Gadgets/Client/Effects/Portals/Next")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")
local Toasts = require("@Client/Stores/Toasts")

local SWITCH, CLOSE = Disguise.Get("KeystoneSwitchPortal"), Disguise.Get("KeystoneClosePortals")
--- Above what the experience and Roblox do with the same keys, but only while they hold it.
local PRIORITY = Enum.ContextActionPriority.High.Value + 10
--- Seconds until the next try after a shot that was refused.
local AGAIN = 0.25

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local aim = Aim(scope)
	local which = State.value(1)
	local readyAt, isAsking, hasExplained = 0, false, false

	local function tell(message: string?, kind: any)
		if message and not scope:IsDestroyed() then
			Toasts.Show({ Kind = kind, Text = message }, nil, { Key = "tool" })
		end
	end
	local function switch()
		which:set(3 - which:get())
	end
	local function ask(payload: { [string]: any }): boolean
		local ray = aim()
		if not ray then
			return false
		end
		payload.Origin, payload.Direction = ray.Origin, ray.Direction
		local isDone, message = Net.UseTool("portal", payload)
		tell(message, "warning")
		return isDone
	end
	local function shoot()
		if isAsking or os.clock() < readyAt then
			return
		end
		readyAt, isAsking = os.clock() + params.Cooldown, true
		local now = which:get()
		local isDone = ask({ Do = "shoot", Which = now })
		isAsking = false
		if isDone and which:get() == now then
			switch()
		elseif not isDone then
			readyAt = os.clock() + AGAIN
		end
	end
	local function close()
		which:set(1)
		task.spawn(ask, { Do = "close" })
	end

	scope:Add(which:observe(function(now)
		Next.Which = now
	end))

	--- The two colours, the next one larger and with a ring around it.
	local function dots(own: Scope.Scope): Instance
		local children: { Instance } = { Shape.row(own, 2) }
		for index = 1, 2 do
			local isNext = State.computed(own, { which }, function(now)
				return now == index
			end)
			table.insert(
				children,
				New(own, "Frame", {
					Name = "Portal",
					LayoutOrder = index,
					Size = State.computed(own, { isNext }, function(on)
						return if on then UDim2.fromOffset(16, 22) else UDim2.fromOffset(10, 14)
					end),
					BackgroundColor3 = Look.COLORS[index].Main,
					BackgroundTransparency = State.computed(own, { isNext }, function(on)
						return if on then 0 else 0.45
					end),
				}, {
					New(own, "UICorner", { CornerRadius = UDim.new(0.5, 0) }),
					New(own, "UIStroke", {
						Color = Theme.color("Text"),
						Thickness = 2,
						Transparency = State.computed(own, { isNext }, function(on)
							return if on then 0 else 1
						end),
					}),
				})
			)
		end
		return New(own, "Frame", {
			Name = "Next",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(34, 24),
		}, children)
	end

	local function explain()
		if not hasExplained then
			hasExplained = true
			local verb = if Device.Input:get() == "touch"
				then "Tap"
				elseif Device.Input:get() == "gamepad" then "Aim at"
				else "Click"
			tell(`{verb} a wall, floor or ceiling to open a portal, then open the other one.`, "info")
		end
	end

	Follow(scope, "KeystonePortalCore", function(held, tool)
		explain()
		held:Connect(tool.Activated, function()
			-- The touch behind it may only be told right after.
			task.defer(shoot)
		end)
		local function bind(action: string, run: () -> (), ...: Enum.KeyCode)
			ContextActionService:BindActionAtPriority(action, function(_, state: Enum.UserInputState)
				if MoveInput.IsTyping() then
					return Enum.ContextActionResult.Pass
				elseif state == Enum.UserInputState.Begin then
					run()
				end
				return Enum.ContextActionResult.Sink
			end, false, PRIORITY, ...)
			held:Add(function()
				ContextActionService:UnbindAction(action)
			end)
		end
		bind(SWITCH, switch, Enum.KeyCode.R, Enum.KeyCode.ButtonX)
		bind(CLOSE, close, Enum.KeyCode.C, Enum.KeyCode.DPadDown)
		Dock.Bar(held, {
			HasButtons = true,
			Name = "Portals",
			Order = 3,
			IsShown = State.value(true),
			Content = {
				dots(held),
				Label(held, {
					Text = State.computed(held, { which }, function(now)
						return `Next: {Look.COLORS[now].Name}`
					end),
					Font = "Medium",
					Props = {
						LayoutOrder = 2,
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromOffset(0, 20),
					},
				}) :: Instance,
				KeyHint(held, {
					Key = Dock.Key(held, "R", "X"),
					Label = "Switch",
					Props = { LayoutOrder = 3 },
				}) :: Instance,
				KeyHint(held, {
					Key = Dock.Key(held, "C", "D-pad down"),
					Label = "Close both",
					Props = { LayoutOrder = 4 },
				}) :: Instance,
				Dock.Press(held, "Switch", 5, switch),
				Dock.Press(held, "Close", 6, close),
			},
		})
	end)
	return function()
		scope:Destroy()
	end, function(data)
		tell(data.Message, "info")
	end
end
