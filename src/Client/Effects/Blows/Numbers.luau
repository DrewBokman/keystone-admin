--!strict
--!native
--[[
	What each blow took, as a number that jumps off whoever was hit, falls and fades. Critical ones are larger and in another color, and
	the one that beats somebody is larger too. Blows that hit the same one within a moment add up in one number.

		local numbers = Numbers(scope, 16)
		numbers.Add(entry, 34, isCritical, isLast, away)
		numbers.Step(now, 16, 90)       -- in each frame: the most of them, and from how many studs away

	They are on the screen and not in the world, so nobody behind a wall gets one. There are only so many labels. While all are in use, those that matter most push out the oldest of the others, and it only takes
	blows from nearer and nearer, until some are free again.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Parent.Horde.Book)
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Sight = require(script.Parent.Parent.Horde.Sight)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Entry = Book.Entry

export type Numbers = {
	Add: (entry: Entry, damage: number, isCritical: boolean, isLast: boolean, away: number) -> (),
	Step: (now: number, most: number, reach: number) -> (),
	--- Whether they can be seen at all, and not something like photo mode has hidden the screen.
	IsOn: () -> boolean,
}

type Number = {
	Label: TextLabel,
	Scale: UIScale,
	Stroke: UIStroke,
	Entry: Entry?,
	Place: Vector3,
	--- When it began, and when it was last added to.
	At: number,
	PopsAt: number,
	--- Which way it goes.
	Side: number,
	Damage: number,
	IsCritical: boolean,
	IsLast: boolean,
	IsShown: boolean,
}

--- Seconds that one stays, in which more is added to it, in which it jumps, and in which it fades.
local STAYS, ADDS, POPS, FADES = 0.8, 0.25, 0.14, 0.28
--- Pixels that it jumps up, falls after that and goes to the side, for somebody who stands right there.
local UP, DOWN, ASIDE = 52, 40, 30
--- Studs from the ground to where it begins.
local OVER = 4.6
--- How large it is: usual ones, for a critical one, for the last one, and how much more at first.
local USUAL, CRITICAL, LAST, POP = 0.8, 0.45, 0.25, 0.5
--- Studs from the camera at which one has its full size, and how small it gets at the least.
local FULL_AT, SMALLEST = 28, 0.68
--- The share of the reach within which blows count, at least, and how that changes when there is no label left and otherwise.
local LEAST_NEAR, NARROWS, WIDENS = 0.15, 0.85, 1.02

return function(scope: Scope.Scope, count: number): Numbers
	local player = Players.LocalPlayer :: Player
	local layer: ScreenGui = New(scope, "ScreenGui", {
		Name = "KeystoneBlowNumbers",
		-- Below the interface of the experience, like marks over players.
		DisplayOrder = -1,
		Parent = player:WaitForChild("PlayerGui"),
	})
	local usual: State.State<Color3>, critical: State.State<Color3> =
		Theme.color("Text"), Theme.color("Warning")
	local numbers: { Number } = {}
	for index = 1, count do
		local scale: UIScale = New(scope, "UIScale", {})
		local stroke: UIStroke = New(scope, "UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			BorderStrokePosition = Enum.BorderStrokePosition.Outer,
			LineJoinMode = Enum.LineJoinMode.Round,
			Thickness = 2,
			Color = Theme.color("Base"),
		})
		local label = Label(scope, {
			Text = "",
			Size = "Title",
			Font = "SemiBold",
			Props = {
				Name = "Blow",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(90, 26),
				TextXAlignment = Enum.TextXAlignment.Center,
				Visible = false,
				Parent = layer,
			},
		})
		scale.Parent, stroke.Parent = label, label
		numbers[index] = {
			Label = label,
			Scale = scale,
			Stroke = stroke,
			Entry = nil,
			Place = Vector3.zero,
			At = -math.huge,
			PopsAt = 0,
			Side = if index % 2 == 0 then 1 else -1,
			Damage = 0,
			IsCritical = false,
			IsLast = false,
			IsShown = false,
		}
	end
	local allowed, near = count, 1
	local range = math.huge

	--- A label for a blow: the one that shows another blow on the same body, a free one, or the oldest that matters less.
	local function take(entry: Entry, now: number, matters: boolean): Number?
		local free: Number?, oldest: Number? = nil, nil
		for index = 1, allowed do
			local one = numbers[index]
			if one.IsShown and one.Entry == entry and now - one.At <= ADDS then
				return one
			elseif not one.IsShown then
				free = free or one
			elseif not (one.IsCritical or one.IsLast) and (not oldest or one.At < oldest.At) then
				oldest = one
			end
		end
		if free then
			return free
		end
		near = math.max(near * NARROWS, LEAST_NEAR)
		return if matters then oldest else nil
	end

	return {
		Add = function(entry, damage, isCritical, isLast, away)
			local now, matters = os.clock(), isCritical or isLast
			if away > range * near * (if matters then 1.5 else 1) then
				return
			end
			local place =
				Vector3.new(entry.X, entry.Y + entry.Ground + OVER * math.max(entry.Scale, 0.4), entry.Z)
			local one = take(entry, now, matters)
			if not one then
				return
			elseif not one.IsShown or one.Entry ~= entry then
				local camera = Workspace.CurrentCamera
				if not camera or not Sight.IsClear(camera.CFrame.Position, place) then
					return
				end
				one.IsShown, one.Entry, one.At = true, entry, now
				one.Damage, one.IsCritical, one.IsLast = 0, false, false
				one.Side = -one.Side
			end
			one.Place, one.PopsAt = place, now
			one.Damage += damage
			one.IsCritical, one.IsLast = one.IsCritical or isCritical, one.IsLast or isLast
			one.Label.Text = tostring(math.max(math.round(one.Damage), 1))
			one.Label.TextColor3 = if one.IsCritical then critical:get() else usual:get()
			one.Label.ZIndex = if one.IsCritical or one.IsLast then 2 else 1
		end,
		Step = function(now, most, reach)
			allowed, range = most, reach
			near = math.min(near * WIDENS, 1)
			local camera = Workspace.CurrentCamera
			local isReduced = Motion.Reduced:get()
			for _, one in numbers do
				if not one.IsShown then
					continue
				end
				local since = now - one.At
				local point, isInFront = Vector3.zero, false
				if camera and since < STAYS then
					point, isInFront = camera:WorldToScreenPoint(one.Place)
				end
				if not isInFront then
					one.Label.Visible = false
					if since >= STAYS then
						one.IsShown, one.Entry = false, nil
					end
					continue
				end
				local share = since / STAYS
				local far = math.clamp(FULL_AT / math.max(point.Z, 1), SMALLEST, 1)
				-- Up quickly, and then down again.
				local rise = if isReduced
					then UP * 0.5
					else UP * (1 - (1 - math.min(share * 2.4, 1)) ^ 2)
						- DOWN * math.max(share - 0.35, 0) ^ 2 / 0.42
				local aside = if isReduced then 0 else one.Side * ASIDE * share
				one.Label.Position = UDim2.fromOffset(point.X + aside * far, point.Y - rise * far)
				local pop = if isReduced then 0 else POP * math.max(1 - (now - one.PopsAt) / POPS, 0)
				one.Scale.Scale = (
					USUAL
					+ (if one.IsCritical then CRITICAL else 0)
					+ (if one.IsLast then LAST else 0)
				)
					* (1 + pop)
					* far
				local clear = math.clamp((since - STAYS + FADES) / FADES, 0, 1)
				one.Label.TextTransparency, one.Stroke.Transparency = clear, 0.15 + 0.85 * clear
				one.Label.Visible = true
			end
		end,
		IsOn = function()
			return layer.Enabled
		end,
	}
end
