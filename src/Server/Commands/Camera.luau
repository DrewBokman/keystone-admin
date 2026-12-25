--!strict
--- Commands for the camera and the light of the person using them. Watch.luau has more of them.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Cameras = require(Server.Services.Cameras)
local Effects = require(Server.Effects)
local Format = require(Server.Format)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Replay = require(Server.AntiCheat.Replay)
local States = require(Server.Services.Undo.States)
local Visibility = require(Server.Services.Visibility)

type Context = Registry.Context

--- Someone watching another player.
type Watch = {
	Target: Player,
	--- The part that keeps the area around the target loaded for the viewer.
	Focus: BasePart?,
	Respawned: RBXScriptConnection?,
}

local watches: { [Player]: Watch } = {}

--- With streaming, a device only has the area around its own character. This adds the area
--- around another part, or takes it away again.
local function setFocus(viewer: Player, watch: Watch, part: BasePart?)
	if not Workspace.StreamingEnabled then
		return
	end
	local previous = watch.Focus
	watch.Focus = part
	if previous then
		-- Fails when the part has been destroyed, in which case there is nothing to undo.
		pcall(viewer.RemoveReplicationFocus, viewer, previous)
	end
	if part then
		viewer:AddReplicationFocus(part)
	end
end

local function stopView(viewer: Player): boolean
	local watch = watches[viewer]
	if not watch then
		return false
	end
	watches[viewer] = nil
	if watch.Respawned then
		watch.Respawned:Disconnect()
	end
	setFocus(viewer, watch, nil)
	Effects.Stop(viewer, "View")
	return true
end

local function startView(viewer: Player, target: Player)
	stopView(viewer)
	local watch: Watch = { Target = target }
	watches[viewer] = watch

	local function focusOn(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 10)
		if watches[viewer] == watch and root and root:IsA("BasePart") then
			setFocus(viewer, watch, root)
		end
	end
	watch.Respawned = target.CharacterAdded:Connect(focusOn)
	if target.Character then
		task.spawn(focusOn, target.Character)
	end
	-- Hidden, because attributes would tell everyone who is watching somebody.
	Effects.StartOnClient(viewer, "View", { UserId = target.UserId }, true)
end

--- Whom somebody views.
States.Define("Viewing", {
	Of = "self",
	Noun = "your camera",
	Read = function(userId: number)
		local viewer = Players:GetPlayerByUserId(userId)
		local watch = if viewer then watches[viewer] else nil
		return { Target = if watch then watch.Target else nil }
	end,
	Put = function(userId: number, _, before: Player?)
		local viewer = Players:GetPlayerByUserId(userId)
		if not viewer then
			return false, nil
		elseif not before then
			stopView(viewer)
			return true
		elseif before.Parent ~= Players or not Visibility.CanFind(viewer, before) then
			return false, "Whoever you viewed can't be viewed any more."
		end
		Cameras.Take(viewer, "View")
		startView(viewer, before)
		return true
	end,
})

Cameras.Register("View", stopView)
Cameras.Register("Freecam", function(viewer)
	Effects.Stop(viewer, "Freecam")
end)
Cameras.Register("Replay", Replay.Stop)
Replay.Starting:Connect(function(viewer)
	Cameras.Take(viewer, "Replay")
end)

Visibility.Changed:Connect(function()
	for viewer, watch in table.clone(watches) do
		if not Visibility.CanFind(viewer, watch.Target) then
			stopView(viewer)
			Network.Toast(
				viewer,
				`{watch.Target.DisplayName} can't be viewed right now, so your camera is back on you.`,
				"info"
			)
		end
	end
end)

--- Effects that people give themselves, with the command that starts each.
local OWN_EFFECTS: { [string]: string } =
	{ View = "view", Freecam = "freecam", Fov = "fov", Fullbright = "fullbright" }

-- Whoever loses a command loses what ends its effect too.
Permissions.RoleChanged:Connect(function(player)
	for effect, name in OWN_EFFECTS do
		local command = Registry.Find(name)
		if Effects.Has(player, effect) and command and not Permissions.Has(player, command.Permission) then
			if effect == "View" then
				stopView(player)
			else
				Effects.Stop(player, effect)
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	stopView(player)
	for viewer, watch in table.clone(watches) do
		if watch.Target == player then
			stopView(viewer)
			Network.Toast(viewer, `{player.DisplayName} left, so your camera is back on you.`, "info")
		end
	end
end)

local definitions: { Registry.Definition } = {
	{
		Name = "view",
		Aliases = { "spectate", "watch" },
		Category = "Camera",
		Description = "Shows what is happening around a player.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any" },
		},
		Undo = { "Viewing", "Effects" },
		Run = function(context: Context, target: Player)
			if target == context.Executor then
				context:Fail("Choose someone else, or use unview to go back to your own character.")
			elseif not Visibility.CanFind(context.Executor, target) then
				context:Fail(`You can't view {target.DisplayName} right now.`)
			end
			Cameras.Take(context.Executor, "View")
			startView(context.Executor, target)
			return `Viewing {target.DisplayName}. Use unview to go back.`
		end,
	},
	{
		Name = "unview",
		Aliases = { "unspectate", "unwatch" },
		Category = "Camera",
		Description = "Puts the camera back on your character.",
		Undo = { "Viewing", "Effects" },
		Run = function(context: Context)
			if not stopView(context.Executor) then
				context:Fail("You aren't viewing anyone.")
			end
			return "The camera is back on your character."
		end,
	},
	{
		Name = "freecam",
		Aliases = { "fc" },
		Category = "Camera",
		Description = "Moves the camera on its own while your character stays put.",
		Undo = { "Viewing", "Effects" },
		Run = function(context: Context)
			Cameras.Take(context.Executor, "Freecam")
			Effects.StartOnClient(context.Executor, "Freecam")
			return "Hold the right mouse button to look around. WASD, Q and E move, Shift is faster and Control slower. Use unfreecam to stop."
		end,
	},
	{
		Name = "unfreecam",
		Aliases = { "unfc" },
		Category = "Camera",
		Description = "Puts the camera back on your character after freecam.",
		Undo = { "Effects" },
		Run = function(context: Context)
			if not Effects.Stop(context.Executor, "Freecam") then
				context:Fail("Freecam isn't on.")
			end
			return "The camera is back on your character."
		end,
	},
	{
		Name = "fov",
		Category = "Camera",
		Description = "Sets your field of view. The usual value is 70.",
		Args = {
			{ Name = "degrees", Type = "number", Min = 10, Max = 120 },
		},
		Undo = { "Effects" },
		Run = function(context: Context, degrees: number)
			Effects.StartOnClient(context.Executor, "Fov", { Degrees = degrees })
			return `Set your field of view to {Format.Number(degrees)}.`
		end,
	},
	{
		Name = "resetfov",
		Aliases = { "unfov" },
		Category = "Camera",
		Description = "Puts your field of view back to what it was.",
		Undo = { "Effects" },
		Run = function(context: Context)
			if not Effects.Stop(context.Executor, "Fov") then
				context:Fail("Your field of view hasn't been changed.")
			end
			return "Reset your field of view."
		end,
	},
}

return definitions
