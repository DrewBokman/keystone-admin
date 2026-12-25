--!strict
--[[
	Keeps track of staff who watch players with a client effect, such as esp or trace.

	A watch ends when it is stopped, when the viewer leaves, or when their role no longer allows
	the command that started it. The effect is hidden and what it needs is sent to the viewer
	alone, so nobody else can tell.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)
local Visibility = require(Server.Services.Visibility)

export type Options = {
	--- Name of the module in Client/Effects, and what it is started with.
	Effect: string,
	Params: { [string]: any },
	--- The command that needs to stay allowed.
	Command: string,
	--- The one player it is about. It ends when they leave or hide, and the viewer is told.
	Target: Player?,
	--- Whether it is about Params.UserIds, or everyone else without them. The effect then gets the
	--- user IDs to leave out as Params.Hidden, and as { Hidden = ... } when they change.
	IsGroup: boolean?,
	--- Seconds between ticks. The role is checked at every tick as well.
	Interval: number,
	--- Runs right after the start and then regularly. Must not yield.
	Tick: ((watch: Watch) -> ())?,
	OnEnd: (() -> ())?,
	--- Starts the same anew after it ended, for undoing. Needed with OnEnd.
	Again: (() -> ())?,
}

export type Watch = { Viewer: Player, Options: Options }

local Watching = {}

local watches: { [Player]: { [string]: Watch } } = {}

local function forget(watch: Watch)
	watches[watch.Viewer][watch.Options.Effect] = nil
	if next(watches[watch.Viewer]) == nil then
		watches[watch.Viewer] = nil
	end
	if watch.Options.OnEnd then
		watch.Options.OnEnd()
	end
end

--- The watch a player has going with an effect.
function Watching.Find(viewer: Player, effect: string): Watch?
	local own = watches[viewer]
	return own and own[effect]
end

--- Ends a watch. Returns whether there was one.
function Watching.Stop(viewer: Player, effect: string): boolean
	local watch = Watching.Find(viewer, effect)
	if not watch then
		return false
	end
	forget(watch)
	Effects.Stop(viewer, effect)
	return true
end

local function isAllowed(watch: Watch): boolean
	local command = Registry.Find(watch.Options.Command)
	return command ~= nil and Permissions.Has(watch.Viewer, command.Permission)
end

--- User IDs of the players that a viewer may not find, in order.
local function listHidden(viewer: Player): { number }
	local hidden: { number } = {}
	for _, player in Players:GetPlayers() do
		if not Visibility.CanFind(viewer, player) then
			table.insert(hidden, player.UserId)
		end
	end
	table.sort(hidden)
	return hidden
end

--- Starts watching. Replaces what the player already watches with the same effect.
function Watching.Start(viewer: Player, options: Options)
	Watching.Stop(viewer, options.Effect)
	if options.IsGroup then
		options.Params.Hidden = listHidden(viewer)
	end
	if not Effects.StartOnClient(viewer, options.Effect, options.Params, true) then
		-- They have just left.
		if options.OnEnd then
			options.OnEnd()
		end
		return
	end
	local watch: Watch = { Viewer = viewer, Options = options }
	watches[viewer] = watches[viewer] or {}
	watches[viewer][options.Effect] = watch

	task.spawn(function()
		while Watching.Find(viewer, options.Effect) == watch do
			local tick = options.Tick
			if tick then
				local ok, problem = pcall(tick, watch)
				if not ok then
					warn(`[Keystone] Watching with {options.Effect} failed: {problem}`)
					Watching.Stop(viewer, options.Effect)
				end
			end
			task.wait(options.Interval)
			if Watching.Find(viewer, options.Effect) == watch and not isAllowed(watch) then
				Watching.Stop(viewer, options.Effect)
			end
		end
	end)
end

--- Sends something to the effect on the viewer's device.
function Watching.Send(watch: Watch, data: any)
	Network.Push(watch.Viewer, "effectData", { Name = watch.Options.Effect, Data = data })
end

--- What somebody watches, by effect.
States.Define("Watching", {
	Of = "self",
	Noun = "what you are watching",
	Read = function(userId: number)
		local viewer = Players:GetPlayerByUserId(userId)
		return if viewer then table.clone(watches[viewer] or {}) else {}
	end,
	Put = function(userId: number, effect: string, before: Watch?)
		local viewer = Players:GetPlayerByUserId(userId)
		if not viewer then
			return false, nil
		elseif not before then
			Watching.Stop(viewer, effect)
			return true
		end
		local options = before.Options
		local target = options.Target
		if
			not isAllowed(before)
			or (target and (target.Parent ~= Players or not Visibility.CanFind(viewer, target)))
		then
			return false, `Use {options.Command} to go on with that.`
		end
		if options.Again then
			options.Again()
		else
			Watching.Start(viewer, options)
		end
		return true, nil, Watching.Find(viewer, effect)
	end,
})

--- The players that parameters are about: those in UserIds, or everyone when it is missing, without
--- those the viewer may not find.
function Watching.GetSubjects(watch: Watch): { Player }
	local userIds: { number }? = watch.Options.Params.UserIds
	local subjects: { Player } = {}
	for _, player in Players:GetPlayers() do
		local isMeant = not userIds or table.find(userIds, player.UserId) ~= nil
		if player ~= watch.Viewer and isMeant and Visibility.CanFind(watch.Viewer, player) then
			table.insert(subjects, player)
		end
	end
	return subjects
end

--- A tick for effects that show where people are. With streaming, a device doesn't have characters
--- that are far away, so it is told roughly where they stand.
function Watching.SendPositions(watch: Watch)
	if not Workspace.StreamingEnabled then
		return
	end
	local positions: { { UserId: number, Position: Vector3 } } = {}
	for _, player in Watching.GetSubjects(watch) do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local at = root.Position
			table.insert(positions, {
				UserId = player.UserId,
				Position = Vector3.new(math.round(at.X), math.round(at.Y), math.round(at.Z)),
			})
		end
	end
	Watching.Send(watch, positions)
end

Permissions.RoleChanged:Connect(function(player)
	for effect, watch in table.clone(watches[player] or {}) do
		if not isAllowed(watch) then
			Watching.Stop(player, effect)
		end
	end
end)

Visibility.Changed:Connect(function()
	for viewer, own in table.clone(watches) do
		local hidden = listHidden(viewer)
		for effect, watch in table.clone(own) do
			local options = watch.Options
			if options.Target and not Visibility.CanFind(viewer, options.Target) then
				Watching.Stop(viewer, effect)
				local name = options.Target.DisplayName
				Network.Toast(
					viewer,
					`{name} can't be watched right now, so {options.Command} ended.`,
					"info"
				)
			elseif
				options.IsGroup and table.concat(hidden, " ") ~= table.concat(options.Params.Hidden, " ")
			then
				-- Also what the effect starts with when the viewer's client asks for it again.
				options.Params.Hidden = hidden
				Watching.Send(watch, { Hidden = hidden })
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	for _, watch in table.clone(watches[player] or {}) do
		forget(watch)
	end
	for viewer, own in table.clone(watches) do
		for effect, watch in table.clone(own) do
			if watch.Options.Target == player then
				Watching.Stop(viewer, effect)
				Network.Toast(viewer, `{player.DisplayName} left, so {watch.Options.Command} ended.`, "info")
			end
		end
	end
end)

return Watching
