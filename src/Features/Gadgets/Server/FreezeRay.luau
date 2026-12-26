--!strict
--[[
	The freeze ray: a tool whose cold beam freezes whoever it hits in a block of ice, for some seconds. The request is
	"freeze".

	The server holds them, with the same Hold as the freeze command, so they can't get free on their own device, and their
	anti-cheat knows that they were moved. It is an effect of its own, "Ice" with the attribute Keystone_Ice, so that it never
	ends a freeze that an admin started. The block, the beam and the shards are only drawn, see Client/Effects/Frost.

	It leaves alone who ranks as high as whoever gave the ray, whom god mode or a force field protects, and who is held by
	something else. Nobody can be kept frozen: after the ice no tool can hold them again for a while.

	The dancing copies of people freeze as well. They stop in the middle of their dance, and go on when the ice breaks.
]]

local Workspace = game:GetService("Workspace")

local Aim = require("@Server/Services/Aim")
local Audience = require("@Server/Services/Audience")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Harm = require("@Server/Services/Harm")
local Hold = require("@Server/Hold")
local Lift = require("@Server/Services/Lift")
local PowerTools = require("@Server/Services/PowerTools")
local Readings = require("@Server/Services/Readings")
local ToolModel = require("@Server/Services/ToolModel")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

local FreezeRay = {
	COMMAND = "freezeray",
	--- Seconds between two shots.
	COOLDOWN = 1.6,
}

local EFFECT = "Ice"
--- Studs that the beam reaches, and next to it in which it still hits somebody.
local REACH, ASSIST = 260, 2
--- Shots of everybody together: at once, and per second.
local MOST_RAYS, RAYS_PER_SECOND = 10, 6
--- Studs over the ground from which somebody who jumps is put down on it, instead of hanging in the air.
local JUMP = 9

local BODY, DARK, TRIM, GLOW, GLASS =
	Color3.fromRGB(222, 232, 242),
	Color3.fromRGB(52, 66, 88),
	Color3.fromRGB(150, 172, 196),
	Color3.fromRGB(118, 220, 255),
	Color3.fromRGB(176, 226, 250)

local rays: { ToolShows.Ray } = {}
local ices: { ToolShows.Ice } = {}
local audience = Audience.new("Frost", { Rays = rays, Ices = ices }, function()
	return #ices > 0
end)
local mayShoot = PowerTools.NewBudget(MOST_RAYS, RAYS_PER_SECOND)
local lastId = 0
local random = Random.new()

--- A white pistol with a tank of something cold on top and rings around a glass barrel. Devices empty the tank.
local function build(): Tool
	local model = ToolModel.new({
		Name = "Freeze Ray",
		ToolTip = "Click somebody to freeze them",
		Grip = CFrame.new(0, -0.2, -0.1),
	})
	local metal, plastic, neon = Enum.Material.Metal, Enum.Material.SmoothPlastic, Enum.Material.Neon
	model.Add("Handle", { Size = Vector3.new(0.28, 0.95, 0.4), Color = DARK, Material = plastic })
	local detail = Disguise.Get("KeystoneGun")
	local cylinder = Enum.PartType.Cylinder
	local along = CFrame.Angles(0, math.pi / 2, 0)
	local function add(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		clear: number?
	)
		return model.Add(detail, {
			Size = size,
			CFrame = at,
			Color = color,
			Material = material,
			Shape = shape,
			Transparency = clear,
		})
	end
	add(Vector3.new(0.5, 0.56, 1.25), CFrame.new(0, 0.6, -0.05), BODY, plastic)
	add(Vector3.new(0.54, 0.14, 1.3), CFrame.new(0, 0.42, -0.05), TRIM, metal)
	add(Vector3.new(0.4, 0.4, 0.3), CFrame.new(0, 0.6, 0.7), DARK, plastic)
	add(
		Vector3.new(1.25, 0.36, 0.36),
		CFrame.new(0, 0.62, -1.2) * along,
		GLASS,
		Enum.Material.Glass,
		cylinder,
		0.45
	)
	add(Vector3.new(1.2, 0.14, 0.14), CFrame.new(0, 0.62, -1.2) * along, GLOW, neon, cylinder)
	for index, size in { 0.7, 0.6, 0.5 } do
		local at = CFrame.new(0, 0.62, -0.5 - index * 0.36) * along
		add(Vector3.new(0.12, size, size), at, if index == 2 then DARK else TRIM, metal, cylinder)
	end
	add(Vector3.new(0.18, 0.42, 0.42), CFrame.new(0, 0.62, -1.86) * along, DARK, metal, cylinder)
	-- The tank, in a cradle.
	add(
		Vector3.new(1, 0.44, 0.44),
		CFrame.new(0, 1.12, 0.05) * along,
		GLASS,
		Enum.Material.Glass,
		cylinder,
		0.55
	)
	for _, back in { -0.5, 0.6 } do
		add(Vector3.new(0.14, 0.5, 0.5), CFrame.new(0, 1.12, back) * along, TRIM, metal, cylinder)
	end
	add(Vector3.new(0.14, 0.3, 0.14), CFrame.new(0, 0.92, -0.5), DARK, metal)
	add(Vector3.new(0.16, 0.1, 0.5), CFrame.new(0, 0.18, -0.36) * CFrame.Angles(0.25, 0, 0), DARK, plastic)
	model.Add(Disguise.Get("KeystoneTank"), {
		Size = Vector3.new(0.92, 0.3, 0.3),
		CFrame = CFrame.new(0, 1.12, 0.05) * along,
		Color = GLOW,
		Material = neon,
		Shape = cylinder,
		Moves = true,
	})
	local core = model.Add(Disguise.Get("KeystoneCore"), {
		Size = Vector3.one * 0.3,
		CFrame = CFrame.new(0, 0.62, -1.98),
		Color = GLOW,
		Material = neon,
		Shape = Enum.PartType.Ball,
		Moves = true,
	})
	local light = Instance.new("PointLight")
	light.Name = Disguise.Get("KeystoneLight")
	light.Color, light.Brightness, light.Range = GLOW, 0.8, 8
	light.Parent = core
	return model.Tool
