--!strict
--[[
	Every sound that Keystone plays, except the one of the music command: what it is for, its ID and exact title in
	the Creator Store, and how it is played. Nothing else has IDs of sounds.

	All of them come from Roblox and its partners Pro Sound Effects and APM Music, whose sounds every experience may
	play. Those that other people upload may not be played without getting them first, so don't add any. Config.Sounds
	can replace them by their Name. Client/Sounds plays them, and docs/SOUNDS.md lists them for owners.

	Volumes and distances were chosen from measurements of the files, not by ear.
]]

--- A sound that is part of Roblox, for when the real one can't be loaded.
export type Fallback = { Id: string, Volume: number, Speed: number, Delay: number? }

export type Entry = {
	Name: string,
	--- For people: when it is heard.
	Use: string,
	Group: "Interface"
		| "Commands"
		| "Tools"
		| "Nuke"
		| "Weather"
		| "Fireworks"
		| "Tornado"
		| "Meteors"
		| "Volcano"
		| "Earthquake"
		| "Blackhole"
		| "Music",
	--- With several, each time another one plays.
	Files: { { Id: number, Title: string } },
	--- 1 is as loud as the file. What plays it can make it quieter or louder.
	Volume: number,
	--- Studs within which it is loudest, and beyond which it can't be heard. Without them it is equally loud
	--- everywhere.
	Near: number?,
	Far: number?,
	--- PlaybackSpeed, which also changes the pitch, and by how much of that it differs from time to time.
	Speed: number?,
	Vary: number?,
	--- Seconds into the file at which it starts, to skip silence.
	From: number?,
	--- How many of it can play at once. One if left out.
	Most: number?,
	--- Whether it never gives way to sounds that aren't, when there are too many.
	IsImportant: boolean?,
	--- For loops whose end doesn't fit their beginning: seconds that a second copy already plays before the first ends.
	Overlap: number?,
	--- All of them play together instead. A loop only uses the first.
	Fallback: { Fallback }?,
}

local BOOM = "rbxasset://sounds/impact_explosion_03.mp3"
local RUSH = "rbxasset://sounds/impact_water.mp3"
local WHISTLE = "rbxasset://sounds/action_falling.ogg"

--- How much sounds of the world differ from time to time.
local VARY = 0.06

