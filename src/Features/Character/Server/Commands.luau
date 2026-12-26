--!strict
--- Commands that change a player's character: health, stats, posture and appearance.

local Players = game:GetService("Players")

local Allowances = require("@Features/AntiCheat/Server/AntiCheat/Movement/Allowances")
local Arguments = require("@Server/Arguments")
local CharacterActions = require("@Server/Services/CharacterActions")
local Bodies = require("@Server/Services/Bodies")
local Characters = require("@Server/Characters")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Format = require("@Server/Format")
local Hold = require("@Server/Hold")
local Invisible = require("@Server/Services/Invisible")
local Registry = require("@Server/Registry")
local Respawn = require("@Server/Services/Respawn")
local Flight = require("@Shared/Flight")
local States = require("@Server/Services/States")
local Stumble = require("@Server/Services/Stumble")
local Types = require("@Shared/Types")

type Context = Registry.Context
type Parts = Characters.Parts

--- Seconds between the end of a flight and sitting down.
local SIT_DELAY = 0.3
--- Effects that resetstats ends.
local STATS = { "Speed", "JumpPower", "HipHeight", "Size" }

--- Gives a player a new character where the old one stands, with the tools they carried. Yields.
local function refresh(player: Player, character: Model)
	if Respawn.IsLoading(player) then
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

	local spawned = Respawn.Load(player)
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
		Characters.Teleport(player, place, "kept")
	end
	for _, tool in tools do
		tool.Parent = backpack
	end
end

--- Whether a number still is what was set here, although the engine rounds it. If not, the experience has changed it since
--- and knows better, so nothing may be put back.
local function isStill(now: number, set: number): boolean
	return math.abs(now - set) <= math.max(0.01, 0.001 * math.abs(set))
end

--- Changes a Humanoid property for as long as the effect lasts.
local function setStat(player: Player, effect: string, property: string, value: number)
	Effects.Start(player, effect, function(parts)
		local humanoid = parts.Humanoid :: any
		local original = humanoid[property]
		humanoid[property] = value
		local set = humanoid[property]
		return function()
			if isStill(humanoid[property], set) then
				humanoid[property] = original
			end
		end
	end)
end

local function applyGod(parts: Parts): () -> ()
	local humanoid = parts.Humanoid
	local original = humanoid.MaxHealth
	humanoid.MaxHealth = math.huge
	humanoid.Health = math.huge
	local set = humanoid.MaxHealth
	return function()
		if humanoid.MaxHealth == set then
			humanoid.MaxHealth = original
			humanoid.Health = original
		else
			-- The experience has set it since and knows better.
			humanoid.Health = math.min(humanoid.Health, humanoid.MaxHealth)
		end
	end
end

local function applyStun(parts: Parts): () -> ()
	Characters.LeaveSeat(parts)
	parts.Humanoid.PlatformStand = true
	return function()
		parts.Humanoid.PlatformStand = false
	end
end

--- Characters that have their usual size for a moment, because they get another avatar, and the scale that they have after it.
local shrunk: { [Model]: number } = {}

--- How large somebody is, or will be again in a moment.
local function scaleOf(character: Model): number
	return shrunk[character] or character:GetScale()
end

--- How far a character has to go up for its feet to stay where they are when it grows. The root of a standard one is one and a half
--- times its own height above the ground.
local function riseOf(root: BasePart, growth: number): number
	return root.Size.Y * 1.5 * (growth - 1)
end

--- Scales a character and moves it so that its feet stay about where they were.
local function scaleTo(player: Player, parts: Parts, scale: number)
	if shrunk[parts.Character] then
		shrunk[parts.Character] = scale
		return
	end
	local rise = riseOf(parts.Root, scale / parts.Character:GetScale())
	Allowances.Moved(player, parts.Root.Position + Vector3.new(0, rise, 0), "size")
	Bodies.ScaleTo(parts.Character, scale)
	if rise > 0 then
		parts.Character:PivotTo(parts.Character:GetPivot() + Vector3.new(0, rise, 0))
	end
	Hold.NoteMoved(parts.Root)
	Flight.NoteMoved(parts.Root)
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
type Look = {
	Own: HumanoidDescription,
	Wanted: HumanoidDescription,
	Busy: boolean,
	--- How somebody with an older body looked before, at the usual size. Roblox often doesn't know, see Services/Bodies.
	Body: Parts?,
}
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

