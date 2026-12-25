--!strict
--[[
	Plays a show of fireworks for this player. The server sends where, when and a seed, and everything that is seen
	follows from the shared clock. Whoever joins in the middle sees the rest of it.

		Position    Vector3, where the mortars stand
		Heading     number, radians: the way from those it is for to the show, as the angle of a CFrame around Y
		At          number, server time at which it starts
		Seed        number
		Length      string, a name in FireworksShow.LENGTHS
		Style       string, a name in FireworksShow.STYLES
		Tier        string?, for tests: "low", "medium" or "high"

	  FireworksShow (Shared)   what bursts when and where
	  Plan                     how much of it this device draws
	  Kinds                    how the stars of each kind fly and burn
	  Burst, Pool              one shell, and the stars that they share
	  Air                      smoke, light and glow
	  Sound                    what is heard, later than it is seen
	  Look, Tiers              colours and textures; how much of it a device draws
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Air = require(script.Air)
local Burst = require(script.Burst)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Plan = require(script.Plan)
local Pool = require(script.Pool)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Show = require(Client.Parent.Shared.FireworksShow)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Tiers = require(script.Tiers)

--- From this many studs away it is small on the screen, so the lowest tier is enough. Beyond the second nothing is
--- drawn. People move, so both are looked at again and again, and count for them from a bit nearer on the way back.
local FAR, FARTHEST = 900, 2500
local BACK = 0.92
--- Points of the screen that a star has to be wide, and its smallest and largest width in studs.
local POINTS, THINNEST, THICKEST = 2.8, 0.3, 2.2
--- Shells that late aren't drawn: they could burst too soon before the next ones.
local LATEST = 0.1
--- Average seconds per frame that are too slow, how long to measure, and which part of everything is left then.
local SLOW_FRAME = 1 / 28
local MEASURE_SECONDS = 1.5
local STRAIN = 0.5
--- Seconds between two looks at what can change slowly: the time of day, the distance and what the player asked for.
local LOOK = 0.5
--- Seconds that a show takes to fade when it is stopped.
local FADE = 0.5
--- Studs of the radius from which on a shell is felt.
local LARGE = 60
--- Height of the sun from which on it is day.
local DAWN = 0.08
local TAU = 2 * math.pi

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local function clock(): number
		return Workspace:GetServerTimeNow() - params.At
	end
	local shells = Show.compose(params.Seed, params.Length, params.Style)
	local ending = Show.duration(shells)
	if clock() > ending then
		return function() end
	end

	local base: Part = New(scope, "Part", {
		Name = "KeystoneFireworks",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one,
		Position = params.Position,
	})
	local windward = Random.new(params.Seed):NextNumber(0, TAU)
	local stage: Stage.Stage = {
		Tier = Tiers.All.low,
		Reduced = false,
		Base = base,
		Frame = CFrame.new(params.Position) * CFrame.Angles(0, params.Heading, 0),
		Wind = Vector3.new(math.cos(windward), 0.15, math.sin(windward)) * 4,
		IsDay = false,
		Thickness = function(position: Vector3): number
			local eye = Workspace.CurrentCamera
			local away = (position - eye.CFrame.Position).Magnitude
			local across = 2
				* away
				* math.tan(math.rad(eye.FieldOfView) / 2)
				/ math.max(eye.ViewportSize.Y, 1)
			return math.clamp(POINTS * across, THINNEST, THICKEST)
		end,
	}
	local pool = Pool.new(scope, stage)
	local air = Air.new(scope, stage)
	local sound = Sound.new(scope, stage, params.Style == "quiet")
	scope:Add(function()
		sound:Destroy()
	end)

	--- What this device draws, and the next of them that leaves the ground.
	local planned: { Plan.Planned } = {}
	local nextShell = 1
	local flying: { any } = {}
	--- When the last shell was launched, and the last one burst, in seconds of the show.
	local launched, burst = -math.huge, -math.huge
	--- With reduced motion, the time from which on something may burst again.
	local calmFrom = -math.huge
	local isNear, strain = true, 1

	--- Shares out what this device can draw from now on.
	local function plan()
		planned = Plan.make(shells, { Tier = stage.Tier, Reduced = stage.Reduced, Strain = strain })
		nextShell = 1
		while planned[nextShell] and planned[nextShell].Launch <= launched do
			nextShell += 1
		end
	end
	--- Follows what can change while it runs. Commands can change the time of day, people walk away or come back, and
	--- someone may ask for less motion because it is too much.
	local function look(eye: Camera, isFirst: boolean)
		stage.IsDay = Lighting:GetSunDirection().Y > DAWN
		local away = (eye.CFrame.Position - params.Position).Magnitude
		isNear = away < FARTHEST * if isNear then 1 else BACK
		local isFar = away > FAR * if stage.Tier == Tiers.All.low then BACK else 1
		local tier = Tiers.All[params.Tier] or if isFar then Tiers.All.low else Tiers.pick()
		local reduced = Motion.Reduced:get()
		if not isFirst and tier == stage.Tier and reduced == stage.Reduced then
			return
		end
		stage.Tier, stage.Reduced = tier, reduced
		plan()
		calmFrom = -math.huge
		if reduced then
			calmFrom = burst + Plan.CALM
			-- What is on its way up and would burst too soon doesn't get there any more.
			local kept: { [Show.Shell]: boolean } = {}
			for _, one in planned do
				kept[one.Shell] = true
			end
			for index = #flying, 1, -1 do
				local one = flying[index]
				if not one.IsSeen and not (kept[one.Shell] and one.Shell.At >= calmFrom) then
					one:Destroy()
					table.remove(flying, index)
				end
			end
		end
	end

	base.Parent = Workspace
	--- When a stopped show began to fade.
	local fadesFrom: number? = nil
	local nextLook, measured, frames = -math.huge, 0, 0
	scope:Connect(RunService.PreRender, function(dt: number)
		local eye = Workspace.CurrentCamera
		local t = clock()
		-- The game may have emptied the Workspace, for a new map for example.
		if t > ending or base.Parent ~= Workspace then
			scope:Destroy()
			return
		elseif not eye then
			return
		end
		if fadesFrom then
			local part = 1 - (t - fadesFrom) / FADE
			if part <= 0 then
				scope:Destroy()
				return
			end
			for _, one in flying do
				one:Fade(part)
			end
			air:Fade(part)
			air:Update(t, dt, eye, part)
			return
		end
		if t >= nextLook then
			look(eye, nextLook == -math.huge)
			nextLook = t + LOOK
		end
		-- A device that turns out to be too slow gets less of it, once.
		if strain == 1 and t > 0 then
			measured += dt
			frames += 1
			if measured > MEASURE_SECONDS then
				if measured / frames > SLOW_FRAME then
					strain = STRAIN
					plan()
				end
				measured, frames = 0, 0
			end
		end
		if isNear then
			pool:Prepare()
		end

		local away = (eye.CFrame.Position - params.Position).Magnitude
		while planned[nextShell] and t >= planned[nextShell].Launch do
			local one = planned[nextShell]
			nextShell += 1
			launched = one.Launch
			if isNear and one.Shell.At >= calmFrom and t <= one.Shell.At + LATEST then
				table.insert(flying, Burst.new(scope, stage, pool, one))
				air:Launch(t, stage.Frame * one.Shell.From)
				sound:Launch(t, t - one.Launch, one.Shell, away)
			end
		end
		for index = #flying, 1, -1 do
			local one = flying[index]
			local shell: Show.Shell = one.Shell
			local since = t - shell.At
			if since >= 0 and not one.IsSeen then
				one.IsSeen = true
				if shell.Kind ~= "comet" then
					burst = shell.At
					air:Burst(t, shell, if shell.Rise == 0 then one.From else one.To)
					sound:Burst(t, since, shell, one.To, away)
					if shell.Size > LARGE and params.Style ~= "quiet" then
						local place: Vector3 = one.To
						Shake.Hit("Firework", { Place = place, Since = since, Owner = scope })
					end
				end
			end
			if not one:Update(since) then
				one:Destroy()
				table.remove(flying, index)
			end
		end
		pool:Flush()
		air:Update(t, dt, eye, math.clamp(t, 0, 1) * math.clamp((ending - t) / 3, 0, 1))
	end)
	return function()
		if fadesFrom or scope:IsDestroyed() then
			return
		end
		fadesFrom = clock()
		sound:Destroy()
		for _, one in flying do
			one:Quench(FADE)
		end
	end
end
