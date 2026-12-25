--!strict
--- Commands that are just for fun: effects on characters and emotes.

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local CharacterActions = require(Server.Services.CharacterActions)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Registry = require(Server.Registry)
local ScreenShake = require(Server.Services.ScreenShake)
local Sounds = require(Server.Services.Sounds)

type Context = Registry.Context

--- Studs someone doing an emote can be moved before it counts as walking away.
local WALK_DISTANCE = 2
--- Seconds between checks of that distance.
local WALK_INTERVAL = 0.2

type Emote = { R15: number, R6: number, Loops: boolean? }

--- Animations every experience may play, because Roblox's own character scripts use them.
local EMOTES: { [string]: Emote } = {
	wave = { R15 = 507770239, R6 = 128777973 },
	point = { R15 = 507770453, R6 = 128853357 },
	cheer = { R15 = 507770677, R6 = 129423030 },
	laugh = { R15 = 507770818, R6 = 129423131 },
	dance = { R15 = 507771019, R6 = 182435998, Loops = true },
	dance2 = { R15 = 507776043, R6 = 182436842, Loops = true },
	dance3 = { R15 = 507777268, R6 = 182436935, Loops = true },
}
local EMOTE_NAMES = { "wave", "point", "cheer", "laugh", "dance", "dance2", "dance3" }

--- A command that keeps an instance in the root part of characters.
local function attach(
	name: string,
	effect: string,
	noun: string,
	description: string,
	create: () -> Instance
): Registry.Definition
	return {
		Name = name,
		Category = "Fun",
		Description = description,
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, effect, function(parts)
					local instance = create()
					instance.Name = Disguise.Get(`Keystone{effect}`)
					instance.Parent = parts.Root
					return function()
						instance:Destroy()
					end
				end)
			end)
			return `Gave {names} {noun}.`
		end,
	}
end

local function removal(name: string, effect: string, noun: string, description: string?): Registry.Definition
	return CharacterActions.Removal({
		Name = name,
		Category = "Fun",
		Description = description or `Removes {noun}.`,
		Effect = effect,
		Noun = noun,
	})
end

--- Plays an emote until it ends, the character walks away or Effects stops it.
local function playEmote(player: Player, emote: Emote)
	Effects.Start(player, "Emote", function(parts)
		local humanoid = parts.Humanoid
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if not animator then
			animator = Instance.new("Animator")
			animator.Parent = humanoid
		end

		local animation = Instance.new("Animation")
		local id = if humanoid.RigType == Enum.HumanoidRigType.R15 then emote.R15 else emote.R6
		animation.AnimationId = `rbxassetid://{id}`
		local track = (animator :: Animator):LoadAnimation(animation)
		track.Priority = Enum.AnimationPriority.Action
		track.Looped = emote.Loops == true
		track:Play()

		local function finish()
			Effects.Stop(player, "Emote")
		end
		local ended = track.Stopped:Connect(finish)
		local watching = true
		task.spawn(function()
			local spot = parts.Root.Position
			while watching do
				task.wait(WALK_INTERVAL)
				if watching and (parts.Root.Position - spot).Magnitude > WALK_DISTANCE then
					finish()
				end
			end
		end)
		return function()
			watching = false
			ended:Disconnect()
			track:Stop()
			track:Destroy()
			animation:Destroy()
		end
	end, false)
end

local definitions: { Registry.Definition } = {
	{
		Name = "explode",
		Category = "Fun",
		Description = "Blows players up. Nothing and nobody else is harmed.",
		Args = {
			{ Name = "players", Type = "players" },
		},
		Undo = { "Body" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(_, parts)
				local explosion = Instance.new("Explosion")
				-- Only for show. Pressure and broken joints would reach bystanders.
				explosion.BlastPressure = 0
				explosion.DestroyJointRadiusPercent = 0
				explosion.ExplosionType = Enum.ExplosionType.NoCraters
				explosion.Position = parts.Root.Position
				explosion.Parent = Workspace
				Sounds.At("Explode", parts.Root.Position)
				ScreenShake.At("Explosion", parts.Root.Position)
				parts.Humanoid.Health = 0
			end)
			return `Blew up {names}.`
		end,
	},
	attach("fire", "Fire", "fire", "Surrounds players with harmless fire.", function()
		return Instance.new("Fire")
	end),
	removal("unfire", "Fire", "fire"),
	attach("smoke", "Smoke", "smoke", "Surrounds players with smoke.", function()
		local smoke = Instance.new("Smoke")
		smoke.Opacity = 0.3
		smoke.RiseVelocity = 3
		return smoke
	end),
	removal("unsmoke", "Smoke", "smoke"),
	attach("sparkles", "Sparkles", "sparkles", "Makes players sparkle.", function()
		return Instance.new("Sparkles")
	end),
	removal("unsparkles", "Sparkles", "sparkles"),
	{
		Name = "spin",
		Category = "Fun",
		Description = "Makes players spin.",
		Args = {
			{ Name = "players", Type = "players" },
			{
				Name = "speed",
				Type = "number",
				Description = "Turns per second",
				Default = "1",
				Min = 0.1,
				Max = 10,
			},
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, speed: number)
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "Spin", function(parts)
					local humanoid = parts.Humanoid
					local attachment = Instance.new("Attachment")
					attachment.Name = Disguise.Get("KeystoneSpin")
					-- A constraint replicates, so the player's own device does the turning.
					local spin = Instance.new("AngularVelocity")
					spin.AngularVelocity = Vector3.new(0, speed * 2 * math.pi, 0)
					spin.RelativeTo = Enum.ActuatorRelativeTo.World
					spin.MaxTorque = math.huge
					spin.Attachment0 = attachment
					spin.Parent = attachment

					-- Otherwise the character keeps turning to where it is walking.
					local autoRotate = humanoid.AutoRotate
					humanoid.AutoRotate = false
					attachment.Parent = parts.Root
					return function()
						attachment:Destroy()
						-- Unless the experience has turned it on since.
						if not humanoid.AutoRotate then
							humanoid.AutoRotate = autoRotate
						end
					end
				end)
			end)
			return `Made {names} spin.`
		end,
	},
	removal("unspin", "Spin", "spin", "Stops players from spinning."),
	{
		Name = "light",
		Category = "Fun",
		Description = "Makes players give off light.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
			{ Name = "color", Type = "color", Default = "white" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, color: Color3)
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Start(player, "Light", function(parts)
					local light = Instance.new("PointLight")
					light.Name = Disguise.Get("KeystoneLight")
					light.Color = color
					light.Range = 24
					light.Brightness = 2
					light.Parent = parts.Root
					return function()
						light:Destroy()
					end
				end)
			end)
			return `Gave {names} a light.`
		end,
	},
	removal("unlight", "Light", "light"),
	{
		Name = "emote",
		Category = "Fun",
		Description = "Makes players do an emote. It ends when they walk.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "emote", Type = "option", Options = EMOTE_NAMES },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player }, name: string)
			local names = CharacterActions.Each(context, players, function(player)
				playEmote(player, EMOTES[name])
			end)
			return `Made {names} do the {name} emote.`
		end,
	},
	removal("unemote", "Emote", "emote", "Ends the emote that players are doing."),
}

return Registry.AllowUnattended(definitions)
