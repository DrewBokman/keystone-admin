--!nocheck
-- DataModel, RunService, TweenService, Debris, CollectionService and small services without much behaviour.
local Api = require("../Api")
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Easing = require("../Easing")
local Instances = require("../Instances")
local Signal = require("../Signal")
local World = require("../World")

local Enum = Datatypes.Enum
local throw = Context.throw

------------------------------------------------------------------------------------------- DataModel

local function guid(world)
	world.guids = (world.guids or 0) + 1
	return string.format(
		"%08x-%04x-4%03x-a%03x-%012x",
		world.guidSeed % 0x100000000,
		world.guids % 0x10000,
		world.guids // 0x10000 % 0x1000,
		world.guidSeed // 7 % 0x1000,
		world.guids * 2654435761 % 0x1000000000000
	)
end
World.guid = guid

local function getService(_, world, name)
	local service = world:service(name)
	if not service then
		throw(`'{name}' is not a valid Service name`)
	end
	return service
end
-- One switch with two names.
Instances.define("getters", "BaseScript", {
	Disabled = function(record)
		return not Instances.read(record, "Enabled")
	end,
})
Instances.define("setters", "BaseScript", {
	Disabled = function(record, value)
		Instances.store(record, "Enabled", not value)
	end,
})

Instances.define("methods", "ServiceProvider", {
	GetService = getService,
	FindService = getService,
	service = getService,
	getService = getService,
})
Instances.define("methods", "DataModel", {
	IsLoaded = function()
		return true
	end,
	BindToClose = function(_, world, handler)
		if not Instances.isServerView(Context.side) then
			throw("BindToClose can only be called on the server")
		end
		table.insert(world.closeCallbacks, { handler = handler, side = Context.side })
	end,
})
Instances.define("getters", "DataModel", {
	Workspace = function(_, world)
		return world:service("Workspace")
	end,
	workspace = function(_, world)
		return world:service("Workspace")
	end,
})

------------------------------------------------------------------------------------------ RunService

Instances.define("methods", "RunService", {
	IsServer = function()
		return Instances.isServerView(Context.side)
	end,
	IsClient = function()
		return not Instances.isServerView(Context.side)
	end,
	IsStudio = function(_, world)
		return world.options.isStudio == true
	end,
	IsRunning = function()
		return true
	end,
	IsRunMode = function()
		return false
	end,
	IsEdit = function()
		return false
	end,
	BindToRenderStep = function(_, world, name, priority, callback)
		local side = Context.side
		if side.kind ~= "client" then
			throw("RunService:BindToRenderStep can only be called from the client")
		end
		side.renderBindings = side.renderBindings or {}
		table.insert(side.renderBindings, { name = name, priority = priority, callback = callback })
		table.sort(side.renderBindings, function(a, b)
			return a.priority < b.priority
		end)
	end,
	UnbindFromRenderStep = function(_, _, name)
		local side = Context.side
		for index = #(side.renderBindings or {}), 1, -1 do
			if side.renderBindings[index].name == name then
				table.remove(side.renderBindings, index)
				return
			end
		end
		throw(
			`RunService:UnbindFromRenderStep removed different functions with same reference name {name} 0 times.`
		)
	end,
})

-- Simulation functions run at a fixed rate, for clients before the server: clients predict, and whatever the
-- server writes afterwards replaces it, which is what a rollback comes down to.
local function simulationSignal(world)
	world.simulation = world.simulation or Signal.new(world, "RunService:BindToSimulation")
	return world.simulation
end
local function runSimulation(world, dt)
	local signal = world.simulation
	if not signal or #signal.connections == 0 then
		return
	end
	-- What PreSimulation changed comes first.
	world.scheduler:flush()
	world.simulationTime = (world.simulationTime or 0) + dt
	while world.simulationTime >= 1 / 60 - 1e-6 do
		world.simulationTime = math.max(world.simulationTime - 1 / 60, 0)
		for _, onServer in { false, true } do
			for _, state in signal.connections do
				if Instances.isServerView(state.side) == onServer and state.connected then
					Context.simulating = true
					world.scheduler:spawn(state.side, state.handler, 1 / 60)
					Context.simulating = false
				end
			end
		end
	end
end

Instances.define("methods", "RunService", {
	BindToSimulation = function(_, world, handler, frequency)
		if not world:isServerAuthority() then
			throw(
				"RunService:BindToSimulation is only available when Workspace.UseFixedSimulation is enabled"
			)
		elseif frequency ~= nil and frequency ~= Enum.StepFrequency.Hz60 then
			Instances.unsupported(world, `RunService:BindToSimulation at {frequency.Name}`)
		end
		return simulationSignal(world).proxy:Connect(handler)
	end,
})

