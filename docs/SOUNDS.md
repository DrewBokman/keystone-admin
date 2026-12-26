# Sounds

Keystone plays sounds for announcements, polls, countdowns, `;explode`, `;rocket`, `;launch`, `;confetti`, `;jail`,
`;nuke`, `;meteors`, `;volcano`, `;earthquake`, `;flood`, `;tsunami`, `;avalanche`, `;blackhole`, `;boss`, `;smite`, the lightning staff, the gravity gun, the freeze ray, the rocket launcher, `;army`, games and weather. They come from Roblox's own library in the Creator Store, so any experience may play them, and
there is nothing to upload or credit. The volumes are a first choice from measurements: listen to them in your own
experience and change what doesn't fit.

## For players

`;sounds off`, `;sounds quiet` and `;sounds full`, or the same choice in the panel under Settings. It counts for
one player and is saved. It doesn't change `;music`.

## For owners

In `Config.luau`:

```lua
Config.Sounds = {
	Enabled = true,      -- false: nothing is played or loaded, and ;sounds doesn't exist
	Volume = 100,        -- 0 to 100, for all of them. 0 is the same as Enabled = false
	PartyMusic = false,  -- true: music during ;disco and ;party
	Replace = { Explode = 1234567890, CountdownTick = 0 },
}
Config.NukeSiren = 9113073742  -- 0 leaves it out
```

`Replace` takes the names below. Use the ID of a sound that your experience may play, or 0 to leave one out. The
volume, speed and distances stay those of the sound it replaces, which are in `Shared/SoundList.luau`. Some loops
overlap themselves so that there is no gap, which works best with sounds of 20 seconds or more.

A sound that can't be loaded is left out. Only the nuke then uses what is part of Roblox itself. Those that are
loaded ahead are tried once more after half a minute, and the others whenever they are to play. Roblox may write a
line of its own about each attempt in the console.

At most 12 play at once, besides those that go on, such as rain and music. When there are more, the bang of a
nuke, a giant meteor, a volcano, a flood or an avalanche, announcements, notices and warnings stay and others give way. What would be very loud together is held back a little.

Music in an experience can lead to claims against videos that people make of it, which is why it is off. With it on,
only those near the lights hear it, and not while `;music` plays.

Silent on purpose: buttons, typing, replies and mistakes, because they happen all the time; moderation of other people;
teleports; and everything that lasts and that people would soon be tired of, such as sparkles and trails.

## All of them

### Interface

| Name | When | IDs and titles |
| --- | --- | --- |
| Announcement | An announcement or broadcast appears | 17208361335 Roblox GUI - Notification High |
| Message | A notice from the staff appears, for whoever gets it | 17208204604 Roblox GUI - Bubble |
| Warning | Somebody is warned, for them only | 17208372272 Roblox GUI - Notification Low |
| Poll | A poll starts, or somebody is asked to play a game | 15675043410 Roblox_UI_Tonal_Stinger |
| CountdownTick | Each of the last 10 seconds of a countdown, the last 3 before and in a game, and each checkpoint of a race | 15675059323 Roblox_UI_Bright_Click |
| CountdownEnd | A countdown is over, and a game begins or ends | 15675085146 Roblox_UI_Indicator |

### Commands

| Name | When | IDs and titles |
| --- | --- | --- |
| Explode | explode | 9114086455 Dirt Explosion 3 (SFX) |
| Rocket | rocket, until the engine stops | 9118591417 Rocket Amateur Model Ignite Quick Burn 2 (SFX) |
| Launch | launch | 9125647857 Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX) |
| Confetti | confetti, the start of a party, and the winners of a game | 9119669295 Suction Pop 2 (SFX) |
| Jail | jail | 9114884923 Jail Cell Door 1 (SFX) |
| Unjail | unjail | 9114885622 Jail Cell Door 13 (SFX) |

### Tools

The lightning staff has the thunder of the weather. Carrying something is silent.

