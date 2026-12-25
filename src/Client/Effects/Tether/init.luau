--!strict
--[[
	What everyone sees of gravity guns: the glowing tether to what somebody carries, the glow around that, and the claws of
	the guns, which open and turn. The server says who carries what, see Server/Services/GravityGun.

		Holds       { ToolShows.Hold }, those that go on when this starts. Later ones are sent one by one

	The tether leaves the gun straight ahead and bends towards what it holds, so it sways when that lags behind. Nothing of it
	flashes: it fades in and out, and its light stays the same.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Held = require(script.Parent.Wield.Held)
local Lightning = require(script.Parent.Lightning.Look)
local Look = require(script.Parent.Wield.Look)
local Make = require(script.Parent.Wield.Make)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Sounds = require(Client.Sounds)
local Tiers = require(script.Parent.Lightning.Tiers)
local ToolShows = require(Client.Parent.Shared.ToolShows)

--- A gun in somebody's hand.
type Gun = {
	Claws: { Held.Piece },
	Core: Held.Piece?,
	--- How far the claws are open, from 0 to 1, and how far they turned.
	Open: number,
	Turned: number,
	Holder: Player,
}
type Shown = {
	Hold: ToolShows.Hold,
	Scope: Scope.Scope,
	Base: Part,
	Glow: Make.Ribbon,
	Core: Make.Ribbon,
	Strands: { Make.Ribbon },
	--- What it holds, as this device sees it. That can come later.
	Thing: BasePart?,
	--- Where that is, for the specks and the glow around it.
	Middle: Attachment,
	Dust: ParticleEmitter,
	Halo: ParticleEmitter,
	Dim: number,
	IsOver: boolean,
	Wave: number,
}

local GLOW, PALE = Look.WARM, Look.WARM_PALE
--- Seconds in which a tether appears, and in which it is gone.
local COMES, GOES = 0.3, 0.22
--- Strands around it, by what the device can draw.
local STRANDS: { [string]: number } = { low = 1, medium = 2, high = 3 }
--- How far it bends, as a share of its length, and at most in studs.
local BEND, MOST_BEND = 0.45, 16
--- Radians per second that the claws turn, at rest and while something is carried, and the middle that they turn around.
local IDLE, BUSY = 0.35, 4.5
local AXIS = CFrame.new(0, 0.62, -1.75)
--- Seconds that something leaves a trail after it was thrown.
local TRAIL = 0.9
--- Studs across from which on something is large, and studs per second from which on it hits hard.
local LARGE, FAST = 8, 45

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	--- Goes on for a moment after the end.
	local remains = Scope.new()
	local shown: { [number]: Shown } = {}
	local running: RBXScriptConnection? = nil

	--- Who carries something at the moment.
	local function isBusy(player: Player): boolean
		for _, one in shown do
			if one.Hold.Holder == player and not one.IsOver then
				return true
			end
		end
		return false
	end

	local guns = Held.new(scope, "KeystoneClaw", function(tool, holder): Gun
		return {
			Claws = Held.Pieces(tool, "KeystoneClaw"),
			Core = Held.Pieces(tool, "KeystoneCore")[1],
			Open = 0,
			Turned = 0,
			Holder = holder,
		}
	end, function(gun: Gun, delta)
		local busy = isBusy(gun.Holder)
		gun.Open += ((if busy then 1 else 0) - gun.Open) * math.min(delta * 12, 1)
		if not Motion.Reduced:get() then
			gun.Turned += (IDLE + (BUSY - IDLE) * gun.Open) * delta
		end
		for _, claw in gun.Claws do
			local from = AXIS:ToObjectSpace(claw.At)
			-- Away from the middle, which is up for a claw.
			claw.Weld.C0 = AXIS
				* CFrame.Angles(0, 0, gun.Turned)
				* from
				* CFrame.Angles(0.35 * gun.Open, 0, 0)
				* CFrame.new(0, 0.14 * gun.Open, 0)
		end
		local core = gun.Core
		if core then
			local breath = if Motion.Reduced:get()
				then 0
				else 0.05 * math.sin(os.clock() * (2.2 + 5 * gun.Open))
			core.Part.Size = core.Size * (1 + breath + 0.35 * gun.Open)
		end
	end)

	--- What it holds, if this device knows it.
	local function findThing(hold: ToolShows.Hold): BasePart?
		if hold.Who then
			local character = hold.Who.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			return if root and root:IsA("BasePart") then root else nil
		end
		local body = if hold.Mark and not hold.Thing then Held.FindMarked(hold.Mark) else nil
		local root = body and body:FindFirstChild("HumanoidRootPart")
		return hold.Thing or if root and root:IsA("BasePart") then root else nil
	end
	--- What is outlined: all of a person or of a copy of one, or a model that hangs together, as built by somebody. Otherwise
	--- one part, since maps are models as well.
	local function findWhole(thing: BasePart): Instance
		local model = thing:FindFirstAncestorOfClass("Model")
		if not model or model == (Workspace :: Instance) then
			return thing
		elseif model:FindFirstChildOfClass("Humanoid") then
			return model
		end
		local isPiece: { [Instance]: boolean } = { [thing] = true }
		for _, piece in thing:GetConnectedParts(true) do
			isPiece[piece] = true
		end
		-- Ends at the first other part, which is soon in a map.
		local waiting: { Instance } = { model }
		while #waiting > 0 do
			for _, child in (table.remove(waiting) :: Instance):GetChildren() do
				if child:IsA("BasePart") and not isPiece[child] then
					return thing
				end
				table.insert(waiting, child)
			end
		end
		return model
	end
	--- About how large it is, across.
	local function measure(thing: BasePart): number
		return math.clamp(thing.Size.Magnitude, 3, 14)
	end

	local function remove(id: number)
		local one = shown[id]
		shown[id] = nil
		one.Scope:Destroy()
	end

	--- Draws a line around what somebody carries.
	local function outline(one: Shown, thing: BasePart)
		local line: Highlight = New(one.Scope, "Highlight", {
			Name = "Outline",
			Adornee = findWhole(thing),
			DepthMode = Enum.HighlightDepthMode.Occluded,
			FillColor = GLOW,
			FillTransparency = 0.88,
			OutlineColor = GLOW,
			OutlineTransparency = 0.15,
			Parent = one.Base,
		})
		-- What it is around must not be kept from going.
		one.Scope:Connect(thing.Destroying, function()
			line.Adornee = nil
		end)
	end

	local function step(delta: number)
		local isReduced = Motion.Reduced:get()
		for id, one in shown do
			one.Dim += delta / if one.IsOver then -GOES else COMES
			local thing = one.Thing
			if one.IsOver and one.Dim <= 0 then
				remove(id)
				continue
			elseif not thing or not thing:IsDescendantOf(Workspace) then
				-- It may only get to this device now.
				local found = if one.IsOver then nil else findThing(one.Hold)
				if found and found ~= thing then
					outline(one, found)
				end
				one.Thing = found
				continue
			end
			one.Dim = math.min(one.Dim, 1)
			local holder = one.Hold.Holder
			local gun = guns.Get(holder)
			local core = if gun and gun.Core then gun.Core.Part else nil
			local from = Held.Muzzle(holder, core)
			if not from then
				continue
			end
			local handle = if core then core.CFrame.LookVector else (thing.Position - from).Unit
			local to = thing.Position
			local way = to - from
			local length = way.Magnitude
			if length < 0.1 then
				continue
			end
			-- It arrives at the side that faces the gun.
			to -= way.Unit * math.min(measure(thing) * 0.2, length / 3)
			local bend = math.min(length * BEND, MOST_BEND)
			one.Base.Position = (from + to) / 2
			one.Middle.WorldPosition = thing.Position
			one.Wave += delta
			local arrives = (way.Unit * 1.6 + handle):Lerp(way.Unit, 0.4)
			one.Glow.Set(from, handle, to, arrives, bend)
			one.Core.Set(from, handle, to, arrives, bend)
			for index, strand in one.Strands do
				local turn = (if isReduced then 0 else one.Wave * 5) + index * 2 * math.pi / #one.Strands
				local aside = Make.Along(Vector3.zero, handle)
				local out = aside.UpVector * math.sin(turn) + aside.LookVector * math.cos(turn)
				local sway = 0.55 + 0.25 * math.sin(one.Wave * 3.1 + index)
				strand.Set(from, handle + out * sway, to, arrives - out * sway, bend)
			end
			local seen = one.Dim * one.Dim
			one.Glow.Beam.Transparency = NumberSequence.new(1 - 0.6 * seen)
			one.Core.Beam.Transparency = NumberSequence.new(1 - 0.95 * seen)
			for _, strand in one.Strands do
				strand.Beam.Transparency = NumberSequence.new(1 - 0.75 * seen)
			end
			one.Dust.Enabled = not one.IsOver
			one.Halo.Enabled = not one.IsOver
		end
		if not next(shown) and running then
			running:Disconnect()
			running = nil
		end
	end

	local function add(hold: ToolShows.Hold)
		if shown[hold.Id] then
			return
		end
		local own = remains:Child()
		local base = Make.Base(own, "KeystoneTether", Workspace)
		local thing = findThing(hold)
		local strands: { Make.Ribbon } = {}
		for index = 1, STRANDS[Tiers.pick().Name] do
			strands[index] = Make.Ribbon(
				own,
				base,
				{ Color = PALE, Width = 0.07, Brightness = 1.6, Clear = 1, Segments = 14 }
			)
		end
		local size = if thing then measure(thing) else 5
		local middle: Attachment = New(own, "Attachment", { Name = "Middle", Parent = base })
		local one: Shown = {
			Hold = hold,
			Scope = own,
			Base = base,
			Glow = Make.Ribbon(
				own,
				base,
				{ Color = GLOW, Width = 1.5, Brightness = 1.2, Clear = 1, IsSoft = true, Segments = 12 }
			),
			Core = Make.Ribbon(
				own,
				base,
				{ Color = PALE, Width = 0.2, Brightness = 2.2, Clear = 1, Segments = 14 }
			),
			Strands = strands,
			Thing = thing,
			Middle = middle,
			-- Specks that are drawn in towards it.
			Dust = New(own, "ParticleEmitter", {
				Texture = Lightning.SPARK,
				Color = Look.Even(GLOW),
				Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.4, 0.35),
					NumberSequenceKeypoint.new(1, 0.05),
				}),
				Lifetime = NumberRange.new(0.5, 0.9),
				Speed = NumberRange.new(-size * 0.9, -size * 0.6),
				SpreadAngle = Vector2.new(180, 180),
				Rate = if Tiers.pick().Name == "low" then 8 else 22,
				LightEmission = 1,
				LightInfluence = 0,
				LockedToPart = true,
				Enabled = false,
				Parent = middle,
			}),
			Halo = New(own, "ParticleEmitter", {
				Texture = Lightning.SPOT,
				Color = Look.Even(GLOW),
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.5, 0.72),
					NumberSequenceKeypoint.new(1, 1),
				}),
				Size = NumberSequence.new(size * 1.5),
				Lifetime = NumberRange.new(0.8),
				Speed = NumberRange.new(0),
				Rate = 5,
				LightEmission = 1,
				LightInfluence = 0,
				LockedToPart = true,
				ZOffset = -size / 2,
				Enabled = false,
				Parent = middle,
			}),
			Dim = 0,
			IsOver = false,
			Wave = hold.Id,
		}
		shown[hold.Id] = one
		if thing then
			outline(one, thing)
		end
		if Workspace:GetServerTimeNow() - hold.At < 1 then
			Sounds.Play("GravityGrab", { Place = if thing then thing.Position else nil })
			guns.Kick(hold.Holder, 0.18, 3)
		end
		if not running then
			running = RunService.PreRender:Connect(step)
		end
	end

	--- What something leaves behind that was thrown, for a moment. If it is large and hard, the ground shakes where it hits.
	local function leaveTrail(thing: BasePart, isHard: boolean)
		local own = remains:Child()
		own:Delay(TRAIL + 0.4, function()
			own:Destroy()
		end)
		local base = Make.Base(own, "KeystoneTether", Workspace)
		base.Position = thing.Position
		local wide = measure(thing) * 0.22
		local trail: Trail = New(own, "Trail", {
			Attachment0 = New(own, "Attachment", { Position = Vector3.new(0, wide, 0), Parent = base }),
			Attachment1 = New(own, "Attachment", { Position = Vector3.new(0, -wide, 0), Parent = base }),
			Color = Look.WARM_FADES,
			Transparency = NumberSequence.new(0.35, 1),
			WidthScale = NumberSequence.new(1, 0.1),
			Lifetime = 0.35,
			LightEmission = 1,
			LightInfluence = 0,
			FaceCamera = true,
			Parent = base,
		})
		local heavy = if isHard then math.clamp((thing.Size.Magnitude - LARGE) / LARGE, 0, 1) else 0
		local last = Vector3.zero
		own:Connect(RunService.PreRender, function()
			if not thing:IsDescendantOf(Workspace) then
				return
			end
			base.Position = thing.Position
			local speed = thing.AssemblyLinearVelocity
			if heavy > 0 and last.Magnitude > FAST and (speed - last).Magnitude > 0.5 * last.Magnitude then
				Shake.Hit("Crash", { Place = thing.Position, Strength = 0.4 + 0.6 * heavy })
				heavy = 0
			end
			last = speed
		end)
		own:Delay(TRAIL, function()
			trail.Enabled = false
		end)
	end

	local function finish(id: number, isThrown: boolean)
		local one = shown[id]
		if not one or one.IsOver then
			return
		end
		one.IsOver = true
		local thing = one.Thing
		if isThrown then
			guns.Kick(one.Hold.Holder, 0.5, 9)
			if one.Hold.Holder == Players.LocalPlayer then
				Shake.Hit("Throw")
			end
			if thing then
				Sounds.Play("GravityThrow", { Place = thing.Position })
				if not Motion.Reduced:get() then
					leaveTrail(thing, not one.Hold.Who)
				end
			end
		end
	end

	scope:Add(Sounds.Preload({ "GravityGrab", "GravityThrow" }))
	for _, hold in table.clone(params.Holds) do
		add(hold)
	end

	return function()
		scope:Destroy()
		for id in shown do
			finish(id, false)
		end
		remains:Delay(TRAIL + 0.5, function()
			if running then
				running:Disconnect()
				running = nil
			end
			remains:Destroy()
		end)
	end, function(news)
		if scope:IsDestroyed() then
			return
		elseif news.Hold then
			add(news.Hold)
		elseif news.Over then
			finish(news.Over, news.IsThrown)
		end
	end
end
