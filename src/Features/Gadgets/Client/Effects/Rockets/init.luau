--!strict
--[[
	What everyone sees of rocket launchers: the rocket on its way, what it does where it goes off, and the next one that slides
	into the tube. The server says where each flies and when it goes off, see Server/RocketLauncher, so it is in the
	same place on every device.

		Rockets     { ToolShows.Rocket }, those that aren't over when this starts. Later ones, and where they go off, are
		            sent one by one

	Never more than three of them flash in a second, together with lightning. All others are calm.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Burst = require("@self/Burst")
local Flashes = require("@Client/Effects/Lightning/Flashes")
local Held = require("@Client/Effects/Wield/Held")
local Make = require("@Client/Effects/Wield/Make")
local Missile = require("@self/Missile")
local Scope = require("@Client/Core/Scope")
local Scorch = require("@Client/Effects/Lightning/Scorch")
local Shards = require("@Client/Effects/Wield/Shards")
local Shake = require("@Client/Shake")
local Sounds = require("@Client/Sounds")
local Tiers = require("@Client/Effects/Lightning/Tiers")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

type Shown = {
	Rocket: ToolShows.Rocket,
	Scope: Scope.Scope,
	Missile: Missile.Missile?,
	--- Portals that it has flown through.
	Leg: number,
	--- How far the tube on this device is from where the server lets it start.
	Aside: Vector3,
	StopSound: (seconds: number?) -> (),
	HasBurst: boolean,
}
--- A launcher in somebody's hand.
type Launcher = { Pieces: { Held.Piece }, From: number, Ready: number, HasClicked: boolean }

--- Seconds in which a rocket gets from the tube to the line that the server knows.
local JOINS = 0.35
--- Seconds after which it is too late to show that one went off.
local LATE = 0.7
--- Seconds before it is ready in which the next rocket slides into the tube, and from how many studs further back.
local SLIDES, BACK = 0.5, 1.6
--- Ground that is steeper than that gets no mark, and studs above and below it in which there has to be something firm.
local LEVEL, FIRM = 0.85, 0.5
--- Seconds that smoke is in the air after the last one.
local LASTING = 4

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	--- Goes on for a moment after the end.
	local remains = Scope.new()
	local others = Make.Base(remains, "KeystoneRockets", Workspace)
	local shatter = Shards(remains, others)
	local mark = Scorch(remains, others)
	local shown: { [number]: Shown } = {}
	local running: RBXScriptConnection? = nil

	local tools = Held.new(scope, "KeystoneRocket", function(tool): Launcher
		return { Pieces = Held.Pieces(tool, "KeystoneRocket"), From = 0, Ready = 0, HasClicked = true }
	end, function(tool: Launcher, _)
		local left = tool.Ready - Workspace:GetServerTimeNow()
		-- Empty at first. Then the next one comes from the back, and overshoots a little.
		local share = math.clamp(1 - left / SLIDES, 0, 1)
		local eased = 1 - (1 - share) ^ 3
		for _, piece in tool.Pieces do
			piece.Part.LocalTransparencyModifier = if left > SLIDES then 1 else 0
			piece.Weld.C0 = CFrame.new(0, 0, BACK * (1 - eased)) * piece.At
		end
		if not tool.HasClicked and left <= 0.08 then
			tool.HasClicked = true
			local first = tool.Pieces[1]
			if first then
				Sounds.Play("RocketReload", { Place = first.Part })
			end
		end
	end)

	--- Whether something at a place stays there, unlike a car, from which a mark would be left hanging in the air.
	local function isFirm(place: Vector3, normal: Vector3): boolean
		local rays = RaycastParams.new()
		rays.RespectCanCollide = true
		local hit = Workspace:Raycast(place + normal * FIRM, normal * -2 * FIRM, rays)
		return hit ~= nil and (hit.Instance:IsA("Terrain") or (hit.Instance :: BasePart).Anchored)
	end

	local function goOff(one: Shown, burst: ToolShows.Burst, now: number)
		one.HasBurst = true
		one.StopSound(0.1)
		if one.Missile then
			one.Missile.Stop()
		end
		if now - burst.At > LATE then
			return
		end
		Burst(remains, others, shatter, {
			Place = burst.Place,
			Normal = burst.Normal,
			Seed = one.Rocket.Seed,
			Tier = Tiers.pick().Name,
			IsCalm = Flashes.IsCalm(1) or not Flashes.Claim(now),
		})
		Sounds.Play("RocketBurst", { Place = burst.Place, Travels = true })
		Shake.Hit("Rocket", { Place = burst.Place, Since = now - burst.At })
		local normal = burst.Normal
		if normal and normal.Y > LEVEL and isFirm(burst.Place, normal) then
			mark(burst.Place, normal, one.Rocket.Seed)
		end
	end

	local function step()
		local now = Workspace:GetServerTimeNow()
		for id, one in shown do
			local rocket = one.Rocket
			local burst = rocket.Burst
			if burst and now >= burst.At then
				if not one.HasBurst then
					goOff(one, burst, now)
				elseif now > burst.At + ToolShows.BLAST_OVER then
					one.Scope:Destroy()
					shown[id] = nil
				end
				continue
			elseif now - rocket.At > 20 then
				-- Whoever never heard of its end.
				one.StopSound()
				one.Scope:Destroy()
				shown[id] = nil
				continue
			end
			if one.Missile then
				local t = math.max(now - rocket.At, 0)
				local studs = ToolShows.ROCKET_SPEED * t
				local next = rocket.Legs[one.Leg + 1]
				if next and studs >= next.Since then
					-- A new one, so that its trail doesn't go across the map.
					one.Leg += 1
					one.Missile.Stop()
					local new = Missile(one.Scope, others, Tiers.pick().Name)
					one.Missile = new
					one.StopSound(0.1)
					one.StopSound = Sounds.Play("RocketFlies", { Place = new.Body })
				end
				local leg = rocket.Legs[one.Leg]
				local missile = one.Missile :: Missile.Missile
				if leg then
					missile.Set(leg.From + leg.Way * (studs - leg.Since), leg.Way, t * 5)
				else
					local joins = 1 - math.clamp(t / JOINS, 0, 1)
					missile.Set(rocket.From + rocket.Way * studs + one.Aside * joins, rocket.Way, t * 5)
				end
			end
		end
		if not next(shown) and running then
			running:Disconnect()
			running = nil
		end
	end

	local function add(rocket: ToolShows.Rocket)
		local now = Workspace:GetServerTimeNow()
		local tool = tools.Get(rocket.Holder)
		if tool then
			tool.From, tool.Ready, tool.HasClicked = rocket.At, rocket.Ready, false
		end
		if shown[rocket.Id] or (rocket.Burst and now > rocket.Burst.At + LATE) then
			return
		end
		local own = remains:Child()
		local isNew = now - rocket.At < LATE
		local first = if tool then tool.Pieces[1] else nil
		local from = if isNew and first then first.Part.Position else rocket.From
		local missile = Missile(own, others, Tiers.pick().Name)
		missile.Set(
			rocket.From + rocket.Way * ToolShows.ROCKET_SPEED * math.max(now - rocket.At, 0),
			rocket.Way,
			0
		)
		local aside = from - rocket.From
		shown[rocket.Id] = {
			Rocket = rocket,
			Scope = own,
			Missile = missile,
			Leg = 0,
			Aside = if aside.Magnitude < 8 then aside else Vector3.zero,
			StopSound = Sounds.Play("RocketFlies", { Place = missile.Body }),
			HasBurst = false,
		}
		if isNew then
			Sounds.Play("RocketShot", { Place = from })
			tools.Kick(rocket.Holder, 0.7, 7)
			if rocket.Holder == Players.LocalPlayer then
				Shake.Hit("RocketShot")
			end
		end
		if rocket.Burst then
			Flashes.Reserve(rocket.Burst.At, rocket.Burst.At)
		end
		if not running then
			running = RunService.PreRender:Connect(step)
		end
	end

	scope:Add(Sounds.Preload({ "RocketShot", "RocketFlies", "RocketBurst", "RocketReload" }))
	for _, rocket in table.clone(params.Rockets) do
		add(rocket)
	end

	return function()
		scope:Destroy()
		for _, one in shown do
			one.StopSound()
			if one.Missile then
				one.Missile.Stop()
			end
		end
		table.clear(shown)
		remains:Delay(LASTING, function()
			if running then
				running:Disconnect()
				running = nil
			end
			remains:Destroy()
		end)
	end, function(news)
		if scope:IsDestroyed() then
			return
		elseif news.Rocket then
			add(news.Rocket)
		elseif news.Leg and shown[news.Id] then
			table.insert(shown[news.Id].Rocket.Legs, news.Leg)
		elseif news.Burst and shown[news.Id] then
			shown[news.Id].Rocket.Burst = news.Burst
			Flashes.Reserve(news.Burst.At, news.Burst.At)
		end
	end
end