--- Copies an older body before it gets another avatar. Yields while Roblox still dresses it.
local function keepBody(humanoid: Humanoid): Parts?
	local character, root = humanoid.Parent, humanoid.RootPart
	if not Bodies.IsOld(humanoid) or not root or not character or not character:IsA("Model") then
		return nil
	end
	Bodies.Await(character)
	local body = Bodies.CopyOld({ Character = character, Humanoid = humanoid, Root = root }, true)
	if body and body.Character:GetScale() ~= 1 then
		body.Character:ScaleTo(1)
	end
	return body
end

--- Puts another avatar on a character, or its own when none is given. The latest call wins.
local function wear(humanoid: Humanoid, borrowed: HumanoidDescription?)
	local known = looks[humanoid]
	local own = if known then known.Own else humanoid:GetAppliedDescription()
	local look: Look = known or { Own = own, Wanted = own, Busy = false, Body = nil }
	looks[humanoid] = look
	look.Wanted = borrowed or look.Own
	if look.Busy then
		return
	end
	look.Busy = true
	task.spawn(function()
		if not known then
			-- Only now. Later it would be the borrowed one.
			look.Body = keepBody(humanoid)
		end
		local current: HumanoidDescription? = nil
		while look.Wanted ~= current and humanoid:IsDescendantOf(game) do
			local target = look.Wanted
			current = target
			local character = humanoid.Parent
			local ok, problem = true, nil :: any
			noteMoved(humanoid)
			local function change()
				ok, problem = pcall(function()
					humanoid:ApplyDescriptionResetAsync(target)
				end)
				local root, body = humanoid.RootPart, look.Body
				if body and root and target == look.Own and humanoid:IsDescendantOf(game) then
					-- Also when Roblox didn't answer.
					local parts: Parts = { Character = character :: Model, Humanoid = humanoid, Root = root }
					local isDressed, reason = pcall(Bodies.Dress, parts, body)
					if not isDressed then
						ok, problem = false, reason
					end
				end
			end
			if character and character:IsA("Model") then
				Bodies.Unstretched(character, function()
					-- Avatars are built at normal size, so a scaled character shrinks for a moment.
					local before = character:GetScale()
					shrunk[character] = before
					if before ~= 1 then
						character:ScaleTo(1)
					end
					change()
					-- Which may be another one by now.
					local scale = shrunk[character]
					shrunk[character] = nil
					if scale == 1 or character:GetScale() ~= 1 or not humanoid:IsDescendantOf(game) then
						return
					end
					character:ScaleTo(scale)
					local root = humanoid.RootPart
					if root and scale > before then
						-- It has grown by now, so this is from its size to the one before it.
						local rise = -riseOf(root, before / scale)
						character:PivotTo(character:GetPivot() + Vector3.new(0, rise, 0))
					end
				end)
			end
			noteMoved(humanoid)
			if not ok and humanoid:IsDescendantOf(game) then
				warn(`[Keystone] Could not change an avatar: {problem}`)
			end
		end
		look.Busy = false
		if look.Wanted == look.Own or not humanoid:IsDescendantOf(game) then
			looks[humanoid] = nil
			local body = look.Body
			if body then
				body.Character:Destroy()
			end
		end
	end)
end

--- Characters that hipheight has lifted off the ground, and how high they were at which scale.
type Lift = { Height: number, Scale: number }
local lifted: { [Model]: Lift } = {}

-- So that a copy of one of them stands on the ground.
Bodies.Explain(function(character, worn)
	local lift, humanoid = lifted[character], character:FindFirstChildOfClass("Humanoid")
	if lift and humanoid then
		worn.Originals[humanoid] = { HipHeight = lift.Height * character:GetScale() / lift.Scale }
	end
end)

--- A number argument with limits.
local function numberArg(name: string, min: number, max: number): Types.ArgSpec
	return { Name = name, Type = "number", Min = min, Max = max }