--- Whether the server simulates everything and clients only predict: options.authorityMode is "Server".
function World:isServerAuthority(): boolean
	local workspace = self.services.Workspace
	return workspace ~= nil and workspace.props.AuthorityMode == Enum.AuthorityMode.Server
end

Instances.define("getters", "RunService", {
	RenderStepped = function()
		if Context.side.kind == "server" then
			throw("RenderStepped event can only be used from local scripts")
		end
	end,
})
Instances.fires([[
	RunService.Heartbeat RunService.PostSimulation RunService.Stepped RunService.PreSimulation
	RunService.RenderStepped RunService.PreRender RunService.PreAnimation
]])

local function clientsOnly(side)
	return side.kind == "client"
end

---------------------------------------------------------------------------------------- TweenService

local TWEENABLE = {
	number = function(a, b, alpha)
		return a + (b - a) * alpha
	end,
	boolean = function(a, b, alpha)
		return if alpha >= 1 then b else a
	end,
	Rect = function(a, b, alpha)
		return Datatypes.Rect.new(a.Min:Lerp(b.Min, alpha), a.Max:Lerp(b.Max, alpha))
	end,
	UDim = function(a, b, alpha)
		return Datatypes.UDim.new(
			a.Scale + (b.Scale - a.Scale) * alpha,
			a.Offset + (b.Offset - a.Offset) * alpha
		)
	end,
}
for _, kind in { "Vector3", "Vector2", "UDim2", "Color3", "CFrame" } do
	TWEENABLE[kind] = function(a, b, alpha)
		return a:Lerp(b, alpha)
	end
end

local function finish(tween, state)
	tween.playing = false
	local world = tween.record.world
	local position = table.find(world.tweens, tween)
	if position then
		table.remove(world.tweens, position)
	end
	Instances.set(tween.record, "PlaybackState", state)
	Instances.fire(tween.record, "Completed", nil, state)
end

Instances.define("methods", "TweenService", {
	Create = function(_, world, instance, info, goals)
		local target = Instances.record(instance)
		if not target then
			throw("Argument 1 missing or nil")
		end
		local checked = {}
		for name, goal in goals do
			local member = target.class.members[name]
			if not member or member.kind ~= "property" or member.read ~= "-" then
				throw(
					`TweenService:Create no property named '{name}' for object '{Instances.read(
						target,
						"Name"
					)}'`
				)
			end
			local current = instance[name]
			local ok, converted = Instances.convert(member.category, member.type, goal)
			if not TWEENABLE[Datatypes.typeof(current)] then
				throw(
					`TweenService:Create property named '{name}' on object '{instance}' is not a data type that can be tweened`
				)
			elseif not ok or member.readOnly then
				throw(
					`TweenService:Create property named '{name}' cannot be tweened due to type mismatch (property is a `
						.. `'{Datatypes.typeof(current)}', but given type is '{Datatypes.typeof(goal)}')`
				)
			end
			checked[name] = converted
		end
		local owner = if Context.side.kind == "client" then Context.side else nil
		local record = Instances.create(world, "Tween", owner)
		record.props.Instance = instance
		record.props.TweenInfo = info
		record.props.PlaybackState = Enum.PlaybackState.Begin
		record.tween = {
			record = record,
			target = target,
			info = info,
			goals = checked,
			side = Context.side,
			elapsed = 0,
			playing = false,
		}
		return record.proxy
	end,
	GetValue = function(_, _, alpha, style, direction)
		return Easing.value(math.clamp(alpha, 0, 1), style, direction)
	end,
	SmoothDamp = function(_, _, current, target, velocity, smoothTime, maxSpeed, dt)
		return Easing.smoothDamp(current, target, velocity, smoothTime, maxSpeed, dt or 1 / 60)
	end,
})
Instances.define("methods", "TweenBase", {
	Play = function(record, world)
		local tween = record.tween
		if tween.playing then
			return
		end
		if record.props.PlaybackState ~= Enum.PlaybackState.Paused then
			tween.elapsed = 0
			tween.starts = nil
		end
		tween.playing = true
		-- A new tween takes over the properties it shares with older ones.
		for _, other in table.clone(world.tweens) do
			if other.target == tween.target and other.side == tween.side then
				local left = false
				for name in other.goals do
					if tween.goals[name] ~= nil then
						other.stolen = other.stolen or {}
						other.stolen[name] = true
					end
					left = left or not (other.stolen and other.stolen[name])
				end
				if not left then
					finish(other, Enum.PlaybackState.Cancelled)
				end
			end
		end
		tween.stolen = nil
		table.insert(world.tweens, tween)
		local delayed = tween.info.DelayTime > 0
		Instances.set(
			record,
			"PlaybackState",
			if delayed then Enum.PlaybackState.Delayed else Enum.PlaybackState.Playing
		)
	end,
	Pause = function(record, world)
		local tween = record.tween
		if tween.playing then
			tween.playing = false
			table.remove(world.tweens, table.find(world.tweens, tween))
			Instances.set(record, "PlaybackState", Enum.PlaybackState.Paused)
		end
	end,
	Cancel = function(record)
		local tween = record.tween
		if tween.playing or record.props.PlaybackState == Enum.PlaybackState.Paused then
			finish(tween, Enum.PlaybackState.Cancelled)
		end
	end,
})
Instances.fires("TweenBase.Completed")