end

--- Whether somebody is in the ice.
function FreezeRay.IsFrozen(player: Player): boolean
	return Effects.Has(player, EFFECT)
end

--- Lets the ice break before its time. Returns false when there is none.
function FreezeRay.Thaw(player: Player): boolean
	return Effects.Stop(player, EFFECT)
end

--- Why a ray does nothing to somebody, or nil.
local function check(grant: PowerTools.Grant, who: Player, parts: Characters.Parts): string?
	local name = who.DisplayName
	if not PowerTools.MayTouch(grant, who) then
		return `{name} can't be frozen. This only works on people who rank below whoever gave you the ray.`
	elseif Harm.IsProtected(who, parts) then
		return `{name} is protected by god mode or a force field.`
	elseif Effects.Has(who, EFFECT) then
		return `{name} is frozen already.`
	elseif
		not Lift.IsFree(who)
		or Effects.Has(who, "Whirl")
		or Effects.Has(who, "Devour")
		or parts.Root.Anchored
	then
		return `Something else holds {name} right now. Try again when they are free.`
	elseif PowerTools.IsResting(who) then
		return `{name} has just got free. Give them a few seconds.`
	end
	return nil
end

--- Puts ice around somebody or a copy, for every device to draw.
local function newIce(who: Player?, character: Model?, seconds: number, mark: number?): ToolShows.Ice
	lastId += 1
	local now = Workspace:GetServerTimeNow()
	local ice: ToolShows.Ice = {
		Id = lastId,
		Who = who,
		Copy = character,
		Mark = mark,
		At = now,
		Until = now + seconds,
		Seed = random:NextInteger(1, 1e6),
	}
	table.insert(ices, ice)
	return ice
end

local function endIce(ice: ToolShows.Ice)
	Audience.Forget(ices, ice)
	audience.Send({ Over = ice.Id, At = Workspace:GetServerTimeNow() })
end

--- Freezes somebody for some seconds, from a moment on. Whether that may be is for the caller to say.
function FreezeRay.Encase(who: Player, parts: Characters.Parts, seconds: number)
	local height = Readings.HeightOverGround(parts, Readings.SolidParams())
	Characters.LeaveSeat(parts)
	if height and height > 0.1 and height < JUMP then
		Characters.Teleport(who, parts.Character:GetPivot() - Vector3.new(0, height, 0), "kept")
	end
	local began = os.clock()
	local ice = newIce(who, nil, seconds)
	Effects.Start(who, EFFECT, function(body)
		local release = Hold.Start(who, body)
		-- Whoever dies in it isn't left standing in the ice until they respawn.
		local died = body.Humanoid.Died:Once(function()
			FreezeRay.Thaw(who)
		end)
		return function()
			died:Disconnect()
			release()
			PowerTools.NoteFreed(who, os.clock() - began)
			endIce(ice)
		end
	end, false)
	audience.Wake()
	audience.Send({ Ice = ice })
	task.delay(seconds, function()
		if table.find(ices, ice) then
			Effects.Stop(who, EFFECT)
		end
	end)
