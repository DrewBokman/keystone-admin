--!strict
--[[
	How much each blow of this player took, as numbers that jump off the place and fall. Those at a weak spot are larger and in
	another color. Several shots in a short time add up in one number, so that the screen doesn't fill up.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Number = {
	Label: TextLabel,
	Scale: UIScale,
	Stroke: UIStroke,
	At: number,
	Place: Vector3,
	Side: number,
	Damage: number,
	IsWeak: boolean,
	IsShown: boolean,
}

--- How many there are, seconds that one stays, in which more is added to it, and in which it fades.
local MOST, STAYS, ADDS, FADES = 8, 0.9, 0.28, 0.3
--- Pixels that it jumps up and to the side.
local UP, ASIDE = 74, 34

return function(
	scope: Scope.Scope,
	layer: Instance
): ((place: Vector3, damage: number, isWeak: boolean) -> (), () -> ())
	local numbers: { Number } = {}
	local usual: State.State<Color3>, weak: State.State<Color3> = Theme.color("Text"), Theme.color("Warning")
	for index = 1, MOST do
		local stroke = New(scope, "UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			BorderStrokePosition = Enum.BorderStrokePosition.Outer,
			LineJoinMode = Enum.LineJoinMode.Round,
			Thickness = 2,
			Color = Theme.color("Base"),
		})
		local scale = New(scope, "UIScale", { Scale = 1 })
		local label = Label(scope, {
			Text = "",
			Size = "Title",
			Font = "SemiBold",
			Props = {
				Name = "Damage",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(120, 26),
				TextXAlignment = Enum.TextXAlignment.Center,
				Visible = false,
				Parent = layer,
			},
		})
		stroke.Parent, scale.Parent = label, label
		numbers[index] = {
			Label = label,
			Scale = scale,
			Stroke = stroke,
			At = -math.huge,
			Place = Vector3.zero,
			Side = 1,
			Damage = 0,
			IsWeak = false,
			IsShown = false,
		}
	end
	local turn = 0
	return function(place, damage, isWeak)
		local now = os.clock()
		local current = numbers[math.max(turn, 1)]
		if turn == 0 or now - current.At > ADDS or current.IsWeak ~= isWeak then
			turn = turn % MOST + 1
			current = numbers[turn]
			current.At, current.Damage, current.Place = now, 0, place
			current.Side = if turn % 2 == 0 then 1 else -1
		end
		current.Damage += damage
		current.IsWeak, current.IsShown = isWeak, true
		current.Label.Text = tostring(math.max(math.round(current.Damage), 1))
		current.Label.TextColor3 = if isWeak then weak:get() else usual:get()
		current.Label.Visible = true
	end, function()
		local now = os.clock()
		local camera = Workspace.CurrentCamera
		for _, one in numbers do
			if not one.IsShown then
				continue
			end
			local since = now - one.At
			local point, isInFront = Vector3.zero, false
			if camera then
				point, isInFront = camera:WorldToScreenPoint(one.Place)
			end
			if since > STAYS or not isInFront then
				one.IsShown = since <= STAYS
				one.Label.Visible = false
				continue
			end
			local share = since / STAYS
			-- Up quickly, and then a little down again.
			local rise = if Motion.Reduced:get()
				then 0.6
				else 1 - (1 - math.min(share * 1.7, 1)) ^ 2 - 0.35 * share ^ 2
			one.Label.Position = UDim2.fromOffset(
				math.round(point.X + one.Side * ASIDE * math.sqrt(share)),
				math.round(point.Y - UP * rise)
			)
			local pop = 1 + 0.5 * math.max(1 - since / 0.14, 0)
			one.Scale.Scale = (if one.IsWeak then 1.55 else 1) * pop
			local clear = math.clamp((since - STAYS + FADES) / FADES, 0, 1)
			one.Label.TextTransparency, one.Stroke.Transparency = clear, 0.15 + 0.85 * clear
			one.Label.Visible = true
		end
	end
end