local function advance(tween, dt)
	tween.elapsed += dt
	local info = tween.info
	local time = tween.elapsed - info.DelayTime
	if time < 0 then
		return
	end
	if not tween.starts then
		tween.starts = {}
		for name in tween.goals do
			tween.starts[name] = tween.target.proxy[name]
		end
		Instances.set(tween.record, "PlaybackState", Enum.PlaybackState.Playing)
	end
	local duration = math.max(info.Time, 1e-6)
	local cycle = if info.Reverses then duration * 2 else duration
	-- Every repetition waits for the delay again.
	local period = cycle + info.DelayTime
	local round = time // period
	local done = info.RepeatCount >= 0 and time >= period * info.RepeatCount + cycle - 1e-9
	local within = if done then cycle else math.min(time - round * period, cycle)
	local alpha = if within > duration then 2 - within / duration else within / duration
	if done then
		alpha = if info.Reverses then 0 else 1
	end
	local eased = if alpha >= 1
		then 1
		elseif alpha <= 0 then 0
		else Easing.value(alpha, info.EasingStyle, info.EasingDirection)
	for name, goal in tween.goals do
		if not (tween.stolen and tween.stolen[name]) then
			local start = tween.starts[name]
			tween.target.proxy[name] = if eased == 1
				then goal
				elseif eased == 0 then start
				else TWEENABLE[Datatypes.typeof(start)](start, goal, eased)
		end
	end
	if done then
		finish(tween, Enum.PlaybackState.Completed)
	end
end

local function updateTweens(world, dt, clients)
	for _, tween in table.clone(world.tweens) do
		if tween.playing and (tween.side.kind == "client") == clients then
			if tween.side.dead then
				table.remove(world.tweens, table.find(world.tweens, tween))
			else
				Context.with(tween.side, advance, tween, dt)
			end
		end
	end
end

--------------------------------------------------------------------------- Debris, CollectionService

local function addItem(_, world, item, lifetime)
	local side = Context.side
	local record = Instances.record(item)
	if not record then
		throw("Argument 1 missing or nil")
	end
	world.scheduler:delay(side, lifetime or 10, function()
		if not record.class.service then
			item:Destroy()
		end
	end)
end
Instances.define("methods", "Debris", { AddItem = addItem, addItem = addItem })

local function tagSignal(kind)
	return function(record, world, tag)
		record.tagSignals = record.tagSignals or { added = {}, removed = {} }
		local group = record.tagSignals[kind]
		group[tag] = group[tag] or Signal.new(world, `CollectionService {tag} {kind}`)
		return group[tag].proxy
	end
end
--- Raises a tag signal for every side, or only for the one that changed the tag for itself.
local function fireTag(world, record, tag, kind, only)
	local service = world:serviceRecord("CollectionService")
	local signal = service.tagSignals and service.tagSignals[kind][tag]
	if signal then
		Signal.fire(signal, function(side)
			if only then
				return side == only
			end
			local own = record.sideTags and record.sideTags[side]
			return (kind == "removed" or Instances.visible(record, side)) and (not own or own[tag] ~= false)
		end, record.proxy)
	end
end
Instances.define("methods", "CollectionService", {
	GetTagged = function(_, world, tag)
		local result = {}
		Instances.descend(world.gameRecord, function(record)
			if Instances.hasTag(record, tag, Context.side) and Instances.visible(record, Context.side) then
				table.insert(result, record.proxy)
			end
		end)
		return result
	end,
	GetAllTags = function(_, world)
		local found, result = {}, {}
		Instances.descend(world.gameRecord, function(record)
			for _, tag in record.tags or {} do
				if not found[tag] then
					found[tag] = true
					table.insert(result, tag)
				end
			end
		end)
		return result
	end,
	AddTag = function(_, _, instance, tag)
		instance:AddTag(tag)
	end,
	RemoveTag = function(_, _, instance, tag)
		instance:RemoveTag(tag)
	end,
	HasTag = function(_, _, instance, tag)
		return instance:HasTag(tag)
	end,
	GetTags = function(_, _, instance)
		return instance:GetTags()
	end,
	GetInstanceAddedSignal = tagSignal("added"),
	GetInstanceRemovedSignal = tagSignal("removed"),
})

