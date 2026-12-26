--!strict
--[[
	Asks the player whether they want to play a game that somebody starts: a small card with what it is, how long there is to
	answer, and two buttons. Ignoring it is an answer as well. It never takes the keyboard or the mouse.

	Everyone can get this, also people without a role, so it only uses what they have. Params are an Invitation, see
	Shared/GameTypes, and so is what the server sends when somebody joins.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Button = require("@Client/Components/Button")
local Counter = require("@Client/Components/Counter")
local Device = require("@Client/Core/Device")
local GameTypes = require("@Features/Games/Shared/GameTypes")
local Label = require("@Client/Components/Label")
local Motion = require("@Client/Theme/Motion")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local Sounds = require("@Client/Sounds")
local State = require("@Client/Core/State")
local Surface = require("@Client/Components/Surface")
local Theme = require("@Client/Theme")
local Toasts = require("@Client/Stores/Toasts")

--- Pixels that the card is wide, from the edge of the screen, and above the bar with the tools.
local WIDTH, MARGIN, OVER = 340, 12, 96
--- Pixels that it moves while it comes, and seconds that it takes to leave.
local MOVES, LEAVES = 24, 0.25

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local card = State.value((params :: any) :: GameTypes.Invitation)
	local isBusy = State.value(false)
	local left = State.value(0)
	local began = Workspace:GetServerTimeNow()
	scope:Add(task.spawn(function()
		while true do
			left:set(math.max(0, math.ceil(card:get().Ends - Workspace:GetServerTimeNow())))
			task.wait(0.2)
		end
	end))

	--- Runs a command. Only a problem needs words, the card shows everything else.
	local function send(line: string)
		if isBusy:get() then
			return
		end
		isBusy:set(true)
		local results = Net.Run(line)
		if results and results[1] and not results[1].Ok then
			Toasts.Report(results)
		end
		if not scope:IsDestroyed() then
			isBusy:set(false)
		end
	end

	local isTouch = State.computed(scope, { Device.Input }, function(input)
		return input == "touch"
	end)
	local hasJoined = State.computed(scope, { card }, function(now)
		return now.HasJoined
	end)
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneInvite",
		-- Below everything else of Keystone, above a game.
		DisplayOrder = 910,
		Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	})
	local shown = Motion.spring(scope, 0, Motion.Open)
	local opacity = Motion.fade(scope, 0)
	shown:To(1)
	opacity:To(1)

	local height = State.value(0)
	local group: CanvasGroup = New(scope, "CanvasGroup", {
		Name = "Fade",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		GroupTransparency = State.computed(scope, { opacity.Value }, function(value)
			return 1 - value
		end),
		Parent = layer,
	})
	local surface = Surface(scope, {
		Props = {
			Name = "Invitation",
			-- With a finger the lower half belongs to steering and jumping.
			AnchorPoint = State.computed(scope, { isTouch }, function(touch)
				return Vector2.new(0.5, if touch then 0 else 1)
			end),
			Position = State.computed(scope, { isTouch, shown.Value }, function(touch, value)
				local moved = math.round((1 - value) * MOVES)
				return if touch
					then UDim2.new(0.5, 0, 0, MARGIN - moved)
					else UDim2.new(0.5, 0, 1, moved - OVER)
			end),
			Size = State.computed(scope, { height, Device.Viewport }, function(pixels, view: Vector2)
				return UDim2.fromOffset(math.min(WIDTH, view.X - 2 * MARGIN), pixels)
			end),
			Parent = group,
		},
	})

	local function button(
		label: State.Can<string>,
		variant: Button.Variant,
		order: number,
		visible: State.State<boolean>,
		run: () -> ()
	): Instance
		local made = Button(scope, {
			Label = label,
			Variant = variant,
			Disabled = isBusy,
			OnActivated = run,
			Props = {
				LayoutOrder = order,
				Size = State.computed(scope, { Theme.Control }, function(pixels)
					return UDim2.fromOffset(0, pixels)
				end),
				Visible = visible,
			},
		})
		Shape.fill(scope).Parent = made
		return made
	end
	local isAsking = State.computed(scope, { hasJoined }, function(joined)
		return not joined
	end)
	local canStart = State.computed(scope, { card }, function(now)
		return now.CanStart and now.Joined >= now.Least
	end)

	local column: Frame
	column = New(scope, "Frame", {
		Name = "Column",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Changed = {
			AbsoluteSize = function()
				height:set(column.AbsoluteSize.Y)
			end,
		},
		Parent = surface.Body,
	}, {
		Shape.padding(scope, 3.5, 4),
		Shape.column(scope, 2),
		New(scope, "Frame", {
			Name = "Head",
			LayoutOrder = 1,
			Size = State.computed(scope, { Theme.textSize("Title") }, function(size)
				return UDim2.new(1, 0, 0, size + 4)
			end),
		}, {
			Label(scope, {
				Text = State.computed(scope, { hasJoined }, function(joined)
					local title = card:get().Title
					return if joined
						then "You're in"
						elseif card:get().IsLate then `Join {title}?`
						else `{title}?`
				end),
				Size = "Title",
				Font = "SemiBold",
				Props = { Name = "Title", Size = UDim2.new(1, -52, 1, 0) },
			}) :: Instance,
			Counter(scope, {
				Text = State.computed(scope, { left }, function(seconds)
					return `{seconds} s`
				end),
				Color = "Secondary",
				Props = {
					Name = "Time",
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(1, 0.5),
				},
			}) :: Instance,
		}),
		Label(scope, {
			Text = State.computed(scope, { card }, function(now: GameTypes.Invitation)
				return if now.HasJoined then "It starts when everyone has answered." else now.About
			end),
			Wrapped = true,
			Props = { Name = "About", LayoutOrder = 2 },
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { card }, function(now: GameTypes.Invitation)
				return if now.IsLate
					then `From {now.From}. It has started already.`
					elseif now.Joined < now.Least then `From {now.From}. {now.Joined} in, {now.Least} needed.`
					else `From {now.From}. {now.Joined} in so far.`
			end),
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "From", LayoutOrder = 3 },
		}) :: Instance,
		New(scope, "Frame", {
			Name = "Buttons",
			LayoutOrder = 4,
			Size = State.computed(scope, { Theme.Control }, function(pixels)
				return UDim2.new(1, 0, 0, pixels + 4)
			end),
		}, {
			Shape.padding(scope, 1, 0, 0, 0),
			Shape.row(scope, 2),
			button("Play", "primary", 1, isAsking, function()
				send("joingame")
			end),
			button("No thanks", "secondary", 2, isAsking, function()
				send("leavegame")
			end),
			button(
				"Start now",
				"primary",
				3,
				State.computed(scope, { hasJoined, canStart }, function(joined, can)
					return joined and can
				end),
				function()
					send("startgame")
				end
			),
			button("Leave", "secondary", 4, hasJoined, function()
				send("leavegame")
			end),
		}),
	})
	-- The time that is left, above the lower edge and clear of its round corners.
	New(scope, "Frame", {
		Name = "Left",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -5),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.color("Accent"),
		Size = State.computed(scope, {
			Motion.follow(
				scope,
				State.computed(scope, { left }, function(seconds): number
					return math.clamp(seconds / math.max(card:get().Ends - began, 1), 0, 1)
				end),
				Motion.Size
			),
		}, function(part: number)
			return UDim2.new(part, math.round(-32 * part), 0, 3)
		end),
		Parent = surface.Body,
	}, { Shape.corner(scope, "Round") })
	Sounds.Play("Poll")

	return function()
		opacity:To(0)
		shown:To(0, Motion.Close)
		scope:Delay(LEAVES, function()
			scope:Destroy()
		end)
	end, function(data)
		card:set(table.clone(data))
	end
end