| Name | When | IDs and titles |
| --- | --- | --- |
| GravityGrab | A gravity gun takes hold of something, and somebody is tagged, found or finishes a race | 9119669295 Suction Pop 2 (SFX) |
| GravityThrow | A gravity gun throws something | 9125647857 Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX) |
| FreezeShot | A freeze ray fires | 9125647857 Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX) |
| IceGrows | A freeze ray freezes somebody | 9125611312 Ice Freeze Large Piece Crackles Liquid Nitro (SFX)<br>9125611419 Ice Freeze Large Piece Crackles Liquid Nitro (SFX) |
| IceCracks | The ice around somebody cracks | 9125611312 Ice Freeze Large Piece Crackles Liquid Nitro (SFX)<br>9125611419 Ice Freeze Large Piece Crackles Liquid Nitro (SFX) |
| IceBreaks | The ice around somebody breaks | 9119669295 Suction Pop 2 (SFX) |
| RocketShot | A rocket launcher fires | 9116973607 Mortar Explosion 5 (SFX)<br>9116973348 Mortar Explosion 2 (SFX) |
| RocketFlies | A rocket of a launcher flies | 9118591417 Rocket Amateur Model Ignite Quick Burn 2 (SFX) |
| RocketBurst | A rocket of a launcher goes off | 9114086424 Dirt Explosion 2 (SFX)<br>9114087096 Dirt Explosion 3 (SFX) |
| RocketReload | The next rocket is in the tube | 15675059323 Roblox_UI_Bright_Click |
| JetStarts | The jets of a jetpack light up | 9118591417 Rocket Amateur Model Ignite Quick Burn 2 (SFX) |
| JetBurns | A jetpack burns | 9120610106 Water Wake Constant 1 (SFX) |
| HookShot | A grapple hook is shot | 9125647857 Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX) |
| HookHits | A grapple hook holds on to something | 9119747138 Sword Impact 202 (SFX) |
| HookReels | The drum of a grapple hook clicks while it reels, for its holder | 15675059323 Roblox_UI_Bright_Click |
| AirRushes | The air around somebody who swings fast or rides a hoverboard, for them only | 9113203785 Attic Wind Whistley Cold Hollow 1 (SFX) |
| BoardGlides | A hoverboard rides | 9120610106 Water Wake Constant 1 (SFX) |
| BoardJumps | A hoverboard jumps | 9125647857 Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX) |
| PortalOpens | A portal opens | 9125647857 Magic Zoom Up Sharp Tubular Whoosh Fast Hiss (SFX) |
| PortalPasses | Something goes through a portal | 9119669295 Suction Pop 2 (SFX) |

### The nuke

| Name | When | IDs and titles |
| --- | --- | --- |
| NukeSiren | A siren before the nuke. Config.NukeSiren changes it | 9113073742 Air Raid Siren Old Fashioned 1 (SFX) |
| NukeFalling | The bomb whistles down | 9114447104 Fireworks Fast 2 (SFX) |
| NukeBlast | The bang, for those who are near | 9117876720 Power Explosions Big Heavy Searing Boom 1 (SFX) |
| NukeBlastFar | The bang, from far away | 9125401684 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| NukeFire | The fire roars after the bang | 9114554564 Gas Fire Explosion 2 (SFX) |
| NukeWind | The wind of the blast, for those who are near | 9120610106 Water Wake Constant 1 (SFX) |

### Weather