local List: { Entry } = {
	-- Interface: quiet, few and short. Pressing, typing, scrolling, replies and errors have none, because they
	-- happen all the time.
	{
		Name = "Announcement",
		Use = "An announcement or broadcast appears",
		Group = "Interface",
		Files = { { Id = 17208361335, Title = "Roblox GUI - Notification High" } },
		Volume = 0.25,
		IsImportant = true,
	},
	{
		Name = "Message",
		Use = "A notice from the staff appears, for whoever gets it",
		Group = "Interface",
		Files = { { Id = 17208204604, Title = "Roblox GUI - Bubble" } },
		Volume = 0.3,
		IsImportant = true,
	},
	{
		Name = "Warning",
		Use = "Somebody is warned, for them only",
		Group = "Interface",
		Files = { { Id = 17208372272, Title = "Roblox GUI - Notification Low" } },
		Volume = 0.3,
		IsImportant = true,
	},
	{
		Name = "Poll",
		Use = "A poll starts",
		Group = "Interface",
		Files = { { Id = 15675043410, Title = "Roblox_UI_Tonal_Stinger" } },
		Volume = 0.15,
	},
	{
		Name = "CountdownTick",
		Use = "Each of the last 10 seconds of a countdown",
		Group = "Interface",
		Files = { { Id = 15675059323, Title = "Roblox_UI_Bright_Click" } },
		Volume = 0.2,
	},
	{
		Name = "CountdownEnd",
		Use = "A countdown is over",
		Group = "Interface",
		Files = { { Id = 15675085146, Title = "Roblox_UI_Indicator" } },
		Volume = 0.3,
	},

	-- Commands. One each, however many players a command is used on.
	{
		Name = "Explode",
		Use = "explode",
		Group = "Commands",
		Files = { { Id = 9114086455, Title = "Dirt Explosion 3 (SFX)" } },
		Volume = 0.45,
		Near = 15,
		Far = 200,
		Vary = VARY,
	},
	{
		Name = "Rocket",
		Use = "rocket, until the engine stops",
		Group = "Commands",
		Files = { { Id = 9118591417, Title = "Rocket Amateur Model Ignite Quick Burn 2 (SFX)" } },
		Volume = 0.5,
		Near = 15,
		Far = 200,
		From = 0.4,
		Vary = VARY,
	},
	{
		Name = "Launch",
		Use = "launch",
		Group = "Commands",
		Files = { { Id = 9125647857, Title = "Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX)" } },
		Volume = 0.35,
		Near = 10,
		Far = 80,
		Vary = VARY,
	},
	{
		Name = "Confetti",
		Use = "confetti, and the start of a party",
		Group = "Commands",
		Files = { { Id = 9119669295, Title = "Suction Pop 2 (SFX)" } },
		Volume = 0.25,
		Near = 8,
		Far = 60,
		Vary = VARY,
	},
	{
		Name = "Jail",
		Use = "jail",
		Group = "Commands",
		Files = { { Id = 9114884923, Title = "Jail Cell Door 1 (SFX)" } },
		Volume = 0.6,
		Near = 10,
		Far = 80,
		Vary = VARY,
	},
	{
		Name = "Unjail",
		Use = "unjail",
		Group = "Commands",
		Files = { { Id = 9114885622, Title = "Jail Cell Door 13 (SFX)" } },
		Volume = 0.8,
		Near = 10,
		Far = 60,
		Vary = VARY,
	},

	-- Tools that Keystone hands out. The lightning staff has the thunder of the weather.
	{
		Name = "GravityGrab",
		Use = "A gravity gun takes hold of something",
		Group = "Tools",
		Files = { { Id = 9119669295, Title = "Suction Pop 2 (SFX)" } },
		Volume = 0.3,
		Near = 10,
		Far = 80,
		Speed = 0.7,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "GravityThrow",
		Use = "A gravity gun throws something",
		Group = "Tools",
		Files = { { Id = 9125647857, Title = "Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX)" } },
		Volume = 0.35,
		Near = 10,
		Far = 90,
		Speed = 1.15,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "FreezeShot",
		Use = "A freeze ray fires",
		Group = "Tools",
		Files = { { Id = 9125647857, Title = "Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX)" } },
		Volume = 0.25,
		Near = 10,
		Far = 90,
		Speed = 1.5,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "IceGrows",
		Use = "A freeze ray freezes somebody",
		Group = "Tools",
		Files = {
			{ Id = 9125611312, Title = "Ice Freeze Large Piece Crackles Liquid Nitro (SFX)" },
			{ Id = 9125611419, Title = "Ice Freeze Large Piece Crackles Liquid Nitro (SFX)" },
		},
		Volume = 0.35,
		Near = 10,
		Far = 80,
		From = 0.3,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "IceCracks",
		Use = "The ice around somebody cracks",
		Group = "Tools",
		Files = {
			{ Id = 9125611312, Title = "Ice Freeze Large Piece Crackles Liquid Nitro (SFX)" },
			{ Id = 9125611419, Title = "Ice Freeze Large Piece Crackles Liquid Nitro (SFX)" },
		},
		Volume = 0.3,
		Near = 10,
		Far = 60,
		Speed = 1.35,
		From = 0.3,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "IceBreaks",
		Use = "The ice around somebody breaks",
		Group = "Tools",
		Files = { { Id = 9119669295, Title = "Suction Pop 2 (SFX)" } },
		Volume = 0.3,
		Near = 10,
		Far = 80,
		Speed = 1.25,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "RocketShot",
		Use = "A rocket launcher fires",
		Group = "Tools",
		Files = {
			{ Id = 9116973607, Title = "Mortar Explosion 5 (SFX)" },
			{ Id = 9116973348, Title = "Mortar Explosion 2 (SFX)" },
		},
		Volume = 0.3,
		Near = 15,
		Far = 200,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "RocketFlies",
		Use = "A rocket of a launcher flies",
		Group = "Tools",
		Files = { { Id = 9118591417, Title = "Rocket Amateur Model Ignite Quick Burn 2 (SFX)" } },
		Volume = 0.35,
		Near = 15,
		Far = 160,
		From = 0.4,
		Vary = VARY,
		Most = 2,
	},
	{
		Name = "RocketBurst",
		Use = "A rocket of a launcher goes off",
		Group = "Tools",
		Files = {
			{ Id = 9114086424, Title = "Dirt Explosion 2 (SFX)" },
			{ Id = 9114087096, Title = "Dirt Explosion 3 (SFX)" },
		},
		Volume = 0.55,
		Near = 25,
		Far = 400,
		Vary = 0.1,
		Most = 3,
	},
	{
		Name = "RocketReload",
		Use = "The next rocket is in the tube",
		Group = "Tools",
		Files = { { Id = 15675059323, Title = "Roblox_UI_Bright_Click" } },
		Volume = 0.2,
		Near = 5,
		Far = 30,
		Speed = 0.8,
	},

	-- The nuke, for everyone. What Roblox comes with takes over when these don't load.
	{
		Name = "NukeSiren",
		Use = "A siren before the nuke. Config.NukeSiren changes it",
		Group = "Nuke",
		Files = { { Id = 9113073742, Title = "Air Raid Siren Old Fashioned 1 (SFX)" } },
		Volume = 0.2,
	},
	{
		Name = "NukeFalling",
		Use = "The bomb whistles down",
		Group = "Nuke",
		Files = { { Id = 9114447104, Title = "Fireworks Fast 2 (SFX)" } },
		Volume = 0.4,
		Speed = 0.5,
		From = 0.3,
		Fallback = { { Id = WHISTLE, Volume = 8, Speed = 1.5 } },
	},
	{
		Name = "NukeBlast",
		Use = "The bang, for those who are near",
		Group = "Nuke",
		Files = { { Id = 9117876720, Title = "Power Explosions Big Heavy Searing Boom 1 (SFX)" } },
		Volume = 0.6,
		IsImportant = true,
		-- The bang itself comes a moment after the beginning.
		From = 0.15,
		Fallback = {
			{ Id = BOOM, Volume = 1, Speed = 0.8 },
			-- A crack, and an echo off the land.
			{ Id = BOOM, Volume = 0.5, Speed = 1.5 },
			{ Id = BOOM, Volume = 0.5, Speed = 0.7, Delay = 0.35 },
		},
	},
	{
		Name = "NukeBlastFar",
		Use = "The bang, from far away",
		Group = "Nuke",
		Files = { { Id = 9125401684, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" } },
		Volume = 0.8,
		IsImportant = true,
		Fallback = {
			{ Id = BOOM, Volume = 1, Speed = 0.8 },
			{ Id = BOOM, Volume = 0.5, Speed = 0.7, Delay = 0.35 },
		},
	},
	{
		Name = "NukeFire",
		Use = "The fire roars after the bang",
		Group = "Nuke",
		Files = { { Id = 9114554564, Title = "Gas Fire Explosion 2 (SFX)" } },
		Volume = 0.3,
		IsImportant = true,
		Fallback = { { Id = RUSH, Volume = 0.35, Speed = 0.35, Delay = 0.1 } },
	},
	{
		Name = "NukeWind",
		Use = "The wind of the blast, for those who are near",
		Group = "Nuke",
		Files = { { Id = 9120610106, Title = "Water Wake Constant 1 (SFX)" } },
		Volume = 0.35,
		Overlap = 1,
	},

	-- Weather, for as long as it lasts
	{
		Name = "Rain",
		Use = "rain",
		Group = "Weather",
		Files = { { Id = 1516791621, Title = "Rain Effect" } },
		Volume = 0.7,
	},
	{
		Name = "StormRain",
		Use = "The rain of a storm",
		Group = "Weather",
		Files = { { Id = 9112858837, Title = "Rain Very Hard Splattery Rain Fall 1 (SFX)" } },
		Volume = 0.6,
	},
	{
		Name = "StormWind",
		Use = "The wind of a storm",
		Group = "Weather",
		Files = { { Id = 9120014775, Title = "Thunder Airy Whomps Calm Sudden Bursts 9 (SFX)" } },
		Volume = 0.25,
		-- Single gusts, so there are always two copies of it.
		Overlap = 13.5,
	},
	{
		Name = "ThunderCrack",
		Use = "Lightning strikes close by",
		Group = "Weather",
		Files = {
			{ Id = 9120021818, Title = "Thunder Sharp Striking Rumbling Crackling 1 (SFX)" },
			{ Id = 9120022060, Title = "Thunder Sharp Striking Rumbling Crackling 3 (SFX)" },
			{ Id = 9120020146, Title = "Thunder Lightning 1 (SFX)" },
		},
		Volume = 0.8,
		Vary = 0.08,
		Most = 2,
	},
	{
		Name = "ThunderRoll",
		Use = "Lightning at some distance or in the clouds, seconds after it is seen",
		Group = "Weather",
		Files = {
			{ Id = 9120016021, Title = "Thunder Cracks Big Rumbling Blasts Booming 2 (SFX)" },
			{ Id = 9120016256, Title = "Thunder Cracks Big Rumbling Blasts Booming 3 (SFX)" },
			{ Id = 9120021794, Title = "Thunder Sharp Booming Strikes Rumbling 4 (SFX)" },
		},
		Volume = 0.8,
		Speed = 0.9,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "Thunder",
		Use = "Lightning far away, many seconds after it is seen",
		Group = "Weather",
		Files = {
			{ Id = 9120017922, Title = "Thunder Distant Boom Thud Rapid Hits 16 (SFX)" },
			{ Id = 9120016245, Title = "Thunder Distant Boom Thud Rapid Hits 2 (SFX)" },
			{ Id = 9120018172, Title = "Thunder Distant Boom Thud Rapid Hits 20 (SFX)" },
		},
		Volume = 1.2,
		Vary = 0.12,
		Most = 2,
	},
	{
		Name = "SnowWind",
		Use = "The wind of snow",
		Group = "Weather",
		Files = { { Id = 9113203785, Title = "Attic Wind Whistley Cold Hollow 1 (SFX)" } },
		Volume = 0.5,
		Overlap = 10,
	},

	-- Fireworks
	{
		Name = "FireworkThump",
		Use = "A shell leaves its mortar",
		Group = "Fireworks",
		Files = {
			{ Id = 9116973607, Title = "Mortar Explosion 5 (SFX)" },
			{ Id = 9116973348, Title = "Mortar Explosion 2 (SFX)" },
		},
		Volume = 0.35,
		Near = 20,
		Far = 400,
		Vary = 0.1,
	},
	{
		Name = "FireworkWhistle",
		Use = "Some shells whistle on the way up",
		Group = "Fireworks",
		Files = { { Id = 9114447096, Title = "Fireworks Fast 1 (SFX)" } },
		-- It is piercing.
		Volume = 0.12,
		Near = 15,
		Far = 300,
		From = 0.3,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "FireworkBreak",
		Use = "A shell bursts nearby",
		Group = "Fireworks",
		Files = {
			{ Id = 9114086424, Title = "Dirt Explosion 2 (SFX)" },
			{ Id = 9114087096, Title = "Dirt Explosion 3 (SFX)" },
		},
		Volume = 0.6,
		Near = 40,
		Far = 400,
		Vary = 0.15,
		Most = 3,
	},
	{
		Name = "FireworkBreakBig",
		Use = "A large shell bursts",
		Group = "Fireworks",
		Files = {
			{ Id = 9114363398, Title = "Explosion Soft Crack 8 (SFX)" },
			{ Id = 9114363540, Title = "Explosion Soft Crack 13 (SFX)" },
		},
		Volume = 0.9,
		Near = 60,
		Far = 600,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "FireworkBreakFar",
		Use = "A shell bursts far away",
		Group = "Fireworks",
		Files = { { Id = 9125401226, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" } },
		Volume = 0.6,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "FireworkCrackle",
		Use = "Stars crackle",
		Group = "Fireworks",
		Files = {
			{ Id = 9125611312, Title = "Ice Freeze Large Piece Crackles Liquid Nitro (SFX)" },
			{ Id = 9125611419, Title = "Ice Freeze Large Piece Crackles Liquid Nitro (SFX)" },
		},
		Volume = 0.12,
		Near = 30,
		Far = 250,
		Speed = 1.3,
		From = 0.3,
		Vary = 0.08,
		Most = 2,
	},
	{
		Name = "FireworkGlitter",
		Use = "Glitter sizzles as it falls",
		Group = "Fireworks",
		Files = {
			{ Id = 9114447505, Title = "Fireworks Sparks 3 (SFX)" },
			{ Id = 9114447275, Title = "Fireworks Sparks 2 (SFX)" },
		},
		Volume = 0.2,
		Near = 30,
		Far = 250,
		From = 0.3,
		Vary = 0.08,
		Most = 2,
	},

	-- The tornado. How strong it is decides about volumes and distances, so those here are for the strongest.
	{
		Name = "TornadoRoar",
		Use = "The tornado roars",
		Group = "Tornado",
		Files = { { Id = 9120610106, Title = "Water Wake Constant 1 (SFX)" } },
		Volume = 0.8,
		Near = 60,
		Far = 600,
		Overlap = 1,
	},
	{
		Name = "TornadoRumble",
		Use = "The ground shakes",
		Group = "Tornado",
		Files = { { Id = 9112775181, Title = "Earthquake Rumble 2 (SFX)" } },
		Volume = 0.6,
		Near = 60,
		Far = 300,
		Overlap = 2,
	},
	{
		Name = "TornadoHowl",
		Use = "Gusts howl around it",
		Group = "Tornado",
		Files = { { Id = 9120014775, Title = "Thunder Airy Whomps Calm Sudden Bursts 9 (SFX)" } },
		Volume = 0.35,
		Near = 60,
		Far = 400,
		Overlap = 13.5,
	},
	{
		Name = "TornadoGrit",
		Use = "Sand and gravel fly",
		Group = "Tornado",
		Files = { { Id = 9114034724, Title = "Debris Rain 1 (SFX)" } },
		Volume = 0.3,
		Near = 10,
		Far = 80,
		Overlap = 5,
	},
	{
		Name = "TornadoBoards",
		Use = "Boards and roofs break",
		Group = "Tornado",
		Files = {
			{ Id = 9114493053, Title = "Floorboard Crash 2 (SFX)" },
			{ Id = 9119189461, Title = "Slate Roof 1 (SFX)" },
		},
		Volume = 0.3,
		Near = 20,
		Far = 200,
		Vary = 0.1,
	},
	{
		Name = "TornadoMetal",
		Use = "Sheet metal crashes",
		Group = "Tornado",
		Files = {
			{ Id = 9116546968, Title = "Metal Crash 8 (SFX)" },
			{ Id = 9116547504, Title = "Metal Crash 4 (SFX)" },
		},
		Volume = 0.3,
		Near = 30,
		Far = 250,
		Vary = 0.1,
	},

	-- Meteors. The delays are those of meteors themselves, as with thunder.
	{
		Name = "MeteorRush",
		Use = "A rock rushes down close by",
		Group = "Meteors",
		Files = { { Id = 9120704346, Title = "Whoosh Deep Booming Blast Reversed At Tail 1 (SFX)" } },
		Volume = 0.3,
		Near = 60,
		Far = 300,
		Vary = 0.08,
		Most = 2,
	},
	{
		Name = "MeteorHit",
		Use = "A small rock lands",
		Group = "Meteors",
		Files = {
			{ Id = 9114086424, Title = "Dirt Explosion 2 (SFX)" },
			{ Id = 9114087096, Title = "Dirt Explosion 3 (SFX)" },
		},
		Volume = 0.7,
		Vary = 0.08,
		Most = 3,
	},
	{
		Name = "MeteorHitBig",
		Use = "A large rock lands",
		Group = "Meteors",
		Files = { { Id = 9114224675, Title = "Earthquake Explosion 5 (SFX)" } },
		Volume = 0.8,
		Vary = 0.08,
		Most = 2,
	},
	{
		Name = "MeteorHitFar",
		Use = "A rock lands far away",
		Group = "Meteors",
		Files = {
			{ Id = 9125401684, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" },
			{ Id = 9125401226, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" },
		},
		Volume = 0.5,
		Vary = 0.08,
		Most = 2,
	},
	{
		Name = "MeteorBurst",
		Use = "A fireball bursts in the sky",
		Group = "Meteors",
		Files = { { Id = 9120769456, Title = "Wind Whoosh Sonic Boom Low End Impact 2 (SFX)" } },
		Volume = 0.5,
		From = 0.9,
	},
	{
		Name = "MeteorRoar",
		Use = "The giant comes down",
		Group = "Meteors",
		Files = { { Id = 9120610106, Title = "Water Wake Constant 1 (SFX)" } },
		Volume = 0.8,
		Overlap = 1,
	},
	{
		Name = "MeteorGiant",
		Use = "The giant lands",
		Group = "Meteors",
		Files = { { Id = 9117876720, Title = "Power Explosions Big Heavy Searing Boom 1 (SFX)" } },
		Volume = 0.7,
		From = 0.15,
		IsImportant = true,
	},
	{
		Name = "MeteorRubble",
		Use = "Stones rain down after the giant",
		Group = "Meteors",
		Files = { { Id = 9114034724, Title = "Debris Rain 1 (SFX)" } },
		Volume = 0.35,
	},

	-- The volcano
	{
		Name = "VolcanoRumble",
		Use = "The ground shakes",
		Group = "Volcano",
		Files = { { Id = 9112775181, Title = "Earthquake Rumble 2 (SFX)" } },
		Volume = 0.7,
		Overlap = 1,
	},
	{
		Name = "VolcanoRoar",
		Use = "It erupts",
		Group = "Volcano",
		Files = { { Id = 9112823552, Title = "Lava Rumble 1 (SFX)" } },
		Volume = 0.5,
		Overlap = 1,
	},
	{
		Name = "VolcanoBlast",
		Use = "The first blast, for those who are near",
		Group = "Volcano",
		Files = { { Id = 9117876720, Title = "Power Explosions Big Heavy Searing Boom 1 (SFX)" } },
		Volume = 0.6,
		From = 0.15,
		IsImportant = true,
	},
	{
		Name = "VolcanoBurst",
		Use = "A burst throws out lava",
		Group = "Volcano",
		Files = {
			{ Id = 9114554564, Title = "Gas Fire Explosion 2 (SFX)" },
			{ Id = 9114554567, Title = "Gas Fire Explosion 3 (SFX)" },
		},
		Volume = 0.45,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "VolcanoBlastFar",
		Use = "A blast or a burst, from far away",
		Group = "Volcano",
		Files = {
			{ Id = 9125401684, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" },
			{ Id = 9125401226, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" },
		},
		Volume = 0.6,
		Vary = 0.08,
		Most = 2,
	},
	{
		Name = "VolcanoBomb",
		Use = "A lump of lava lands close by",
		Group = "Volcano",
		Files = {
			{ Id = 9114086424, Title = "Dirt Explosion 2 (SFX)" },
			{ Id = 9114087096, Title = "Dirt Explosion 3 (SFX)" },
		},
		Volume = 0.4,
		Near = 25,
		Far = 220,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "VolcanoStones",
		Use = "The mountain grows and sinks",
		Group = "Volcano",
		Files = { { Id = 9114034724, Title = "Debris Rain 1 (SFX)" } },
		Volume = 0.3,
		Near = 80,
		Far = 500,
		Most = 2,
	},

	-- The earthquake
	{
		Name = "QuakeThud",
		Use = "The first waves arrive",
		Group = "Earthquake",
		Files = { { Id = 9125401226, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" } },
		Volume = 0.8,
		Speed = 0.8,
	},
	{
		Name = "QuakeRumble",
		Use = "The ground shakes",
		Group = "Earthquake",
		Files = { { Id = 9112775181, Title = "Earthquake Rumble 2 (SFX)" } },
		Volume = 0.85,
		Overlap = 1,
		IsImportant = true,
	},
	{
		Name = "QuakeJolt",
		Use = "A strong jolt",
		Group = "Earthquake",
		Files = {
			{ Id = 9125401684, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" },
			{ Id = 9125401226, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" },
		},
		Volume = 0.7,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "QuakeTear",
		Use = "The ground tears open",
		Group = "Earthquake",
		Files = { { Id = 9114224675, Title = "Earthquake Explosion 5 (SFX)" } },
		Volume = 0.8,
		IsImportant = true,
	},
	{
		Name = "QuakeRubble",
		Use = "Rubble trickles down after a jolt",
		Group = "Earthquake",
		Files = { { Id = 9114034724, Title = "Debris Rain 1 (SFX)" } },
		Volume = 0.35,
	},
	{
		Name = "QuakeHouse",
		Use = "Houses groan and lose tiles",
		Group = "Earthquake",
		Files = {
			{ Id = 9114493053, Title = "Floorboard Crash 2 (SFX)" },
			{ Id = 9119189461, Title = "Slate Roof 1 (SFX)" },
		},
		Volume = 0.35,
		Near = 15,
		Far = 160,
		Speed = 0.85,
		Vary = 0.12,
		Most = 2,
	},

	-- The black hole
	{
		Name = "HoleOpens",
		Use = "A black hole opens",
		Group = "Blackhole",
		Files = { { Id = 9125401226, Title = "Boom Impact Deep Distant Thumping Hits Boomi (SFX)" } },
		Volume = 0.8,
		Near = 80,
		Far = 700,
		Speed = 0.6,
	},
	{
		Name = "HoleHum",
		Use = "It hums while it is there",
		Group = "Blackhole",
		Files = { { Id = 9112775181, Title = "Earthquake Rumble 2 (SFX)" } },
		Volume = 0.8,
		Overlap = 1,
		IsImportant = true,
	},
	{
		Name = "HoleWind",
		Use = "It draws in the air",
		Group = "Blackhole",
		Files = { { Id = 9113203785, Title = "Attic Wind Whistley Cold Hollow 1 (SFX)" } },
		Volume = 0.55,
		Overlap = 1,
	},
	{
		Name = "HoleEats",
		Use = "It swallows somebody",
		Group = "Blackhole",
		Files = { { Id = 9120769456, Title = "Wind Whoosh Sonic Boom Low End Impact 2 (SFX)" } },
		Volume = 0.6,
		Near = 40,
		Far = 260,
		Speed = 0.75,
		Vary = 0.1,
		Most = 2,
	},
	{
		Name = "HoleFalls",
		Use = "It falls in, and everything rushes after it",
		Group = "Blackhole",
		Files = { { Id = 9120704346, Title = "Whoosh Deep Booming Blast Reversed At Tail 1 (SFX)" } },
		Volume = 0.9,
		Near = 90,
		Far = 800,
		IsImportant = true,
	},
	{
		Name = "HoleFlash",
		Use = "The flash at its end",
		Group = "Blackhole",
		Files = { { Id = 9117876720, Title = "Power Explosions Big Heavy Searing Boom 1 (SFX)" } },
		Volume = 1,
		Near = 90,
		Far = 1200,
		Speed = 0.85,
		IsImportant = true,
	},

	-- Music, only when Config.Sounds.PartyMusic is on
	{
		Name = "DiscoMusic",
		Use = "disco",
		Group = "Music",
		Files = { { Id = 1835908376, Title = "Disco Dancing Party" } },
		Volume = 0.35,
	},
	{
		Name = "PartyMusic",
		Use = "party",
		Group = "Music",
		Files = { { Id = 1842905741, Title = "Party Like Its 2025" } },
		Volume = 0.35,
	},
}

local ByName: { [string]: Entry } = {}
for _, entry in List do
	ByName[entry.Name] = entry
end

return { List = List, ByName = ByName }
