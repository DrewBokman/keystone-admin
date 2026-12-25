--!strict
--[[
	People who get too close. What is nearer to a black hole is pulled so much harder than what is a little farther away that
	it draws everything out into a thread. So a copy of them is drawn that gets longer towards the middle and thinner across
	it, reddens, and is gone behind the edge. They themselves are held by the server meanwhile, unseen on this device, and
	come back somewhere else, see Services/Maw. Whom it happens to sees everything go dark for that moment.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

local smooth = Timeline.smooth
--- How much longer and thinner somebody is at the end, and how far around the middle they get, in radians.
local LONGER, THINNER, SWEEPS = 7, 0.12, 1.5
--- Parts of a body that are drawn at most. Some wear dozens of things.
local MOST_PARTS = 30
--- Children of a part that make it look the way it does.
local LOOKS = { "SpecialMesh", "Decal", "SurfaceAppearance" }
--- Clothes that only fit with these are left out.
local FITTED = "WrapLayer"
--- Seconds in which the picture of whom it happens to comes back.
local RETURNS = 0.7
--- Seconds after which it is too late for the sound.
local LATE = 0.4
--- Studs from the middle at which somebody has come back, and seconds after which they are shown wherever they are.
local AWAY, LONGEST = 30, 5

type Limb = { Part: BasePart, Offset: Vector3, Turned: CFrame, Size: Vector3, Color: Color3 }
type Body = {
	Character: Model,
	--- When it began, in seconds since the black hole appeared, and where they were.
	At: number,
	From: Vector3,
	--- From their feet to their head or the other way around, whichever is closer to the way in.
	Axis: Vector3,
	Limbs: { Limb },
	Scope: Scope.Scope,
	--- What can't be seen of the real one, and how clear each would be otherwise.
	Hidden: { [Instance]: number },
	IsOwn: boolean,
	Root: BasePart,
	--- When they were somewhere else again.
	BackAt: number?,
}

export type Stretch = { Add: (character: Model, at: number) -> (), Update: (camera: Camera) -> () }

--- Hides somebody. What something else sets meanwhile, such as the camera in first person, counts after that.
local function hide(hidden: { [Instance]: number })
	for item in hidden do
		local target = item :: any
		if target.LocalTransparencyModifier ~= 1 then
			hidden[item] = target.LocalTransparencyModifier
			target.LocalTransparencyModifier = 1
		end
	end
end
--- And shows them as they would be without that. Only once, or it would take over from whatever changes them next.
local function show(hidden: { [Instance]: number })
	for item, usual in hidden do
		(item :: any).LocalTransparencyModifier = usual
	end
	table.clear(hidden)
end

return function(scope: Scope.Scope, stage: Stage.Stage): Stretch
	local bodies: { Body } = {}

	--- What is drawn instead of a character. It has a Humanoid, or they would lose their shirt.
	local function copy(own: Scope.Scope, character: Model, from: Vector3): { Limb }
		local limbs: { Limb } = {}
		local model: Model = New(own, "Model", { Name = "Stretched", Parent = stage.Base })
		New(own, "Humanoid", {
			RequiresNeck = false,
			EvaluateStateMachine = false,
			BreakJointsOnDeath = false,
			DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None,
			HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff,
			Parent = model,
		})
		for _, item in character:GetDescendants() do
			if item:IsA("Clothing") then
				New(
					own,
					item.ClassName,
					if item:IsA("Shirt")
						then { ShirtTemplate = item.ShirtTemplate, Parent = model }
						elseif item:IsA("Pants") then {
							PantsTemplate = item.PantsTemplate,
							Parent = model,
						}
						else { Parent = model }
				)
			elseif
				#limbs >= MOST_PARTS
				or not item:IsA("BasePart")
				or item.Transparency >= 1
				or item:FindFirstChildOfClass(FITTED)
			then
				continue
			else
				-- What can't be copied stays away.
				local part = item:Clone() :: BasePart?
				if not part then
					continue
				end
				for _, child in part:GetChildren() do
					if not table.find(LOOKS, child.ClassName) then
						child:Destroy()
					end
				end
				part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
				part.CastShadow, part.LocalTransparencyModifier = false, 0
				part.Parent = model
				own:Add(part)
				table.insert(limbs, {
					Part = part,
					Offset = item.Position - from,
					Turned = item.CFrame.Rotation,
					Size = item.Size,
					Color = item.Color,
				})
			end
		end
		return limbs
	end

	local function remove(index: number)
		local body = bodies[index]
		table.remove(bodies, index)
		show(body.Hidden)
		body.Scope:Destroy()
	end
	scope:Add(function()
		for index = #bodies, 1, -1 do
			remove(index)
		end
	end)

	local function add(character: Model, at: number)
		local root = character:FindFirstChild("HumanoidRootPart")
		local isOwn = character == Players.LocalPlayer.Character
		if
			not (root and root:IsA("BasePart"))
			or stage.T - at > Timeline.GONE
			or (root.Position - stage.Middle).Magnitude > AWAY * stage.Scale
			or (#bodies >= stage.Tier.Stretched and not isOwn)
		then
			return
		end
		for _, body in bodies do
			if body.Character == character then
				return
			end
		end
		local own, up = scope:Child(), root.CFrame.UpVector
		local hidden: { [Instance]: number } = {}
		for _, item in character:GetDescendants() do
			if item:IsA("BasePart") or item:IsA("Decal") then
				hidden[item] = (item :: any).LocalTransparencyModifier
			end
		end
		table.insert(bodies, {
			Character = character,
			At = at,
			From = root.Position,
			Axis = if up:Dot(stage.Middle - root.Position) < 0 then -up else up,
			Limbs = copy(own, character, root.Position),
			Scope = own,
			Hidden = hidden,
			IsOwn = isOwn,
			Root = root,
		})
		if stage.T - at < LATE then
			own:Add(Sounds.Play("HoleEats", { Place = root.Position }))
		end
	end

	--- Draws somebody at a part of the way.
	local function draw(body: Body, share: number)
		local middle = stage.Middle
		local start = body.From - middle
		-- Slowly at first, and then faster than anything.
		local left = (1 - share ^ 1.7) ^ 0.7
		local turn = CFrame.Angles(0, SWEEPS * share ^ 1.4, 0)
		local place = middle + turn * (start * left)
		local toward = if start.Magnitude > 0.1 then -(turn * start.Unit) else Vector3.yAxis
		local away = start.Magnitude * left
		local long = 1 + (LONGER - 1) * share ^ 1.6
		-- They fall in head or feet first.
		local hinge = (turn * body.Axis):Cross(toward)
		local angle = math.asin(math.min(hinge.Magnitude, 1)) * smooth(0, 0.4, share)
		local lean = if hinge.Magnitude > 1e-3 then CFrame.fromAxisAngle(hinge.Unit, angle) * turn else turn
		local thin = 1 + (THINNER - 1) * smooth(0, 0.9, share)
		-- Its light has to climb out, which makes it redder and darker.
		local red = Look.gas(0.42 - 0.3 * share, 1)
		for _, limb in body.Limbs do
			local offset = lean * limb.Offset
			local along = offset:Dot(toward)
			local at = place + toward * math.min(along * long, away) + (offset - toward * along) * thin
			local frame = lean * limb.Turned
			local function across(axis: Vector3): number
				local share_ = axis:Dot(toward) ^ 2
				return math.sqrt(long ^ 2 * share_ + thin ^ 2 * (1 - share_))
			end
			limb.Part.CFrame = CFrame.new(at) * frame.Rotation
			limb.Part.Size = limb.Size
				* Vector3.new(across(frame.XVector), across(frame.YVector), across(frame.ZVector))
			limb.Part.Color = limb.Color:Lerp(red, smooth(0.15, 0.85, share))
		end
	end

	return {
		Add = add,
		Update = function(_)
			stage.Dark = 0
			for index = #bodies, 1, -1 do
				local body = bodies[index]
				local since = stage.T - body.At
				if
					not body.BackAt
					and (
						since > LONGEST
						or not body.Root:IsDescendantOf(Workspace)
						or since > 0.5 * Timeline.EATEN
							and (body.Root.Position - stage.Middle).Magnitude > AWAY * stage.Scale
					)
				then
					body.BackAt = since
				end
				local back = body.BackAt
				if body.IsOwn then
					stage.Dark = smooth(0.35 * Timeline.EATEN, 0.95 * Timeline.EATEN, since)
						* if back then 1 - smooth(back, back + RETURNS, since) else 1
				end
				if back then
					show(body.Hidden)
					if since > back + RETURNS or not body.IsOwn then
						remove(index)
					end
					continue
				end
				-- The camera script shows one's own again and again.
				hide(body.Hidden)
				if since < Timeline.EATEN then
					draw(body, math.clamp(since / Timeline.EATEN, 0, 1))
				elseif #body.Limbs > 0 then
					table.clear(body.Limbs)
					body.Scope:Clear()
				end
			end
		end,
	}
end