| Name | When | IDs and titles |
| --- | --- | --- |
| Rain | rain | 1516791621 Rain Effect |
| StormRain | The rain of a storm | 9112858837 Rain Very Hard Splattery Rain Fall 1 (SFX) |
| StormWind | The wind of a storm | 9120014775 Thunder Airy Whomps Calm Sudden Bursts 9 (SFX) |
| ThunderCrack | Lightning strikes close by | 9120021818 Thunder Sharp Striking Rumbling Crackling 1 (SFX)<br>9120022060 Thunder Sharp Striking Rumbling Crackling 3 (SFX)<br>9120020146 Thunder Lightning 1 (SFX) |
| ThunderRoll | Lightning at some distance or in the clouds, seconds after it is seen | 9120016021 Thunder Cracks Big Rumbling Blasts Booming 2 (SFX)<br>9120016256 Thunder Cracks Big Rumbling Blasts Booming 3 (SFX)<br>9120021794 Thunder Sharp Booming Strikes Rumbling 4 (SFX) |
| Thunder | Lightning far away, many seconds after it is seen | 9120017922 Thunder Distant Boom Thud Rapid Hits 16 (SFX)<br>9120016245 Thunder Distant Boom Thud Rapid Hits 2 (SFX)<br>9120018172 Thunder Distant Boom Thud Rapid Hits 20 (SFX) |
| SnowWind | The wind of snow | 9113203785 Attic Wind Whistley Cold Hollow 1 (SFX) |

### Fireworks

| Name | When | IDs and titles |
| --- | --- | --- |
| FireworkThump | A shell leaves its mortar | 9116973607 Mortar Explosion 5 (SFX)<br>9116973348 Mortar Explosion 2 (SFX) |
| FireworkWhistle | Some shells whistle on the way up | 9114447096 Fireworks Fast 1 (SFX) |
| FireworkBreak | A shell bursts nearby | 9114086424 Dirt Explosion 2 (SFX)<br>9114087096 Dirt Explosion 3 (SFX) |
| FireworkBreakBig | A large shell bursts | 9114363398 Explosion Soft Crack 8 (SFX)<br>9114363540 Explosion Soft Crack 13 (SFX) |
| FireworkBreakFar | A shell bursts far away | 9125401226 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| FireworkCrackle | Stars crackle | 9125611312 Ice Freeze Large Piece Crackles Liquid Nitro (SFX)<br>9125611419 Ice Freeze Large Piece Crackles Liquid Nitro (SFX) |
| FireworkGlitter | Glitter sizzles as it falls | 9114447505 Fireworks Sparks 3 (SFX)<br>9114447275 Fireworks Sparks 2 (SFX) |

### Tornado

| Name | When | IDs and titles |
| --- | --- | --- |
| TornadoRoar | The tornado roars | 9120610106 Water Wake Constant 1 (SFX) |
| TornadoRumble | The ground shakes | 9112775181 Earthquake Rumble 2 (SFX) |
| TornadoHowl | Gusts howl around it | 9120014775 Thunder Airy Whomps Calm Sudden Bursts 9 (SFX) |
| TornadoGrit | Sand and gravel fly | 9114034724 Debris Rain 1 (SFX) |
| TornadoBoards | Boards and roofs break | 9114493053 Floorboard Crash 2 (SFX)<br>9119189461 Slate Roof 1 (SFX) |
| TornadoMetal | Sheet metal crashes | 9116546968 Metal Crash 8 (SFX)<br>9116547504 Metal Crash 4 (SFX) |

### Meteors

| Name | When | IDs and titles |
| --- | --- | --- |
| MeteorRush | A rock rushes down close by | 9120704346 Whoosh Deep Booming Blast Reversed At Tail 1 (SFX) |
| MeteorHit | A small rock lands | 9114086424 Dirt Explosion 2 (SFX)<br>9114087096 Dirt Explosion 3 (SFX) |
| MeteorHitBig | A large rock lands | 9114224675 Earthquake Explosion 5 (SFX) |
| MeteorHitFar | A rock lands far away | 9125401684 Boom Impact Deep Distant Thumping Hits Boomi (SFX)<br>9125401226 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| MeteorBurst | A fireball bursts in the sky | 9120769456 Wind Whoosh Sonic Boom Low End Impact 2 (SFX) |
| MeteorRoar | The giant comes down | 9120610106 Water Wake Constant 1 (SFX) |
| MeteorGiant | The giant lands | 9117876720 Power Explosions Big Heavy Searing Boom 1 (SFX) |
| MeteorRubble | Stones rain down after the giant | 9114034724 Debris Rain 1 (SFX) |

