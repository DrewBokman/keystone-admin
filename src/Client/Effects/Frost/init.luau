--!strict
--[[
	What everyone sees of freeze rays: the beam, the block of ice around whoever it hits, and the tanks of the rays, which
	are empty after a shot and fill up again. The server says who hits whom and until when, see Server/Services/FreezeRay.

		Rays, Ices  { ToolShows.Ray }, { ToolShows.Ice }, those that go on when this starts. Later ones are sent one by one

	A beam that would be the fourth flash in a second comes softly and without its light, and with reduced motion all do.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Flashes = require(script.Parent.Lightning.Flashes)
local Held = require(script.Parent.Wield.Held)
local Ice = require(script.Ice)
local Look = require(script.Parent.Wield.Look)
local Make = require(script.Parent.Wield.Make)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shards = require(script.Parent.Wield.Shards)
local Shake = require(Client.Shake)
local Sounds = require(Client.Sounds)
local Tiers = require(script.Parent.Lightning.Tiers)
local ToolShows = require(Client.Parent.Shared.ToolShows)

type Ray = {
	Ray: ToolShows.Ray,
	Scope: Scope.Scope,
	Base: Part,
	Ribbons: { Make.Ribbon },
	--- How much shines through each of them at most.
	Clear: { number },
	Light: PointLight?,
	From: Vector3,
	HasHit: boolean,
	IsCalm: boolean,
}
type Frozen = { Ice: ToolShows.Ice, Scope: Scope.Scope, Block: Ice.Ice?, HasCracked: boolean }
--- A ray in somebody's hand.
type Gun = { Tank: Held.Piece?, Core: Held.Piece?, From: number, Ready: number }

local GLOW, PALE = Look.COLD, Look.COLD_PALE
local EMPTY = Look.COLD_EMPTY
--- Brightness of the lamp where it hits, and its range.
local LAMP, RANGE = 2.4, 14
--- Seconds after which a ray isn't drawn any more that this device heard of too late.
local LATE = 0.6
--- Pieces that ice breaks into, and flakes where a ray hits.
local PIECES: { [string]: number } = { low = 8, medium = 14, high = 22 }
local FLAKES: { [string]: number } = { low = 8, medium = 16, high = 26 }
--- Seconds that the smoke of it can still be there.
local LASTING = 3

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	--- Goes on for a moment after the end.
	local remains = Scope.new()
	local others = Make.Base(remains, "KeystoneFrost", Workspace)
	local shatter = Shards(remains, others)
	local rays: { [number]: Ray } = {}
	local frozen: { [number]: Frozen } = {}
	local running: RBXScriptConnection? = nil

	local tools = Held.new(scope, "KeystoneTank", function(tool): Gun
		return {
			Tank = Held.Pieces(tool, "KeystoneTank")[1],
			Core = Held.Pieces(tool, "KeystoneCore")[1],
			From = 0,
			Ready = 0,
		}
	end, function(tool: Gun, _)
		local now = Workspace:GetServerTimeNow()
		local share = if now >= tool.Ready
			then 1
			else math.clamp((now - tool.From) / math.max(tool.Ready - tool.From, 0.01), 0, 1)
		local tank, core = tool.Tank, tool.Core
		if tank then
			-- It fills up from the back. A cylinder is as long as X.
			local length = tank.Size.X * math.max(share, 0.04)
			tank.Part.Size = Vector3.new(length, tank.Size.Y, tank.Size.Z)
			tank.Weld.C0 = tank.At * CFrame.new(-(tank.Size.X - length) / 2, 0, 0)
		end
		if core then
			core.Part.Color = EMPTY:Lerp(GLOW, share * share)
		end
	end)

	--- Sends off flakes and mist at a place, on something of their own.
	local function spray(frame: CFrame, box: Vector3, flakes: number, puffs: number)
		local own = remains:Child()
		own:Delay(LASTING, function()
			own:Destroy()
		end)
		local base = Make.Base(own, "Spray", others)
		base.Size, base.CFrame = box, frame
		local small: ParticleEmitter = New(own, "ParticleEmitter", { Parent = base }, nil, Look.FLAKE)
		local soft: ParticleEmitter = New(own, "ParticleEmitter", { Parent = base }, nil, Look.COLD_AIR)
		small:Emit(flakes)
		soft:Emit(puffs)
	end

	--- The character that a ray hits or that ice is around: somebody's, or a copy of it.
	local function characterOf(one: any): Model?
		local mark: number? = one.Mark
		return one.Copy or if one.Who then one.Who.Character elseif mark then Held.FindMarked(mark) else nil
	end

	--- Where a ray ends now. Whoever it hits may be on their way.
	local function getEnd(ray: ToolShows.Ray): Vector3
		local character = characterOf(ray)
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else ray.Place
	end

	local function stepRay(id: number, one: Ray, now: number)
		local t = now - one.Ray.At
		if t >= ToolShows.RAY_LASTS then
			one.Scope:Destroy()
			rays[id] = nil
			return
		end
		local tool = tools.Get(one.Ray.Holder)
		local from = Held.Muzzle(one.Ray.Holder, if tool and tool.Core then tool.Core.Part else nil)
			or one.From
		local to = getEnd(one.Ray)
		local way = to - from
		if way.Magnitude < 0.1 then
			return
		end
		local reached = from + way * math.clamp(t / ToolShows.RAY_HITS, 0.05, 1)
		one.Base.Position = (from + to) / 2
		local fades = math.clamp((t - ToolShows.RAY_HITS) / (ToolShows.RAY_LASTS - ToolShows.RAY_HITS), 0, 1)
		local seen = (1 - fades) ^ 1.5
		if one.IsCalm then
			seen *= 0.5 * math.clamp(t / 0.25, 0, 1)
		end
		for index, ribbon in one.Ribbons do
			-- The last two wind around the others.
			local turn = t * 26 + index * math.pi
			local aside = Make.Along(Vector3.zero, way)
			local out = if index > 2
				then aside.UpVector * math.sin(turn) + aside.LookVector * math.cos(turn)
				else Vector3.zero
			ribbon.Set(
				from,
				way.Unit + out,
				reached,
				way.Unit + out,
				if index > 2 then way.Magnitude * 0.3 else 0
			)
			ribbon.Beam.Transparency = NumberSequence.new(1 - (1 - one.Clear[index]) * seen)
		end
		if one.Light then
			one.Light.Brightness = LAMP * seen * math.clamp(t / ToolShows.RAY_HITS, 0, 1)
			local lamp = one.Light.Parent :: Attachment
			lamp.WorldPosition = reached - way.Unit
		end
		if not one.HasHit and t >= ToolShows.RAY_HITS then
			one.HasHit = true
			local normal = one.Ray.Normal
			if normal or one.Ray.Who or one.Ray.Copy or one.Ray.IsBody then
				local count = FLAKES[Tiers.pick().Name]
				spray(Make.Upon(to, normal or -way.Unit), Vector3.one, count, math.ceil(count / 4))
			end
		end
	end

	--- What is around somebody: how large they are, and how far their root is over the ground that they stand on.
	local function measure(character: Model, root: BasePart): (Vector3, number)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local scale = character:GetScale()
		local leg = character:FindFirstChild("Left Leg")
		local foot = root.Size.Y / 2 + if humanoid then humanoid.HipHeight else 2
		if leg and leg:IsA("BasePart") then
			-- R6 characters stand on their legs, on top of the hip height.
			foot += leg.Size.Y
		end
		return Vector3.new(3.7 * scale, foot + 2.1 * scale, 1.9 * scale), foot
	end

	local function stepIce(one: Frozen, now: number)
		local character = characterOf(one.Ice)
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not character or not root or not root:IsA("BasePart") then
			return
		end
		local block = one.Block
		if not block then
			local size, foot = measure(character, root)
			block = Ice(one.Scope, others, size, foot, one.Ice.Seed, Tiers.pick().Name)
			one.Block = block
		end
		local left = one.Ice.Until - now;
		(block :: Ice.Ice).Update(now - one.Ice.At, left, root.CFrame)
		if not one.HasCracked and left < ToolShows.ICE_CRACKS then
			one.HasCracked = true
			Sounds.Play("IceCracks", { Place = root.Position, Volume = 0.6 })
		end
	end

	local function step()
		local now = Workspace:GetServerTimeNow()
		for id, one in rays do
			stepRay(id, one, now)
		end
		for _, one in frozen do
			stepIce(one, now)
		end
		if not next(rays) and not next(frozen) and running then
			running:Disconnect()
			running = nil
		end
	end
	local function run()
		if not running then
			running = RunService.PreRender:Connect(step)
		end
	end

	local function addRay(ray: ToolShows.Ray)
		local tool = tools.Get(ray.Holder)
		if tool then
			tool.From, tool.Ready = ray.At, ray.Ready
		end
		local from = Held.Muzzle(ray.Holder, if tool and tool.Core then tool.Core.Part else nil)
		if rays[ray.Id] or Workspace:GetServerTimeNow() - ray.At > LATE or not from then
			return
		end
		local own = remains:Child()
		local base = Make.Base(own, "Ray", others)
		local now = Workspace:GetServerTimeNow()
		local isCalm = Flashes.IsCalm(1) or not Flashes.Claim(now)
		if not isCalm then
			-- The storm leaves out what would flash in the second after it.
			Flashes.Reserve(now, now)
		end
		local looks: { Make.RibbonLook } = {
			{ Color = GLOW, Width = 1.7, Brightness = 1.4, Clear = 0.35, IsSoft = true },
			{ Color = PALE, Width = 0.28, Brightness = 2.4, Clear = 0 },
		}
		if Tiers.pick().Name ~= "low" then
			for _ = 1, 2 do
				table.insert(
					looks,
					{ Color = PALE, Width = 0.09, Brightness = 1.8, Clear = 0.2, Segments = 16 }
				)
			end
		end
		local ribbons: { Make.Ribbon }, clear: { number } = {}, {}
		for index, look in looks do
			ribbons[index] = Make.Ribbon(own, base, look)
			clear[index] = look.Clear
			ribbons[index].Beam.Transparency = NumberSequence.new(1)
		end
		rays[ray.Id] = {
			Ray = ray,
			Scope = own,
			Base = base,
			Ribbons = ribbons,
			Clear = clear,
			Light = if isCalm
				then nil
				else New(own, "PointLight", {
					Color = GLOW,
					Range = RANGE,
					Brightness = 0,
					Parent = New(own, "Attachment", { Parent = base }),
				}),
			From = from,
			HasHit = false,
			IsCalm = isCalm,
		}
		Sounds.Play("FreezeShot", { Place = from })
		tools.Kick(ray.Holder, 0.32, 6)
		if ray.Holder == Players.LocalPlayer then
			Shake.Hit("FreezeShot")
		end
		run()
	end

	local function addIce(ice: ToolShows.Ice)
		if frozen[ice.Id] or not (ice.Who or ice.Copy or ice.Mark) then
			return
		end
		frozen[ice.Id] = { Ice = ice, Scope = remains:Child(), HasCracked = false }
		if Workspace:GetServerTimeNow() - ice.At < LATE then
			local character = characterOf(ice)
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				Sounds.Play("IceGrows", { Place = root.Position })
			end
		end
		run()
	end

	--- Lets ice break: all of it at once.
	local function finish(id: number)
		local one = frozen[id]
		if not one then
			return
		end
		frozen[id] = nil
		if one.Block then
			local middle, size = one.Block.Measure()
			local tier = Tiers.pick().Name
			shatter({
				Count = PIECES[tier],
				From = middle,
				Box = size,
				Speed = 15,
				Size = NumberRange.new(0.5, 1.5),
				Color = Look.ICE_PIECES,
				Material = Enum.Material.Ice,
				Clear = 0.25,
				Seconds = 1.4,
				Seed = one.Ice.Seed,
			})
			spray(middle, size, FLAKES[tier], 7)
			Sounds.Play("IceBreaks", { Place = middle.Position })
			Shake.Hit("IceBreaks", { Place = middle.Position })
		end
		one.Scope:Destroy()
	end

	scope:Add(Sounds.Preload({ "FreezeShot", "IceGrows", "IceCracks", "IceBreaks" }))
	for _, ice in table.clone(params.Ices) do
		addIce(ice)
	end
	for _, ray in table.clone(params.Rays) do
		addRay(ray)
	end

	return function()
		scope:Destroy()
		for id in frozen do
			finish(id)
		end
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
		elseif news.Ray then
			addRay(news.Ray)
		elseif news.Ice then
			addIce(news.Ice)
		elseif news.Over then
			finish(news.Over)
		end
	end
end
