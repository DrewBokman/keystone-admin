--!strict
--- Commands that change a player's character: health, stats, posture and appearance.

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Allowances = require(Server.AntiCheat.Movement.Allowances)
local Arguments = require(Server.Arguments)
local CharacterActions = require(Server.Services.CharacterActions)
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Format = require(Server.Format)
local Hold = require(Server.Hold)
local Registry = require(Server.Registry)
local Flight = require(Server.Parent.Shared.Flight)
local Types = require(Server.Parent.Shared.Types)

type Context = Registry.Context
type Parts = Characters.Parts

--- Seconds after which someone who was tripped gets back up.
local TRIP_SECONDS = 2.5
--- What the anti-cheat allows them: the fall pushes them forwards, and they may roll down something.
local TRIP_ALLOWS: Effects.Allows = { Limits = { Speed = 40, FreeAir = true }, Tail = 5 }
--- Seconds between the end of a flight and sitting down.
local SIT_DELAY = 0.3
--- Effects that resetstats ends.
local STATS = { "Speed", "JumpPower", "HipHeight", "Size" }

--- What hides an instance: a property and the value it gets.
local HIDDEN: { [string]: { Property: string, Value: any } } = {
	BasePart = { Property = "Transparency", Value = 1 },
	Decal = { Property = "Transparency", Value = 1 },
	LayerCollector = { Property = "Enabled", Value = false },
	Light = { Property = "Enabled", Value = false },
	ParticleEmitter = { Property = "Enabled", Value = false },
	Beam = { Property = "Enabled", Value = false },
	Trail = { Property = "Enabled", Value = false },
	Fire = { Property = "Enabled", Value = false },
	Smoke = { Property = "Enabled", Value = false },
	Sparkles = { Property = "Enabled", Value = false },
	ForceField = { Property = "Visible", Value = false },
}

--- Players whose character is being replaced right now.
local loading: { [Player]: boolean } = {}

--- Gives a player a new character. Yields. Returns false if one was already on its way or it failed.
local function loadCharacter(player: Player): boolean
	if loading[player] then
		return false
	end
	loading[player] = true
	local ok, problem = pcall(player.LoadCharacterAsync, player)
	loading[player] = nil
	if not ok and player.Parent == Players then
		warn(`[Keystone] Could not respawn {player.Name}: {problem}`)
	end
	return ok
end

