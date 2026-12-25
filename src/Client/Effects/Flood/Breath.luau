--!strict
--[[
	The breath of this player. Under water it runs out: a small sign shows how much is left, the picture loses its color and
	gets darker near the end, and whoever comes up gasps, coughs and needs some seconds until all of it is back.

	The server counts for itself and decides what it costs, by the same rules, which are in Shared/FloodBody. So this only shows
	it, and where nobody can drown there is no sign.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Body = require(Client.Parent.Shared.FloodBody)
local Device = require(Client.Core.Device)
local EffectRunner = require(Client.EffectRunner)
local Fade = require(Client.Components.Fade)
local Label = require(Client.Components.Label)
local Meter = require(Client.Components.Meter)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = Timeline.smooth
--- Parts of a breath below which it is told what to do, and below which it gets dark.
local LOW, DARK = 0.45, 0.5
--- What is short of a full breath before the sign appears, so that a splash doesn't show it.
local SHOWS = 0.04
--- Below this part somebody gasps when they come up, and below this one they cough as well.
local GASPS, COUGHS = 0.85, 0.5
--- Seconds after coming up at which they cough.
local COUGH_AT = { 1.3, 2.9 }
--- Pixels of the bar, and from the lower edge of the screen to the sign: over the tools that somebody carries, and on phones
--- over the jump button as well.
local BAR, HIGH, HIGH_ON_PHONES = Vector2.new(132, 6), 104, 98
local HEIGHT = 36
--- How much darker and paler the picture gets.
local DIMS, PALES = 0.2, 0.75
--- Times per second that the sign breathes when it is urgent.
local PULSE = 0.9

--- Three bubbles, drawn on 16 pixels.
local function bubbles(scope: Scope.Scope, color: State.State<Color3>): Frame
	local holder: Frame =
		New(scope, "Frame", { Name = "Bubbles", Size = UDim2.fromOffset(16, 16), LayoutOrder = 1 })
	for _, ring in { { X = 0, Y = 6, Size = 10 }, { X = 9, Y = 1, Size = 6 }, { X = 12, Y = 10, Size = 4 } } do
		New(scope, "Frame", {
			Name = "Bubble",
			Position = UDim2.fromOffset(ring.X, ring.Y),
			Size = UDim2.fromOffset(ring.Size, ring.Size),
			Parent = holder,
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "UIStroke", { Color = color, Thickness = 1.5 }),
		})
	end
	return holder
end

--- Builds the sign. Share is how much of the breath is left, and words what it says next to it, if anything.
local function sign(
	scope: Scope.Scope,
	share: State.State<number>,
	words: State.State<string>,
	isShown: State.State<boolean>
)
	local gui = (Players.LocalPlayer :: Player):FindFirstChildOfClass("PlayerGui")
	if not gui then
		return
	end
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneBreath",
		-- Below everything else of Keystone.
		DisplayOrder = 900,
		Parent = gui,
	})
	local opacity = Motion.fade(scope, 0)
	local shown = Motion.spring(scope, 0, Motion.Open)
	scope:Add(isShown:observe(function(is)
		opacity:To(if is then 1 else 0)
		shown:To(if is then 1 else 0, if is then Motion.Open else Motion.Close)
	end))
	local color = Motion.follow(
		scope,
		State.computed(
			scope,
			{ share, Theme.color("Accent"), Theme.color("Warning"), Theme.color("Danger") },
			function(left, calm, warning, danger): Color3
				return if left < 0.2 then danger elseif left < LOW then warning else calm
			end
		),
		Motion.Hover
	)
	local root: Frame = New(scope, "Frame", {
		Name = "Breath",
		AnchorPoint = Vector2.new(0.5, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEIGHT),
		Position = State.computed(scope, { shown.Value, Device.Compact }, function(value, isCompact)
			return UDim2.new(0.5, 0, 1, -(if isCompact then HIGH_ON_PHONES else HIGH) + 14 * (1 - value))
		end),
		BackgroundColor3 = Theme.color("Base"),
		BackgroundTransparency = Theme.token("Surface", "Solid"),
		Visible = State.computed(scope, { opacity.Value }, function(value)
			return value > 0
		end),
		Parent = layer,
	}, {
		Shape.corner(scope, "Round"),
		Shape.stroke(scope),
		Shape.padding(scope, 0, 4),
		Shape.row(scope, 2.5),
		bubbles(scope, color) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { words }, function(text)
				return if text == "" then "Air" else text
			end),
			Color = State.computed(
				scope,
				{ words, Theme.color("Secondary"), Theme.color("Text") },
				function(text, calm, loud)
					return if text == "" then calm else loud
				end
			),
			Font = "Medium",
			Props = { LayoutOrder = 2 },
		}) :: Instance,
		Meter(scope, {
			Content = State.computed(scope, { share, color }, function(left, tint): Meter.Content
				return { Id = "air", Max = 1, Parts = { { Key = "air", Value = left, Color = tint } } }
			end),
			Props = { Size = UDim2.fromOffset(BAR.X, BAR.Y), LayoutOrder = 3 },
		}) :: Instance,
	})
	Fade(scope, root, opacity.Value)