### Volcano

| Name | When | IDs and titles |
| --- | --- | --- |
| VolcanoRumble | The ground shakes | 9112775181 Earthquake Rumble 2 (SFX) |
| VolcanoRoar | It erupts | 9112823552 Lava Rumble 1 (SFX) |
| VolcanoBlast | The first blast, for those who are near | 9117876720 Power Explosions Big Heavy Searing Boom 1 (SFX) |
| VolcanoBurst | A burst throws out lava | 9114554564 Gas Fire Explosion 2 (SFX)<br>9114554567 Gas Fire Explosion 3 (SFX) |
| VolcanoBlastFar | A blast or a burst, from far away | 9125401684 Boom Impact Deep Distant Thumping Hits Boomi (SFX)<br>9125401226 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| VolcanoBomb | A lump of lava lands close by | 9114086424 Dirt Explosion 2 (SFX)<br>9114087096 Dirt Explosion 3 (SFX) |
| VolcanoStones | The mountain grows and sinks | 9114034724 Debris Rain 1 (SFX) |

### Earthquake

| Name | When | IDs and titles |
| --- | --- | --- |
| QuakeThud | The first waves arrive | 9125401226 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| QuakeRumble | The ground shakes | 9112775181 Earthquake Rumble 2 (SFX) |
| QuakeJolt | A strong jolt | 9125401684 Boom Impact Deep Distant Thumping Hits Boomi (SFX)<br>9125401226 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| QuakeTear | The ground tears open | 9114224675 Earthquake Explosion 5 (SFX) |
| QuakeRubble | Rubble trickles down after a jolt | 9114034724 Debris Rain 1 (SFX) |
| QuakeHouse | Houses groan and lose tiles | 9114493053 Floorboard Crash 2 (SFX)<br>9119189461 Slate Roof 1 (SFX) |

### Black hole

| Name | When | IDs and titles |
| --- | --- | --- |
| HoleOpens | A black hole opens | 9125401226 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| HoleHum | It hums while it is there | 9112775181 Earthquake Rumble 2 (SFX) |
| HoleWind | It draws in the air | 9113203785 Attic Wind Whistley Cold Hollow 1 (SFX) |
| HoleEats | It swallows somebody | 9120769456 Wind Whoosh Sonic Boom Low End Impact 2 (SFX) |
| HoleFalls | It falls in, and everything rushes after it | 9120704346 Whoosh Deep Booming Blast Reversed At Tail 1 (SFX) |
| HoleFlash | The flash at its end | 9117876720 Power Explosions Big Heavy Searing Boom 1 (SFX) |

### Flood

| Name | When | IDs and titles |
| --- | --- | --- |
| FloodRumble | The wave is still far away | 9112775181 Earthquake Rumble 2 (SFX) |
| FloodWave | The roar of the wave | 9114492707 Flood Massive Flowing Water 2 (SFX) |
| FloodRush | The current behind the wave | 9114492638 Flood Massive Flowing Water 1 (SFX) |
| FloodStands | The water is high | 9114492663 Flood Bubbling Water 2 (SFX) |
| FloodUnder | Under water | 9112889917 Underwater Ambience 1 (SFX) |
| FloodBreaks | The wave breaks over somebody | 9119677123 Surf Ocean Wave Impact On Zuma Beach 2 (SFX)<br>9119677145 Surf Ocean Wave Impact On Zuma Beach 3 (SFX) |
| FloodSurge | Water beats against walls | 9120618797 Wave Spraying 3 (SFX)<br>9119476515 Splash Deep Thunking Impact 1 (SFX) |
| FloodPlunge | The head goes under water | 9120585780 Water Splash Big Water Splash Dive In 2 (SFX) |
| FloodTumble | The water tumbles somebody | 9120312514 Underwater Bubbles Overmodulated 1 (SFX)<br>9120312572 Underwater Bubbles Overmodulated 2 (SFX) |
| FloodSlam | The water throws somebody against something | 9119481909 Splash Thunking Impact 1 (SFX)<br>9116325857 Logs And Boards Splash Thrown In Water 7 (SFX) |
| FloodGasp | Somebody comes up out of the water | 9114554782 Gasp Deep Inhale And Exhale 2 (SFX) |
| FloodCough | Somebody nearly ran out of air | 9113948417 Cough Human Male Reflex 1 (SFX)<br>9113948416 Cough Dry 3 (SFX) |
| FloodRunsOff | The water runs off | 9120583776 Water Spill Interior Floor 1 (SFX) |