end

States.Define("Team", {
	Of = "player",
	Read = function(player: Player)
		-- False for nobody's, so that this isn't the same as nothing.
		return { Team = if player.Neutral then false else player.Team or false }
	end,
	Put = function(player: Player, _, before: (Team | boolean)?)
		local team = if typeof(before) == "Instance" then before :: Team else nil
		if team and not team.Parent then
			return false, `There is no team {team.Name} any more.`
		end
		player.Team = team
		player.Neutral = team == nil
		return true
	end,
})

--- Who sits because of a command. Those who sat before that keep sitting.
States.Define("Sitting", {
	Of = "player",
	Loose = true,
	Read = function(player: Player)
		local parts = Characters.Get(player)
		return { IsStanding = if parts and not parts.Humanoid.Sit then parts.Character else nil }
	end,
	Put = function(player: Player, _, before: Model?)
		local parts = Characters.Get(player)
		if not before or not parts or parts.Character ~= before then
			return false, nil
		end
		parts.Humanoid.Sit = false
		return true
	end,
})

local definitions: { Registry.Definition } = {
	{
		Name = "respawn",
		Category = "Character",
		Description = "Respawns players at a spawn point.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { States = { "Body" }, IsReplaced = true },
		Run = function(_: Context, players: { Player })
			for _, player in players do
				task.spawn(Respawn.Load, player)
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
		Undo = { Never = "Nobody can get their old body back once they have a new one." },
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
		Undo = { "Body" },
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
		Undo = { "Health", "Body" },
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
		Undo = { "Health" },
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
		Undo = { "Effects", "Health" },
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
		Undo = { "Effects", "Health" },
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
		Undo = { "Effects", "Health" },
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
		Undo = { "Effects" },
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
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, power: number)
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "JumpPower", function(parts)
					local humanoid = parts.Humanoid
					local original, usedPower = humanoid.JumpPower, humanoid.UseJumpPower
					-- Many experiences use JumpHeight instead, which would make JumpPower do nothing.
					humanoid.UseJumpPower = true
					humanoid.JumpPower = power
					local set = humanoid.JumpPower
					return function()
						if isStill(humanoid.JumpPower, set) then
							humanoid.JumpPower = original
						end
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
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, height: number)
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "HipHeight", function(parts)
					local humanoid, character = parts.Humanoid, parts.Character
					local original, scale = humanoid.HipHeight, character:GetScale()
					humanoid.HipHeight = height
					lifted[character] = { Height = original, Scale = scale }
					return function()
						lifted[character] = nil
						-- The size may have changed since, and usually the height with it.
						local growth = character:GetScale() / scale
						if isStill(humanoid.HipHeight, height * growth) then
							humanoid.HipHeight = original * growth
						elseif isStill(humanoid.HipHeight, height) then
							humanoid.HipHeight = original
						end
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
		Undo = { "Effects" },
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
		Undo = { "Effects" },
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
		Undo = { "Flight", "Sitting" },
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
		Undo = "nothing",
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
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player, parts)
				Characters.LeaveSeat(parts)
				Stumble.Fall(player)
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
		Undo = { "Effects", "Flight" },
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
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, scale: number)
			local names = CharacterActions.Each(context, players, function(player)
				if scale == 1 then
					Effects.Stop(player, "Size")
					return
				end
				Effects.Start(player, "Size", function(parts)
					local original = scaleOf(parts.Character)
					scaleTo(player, parts, original * scale)
					return function()
						if isStill(scaleOf(parts.Character), original * scale) then
							scaleTo(player, parts, original)
						end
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
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Invisible.Start(player)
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
		Undo = { "Effects" },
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
		Undo = { "Team" },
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
		Undo = { "Effects" },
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
		Undo = { "Accessories" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(_, parts)
				for _, child in parts.Character:GetChildren() do
					if child:IsA("Accessory") then
						-- Kept for a while, so that it can be undone.
						child.Parent = nil
					end
				end
			end)
			return `Removed the accessories of {names}.`
		end,
	},
}

return Registry.AllowUnattended(definitions)