local function inGame(record)
	return record
		and (record.class.name == "DataModel" or Instances.isDescendantOf(record, record.world.gameRecord))
end

----------------------------------------------------------------------------------------------- Stats

Instances.define("methods", "Stats", {
	GetTotalMemoryUsageMb = function()
		return 512
	end,
	GetMemoryUsageMbForTag = function()
		return 16
	end,
})
Instances.define("getters", "Stats", {
	HeartbeatTimeMs = function()
		return 1000 / 60
	end,
	FrameTime = function()
		return 1 / 60
	end,
	PhysicsStepTimeMs = function()
		return 1
	end,
	InstanceCount = function(_, world)
		return world.instanceCount
	end,
})

------------------------------------------------------------------------------------------ extension

local function bootServices(world)
	-- These exist from the start, so that scripts can find them as children of game.
	for _, name in
		{
			"Workspace",
			"Players",
			"Lighting",
			"ReplicatedFirst",
			"ReplicatedStorage",
			"ServerScriptService",
			"ServerStorage",
			"StarterGui",
			"StarterPack",
			"StarterPlayer",
			"SoundService",
			"Teams",
			"TextChatService",
			"RunService",
		}
	do
		world:service(name)
	end
	for _, name in { "StarterPlayerScripts", "StarterCharacterScripts" } do
		Instances.build(world, name, {}, world:serviceRecord("StarterPlayer")).parentLocked = true
	end
	world:serviceRecord("ServerScriptService").serverOnly = true
	world:serviceRecord("ServerStorage").serverOnly = true
end

World.extend({
	setup = function(world)
		local options = world.options
		world.tweens = {}
		world.closeCallbacks = {}
		world.guidSeed = options.guidSeed or Datatypes.Random.new():NextInteger(1, 2000000000)
		local props = world.gameRecord.props
		props.CreatorId = options.creatorId or 1
		props.CreatorType = options.creatorType or Enum.CreatorType.User
		props.GameId = options.gameId or 1000001
		props.PlaceId = options.placeId or 2000001
		props.PlaceVersion = options.placeVersion or 1
		props.JobId = if options.isStudio then "" else guid(world)
		props.PrivateServerId = options.privateServerId or ""
		props.PrivateServerOwnerId = options.privateServerOwnerId or 0
		bootServices(world)
		if options.authorityMode then
			local workspace = world:serviceRecord("Workspace").props
			workspace.AuthorityMode = Enum.AuthorityMode[options.authorityMode]
			-- Studio turns this on along with it.
			workspace.StreamingEnabled = options.authorityMode == "Server"
		end
	end,
	tagChanged = function(world, record, tag, added, only)
		if inGame(record) then
			fireTag(world, record, tag, if added then "added" else "removed", only)
		end
	end,
	treeChanged = function(world, record, old)
		local service = world.services.CollectionService
		if not service or not service.tagSignals then
			return
		end
		local was, is = inGame(old), inGame(record)
		if was ~= is then
			local function each(target)
				for _, tag in target.tags or {} do
					fireTag(world, target, tag, if is then "added" else "removed")
				end
			end
			each(record)
			Instances.descend(record, each)
		end
	end,
	step = {
		render = function(world, dt)
			local service = world:serviceRecord("RunService")
			for _, side in table.clone(world.clients) do
				for _, binding in table.clone(side.renderBindings or {}) do
					world.scheduler:spawn(side, binding.callback, dt)
				end
			end
			Instances.fire(service, "PreRender", clientsOnly, dt)
			Instances.fire(service, "RenderStepped", clientsOnly, dt)
			world.scheduler:flush()
			updateTweens(world, dt, true)
		end,
		simulate = function(world, dt)
			local service = world:serviceRecord("RunService")
			Instances.fire(service, "PreAnimation", nil, dt)
			world:resetPoses()
			Instances.fire(service, "Stepped", nil, world.scheduler.now, dt)
			Instances.fire(service, "PreSimulation", nil, dt)
			runSimulation(world, dt)
		end,
		heartbeat = function(world, dt)
			updateTweens(world, dt, false)
			local service = world:serviceRecord("RunService")
			Instances.fire(service, "PostSimulation", nil, dt)
			Instances.fire(service, "Heartbeat", nil, dt)
		end,
	},
})

--- Whether a record is in the tree under game.
function World.inGame(_, record): boolean
	return inGame(record) == true
end

-- Classes whose ancestors matter elsewhere; kept here to fail early if the API dump is outdated.
assert(Api.classes.Tween and Api.classes.TweenBase)

return nil
