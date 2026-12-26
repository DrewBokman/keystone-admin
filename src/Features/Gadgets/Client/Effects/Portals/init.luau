--!strict
--[[
	What everyone sees and hears of portals: the shot that flies to the wall, how one opens and closes, its living rim, the soft picture
	of the other side in it, and a ripple when something goes through. It also takes this player through, see Pass.

		Portals         { ToolShows.Portal }, those that are there when this starts. Later ones are sent one by one
		ForEveryone     whether others than whoever shot them may go through
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local EffectRunner = require("@Client/EffectRunner")
local Held = require("@Client/Effects/Wield/Held")
local Hole = require("@self/Hole")
local Look = require("@self/Look")
local Make = require("@Client/Effects/Wield/Make")
local Next = require("@self/Next")
local Pass = require("@self/Pass")
local Scope = require("@Client/Core/Scope")
local Sounds = require("@Client/Sounds")
local Through = require("@self/Through")
local Tiers = require("@Client/Effects/Lightning/Tiers")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

type Shown = {
	Portal: ToolShows.Portal,
	Scope: Scope.Scope,
	Hole: Hole.Hole,
	Shot: Make.Ribbon?,
	--- How far it is open, 0 to 1, how fast that changes, and whether it closes.
	Open: number,
	Speed: number,
	IsClosing: boolean,
	HasOpened: boolean,
	LookedAt: number,
	--- Seconds since its rim was moved.
	Waited: number,
}
type Gun = { Core: { Held.Piece }, Prongs: { Held.Piece }, Turned: number, Which: number, Holder: Player }

--- The spring that opens one, a little too far at first, and how fast one closes.
local STIFF, DAMPED, CLOSES = 170, 17, 5
--- Studs from the camera in which the other side is looked at, and seconds between looks.
local NEAR, LOOKS = 90, 0.08
--- Studs from the camera beyond which nothing of it moves, and beyond which it moves only so many seconds apart.
local SEEN, FAR, RESTS = 400, 120, 1 / 15
--- Studs behind the camera at which nobody sees any of it.
local BEHIND = 7
--- Seconds after which it is too late for the sound of a shot.
local LATE = 0.6
--- Studs that a shot is long.
local LONG = 9

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	--- Goes on until the last one is closed.
	local remains = Scope.new()
	local root = Make.Base(remains, "KeystonePortals", Workspace)
	local shown: { [number]: Shown } = {}
	local running: RBXScriptConnection? = nil
	local player = Players.LocalPlayer
	local isForEveryone = params.ForEveryone
	local ways: { Pass.Way } = {}
	scope:Add(Sounds.Preload({ "PortalOpens", "PortalPasses" }))

	local guns = Held.new(scope, "KeystonePortalCore", function(tool, holder): Gun
		return {
			Core = Held.Pieces(tool, "KeystonePortalCore"),
			Prongs = Held.Pieces(tool, "KeystoneProng"),
			Turned = 0,
			Which = 0,
			Holder = holder,
		}
	end, function(gun: Gun, delta: number)
		gun.Turned += delta * 1.1
		for _, piece in gun.Prongs do
			-- Around the axis of the barrel, 0.7 studs over the handle.
			local axis = CFrame.new(0, 0.7, 0)
			piece.Weld.C0 = axis * CFrame.Angles(0, 0, gun.Turned) * axis:Inverse() * piece.At
		end
		if gun.Holder == player and gun.Which ~= Next.Which then
			gun.Which = Next.Which
			for _, piece in gun.Core do
				piece.Part.Color = Look.COLORS[gun.Which].Main
			end
		end
	end)

	local function partnerOf(portal: ToolShows.Portal): Shown?
		for _, one in shown do
			local other = one.Portal
			if other.Holder == portal.Holder and other.Which ~= portal.Which and not one.IsClosing then
				return one
			end
		end
		return nil
	end

	--- Those that this player may go through now.
	local function readWays(now: number)
		table.clear(ways)
		if EffectRunner.Has("Game") then
			return
		end
		for id, one in shown do
			local portal = one.Portal
			local other = if one.IsClosing or portal.At > now then nil else partnerOf(portal)
			if other and other.Portal.At <= now and (isForEveryone or portal.Holder == player) then
				table.insert(
					ways,
					{ Id = id, From = portal.Frame, To = other.Portal.Frame, ToId = other.Portal.Id }
				)
			end
		end
	end

	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude

	local function step(delta: number)
		local dt = math.min(delta, 0.1)
		local now, clock = Workspace:GetServerTimeNow(), os.clock()
		local camera = Workspace.CurrentCamera
		local eyes = if camera then camera.CFrame.Position else Vector3.zero
		local facing = if camera then camera.CFrame.LookVector else -Vector3.zAxis
		rays.FilterDescendantsInstances = { root }
		--- Only one looks at the other side in each frame, those that waited longest first.
		local looks: Shown? = nil
		for id, one in shown do
			local portal = one.Portal
			local shot = one.Shot
			if shot then
				local way = portal.Frame.Position - portal.From
				local share = (now - portal.Shot) / math.max(portal.At - portal.Shot, 0.01)
				if share >= 1 then
					shot.Beam.Enabled = false
					one.Shot = nil
				else
					local at = portal.From + way * math.max(share, 0)
					local tail = at - way.Unit * math.min(LONG, way.Magnitude * share)
					shot.Set(tail, way, at, way, 0)
				end
			end
			if one.IsClosing then
				one.Open -= CLOSES * dt
				if one.Open <= 0 then
					one.Scope:Destroy()
					shown[id] = nil
					continue
				end
			elseif now >= portal.At then
				if not one.HasOpened then
					one.HasOpened = true
					if now - portal.At < LATE then
						Sounds.Play("PortalOpens", { Place = portal.Frame.Position })
					else
						one.Open = 1
					end
				end
				one.Speed += ((1 - one.Open) * STIFF - one.Speed * DAMPED) * math.min(dt, 1 / 30)
				one.Open = math.clamp(one.Open + one.Speed * math.min(dt, 1 / 30), 0, 1.15)
			end
			one.Waited += dt
			local distance = (portal.Frame.Position - eyes).Magnitude
			local isStill = one.Open > 0.99 and one.Open < 1.01 and not one.IsClosing
			if
				isStill
				and (
					distance > SEEN
					or (distance > FAR and one.Waited < RESTS)
					or (portal.Frame.Position - eyes):Dot(facing) < -BEHIND
				)
			then
				continue
			end
			local other = partnerOf(portal)
			local leads = other ~= nil and other.Portal.At <= now
			one.Hole.Step(one.Open, leads, math.min(one.Waited, 0.1))
			one.Waited = 0
			if
				leads
				and distance < NEAR
				and clock - one.LookedAt > LOOKS
				-- In front of the camera, and seen from its front.
				and (portal.Frame.Position - eyes):Dot(facing) > -5
				and (eyes - portal.Frame.Position):Dot(portal.Frame.LookVector) > 0
				and (looks == nil or one.LookedAt < looks.LookedAt)
			then
				looks = one
			end
		end
		if looks then
			looks.LookedAt = clock
			local other = partnerOf(looks.Portal)
			if other then
				looks.Hole.Paint(Through.Look(looks.Hole, other.Portal.Frame, eyes, rays))
			end
		end
		readWays(now)
		if not next(shown) and running then
			running:Disconnect()
			running = nil
		end
	end

	local function close(id: number, isAtOnce: boolean)
		local one = shown[id]
		if one and isAtOnce then
			shown[id] = nil
			one.Scope:Destroy()
		elseif one then
			one.IsClosing, one.Open = true, math.min(one.Open, 1)
		end
	end

	local function add(portal: ToolShows.Portal)
		if shown[portal.Id] or not portal.Holder then
			return
		end
		for id, one in shown do
			if one.Portal.Holder == portal.Holder and one.Portal.Which == portal.Which then
				close(id, false)
			end
		end
		local own = remains:Child()
		local colors = Look.COLORS[portal.Which] or Look.COLORS[1]
		local now = Workspace:GetServerTimeNow()
		local isNew = now - portal.Shot < LATE
		shown[portal.Id] = {
			Portal = portal,
			Scope = own,
			Hole = Hole(own, root, portal.Frame, portal.Which, Tiers.pick().Name),
			Shot = if isNew
				then Make.Ribbon(own, root, {
					Color = colors.Main,
					Width = 0.9,
					Brightness = 3,
					Clear = 0,
					IsSoft = true,
				})
				else nil,
			Open = 0,
			Speed = 0,
			IsClosing = false,
			HasOpened = false,
			LookedAt = 0,
			Waited = 0,
		}
		if isNew then
			local gun = guns.Get(portal.Holder)
			if gun then
				for _, piece in gun.Core do
					piece.Part.Color = colors.Main
				end
				gun.Which = portal.Which
			end
			guns.Kick(portal.Holder, 0.4, 6)
		end
		running = running or RunService.PreRender:Connect(step)
	end

	--- Something has gone through from one into another.
	local function ripple(from: number, to: number)
		for index, id in { from, to } do
			local one = shown[id]
			if one then
				one.Hole.Ripple()
				if index == 2 then
					Sounds.Play("PortalPasses", { Place = one.Portal.Frame.Position })
				end
			end
		end
	end

	for _, portal in table.clone(params.Portals) do
		add(portal)
	end
	Pass(scope, function()
		return ways
	end, ripple)

	return function()
		scope:Destroy()
		table.clear(ways)
		if running then
			running:Disconnect()
			running = nil
		end
		for id in shown do
			close(id, true)
		end
		remains:Destroy()
	end, function(news)
		if scope:IsDestroyed() then
			return
		elseif news.Portal then
			add(news.Portal)
		elseif news.Closed then
			close(news.Closed, false)
		elseif news.Passed then
			-- This player's own was shown as it happened.
			if news.Passed.Who ~= player then
				ripple(news.Passed.From, news.Passed.To)
			end
		elseif news.ForEveryone ~= nil then
			isForEveryone = news.ForEveryone
		end
	end
end