--- Gives a player a new character where the old one stands, with the tools they carried. Yields.
local function refresh(player: Player, character: Model)
	if loading[player] then
		return
	end
	local place = character:GetPivot()

	-- Spawning clears the backpack, so the tools wait outside the game meanwhile.
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:UnequipTools()
	end
	local tools: { Tool } = {}
	local names: { [string]: boolean } = {}
	local oldBackpack = player:FindFirstChildOfClass("Backpack")
	for _, tool in if oldBackpack then oldBackpack:GetChildren() else {} do
		if tool:IsA("Tool") then
			tool.Parent = nil
			table.insert(tools, tool)
			names[tool.Name] = true
		end
	end

	local spawned = loadCharacter(player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if player.Parent ~= Players or not backpack then
		for _, tool in tools do
			tool:Destroy()
		end
		return
	end
	if spawned then
		-- Starter tools were handed out again. Keep the ones the player already had.
		for _, tool in backpack:GetChildren() do
			if tool:IsA("Tool") and names[tool.Name] then
				tool:Destroy()
			end
		end
		Characters.Teleport(player, place)
	end
	for _, tool in tools do
		tool.Parent = backpack
	end
end

--- Changes a Humanoid property for as long as the effect lasts.
local function setStat(player: Player, effect: string, property: string, value: number)
	Effects.Start(player, effect, function(parts)
		local humanoid = parts.Humanoid :: any
		local original = humanoid[property]
		humanoid[property] = value
		return function()
			humanoid[property] = original
		end
	end)
end

local function applyGod(parts: Parts): () -> ()
	local humanoid = parts.Humanoid
	local original = humanoid.MaxHealth
	humanoid.MaxHealth = math.huge
	humanoid.Health = math.huge
	return function()
		humanoid.MaxHealth = original
		humanoid.Health = original
	end
end

--- The latest fall of each player who is on the ground.
local falls: { [Player]: {} } = {}

--- Makes a player fall over. Falling again meanwhile starts over.
local function trip(player: Player)
	local fall = {}
	falls[player] = fall
	Effects.StartOnClient(player, "Trip", nil, nil, TRIP_ALLOWS)
	task.delay(TRIP_SECONDS, function()
		if falls[player] == fall then
			falls[player] = nil
			Effects.Stop(player, "Trip")
		end
	end)
end

local function applyStun(parts: Parts): () -> ()
	Characters.LeaveSeat(parts)
	parts.Humanoid.PlatformStand = true
	return function()
		parts.Humanoid.PlatformStand = false
	end
end

--- Scales a character and moves it so that its feet stay about where they were.
local function scaleTo(player: Player, parts: Parts, scale: number)
	local growth = scale / parts.Character:GetScale()
	-- The root of a standard character is one and a half times its own height above the ground.
	local rise = parts.Root.Size.Y * 1.5 * (growth - 1)
	Allowances.Moved(player, parts.Root.Position + Vector3.new(0, rise, 0), "size")
	parts.Character:ScaleTo(scale)
	if rise > 0 then
		parts.Character:PivotTo(parts.Character:GetPivot() + Vector3.new(0, rise, 0))
	end
	Hold.NoteMoved(parts.Root)
	Flight.NoteMoved(parts.Root)
end

--- Hides everything in the character, including what is added later, such as equipped tools.
local function applyInvisible(parts: Parts): () -> ()
	local character, humanoid = parts.Character, parts.Humanoid
	local originals: { [Instance]: { Property: string, Value: any } } = {}

	local function hide(instance: Instance)
		for className, change in HIDDEN do
			if instance:IsA(className) and not originals[instance] then
				local target = instance :: any
				originals[instance] = { Property = change.Property, Value = target[change.Property] }
				target[change.Property] = change.Value
			end
		end
	end
	local function show(instance: Instance)
		local original = originals[instance]
		if original then
			originals[instance] = nil
			(instance :: any)[original.Property] = original.Value
		end
	end

	local nameDisplay = humanoid.DisplayDistanceType
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	for _, instance in character:GetDescendants() do
		hide(instance)
	end
	local added = character.DescendantAdded:Connect(hide)
	-- A tool that is put away or dropped has to be visible again.
	local removing = character.DescendantRemoving:Connect(show)

	return function()
		added:Disconnect()
		removing:Disconnect()
		for instance in table.clone(originals) do
			show(instance)
		end
		humanoid.DisplayDistanceType = nameDisplay
	end
end

local function applyForceField(parts: Parts): () -> ()
	local field = Instance.new("ForceField")
	field.Name = Disguise.Get("KeystoneForceField")
	field.Parent = parts.Character
	return function()
		field:Destroy()
	end
end

--- Avatars being borrowed or given back. Applying one yields, so a change that comes in
--- meanwhile waits here instead of mixing with it.
type Look = { Own: HumanoidDescription, Wanted: HumanoidDescription, Busy: boolean }
local looks: { [Humanoid]: Look } = {}

--- Tells the anti-cheat that a body changes, which moves it a little without anyone walking.
local function noteMoved(humanoid: Humanoid)
	local character = humanoid.Parent
	local player = if character and character:IsA("Model")
		then Players:GetPlayerFromCharacter(character)
		else nil
	local root = humanoid.RootPart
	if player and root then
		Allowances.Moved(player, root.Position, "avatar")
	end
end

--- Puts another avatar on a character, or its own when none is given. The latest call wins.
local function wear(humanoid: Humanoid, borrowed: HumanoidDescription?)
	local look = looks[humanoid]
	if not look then
		local own = humanoid:GetAppliedDescription()
		look = { Own = own, Wanted = own, Busy = false }
		looks[humanoid] = look
	end
	look.Wanted = borrowed or look.Own
	if look.Busy then
		return
	end
	look.Busy = true
	task.spawn(function()
		local current: HumanoidDescription? = nil
		while look.Wanted ~= current and humanoid:IsDescendantOf(game) do
			local target = look.Wanted
			current = target
			-- Avatars are built at normal size, so a scaled character shrinks for a moment.
			local character = humanoid.Parent
			local scale = if character and character:IsA("Model") then character:GetScale() else 1
			noteMoved(humanoid)
			local ok, problem = pcall(function()
				if scale ~= 1 then
					(character :: Model):ScaleTo(1)
				end
				humanoid:ApplyDescriptionResetAsync(target)
			end)
			if scale ~= 1 and (character :: Model):GetScale() == 1 then
				(character :: Model):ScaleTo(scale)
			end
			noteMoved(humanoid)
			if not ok and humanoid:IsDescendantOf(game) then
				warn(`[Keystone] Could not change an avatar: {problem}`)
			end
		end
		look.Busy = false
		if look.Wanted == look.Own or not humanoid:IsDescendantOf(game) then
			looks[humanoid] = nil
		end
	end)
end

--- A number argument with limits.
local function numberArg(name: string, min: number, max: number): Types.ArgSpec
	return { Name = name, Type = "number", Min = min, Max = max }
end

local definitions: { Registry.Definition } = {
	{
		Name = "respawn",
		Category = "Character",
		Description = "Respawns players at a spawn point.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(_: Context, players: { Player })
			for _, player in players do
				task.spawn(loadCharacter, player)
			end
			return `Respawned {Format.Players(players)}.`
		end,
	},
	{
		Name = "refresh",
		Aliases = { "re" },
		Category = "Character",
		Description = "Respawns players where they are. They keep their tools.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local refreshed: { Player } = {}
			for _, player in players do
				local character = player.Character
				-- Without a root the character fell out of the world, and so would the new one.
				if character and character:FindFirstChild("HumanoidRootPart") then
					task.spawn(refresh, player, character)
					table.insert(refreshed, player)
				end
			end
			if #refreshed == 0 then
				context:Fail(
					`{Format.Players(players)} can't be put back in place without a character. Use respawn instead.`
				)
			end
			return `Refreshed {Format.Players(refreshed)}.`
		end,
	},
	{
		Name = "kill",
		Category = "Character",
		Description = "Kills players, even in god mode.",
		Args = {
			{ Name = "players", Type = "players" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(_, parts)
				parts.Humanoid.Health = 0
			end)
			return `Killed {names}.`
		end,
	},
	{
		Name = "damage",
		Category = "Character",
		Description = "Takes health away.",
		Args = {
			{ Name = "players", Type = "players" },
			numberArg("amount", 0.1, 1e6),
		},
		Run = function(context: Context, players: { Player }, amount: number)
			local mortal, immortal = {}, {}
			for _, player in players do
				table.insert(if Effects.Has(player, "God") then immortal else mortal, player)
			end
			if #immortal > 0 then
				local note = `{Format.Players(immortal)} can't be hurt in god mode. Use ungod first.`
				if #mortal == 0 then
					context:Fail(note)
				end
				context:Reply(note, "warning")
			end
			local names = CharacterActions.Each(context, mortal, function(_, parts)
				parts.Humanoid.Health -= amount
			end)
			return `Took {Format.Number(amount)} health from {names}.`
		end,
	},
	{
		Name = "heal",
		Category = "Character",
		Description = "Restores full health.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(_, parts)
				parts.Humanoid.Health = parts.Humanoid.MaxHealth
			end)
			return `Healed {names}.`
		end,
	},
	{
		Name = "health",
		Aliases = { "hp" },
		Category = "Character",
		Description = "Sets health and maximum health until the next respawn. Ends god mode.",
		Args = {
			{ Name = "players", Type = "players" },
			numberArg("amount", 1, 1e6),
		},
		Run = function(context: Context, players: { Player }, amount: number)
			local names = CharacterActions.Each(context, players, function(player, parts)
				Effects.Stop(player, "God")
				parts.Humanoid.MaxHealth = amount
				parts.Humanoid.Health = amount
			end)
			return `Set the health of {names} to {Format.Number(amount)}.`
		end,
	},
	{
		Name = "god",
		Category = "Character",
		Description = "Makes players immune to damage.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "God", applyGod)
			end)
			return `Gave {names} god mode.`
		end,
	},
	CharacterActions.Removal({
		Name = "ungod",
		Category = "Character",
		Description = "Ends god mode.",
		Effect = "God",
		Noun = "god mode",
	}),
	{
		Name = "speed",
		Aliases = { "ws", "walkspeed" },
		Category = "Character",
		Description = "Sets walking speed until resetstats. The usual speed is 16.",
		Args = {
			{ Name = "players", Type = "players" },
			numberArg("speed", 0, 500),
		},
		Run = function(context: Context, players: { Player }, speed: number)
			local names = CharacterActions.Each(context, players, function(player)
				setStat(player, "Speed", "WalkSpeed", speed)
			end)
			return `Set the walking speed of {names} to {Format.Number(speed)}.`
		end,
	},
	{
		Name = "jumppower",
		Aliases = { "jp" },
		Category = "Character",
		Description = "Sets jump power until resetstats. The usual power is 50.",
		Args = {
			{ Name = "players", Type = "players" },
			numberArg("power", 0, 1000),
		},
		Run = function(context: Context, players: { Player }, power: number)
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "JumpPower", function(parts)
					local humanoid = parts.Humanoid
					local original, usedPower = humanoid.JumpPower, humanoid.UseJumpPower
					-- Many experiences use JumpHeight instead, which would make JumpPower do nothing.
					humanoid.UseJumpPower = true
					humanoid.JumpPower = power
					return function()
						humanoid.JumpPower = original
						humanoid.UseJumpPower = usedPower
					end
				end)
			end)
			return `Set the jump power of {names} to {Format.Number(power)}.`
		end,
	},
	{
		Name = "hipheight",
		Category = "Character",
		Description = "Sets how far the character floats above the ground until resetstats.",
		Args = {
			{ Name = "players", Type = "players" },
			numberArg("height", 0, 100),
		},
		Run = function(context: Context, players: { Player }, height: number)
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "HipHeight", function(parts)
					local humanoid, character = parts.Humanoid, parts.Character
					local original, scale = humanoid.HipHeight, character:GetScale()
					humanoid.HipHeight = height
					return function()
						-- The size may have changed since, and the normal height with it.
						humanoid.HipHeight = original * character:GetScale() / scale
					end
				end)
			end)
			return `Set the hip height of {names} to {Format.Number(height)}.`
		end,
	},
	{
		Name = "resetstats",
		Category = "Character",
		Description = "Puts walking speed, jump power, hip height and size back to normal.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local changed: { Player } = {}
			for _, player in players do
				local isChanged = false
				for _, stat in STATS do
					isChanged = Effects.Stop(player, stat) or isChanged
				end
				if isChanged then
					table.insert(changed, player)
				end
			end
			if #changed == 0 then
				context:Fail(`Nothing was changed for {Format.Players(players)}.`)
			end
			return `Reset the stats of {Format.Players(changed)}.`
		end,
	},
	{
		Name = "freeze",
		Category = "Character",
		Description = "Holds players in place.",
		Args = {
			{ Name = "players", Type = "players" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "Freeze", function(parts)
					return Hold.Start(player, parts)
				end)
			end)
			return `Froze {names}.`
		end,
	},
	CharacterActions.Removal({
		Name = "thaw",
		Aliases = { "unfreeze" },
		Category = "Character",
		Description = "Lets frozen players move again, also those in the ice of a freeze ray.",
		Effect = "Freeze",
		Also = "Ice",
		Noun = "freeze",
	}),
	{
		Name = "sit",
		Category = "Character",
		Description = "Makes players sit down. Ends flight.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player, parts)
				if not Effects.Stop(player, "Fly") then
					parts.Humanoid.Sit = true
					return
				end
				-- Seats are off in flight, which the player's device has to hear about first.
				task.delay(SIT_DELAY, function()
					local isHere = Characters.Get(player) ~= nil and player.Character == parts.Character
					if isHere and not Effects.Has(player, "Fly") then
						parts.Humanoid.Sit = true
					end
				end)
			end)
			return `Made {names} sit down.`
		end,
	},
	{
		Name = "jump",
		Category = "Character",
		Description = "Makes players jump.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(_, parts)
				parts.Humanoid.Jump = true
			end)
			return `Made {names} jump.`
		end,
	},
	{
		Name = "trip",
		Category = "Character",
		Description = "Makes players fall over.",
		Args = {
			{ Name = "players", Type = "players" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player, parts)
				Characters.LeaveSeat(parts)
				trip(player)
			end)
			return `Tripped {names}.`
		end,
	},
	{
		Name = "stun",
		Category = "Character",
		Description = "Knocks players down so they can't move. Ends flight.",
		Args = {
			{ Name = "players", Type = "players" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Stop(player, "Fly")
				Effects.Start(player, "Stun", applyStun)
			end)
			return `Stunned {names}.`
		end,
	},
	CharacterActions.Removal({
		Name = "unstun",
		Category = "Character",
		Description = "Lets stunned players move again.",
		Effect = "Stun",
		Noun = "stun",
	}),
	{
		Name = "size",
		Aliases = { "scale" },
		Category = "Character",
		Description = "Scales characters until resetstats. 1 is the normal size.",
		Args = {
			{ Name = "players", Type = "players" },
			numberArg("scale", 0.3, 5),
		},
		Run = function(context: Context, players: { Player }, scale: number)
			local names = CharacterActions.Each(context, players, function(player)
				if scale == 1 then
					Effects.Stop(player, "Size")
					return
				end
				Effects.Start(player, "Size", function(parts)
					local original = parts.Character:GetScale()
					scaleTo(player, parts, original * scale)
					return function()
						scaleTo(player, parts, original)
					end
				end)
			end)
			return `Set the size of {names} to {Format.Number(scale)}.`
		end,
	},
	{
		Name = "invisible",
		Category = "Character",
		Description = "Hides characters and what they carry from everyone.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "Invisible", applyInvisible)
			end)
			return `Made {names} invisible.`
		end,
	},
	CharacterActions.Removal({
		Name = "visible",
		Category = "Character",
		Description = "Shows invisible characters again.",
		Effect = "Invisible",
		Noun = "invisibility",
	}),
	{
		Name = "forcefield",
		Aliases = { "ff" },
		Category = "Character",
		Description = "Puts a force field around players.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "ForceField", applyForceField)
			end)
			return `Gave {names} a force field.`
		end,
	},
	CharacterActions.Removal({
		Name = "unforcefield",
		Aliases = { "unff" },
		Category = "Character",
		Description = "Removes force fields.",
		Effect = "ForceField",
		Noun = "force field",
	}),
	{
		Name = "team",
		Category = "Character",
		Description = "Moves players to a team.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "team", Type = "team" },
		},
		Run = function(_: Context, players: { Player }, team: Team)
			for _, player in players do
				player.Neutral = false
				player.Team = team
			end
			return `Moved {Format.Players(players)} to {team.Name}.`
		end,
	},
	{
		Name = "become",
		Aliases = { "char" },
		Category = "Character",
		Description = "Gives players the avatar of any Roblox user. Names stay the same.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "user", Type = "user", Scope = "any" },
		},
		Run = function(context: Context, players: { Player }, user: Arguments.User)
			local ok, description = pcall(Players.GetHumanoidDescriptionFromUserIdAsync, Players, user.UserId)
			if not ok then
				context:Fail(`The avatar of {user.Name} could not be loaded. Try again in a moment.`)
			end
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "Become", function(parts)
					wear(parts.Humanoid, description)
					return function()
						wear(parts.Humanoid)
					end
				end)
			end)
			return `Gave {names} the avatar of {user.Name}.`
		end,
	},
	CharacterActions.Removal({
		Name = "unbecome",
		Aliases = { "unchar" },
		Category = "Character",
		Description = "Gives players their own avatar back.",
		Effect = "Become",
		Noun = "borrowed avatar",
	}),
	{
		Name = "removehats",
		Aliases = { "nohats" },
		Category = "Character",
		Description = "Removes hats, hair and other accessories until the next respawn.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(_, parts)
				parts.Humanoid:RemoveAccessories()
			end)
			return `Removed the accessories of {names}.`
		end,
	},
}

return Registry.AllowUnattended(definitions)