### Tsunami

| Name | When | IDs and titles |
| --- | --- | --- |
| TsunamiSiren | A siren behind the houses, before the wave | 9113073742 Air Raid Siren Old Fashioned 1 (SFX) |
| TsunamiDrains | The sea draws back over the sand | 9120583776 Water Spill Interior Floor 1 (SFX) |

### Avalanche

| Name | When | IDs and titles |
| --- | --- | --- |
| AvalancheCrack | The slab breaks off | 9125401684 Boom Impact Deep Distant Thumping Hits Boomi (SFX)<br>9125401226 Boom Impact Deep Distant Thumping Hits Boomi (SFX) |
| AvalancheRumble | The ground shakes under the snow | 9112775181 Earthquake Rumble 2 (SFX) |
| AvalancheRoar | The roar of the snow | 9114034724 Debris Rain 1 (SFX) |
| AvalancheWind | The wind in the cloud of powder | 9113203785 Attic Wind Whistley Cold Hollow 1 (SFX) |
| AvalancheGust | The air ahead of the snow hits somebody | 9120769456 Wind Whoosh Sonic Boom Low End Impact 2 (SFX) |
| AvalancheTumble | The snow tumbles somebody | 9120704346 Whoosh Deep Booming Blast Reversed At Tail 1 (SFX) |
| AvalancheThud | The snow throws somebody against something | 9114086424 Dirt Explosion 2 (SFX)<br>9114087096 Dirt Explosion 3 (SFX) |
| AvalancheDig | Somebody digs in the snow | 9125611312 Ice Freeze Large Piece Crackles Liquid Nitro (SFX)<br>9125611419 Ice Freeze Large Piece Crackles Liquid Nitro (SFX) |
| AvalancheDug | Somebody is out of the snow | 9114086424 Dirt Explosion 2 (SFX) |

### Games and armies

| Name | When | IDs and titles |
| --- | --- | --- |
| ZombieGroan | A zombie groans, in the game of that name | 9114628818 Goliath Vocal Deep Growling Voice 22 (SFX)<br>9114628620 Goliath Vocal Deep Growling Voice 21 (SFX)<br>9114628321 Goliath Vocal Deep Growling Voice 17 (SFX)<br>9113636490 Bull Monster Groan 1 (SFX) |
| Heartbeat | The heart of somebody who has zombies close by | 9119882039 Synth Whomps 38 (SFX) |
| WarHorn | Two armies are about to charge | 9114821678 Horn Blow 21 (SFX) |
| BattleCry | An army charges | 9120974378 Wrestling Crowd 3 (SFX)<br>9120974402 Wrestling Crowd 4 (SFX) |
| SwordClash | Swords of two soldiers meet | 9119747138 Sword Impact 202 (SFX) |

### Music at a disco or party

| Name | When | IDs and titles |
| --- | --- | --- |
| DiscoMusic | disco | 1835908376 Disco Dancing Party |
| PartyMusic | party | 1842905741 Party Like Its 2025 |
