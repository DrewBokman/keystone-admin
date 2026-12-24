--!strict
--[[
	The ghost of one person: see-through blocks as large as their body, which walk, jump, fall, climb, swim and sit by
	what the samples say. It belongs to nobody and touches nothing.

		local ghost = Ghost(scope, { Person = replay.Main, IsMain = true, Parent = folder })
		ghost.Show(moment, delta)
		ghost.Finish(parts, frames)    -- adds where its parts go, for moving all ghosts at once
]]

local Client = script.Parent.Parent.Parent
local Format = require(Client.Parent.Shared.ReplayFormat)
local Label = require(Client.Components.Label)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local ReplayTrack = require(Client.Parent.Shared.ReplayTrack)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Person: Format.Person,
	--- Whether the replay is about them. The others are gray and fainter.
	IsMain: boolean,
	Parent: Instance,
}

export type Ghost = {
	--- What the camera follows: a part at their head that can't be seen.
	Eye: BasePart,
	--- Takes what they did now, and how many studs they are above the ground, if that is known.
	Show: (moment: ReplayTrack.Moment?, delta: number, height: number?) -> (),
	Finish: (parts: { BasePart }, frames: { CFrame }) -> (),
}

--- How far each limb is turned: forward for legs and arms, and arms out to the side.
type Pose = {
	Left: number,
	Right: number,
	ArmLeft: number,
	ArmRight: number,
	Spread: number,
	Lean: number,
	Lift: number,
}

--- Out of sight, for what isn't there now. Moving is cheaper than making parts again.
local AWAY = CFrame.new(0, -100000, 0)
--- Studs of a whole step for each stud of leg.
local STRIDE = 3
--- The speed at which legs swing all the way.
local FULL_SPEED = 20
local SWING = 0.95
--- How fast one pose turns into the next. Higher is faster.
local BLEND = 16
--- Studs above the ground from which nobody walks, whatever they claim.
local FLOATING = 2.5

--- The pose for a moment.
local function getPose(moment: ReplayTrack.Moment, body: Format.Body, height: number?): Pose
	local kind = Format.States[moment.State] or "Ground"
	local turn = moment.Walked * 2 * math.pi / (math.max(0.4, body.Leg.Y) * STRIDE)
	if kind == "Ground" and height and height > FLOATING then
		return { Left = 0.08, Right = -0.08, ArmLeft = 0.1, ArmRight = 0.1, Spread = 0.45, Lean = 0, Lift = 0 }
	elseif kind == "Ground" then
		local share = math.clamp(moment.Speed / FULL_SPEED, 0, 1)
		local swing = math.sin(turn) * SWING * share
		return {
			Left = swing,
			Right = -swing,
			ArmLeft = -swing * 0.9,
			ArmRight = swing * 0.9,
			Spread = 0.05,
			Lean = 0.1 * share,
			-- Legs that are apart reach less far down.
			Lift = -(1 - math.cos(swing)) * body.Leg.Y,
		}
	elseif kind == "Jump" then
		return { Left = 0.5, Right = -0.25, ArmLeft = 2.8, ArmRight = 2.8, Spread = 0.15, Lean = 0, Lift = 0 }
	elseif kind == "Fall" then
		local rise = math.clamp(moment.Rise / 60, -1, 1)
		return {
			Left = 0.25,
			Right = -0.2,
			ArmLeft = 2.4 - rise * 0.6,
			ArmRight = 2.4 - rise * 0.6,
			Spread = 0.5,
			Lean = 0,
			Lift = 0,
		}
	elseif kind == "Climb" then
		local reach = math.sin(moment.Frame.Y * 1.8) * 0.5
		return {
			Left = 0.35 + reach,
			Right = 0.35 - reach,
			ArmLeft = 2.5 - reach,
			ArmRight = 2.5 + reach,
			Spread = 0.05,
			Lean = 0,
			Lift = 0,
		}
	elseif kind == "Swim" then
		local kick = math.sin(turn * 1.5) * 0.35
		return {
			Left = kick,
			Right = -kick,
			ArmLeft = 1.6 + kick * 2,
			ArmRight = 1.6 - kick * 2,
			Spread = 0.3,
			Lean = 0.9 * math.clamp(moment.Speed / 10, 0, 1),
			Lift = 0,
		}
	elseif kind == "Sit" then
		return { Left = 1.5, Right = 1.5, ArmLeft = 0.75, ArmRight = 0.75, Spread = 0.05, Lean = 0, Lift = 0 }
	end
	return { Left = 0.12, Right = -0.1, ArmLeft = 0.3, ArmRight = -0.2, Spread = 0.7, Lean = 0, Lift = 0 }
end

