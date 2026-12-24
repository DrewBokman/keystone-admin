--!strict
--[[
	Dances, the disco and party that are for everyone, rockets, and words above someone's head.

	One show runs at a time, and a new one takes its place. Its lights are the same colours all the
	time and only move, slowly enough that no spot gets brighter or darker more than three times a
	second: faster changes can cause seizures. They light up nothing but themselves and what they shine on,
	so the commands that change lighting work as always.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Readings = require(script.Parent.Readings)

type Parts = Characters.Parts
type Dance = { R15: { number }, R6: { number } }

--- Shared with the emote command, so that one ends the other and unemote ends both.
local EMOTE = "Emote"
--- Studs a dancer can be moved before it counts as walking away, and seconds between checks.
local WALK_DISTANCE = 2
local WALK_INTERVAL = 0.2
--- Seconds of one move before the next, and that they blend into each other.
local MOVE_SECONDS = 8
local BLEND_SECONDS = 0.4

--- Roblox's own dances, which every experience may play. Each has three moves.
local DANCES: { Dance } = {
	{ R15 = { 507771019, 507771955, 507772104 }, R6 = { 182435998, 182491037, 182491065 } },
	{ R15 = { 507776043, 507776720, 507776879 }, R6 = { 182436842, 182491248, 182491277 } },
	{ R15 = { 507777268, 507777451, 507777623 }, R6 = { 182436935, 182491368, 182491423 } },
}

--- One set of lights reaches people this many studs around it.
local REACH = 40
local MAX_RIGS = 6
--- Studs above people's middle, and the least below a low ceiling.
local RIG_HEIGHT = 14
local MIN_RIG_HEIGHT = 3
--- Every light that passes is two changes of brightness, and there may be 3 per second.
local LIGHTS = 5
local TURNS_PER_SECOND = 0.25
--- How far down the lights point, in degrees, and how long their beams are.
local TILT = 55
local BEAM_LENGTH = 18
--- Pieces of confetti of each colour per second and set, and how many seconds they fall.
local CONFETTI_RATE = 8
local CONFETTI_SECONDS = 4
local COLORS = {
	Color3.fromRGB(240, 90, 90),
	Color3.fromRGB(245, 200, 70),
	Color3.fromRGB(90, 200, 120),
	Color3.fromRGB(80, 150, 245),
	Color3.fromRGB(185, 110, 235),
}

--- Seconds and studs that words above a head can be seen for.
local WORDS_SECONDS = 6
local WORDS_DISTANCE = 60

type Show = {
	Rigs: { Instance },
	--- The dances it started, to end no others.
	Dancers: { [Player]: {} },
}

local Party = {}

Party.DANCES = #DANCES
local show: Show? = nil
--- What each player dances. A table of its own for every start.
local dances: { [Player]: {} } = {}

--- Makes a player do one of the dances until they walk. Returns what tells it apart from later
--- ones, for StopDance.
function Party.Dance(player: Player, number: number): {}
	local token = {}
	Effects.Start(player, EMOTE, function(parts)
		dances[player] = token
		local humanoid = parts.Humanoid
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if not animator then
			animator = Instance.new("Animator")
			animator.Parent = humanoid
		end

		local dance = DANCES[number]
		local tracks: { AnimationTrack } = {}
		for index, id in if humanoid.RigType == Enum.HumanoidRigType.R15 then dance.R15 else dance.R6 do
			local animation = Instance.new("Animation")
			animation.AnimationId = `rbxassetid://{id}`
			local track = (animator :: Animator):LoadAnimation(animation)
			animation:Destroy()
			track.Priority = Enum.AnimationPriority.Action
			track.Looped = true
			tracks[index] = track
		end
		tracks[1]:Play()

		local watching = task.spawn(function()
			local spot = parts.Root.Position
			local move, since = 1, os.clock()
			while true do
				task.wait(WALK_INTERVAL)
				if (parts.Root.Position - spot).Magnitude > WALK_DISTANCE then
					-- Stopping it cancels this thread, which can't be done from within.
					task.defer(Party.StopDance, player, token)
					return
				elseif os.clock() - since >= MOVE_SECONDS then
					tracks[move]:Stop(BLEND_SECONDS)
					move = move % #tracks + 1
					tracks[move]:Play(BLEND_SECONDS)
					since = os.clock()
				end
			end
		end)
		return function()
			if dances[player] == token then
				dances[player] = nil
			end
			if coroutine.status(watching) == "suspended" then
				task.cancel(watching)
			end
			for _, track in tracks do
				track:Stop()
				track:Destroy()
			end
		end
	end, false)
	return token
end

--- Ends a dance, unless the player does something else by now.
function Party.StopDance(player: Player, token: {})
	if dances[player] == token then
		Effects.Stop(player, EMOTE)
	end
end

--- A ball with coloured lights that turns by itself above a place.
local function createRig(place: Vector3, confetti: boolean): BasePart
	local ball = Instance.new("Part")
	ball.Name = "KeystoneDisco"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.new(2, 2, 2)
	ball.Color = Color3.fromRGB(200, 205, 215)
	ball.Material = Enum.Material.Metal
	ball.Reflectance = 0.4
	ball.CanCollide = false
	ball.CanTouch = false
	ball.CanQuery = false
	ball.Position = place

	-- Turned by physics, which devices see move smoothly. Moving it by script would be jerky.
	local middle = Instance.new("Attachment")
	middle.Parent = ball
	local hold = Instance.new("AlignPosition")
	hold.Mode = Enum.PositionAlignmentMode.OneAttachment
	hold.MaxForce = math.huge
	hold.Position = place
	hold.Attachment0 = middle
	hold.Parent = ball
	local turn = Instance.new("AngularVelocity")
	turn.RelativeTo = Enum.ActuatorRelativeTo.World
	turn.MaxTorque = math.huge
	turn.AngularVelocity = Vector3.new(0, TURNS_PER_SECOND * 2 * math.pi, 0)
	turn.Attachment0 = middle
	turn.Parent = ball

	for index = 1, LIGHTS do
		local color = COLORS[(index - 1) % #COLORS + 1]
		local lamp = Instance.new("Attachment")
		lamp.CFrame = CFrame.Angles(0, index / LIGHTS * 2 * math.pi, 0) * CFrame.Angles(-math.rad(TILT), 0, 0)
		local far = Instance.new("Attachment")
		far.CFrame = lamp.CFrame * CFrame.new(0, 0, -BEAM_LENGTH)
		lamp.Parent = ball
		far.Parent = ball

		local light = Instance.new("SpotLight")
		light.Color = color
		light.Face = Enum.NormalId.Front
		light.Angle = 40
		light.Range = 40
		light.Brightness = 3
		light.Parent = lamp
		-- Lights alone can't be seen by day.
		local beam = Instance.new("Beam")
		beam.Color = ColorSequence.new(color)
		beam.Transparency = NumberSequence.new(0.6, 1)
		beam.LightEmission = 0.6
		beam.LightInfluence = 0
		beam.FaceCamera = true
		beam.Width0 = 0.4
		beam.Width1 = 5
		beam.Segments = 1
		beam.Attachment0 = lamp
		beam.Attachment1 = far
		beam.Parent = lamp

		if confetti then
			local paper = Instance.new("ParticleEmitter")
			paper.Color = ColorSequence.new(color)
			paper.LightInfluence = 0.5
			paper.Rate = CONFETTI_RATE
			paper.Lifetime = NumberRange.new(CONFETTI_SECONDS)
			paper.Speed = NumberRange.new(10, 18)
			paper.SpreadAngle = Vector2.new(180, 180)
			paper.Drag = 1.5
			paper.Acceleration = Vector3.new(0, -8, 0)
			paper.Size = NumberSequence.new(0.35)
			paper.Rotation = NumberRange.new(0, 360)
			paper.RotSpeed = NumberRange.new(-120, 120)
			paper.Parent = middle
		end
	end

	ball.Parent = Workspace
	ball:SetNetworkOwner(nil)
	return ball
end

--- Places for lights, so that most people are near one. Invisible people get none, because it
--- would show where they are.
local function findPlaces(players: { Player }): { Vector3 }
	local places: { Vector3 } = {}
	local params = Readings.SolidParams()
	for _, player in players do
		local parts = Characters.Get(player)
		if not parts or #places >= MAX_RIGS or Effects.Has(player, "Invisible") then
			continue
		end
		local position = parts.Root.Position
		local isCovered = false
		for _, place in places do
			isCovered = isCovered or (place - position).Magnitude <= REACH
		end
		if not isCovered then
			local ceiling = Workspace:Raycast(position, Vector3.new(0, RIG_HEIGHT + 2, 0), params)
			local height = if ceiling then math.max(ceiling.Distance - 2, MIN_RIG_HEIGHT) else RIG_HEIGHT
			table.insert(places, position + Vector3.new(0, height, 0))
		end
	end
	return places
end

--- Ends the show. Returns false when there is none.
function Party.StopShow(): boolean
	local current = show
	show = nil
	if not current then
		return false
	end
	for _, rig in current.Rigs do
		rig:Destroy()
	end
	for player, token in current.Dancers do
		Party.StopDance(player, token)
	end
	return true
end

--- Puts up lights near the given players for some seconds, with confetti if wanted, and has the
--- dancers dance until it ends. The first players get lights first.
function Party.StartShow(players: { Player }, seconds: number, confetti: boolean, dancers: { Player })
	Party.StopShow()
	local current: Show = { Rigs = {}, Dancers = {} }
	show = current
	for _, place in findPlaces(players) do
		table.insert(current.Rigs, createRig(place, confetti))
	end
	for index, player in dancers do
		current.Dancers[player] = Party.Dance(player, index % #DANCES + 1)
	end
	task.delay(seconds, function()
		if show == current then
			Party.StopShow()
		end
	end)
end

--- A rocket on someone's back, for Lift.Launch.
function Party.DressRocket(parts: Parts): Instance
	local scale = parts.Root.Size.Y / 2
	local rocket = Instance.new("Model")
	rocket.Name = "KeystoneRocket"
	local middle = parts.Root.CFrame * CFrame.new(0, 0, 1.6 * scale)

	local function add(name: string, shape: Enum.PartType, color: Color3, size: Vector3, offset: CFrame): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Shape = shape
		part.Color = color
		part.Material = Enum.Material.SmoothPlastic
		part.Size = size * scale
		part.CFrame = middle * (offset.Rotation + offset.Position * scale)
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Massless = true
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = parts.Root
		weld.Part1 = part
		weld.Parent = part
		part.Parent = rocket
		return part
	end

	local white, red = Color3.fromRGB(235, 235, 240), Color3.fromRGB(215, 65, 60)
	-- A cylinder lies along its X axis.
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	add("Body", Enum.PartType.Cylinder, white, Vector3.new(4, 1.4, 1.4), upright)
	add("Nose", Enum.PartType.Ball, red, Vector3.new(1.4, 1.4, 1.4), CFrame.new(0, 2, 0))
	add("Fins", Enum.PartType.Block, red, Vector3.new(2.6, 1, 0.2), CFrame.new(0, -1.6, 0))
	local engine = add("Engine", Enum.PartType.Block, red, Vector3.new(0.8, 0.4, 0.8), CFrame.new(0, -2.1, 0))
	local fire = Instance.new("Fire")
	fire.Size = 5
	-- Flames go up unless told otherwise.
	fire.Heat = -15
	fire.Parent = engine
	rocket.Parent = parts.Character
	return rocket
end

--- Turns the rocket's engine off.
function Party.StopRocket(rocket: Instance?)
	local fire = rocket and rocket:FindFirstChildWhichIsA("Fire", true)
	if fire then
		fire.Enabled = false
	end
end

--- Shows words above a player's head for a few seconds, for people nearby. Replaces earlier ones.
--- Never pass what a player wrote: anyone could then talk to others past the chat.
function Party.ShowWords(player: Player, text: string)
	local parts = Characters.Get(player)
	if not parts then
		return
	end
	local head = parts.Character:FindFirstChild("Head")
	local anchor = if head and head:IsA("BasePart") then head else parts.Root
	local earlier = parts.Character:FindFirstChild("KeystoneWords")
	if earlier then
		earlier:Destroy()
	end

	local board = Instance.new("BillboardGui")
	board.Name = "KeystoneWords"
	board.Adornee = anchor
	board.MaxDistance = WORDS_DISTANCE
	board.Size = UDim2.fromOffset(260, 120)
	board.StudsOffsetWorldSpace = Vector3.new(0, 2.5, 0)
	-- Grows upwards from above the name.
	board.SizeOffset = Vector2.new(0, 0.5)
	board.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.fromScale(0.5, 1)
	label.AutomaticSize = Enum.AutomaticSize.XY
	label.BackgroundColor3 = Color3.fromRGB(23, 26, 29)
	label.BackgroundTransparency = 0.1
	label.BorderSizePixel = 0
	label.TextColor3 = Color3.fromRGB(236, 239, 241)
	label.TextSize = 16
	label.Font = Enum.Font.BuilderSansMedium
	label.TextWrapped = true
	label.Text = text
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = label
	local padding = Instance.new("UIPadding")
	padding.PaddingTop, padding.PaddingBottom = UDim.new(0, 6), UDim.new(0, 6)
	padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 10), UDim.new(0, 10)
	padding.Parent = label
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(260, 120)
	limit.Parent = label
	label.Parent = board
	board.Parent = parts.Character
	task.delay(WORDS_SECONDS, board.Destroy, board)
end

return Party