end

--- The same for a copy. The ice also ends when the copy does.
local function freezeCopy(copy: Copies.Copy, seconds: number)
	local ice: ToolShows.Ice? = nil
	local release = Copies.Hold(copy, false, function()
		if ice then
			endIce(ice)
		end
	end)
	local body = Copies.PartsOf(copy)
	if not release or not body then
		return
	end
	ice = newIce(nil, body.Character, seconds, Copies.MarkOf(copy))
	audience.Wake()
	audience.Send({ Ice = ice })
	task.delay(seconds, function()
		release()
	end)
end

--- What the beam does when it gets to somebody. They may have died, left or been taken away since, and whoever gave the ray
--- may have lost their role.
local function hitPerson(grant: PowerTools.Grant, who: Player, character: Model)
	local parts = Characters.Get(who)
	if parts and parts.Character == character and not check(grant, who, parts) then
		FreezeRay.Encase(who, parts, grant.Power)
	end
end

local function hitCopy(grant: PowerTools.Grant, copy: Copies.Copy)
	if not PowerTools.CheckCopy(grant, copy) then
		freezeCopy(copy, grant.Power)
	end
end

local function shoot(grant: PowerTools.Grant, parts: Characters.Parts, aim: Aim.Aim): any
	if not mayShoot() then
		return PowerTools.Refuse("There are a lot of freeze rays already. Try again in a moment.")
	end
	local holder = grant.Player
	local start = Aim.StartOf(aim, parts.Root)
	local params = Aim.ParamsWithout(parts.Character)
	local hit = Aim.Cast(start, aim.Direction * REACH, params)
	local length = if hit then (hit.Position - start).Magnitude else REACH
	local copy: Copies.Copy? = (Copies.Find(start, aim.Direction, length, Copies.BODY))
	local who = if hit and not copy then Aim.PlayerOf(hit.Instance) else nil
	if who and Effects.Has(who, "Invisible") then
		who = nil
	end
	if not who and not copy then
		who, copy = Aim.FindBody(holder, start, aim.Direction, length, ASSIST)
	end
	local body = if copy then Copies.PartsOf(copy) elseif who then Characters.Get(who) else nil
	local place = if copy
		then Copies.PlaceOf(copy)
		elseif body then body.Root.Position
		elseif hit then hit.Position
		else start + aim.Direction * REACH
	local normal = if hit and not body and not copy then hit.Normal else nil

	-- From the holder it can be another way than from their camera, and a longer one.
	local way = place - parts.Root.Position
	if way.Magnitude > REACH then
		way = way.Unit * REACH
		who, copy, body, place, normal = nil, nil, nil, parts.Root.Position + way, nil
	end
	local blocked = Workspace:Raycast(parts.Root.Position, way, Readings.SolidParams())
	if blocked and (blocked.Position - place).Magnitude > 1 then
		who, copy, body, place, normal = nil, nil, nil, blocked.Position, blocked.Normal
	end

	local problem = if copy
		then PowerTools.CheckCopy(grant, copy)
		elseif who and body then check(grant, who, body)
		else nil
	local now = Workspace:GetServerTimeNow()
	grant.Ready = now + FreezeRay.COOLDOWN
	lastId += 1
	local ray: ToolShows.Ray = {
		Id = lastId,
		Holder = holder,
		Place = place,
		Normal = normal,
		Who = who,
		Copy = if copy and body then body.Character else nil,
		IsBody = copy ~= nil,
		IsShielded = problem ~= nil,
		At = now,
		Ready = grant.Ready,
	}
	table.insert(rays, ray)
	audience.Wake()
	audience.Send({ Ray = ray })
	task.delay(ToolShows.RAY_LASTS, function()
		Audience.Forget(rays, ray)
	end)
	if copy and not problem then
		task.delay(ToolShows.RAY_HITS, hitCopy, grant, copy)
	elseif who and body and not problem then
		task.delay(ToolShows.RAY_HITS, hitPerson, grant, who, body.Character)
	end
	return { Ok = true, Message = problem }
end

local tools = PowerTools.Define({
	Effect = "FreezeRay",
	Params = { Cooldown = FreezeRay.COOLDOWN },
	Command = FreezeRay.COMMAND,
	Request = "freeze",
	Noun = "freeze ray",
	Build = build,
	Given = function(grant)
		audience.Hold(grant.Player)
	end,
	Taken = function(grant)
		audience.Release(grant.Player)
	end,
	Use = shoot,
})
FreezeRay.Give = tools.Give
FreezeRay.Take = tools.Take

return FreezeRay