end

export type Breath = {
	--- Every frame: whether their head is under water, and what part of their health they have.
	Step: (isUnder: boolean, health: number, dt: number) -> (),
	--- For a new character, and for whoever isn't in the water's hands any more.
	Fill: () -> (),
}

return function(scope: Scope.Scope, stage: Stage.Stage): Breath
	local air = Body.AIR
	local share = State.value(1)
	local words = State.value("")
	local isShown = State.value(false)
	local isBuilt = false
	local wasUnder = false
	--- Whether there was little left, until all of it is back.
	local wasLow = false
	--- Since when they have been up, and how many times they still cough.
	local upAt, coughs = 0, #COUGH_AT + 1
	--- Only this player sees it there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect? = nil
	local seenBy: Camera? = nil

	local function dim(amount: number)
		local camera = Workspace.CurrentCamera
		if amount <= 0 or EffectRunner.Has("Fullbright") or not camera then
			if grade then
				grade.Enabled = false
			end
			return
		end
		if seenBy ~= camera or not grade then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneBreath", Parent = camera })
		end
		local effect = grade :: ColorCorrectionEffect
		effect.Enabled = true
		effect.Brightness = -DIMS * amount
		effect.Contrast = 0.12 * amount
		effect.Saturation = -PALES * amount
	end

	return {
		Step = function(isUnder, health, dt)
			air = Body.breathe(air, isUnder, dt, health)
			local left = air / Body.AIR
			wasLow = (wasLow and left < 1 - SHOWS) or (isUnder and left < LOW)
			if stage.Deadly and not isBuilt and left < 1 - SHOWS then
				isBuilt = true
				sign(scope, share, words, isShown)
			end
			if isBuilt then
				-- Not in every frame: nobody sees a hundredth of it.
				local step = math.round(left * 100) / 100
				share:set(step)
				words:set(
					if isUnder and left < LOW
						then "Hold jump to swim up"
						elseif not isUnder and wasLow then "Catching your breath"
						else ""
				)
				isShown:set(left < 1 - SHOWS)
			end
			if wasUnder and not isUnder and stage.Left == 1 then
				upAt = stage.T
				coughs = if left < COUGHS then 1 else #COUGH_AT + 1
				if left < GASPS then
					scope:Add(Sounds.Play("FloodGasp", { Volume = 1 - 0.4 * left }))
				end
			elseif not isUnder and COUGH_AT[coughs] and stage.T - upAt > COUGH_AT[coughs] then
				coughs += 1
				scope:Add(Sounds.Play("FloodCough"))
			elseif isUnder then
				coughs = #COUGH_AT + 1
			end
			wasUnder = isUnder
			-- It swells slowly with the last of the air, never quicker than a calm breath.
			local dark = 1 - smooth(0, DARK, left)
			if dark > 0 and not stage.Reduced then
				dark *= 0.88 + 0.12 * math.sin(2 * math.pi * PULSE * stage.T)
			end
			dim(if stage.Deadly then dark * stage.Left else 0)
		end,
		Fill = function()
			air, wasUnder, wasLow, coughs = Body.AIR, false, false, #COUGH_AT + 1
			share:set(1)
			words:set("")
			isShown:set(false)
			dim(0)
		end,
	}
end