return function(scope: Scope.Scope, options: Options): Ghost
	local isMain = options.IsMain
	local body = options.Person.Body
	local color = Theme.color(if isMain then "Accent" else "Secondary")
	-- Whitish, as a ghost is, so that no body in a colour of the theme is mistaken for one.
	local pale = State.computed(scope, { color }, function(value: Color3)
		return value:Lerp(Look.Pale, if isMain then 0.55 else 0.35)
	end)
	local model: Model = New(scope, "Model", {
		Name = if isMain then "KeystoneGhost" else "KeystoneGhostOther",
		Parent = options.Parent,
	})
	local function part(size: Vector3, transparency: number, tint: State.Can<Color3>): BasePart
		return New(scope, "Part", {
			Name = "Part",
			Size = size,
			Anchored = true,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
			Material = Enum.Material.SmoothPlastic,
			Color = tint,
			Transparency = transparency,
			CFrame = AWAY,
			Parent = model,
		})
	end
	local through = if isMain then 0.3 else 0.62
	-- Slightly smaller, so that faces which lie on each other don't flicker.
	local shrink = Vector3.new(0.04, 0, 0.04)
	local head = part(body.Head, through, pale)
	local torso = part(body.Torso, through, pale)
	local armLeft, armRight = part(body.Arm - shrink, through, pale), part(body.Arm - shrink, through, pale)
	local legLeft, legRight = part(body.Leg - shrink, through, pale), part(body.Leg - shrink, through, pale)
	--- Two eyes tell which way they look.
	local eyeSize = Vector3.new(body.Head.X * 0.16, body.Head.Y * 0.26, 0.08)
	local dark = Look.Eyes
	local eyes =
		{ part(eyeSize, if isMain then 0 else 0.4, dark), part(eyeSize, if isMain then 0 else 0.4, dark) }
	local eye = part(Vector3.one, 1, pale)
	local parts = { head, torso, armLeft, armRight, legLeft, legRight, eyes[1], eyes[2], eye }

	--- What they sat in, as a box that is only made for those who sat in something.
	local vehicle: BasePart? = nil
	local vehicleFrame = AWAY

	New(scope, "Highlight", {
		Name = "Outline",
		Adornee = model,
		DepthMode = if isMain then Enum.HighlightDepthMode.AlwaysOnTop else Enum.HighlightDepthMode.Occluded,
		FillColor = color,
		FillTransparency = if isMain then 0.8 else 1,
		OutlineColor = color,
		OutlineTransparency = if isMain then 0 else 0.35,
		Parent = model,
	})
	New(scope, "BillboardGui", {
		Name = "Name",
		Adornee = eye,
		Size = UDim2.fromOffset(180, 24),
		StudsOffsetWorldSpace = Vector3.new(0, body.Head.Y / 2 + 1.1, 0),
		AlwaysOnTop = true,
		MaxDistance = if isMain then math.huge else 150,
		LightInfluence = 0,
		Parent = model,
	}, {
		New(scope, "Frame", {
			Name = "Plate",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20),
			BackgroundColor3 = Theme.color("Base"),
			BackgroundTransparency = if isMain then 0.15 else 0.4,
		}, {
			Shape.corner(scope, "Round"),
			Shape.padding(scope, 0, 2),
			Label(scope, {
				Text = options.Person.DisplayName,
				Size = "Small",
				Font = "Medium",
				Color = if isMain then "Text" else "Secondary",
				Props = { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1) },
			}) :: Instance,
		}),
	})

	--- What is drawn now, on its way to what should be.
	local current: Pose = { Left = 0, Right = 0, ArmLeft = 0, ArmRight = 0, Spread = 0, Lean = 0, Lift = 0 }
	local frames: { CFrame } = table.create(#parts, AWAY)

	--- Turns a limb around its upper end.
	local function hang(at: CFrame, size: Vector3, forward: number, out: number): CFrame
		return at * CFrame.Angles(forward, 0, out) * CFrame.new(0, -size.Y / 2, 0)
	end

	local function showVehicle(seat: Format.Seat?, frame: CFrame)
		if not seat then
			vehicleFrame = AWAY
			return
		end
		local box = vehicle
		if not box then
			box = part(seat.Size, if isMain then 0.72 else 0.82, pale)
			vehicle = box
		end
		local shown = box :: BasePart
		if shown.Size ~= seat.Size then
			shown.Size = seat.Size
		end
		vehicleFrame = frame * seat.Offset
	end

	local ghost = {} :: Ghost
	ghost.Eye = eye

	function ghost.Show(moment, delta, height)
		if not moment or not moment.IsAlive then
			table.move(table.create(#parts, AWAY), 1, #parts, 1, frames)
			-- The camera stays where they were.
			frames[#frames] = eye.CFrame
			showVehicle(nil, AWAY)
			return
		end
		local wanted = getPose(moment, body, height)
		local share = if delta > 0 then 1 - math.exp(-BLEND * delta) else 1
		local pose = current :: any
		for name, value in wanted :: any do
			pose[name] += (value - pose[name]) * share
		end
		local root = moment.Frame * CFrame.new(0, current.Lift, 0)
		local hips = root * CFrame.new(0, -body.Hip + body.Leg.Y, 0)
		local trunk = hips * CFrame.Angles(-current.Lean, 0, 0)
		local shoulders = trunk * CFrame.new(0, body.Torso.Y, 0)
		local top = shoulders * CFrame.new(0, body.Head.Y / 2, 0)
		local side, aside = body.Torso.X / 4, body.Torso.X / 2 + body.Arm.X / 2
		frames[1] = top
		frames[2] = trunk * CFrame.new(0, body.Torso.Y / 2, 0)
		frames[3] = hang(shoulders * CFrame.new(-aside, -0.1, 0), body.Arm, current.ArmLeft, -current.Spread)
		frames[4] = hang(shoulders * CFrame.new(aside, -0.1, 0), body.Arm, current.ArmRight, current.Spread)
		frames[5] = hang(hips * CFrame.new(-side, 0, 0), body.Leg, current.Left, 0)
		frames[6] = hang(hips * CFrame.new(side, 0, 0), body.Leg, current.Right, 0)
		local face = top * CFrame.new(0, body.Head.Y * 0.08, -body.Head.Z / 2)
		frames[7] = face * CFrame.new(-body.Head.X * 0.2, 0, 0)
		frames[8] = face * CFrame.new(body.Head.X * 0.2, 0, 0)
		-- Without the turning of a body that tumbles.
		frames[9] = CFrame.new(top.Position)
		showVehicle(moment.Seat, moment.Frame)
	end

	function ghost.Finish(into, places)
		for index, one in parts do
			table.insert(into, one)
			table.insert(places, frames[index])
		end
		if vehicle then
			table.insert(into, vehicle)
			table.insert(places, vehicleFrame)
		end
	end
	return ghost
end
