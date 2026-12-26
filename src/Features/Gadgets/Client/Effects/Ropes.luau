--!strict
--[[
	What everyone sees and hears of grapple hooks: the hook on its way, the rope behind it that sags and tightens, how it holds or pulls
	something over, and how it comes back. The arm of whoever hangs on one points along the rope. The server says where each hook ends,
	see Server/Grapple.

		Hooks       { ToolShows.Hook }, those that are out when this starts. Later ones are sent one by one

	A rope is an arc through both ends, whose middle hangs as far down as its length asks for. It is made of a few beams.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Held = require("@Client/Effects/Wield/Held")
local Hook = require("@Features/Gadgets/Client/Effects/Ride/Hook")
local Joints = require("@Client/Effects/Disaster/Joints")
local Make = require("@Client/Effects/Wield/Make")
local Own = require("@Features/Gadgets/Client/Effects/Ride/Own")
local Rope = require("@Features/Gadgets/Client/Effects/Ride/Rope")
local Scope = require("@Client/Core/Scope")
local Sounds = require("@Client/Sounds")
local Swinging = require("@Features/Gadgets/Shared/Grapple")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

--- A grapple hook in somebody's hand.
type Tool = { Hook: { Held.Piece }, Drum: { Held.Piece }, Turned: number, Speed: number, IsOut: boolean }
type Shown = {
	Hook: ToolShows.Hook,
	Scope: Scope.Scope,
	Body: Hook.Hook,
	Rope: Rope.Rope,
	--- When it began to come back, and from where.
	Back: number?,
	From: Vector3,
	HasHit: boolean,
	--- What the rope does at the moment: how long it is, and how it trembles after it tightened.
	Length: number,
	Tight: number,
	Twang: number,
	Phase: number,
	Arm: { [string]: Joints.Joint },
	LookedAt: number,
	--- Where it is on what it pulls over.
	On: Vector3?,
}

local ARM = { Arm = { "RightShoulder", "Right Shoulder" } }
--- Seconds in which it comes back, and seconds that something is held that it pulled over.
local BACK, PULLS = ToolShows.HOOK_BACK, 1.1
--- Seconds after which it is too late to show that one was shot.
local LATE = 0.6
--- How much longer than its way a rope is while it flies, and while whoever holds it stands.
local LOOSE, STANDS = 1.02, 1.05

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local root = Make.Base(scope, "KeystoneRopes", Workspace)
	local shown: { [number]: Shown } = {}
	local running: { RBXScriptConnection } = {}
	local player = Players.LocalPlayer
	scope:Add(Sounds.Preload({ "HookShot", "HookHits" }))

	local tools = Held.new(scope, "KeystoneHook", function(tool): Tool
		return {
			Hook = Held.Pieces(tool, "KeystoneHook"),
			Drum = Held.Pieces(tool, "KeystoneDrum"),
			Turned = 0,
			Speed = 0,
			IsOut = false,
		}
	end, function(tool: Tool, delta: number)
		tool.Turned += tool.Speed * delta
		tool.Speed *= math.exp(-5 * delta)
		for _, piece in tool.Hook do
			piece.Part.LocalTransparencyModifier = if tool.IsOut then 1 else 0
		end
		if math.abs(tool.Speed) > 0.05 then
			local first = tool.Drum[1]
			for _, piece in tool.Drum do
				-- All of it turns around the middle of the drum.
				local axis = CFrame.new(first.At.Position)
				piece.Weld.C0 = axis * CFrame.Angles(tool.Turned, 0, 0) * axis:Inverse() * piece.At
			end
		end
	end)

	local function finish(id: number)
		local one = shown[id]
		if one then
			shown[id] = nil
			Joints.LetGo(one.Arm)
			local tool = tools.Get(one.Hook.Holder)
			if tool then
				tool.IsOut = false
			end
			one.Scope:Destroy()
		end
	end

	--- Where the rope leaves the tool.
	local function startOf(one: Shown, tool: Tool?): Vector3
		local first = tool and tool.Hook[1]
		return Held.Muzzle(one.Hook.Holder, if first then first.Part else nil) or one.Hook.From
	end

	--- Points the arm along the rope, for somebody who hangs on it.
	local function point(one: Shown)
		local character = one.Hook.Holder and one.Hook.Holder.Character
		if not character or one.Tight < 0.05 or one.Back then
			Joints.LetGo(one.Arm)
			return
		end
		local now = os.clock()
		if now - one.LookedAt > 0.5 then
			one.LookedAt = now
			one.Arm = Joints.Find(character, ARM, one.Arm)
		end
		local joint = one.Arm.Arm
		local part = joint and joint.Instance.Parent
		if not joint or not part or not part:IsA("BasePart") then
			return
		end
		local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
		if not torso or not torso:IsA("BasePart") then
			return
		end
		local way = torso.CFrame:PointToObjectSpace(one.Hook.Place)
			- Vector3.new(torso.Size.X / 2, torso.Size.Y / 2, 0)
		if way.Magnitude > 1 then
			local down = -Vector3.yAxis
			local axis = down:Cross(way.Unit)
			local angle = math.acos(math.clamp(down:Dot(way.Unit), -1, 1))
			if axis.Magnitude > 1e-3 then
				Joints.Write(joint, CFrame.fromAxisAngle(axis.Unit, angle), false)
			end
		end
	end

	--- How long and how tight the rope of somebody is who hangs on it.
	local function readRope(one: Shown, distance: number, dt: number)
		local hook = one.Hook
		local before = one.Tight
		if hook.Holder == player and Own.Rope then
			one.Length, one.Tight = Own.Rope.Length, Own.Rope.Tight
		else
			-- Whoever hangs is moved by it, and whoever walks isn't.
			local character = hook.Holder and hook.Holder.Character
			local body = character and character:FindFirstChild("HumanoidRootPart")
			local fast = body
				and body:IsA("BasePart")
				and (
					math.abs(body.AssemblyLinearVelocity.Y) > 3
					or body.AssemblyLinearVelocity.Magnitude > 26
				)
			one.Tight = math.clamp(one.Tight + (if fast then 6 else -2) * dt, 0, 1)
			local goal = distance * (1 + (STANDS - 1) * (1 - one.Tight))
			one.Length += (goal - one.Length) * math.min(10 * dt, 1)
		end
		if one.Tight > 0.5 and before <= 0.5 then
			one.Twang = 1
		end
	end

	local function step(delta: number)
		local dt = math.min(delta, 0.1)
		local now = Workspace:GetServerTimeNow()
		for id, one in shown do
			local hook = one.Hook
			local tool = tools.Get(hook.Holder)
			local from = startOf(one, tool)
			local place = hook.Place
			local thing = hook.Thing
			if thing and one.On and thing:IsDescendantOf(Workspace) then
				place = thing.CFrame * one.On
			end
			local back = one.Back
			if not back and now >= hook.Lands then
				if not one.HasHit then
					one.HasHit = true
					if hook.Kind ~= "misses" and now - hook.Lands < LATE then
						one.Body.Hit(hook.Normal)
						Sounds.Play("HookHits", { Place = hook.Place })
					end
				end
				local stays = if hook.Kind == "holds"
					then math.huge
					elseif hook.Kind == "pulls" then PULLS
					else 0
				if now > hook.Lands + stays then
					one.Back, one.From = now, place
					back = now
				end
			end
			local tip = place
			if back then
				local share = (now - back) / BACK
				if share >= 1 then
					finish(id)
					continue
				end
				tip = one.From:Lerp(from, share * share)
				one.Length = (tip - from).Magnitude * (1 + 0.12 * (1 - share))
				one.Tight = 0
				if tool then
					tool.Speed = -30
				end
			elseif now < hook.Lands then
				local share = math.clamp((now - hook.At) / math.max(hook.Lands - hook.At, 0.01), 0, 1)
				tip = from:Lerp(place, share)
				one.Length = (tip - from).Magnitude * LOOSE
				if tool then
					tool.Speed = 45
				end
			else
				local before = one.Length
				readRope(one, (tip - from).Magnitude, dt)
				if tool and math.abs(one.Length - before) > 0.02 then
					tool.Speed = math.clamp((one.Length - before) / dt * 1.5, -60, 60)
				end
			end
			if tool then
				tool.IsOut = true
			end
			one.Phase += dt
			one.Twang *= math.exp(-3.5 * dt)
			local way = tip - from
			local isOut = way.Magnitude > 0.5
			one.Body.Set(
				tip,
				if isOut then way.Unit else Vector3.zAxis,
				if now < hook.Lands or back then nil else hook.Normal
			)
			one.Rope.Set(
				from,
				tip,
				Swinging.Sag(way.Magnitude, one.Length) * (1 - one.Tight),
				one.Twang * math.sin(one.Phase * 38) * 0.35
			)
		end
		if not next(shown) then
			for _, connection in running do
				connection:Disconnect()
			end
			table.clear(running)
		end
	end

	local function add(hook: ToolShows.Hook)
		if not hook.Holder or shown[hook.Id] then
			return
		end
		-- One at a time for each of them.
		for id, one in shown do
			if one.Hook.Holder == hook.Holder then
				finish(id)
			end
		end
		local own = scope:Child()
		local thing = hook.Thing
		shown[hook.Id] = {
			Hook = hook,
			Scope = own,
			Body = Hook(own, root),
			Rope = Rope(own, root),
			Back = nil,
			From = hook.Place,
			HasHit = false,
			Length = 0,
			Tight = 0,
			Twang = 0,
			Phase = 0,
			Arm = {},
			LookedAt = 0,
			On = if thing then thing.CFrame:PointToObjectSpace(hook.Place) else nil,
		}
		if Workspace:GetServerTimeNow() - hook.At < LATE then
			Sounds.Play("HookShot", { Place = hook.From })
			tools.Kick(hook.Holder, 0.35, 5)
		end
		if #running == 0 then
			table.insert(running, RunService.PreRender:Connect(step))
			table.insert(
				running,
				RunService.PreSimulation:Connect(function()
					for _, one in shown do
						point(one)
					end
				end)
			)
		end
	end
	for _, hook in table.clone(params.Hooks) do
		add(hook)
	end

	return function()
		for id in shown do
			finish(id)
		end
		for _, connection in running do
			connection:Disconnect()
		end
		table.clear(running)
		scope:Destroy()
	end, function(news)
		if scope:IsDestroyed() then
			return
		elseif news.Hook then
			add(news.Hook)
		else
			local one = shown[news.Over]
			if one and not one.Back then
				one.Back, one.From = Workspace:GetServerTimeNow(), one.Hook.Place
			end
		end
	end
end
