# Coming from Infinite Yield

Infinite Yield is a script that players inject into games they don't run. Keystone is part of your
experience and runs on its server. That changes what a command can be:

- Commands act for everyone, not only on one screen, because the server carries them out.
- They work on other players, limited by role: you can only act on people below you.
- Tools for getting around a game's rules or hiding from its moderators have no place here.

This page covers every command in the Infinite Yield source, by its main name. The first part lists
what Keystone offers instead. The second lists what was left out, and why.

Most Keystone commands take players first and use you when you leave them out, so `;fly` and
`;fly bob 80` both work. `;help <command>` explains any of them.

## Available in Keystone

### Movement

| Infinite Yield | Keystone |
| --- | --- |
| `fly`, `cframefly`, `vehiclefly` | `;fly [players] [speed] [noclip]` |
| `unfly`, `uncframefly`, `unvehiclefly` | `;unfly` |
| `flyspeed`, `cframeflyspeed`, `vehicleflyspeed` | `;flyspeed <players> <speed>` |
| `togglefly`, `togglevfly` | `E` while flying, or `L3` on a gamepad. `Interface.FlightKey` in the configuration changes the key |
| `noclip` | `;noclip` |
| `unnoclip` | `;clip` |
| `togglenoclip` | `;noclip` and `;clip` |
| `float` | `;float` |
| `unfloat` | `;unfloat` |
| `togglefloat` | `;float` and `;unfloat` |
| `infinitejump`, `flyjump` | `;infinitejump` |
| `uninfinitejump`, `unflyjump` | `;uninfinitejump` |

Speeds are in studs per second, 120 unless you say otherwise. Flying goes through walls by default.
`;fly bob 120 off` keeps Bob outside of them. Someone in jail never gets noclip with flight.

The flight is the one of Adonis, but Adonis counts its speed in studs per frame. Multiply by 60: `:fly me 2` is
`;fly me 120`, and `:flyspeed me 5` is `;flyspeed me 300`. The highest speed is 3000, or 50 in Adonis.

### Characters

| Infinite Yield | Keystone |
| --- | --- |
| `reset`, `respawn` | `;respawn` |
| `refresh` | `;refresh` |
| `god` | `;god`, ended with `;ungod` |
| `invisible`, `toolinvisible` | `;invisible` |
| `visible` | `;visible` |
| `toggleinvis` | `;invisible` and `;visible` |
| `speed`, `loopspeed` | `;speed`. It holds until `;resetstats`, so there is nothing to loop |
| `jumppower`, `loopjumppower` | `;jumppower`, also until `;resetstats` |
| `unloopspeed`, `unloopjumppower` | `;resetstats` |
| `hipheight` | `;hipheight` |
| `freeze`, `anchor` | `;freeze` |
| `thaw`, `unanchor` | `;thaw` |
| `sit` | `;sit` |
| `jump` | `;jump` |
| `trip` | `;trip` |
| `platformstand` | `;stun` |
| `unplatformstand` | `;unstun` |
| `team` | `;team`, a real team change |
| `nohats` | `;removehats` |
| `noface` | `;noface`, undone with `;face` |
| `headsize` | `;headsize <players> <scale>`, for looks and for everyone to see. `;unheadsize` undoes it |
| `spin` | `;spin` |
| `unspin` | `;unspin` |
| `light` | `;light` |
| `nolight` | `;unlight` |
| `emote`, `defemote` | `;emote` |
| `dance` | `;dance <players>` |
| `undance` | `;undance` |
| `stopanimations` | `;unemote` |

### Teleporting

| Infinite Yield | Keystone |
| --- | --- |
| `goto` | `;goto <player>` |
| `clientbring` | `;bring <players>`, for real rather than on your screen |
| `tpposition` | `;position <x> <y> <z>` |
| `offset`, `thru` | `;offset <right> <up> <forward>` |
| `notifyposition`, `copyposition` | `;coords [player]` |
| `setwaypoint`, `waypointpos` | `;setwarp <name>` where you stand. Warps are shared by all servers |
| `waypoint` | `;warp <warp> [players]` |
| `waypoints` | `;warps` |
| `deletewaypoint` | `;removewarp <warp>` |
| `spawnpoint` | `;spawnpoint` |
| `nospawnpoint` | `;unspawnpoint` |
| `gameteleport` | `;place <players> <placeId>` |
| `rejoin` | `;rejoin` |

### Camera and seeing players

| Infinite Yield | Keystone |
| --- | --- |
| `view`, `lookat` | `;view <player>` |
| `unview` | `;unview` |
| `freecam` | `;freecam` |
| `unfreecam` | `;unfreecam` |
| `fov` | `;fov`, undone with `;resetfov` |
| `esp`, `chams` | `;esp [players] [style]`, for staff whose role allows it |
| `espteam` | `;esp enemies`, or `;esp %red` for one team |
| `noesp`, `nochams` | `;unesp` |
| `locate` | `;track <players>`, which also points to people out of view |
| `unlocate` | `;untrack` |
| `hitboxes` | `;hitboxes [players]`, which also points out enlarged ones |
| `unhitboxes` | `;unhitboxes` |
| `xray`, `loopxray` | `;xray [transparency]`. It holds, also for parts that are added later |
| `unxray`, `unloopxray` | `;unxray` |
| `togglexray` | `;xray` and `;unxray` |
| `fullbright`, `loopfullbright` | `;fullbright`. It holds, so there is nothing to loop |
| `unfullbright`, `unloopfullbright` | `;unfullbright` |

### World

| Infinite Yield | Keystone |
| --- | --- |
| `time` | `;time` |
| `day` | `;day` |
| `night` | `;night` |
| `brightness` | `;brightness` |
| `ambient` | `;ambient <color>` |
| `nofog` | `;nofog`, or `;fog <distance>` to add some |
| `gravity` | `;gravity` |
| `restorelighting`, `unambient` | `;restorelighting` |
| `clearhats` | `;cleartools`, which also removes dropped tools |

### Tools

| Infinite Yield | Keystone |
| --- | --- |
| `tools` | `;tools` lists them and `;give <players> <tool>` hands them out |
| `notools` | `;removetools` |
| `copytools` | `;copytools <player> [to]` |
| `viewbackpack` | `;backpack <player>` |

### Information, messages and logs

| Infinite Yield | Keystone |
| --- | --- |
| `serverinfo`, `jobid`, `notifyjobid` | `;serverinfo` |
| `notifyping` | `;ping` |
| `age`, `joindate`, `userid`, `copyuserid`, `copyname` | `;whois <player>`. Its rows can be copied |
| `staffwatch` | `;joinlogs`, and `staff` stands for all staff in any player argument, as in `;track staff` |
| `logs` | `;logs` |
| `chatlogs` | `;chatlogs` |
| `joinlogs` | `;joinlogs` |
| `whisper` | Left out, as private messages belong in Roblox's chat. `;message <players> <text>` shows a notice from the staff that can't be answered |
| `exit` | `;shutdown` closes the server for everyone. To leave, use the Roblox menu |
| `lastcommand` | The command bar keeps a history |
| `addplugin` | `Keystone.AddCommand` in `src/API.luau`, from your own server scripts |
| `removecmd` | `Config.Commands` turns a command off or changes who may use it |

### Inspecting the game

| Infinite Yield | Keystone |
| --- | --- |
| `explorer`, `moondex` | `;dex`, and `;undex` closes it. It shows and changes the server too, so only owners have it by default |

## Left out

### Exploiting, or getting around the game's rules

These read or change things a player isn't meant to, fake input, or exist to get past an
anti-cheat. The owner of an experience has Studio for the honest half of this list.

- **Inspecting and copying the game:** `remotespy`, `simplespy`, `audiologger`, `animationlogger`,
  `savegame`, `partname`, `debug`
- **Tricking the client or the network:** `datalimit`, `replicationlag`, `setcreatorid`,
  `clientantikick`, `clientantiteleport`, `allowrejoin`, `spoofspeed`, `spoofjumppower`,
  `noprompts`, `showprompts`, `antiidle`, `clearnilinstances`, `nilchar`, `unnilchar`, `noroot`,
  `replaceroot`, `split`, `strengthen`, `unstrengthen`, `weaken`, `unweaken`, `breakvelocity`,
  `deletevelocity`, `enablestate`, `disablestate`, `promptr6`, `promptr15`
- **Movement meant to pass an anti-cheat:** `tweengoto`, `tweenspeed`, `tweentpposition`,
  `tweenoffset`, `tweenwaypoint`, `tweengotocam`, `tweengotopart`, `tweengotopartclass`,
  `tweengotomodel`, `tweentptool`, `tpwalk`, `untpwalk`, `pulsetp`, `fakeout`
- **Triggering things from afar or automatically:** `fireclickdetectors`, `firetouchinterests`,
  `fireproximityprompts`, `noclickdetectorlimits`, `noproximitypromptlimits`,
  `instantproximityprompts`, `uninstantproximityprompts`, `disableproximityprompts`,
  `enableproximityprompts`, `autoclick`, `unautoclick`, `autokeypress`, `unautokeypress`
- **Unfair to other players:** `reach`, `boxreach`, `unreach`, `hitbox`,
  `handlekill`, `usetools`, `equiptools`, `unequiptools`, `dupetools`, `grabtools`,
  `ungrabtools`, `grippos`, `infpathtools`, `uninfpathtools`, `antifling`, `unantifling`,
  `toggleantifling`, `antivoid`, `unantivoid`
- **Avoiding moderators:** `rolewatch`, `rolewatchstop`, `rolewatchleave`, `unstaffwatch`

### Harassment and spam

- **Throwing players around:** `fling`, `unfling`, `togglefling`, `flyfling`, `unflyfling`,
  `toggleflyfling`, `walkfling`, `unwalkfling`, `togglewalkfling`, `invisfling`, `loopbring`,
  `unloopbring`
- **Sexual content:** `bang`, `unbang`, `jerk`, `naked`
- **Pestering someone:** `scare`, `carpet`, `uncarpet`, `headsit`, `orbit`, `unorbit`, `stareat`,
  `unstareat`, `walkto`, `pathfindwalkto`, `unwalkto`, `loopgoto`, `unloopgoto`, `hug`, `unhug`,
  `listento`, `unlistento`, `findfriendgroups`
- **Flooding or dodging the chat:** `spam`, `unspam`, `spamspeed`, `pmspam`, `unpmspam`, `parrot`,
  `unparrot`, `vsay`, `chat`, `chatage`, `chatjoindate`
- **Noise:** `loopoof`, `unloopoof`

### Settings Roblox or your experience already has

Players find these in the Roblox menu or through their own device, and owners set them in Studio.

- **Roblox menu, keys and device:** `console`, `oldconsole`, `volume`, `setfpscap`,
  `removefpscap`, `record`, `screenshot`, `togglefullscreen`, `mousesensitivity`, `antilag`,
  `unantilag`, `ctrllock`, `unctrllock`, `alignmentkeys`, `unalignmentkeys`, `muteallvoices`,
  `unmuteallvoices`, `mutevc`, `unmutevc`, `friend`, `unfriend`, `inspect`, `phonebook`,
  `inviteprompt`, `serverhop`, `joinjobid`, `autorejoin`, `cancelteleport`, `clearerror`
- **Studio settings:** `enableshiftlock`, `firstp`, `thirdp`, `maxzoom`, `minzoom`, `camdistance`,
  `noclipcam`, `fixcam`, `bubblechat`, `unbubblechat`, `chatwindow`, `unchatwindow`, `darkchat`,
  `enable`, `disable`, `globalshadows`, `unglobalshadows`, `2022materials`, `un2022materials`,
  `maxslopeangle`, `destroyheight`, `removeterrain`, `deletelighting`, `antigameplaypaused`,
  `unantigameplaypaused`, `removeads`

### Only change your own screen

They would look like moderation but nobody else would see the result, or they hide what the
experience shows on purpose.

- **The map:** `delete`, `deleteclass`, `deleteinvisparts`, `invisibleparts`, `uninvisibleparts`,
  `btools`, `f3x`, `clickdelete`, `lockworkspace`, `unlockworkspace`,
  `partesp`, `unpartesp`, `norender`, `render`
- **Interface and sound:** `showguis`, `unshowguis`, `hideguis`, `unhideguis`, `guidelete`,
  `unguidelete`, `nobillboardgui`, `loopnobgui`, `unloopnobgui`, `hovername`, `unhovername`,
  `killsounds`, `loopkillsounds`, `unloopkillsounds`, `stopsounds`, `pausesounds`, `playsounds`,
  `muteboombox`, `unmuteboombox`, `notify`

### Not useful with a server behind the commands

- **Moving loose parts by touch physics:** `bringpart`, `bringpartclass`, `tpunanchored`,
  `freezeunanchored`, `thawunanchored`, `vehiclenoclip`, `vehicleclip`, `togglevnoclip`,
  `vehiclegoto`
- **Going to parts by name:** `gotopart`, `gotopartclass`, `gotomodel`, `gotopartdelay`,
  `viewpart`. Use `;setwarp` for places worth going back to
- **Movement gimmicks:** `swim`, `unswim`, `toggleswim`, `climb`, `unclimb`, `wallwalk`, `walltp`,
  `nowalltp`, `sitwalk`, `unsitwalk`, `nosit`, `unnosit`, `lay`, `autojump`, `unautojump`,
  `edgejump`, `unedgejump`, `bunnyhop`, `unbunnyhop`, `norotate`, `unnorotate`, `qefly`,
  `walktoposition`, `walktowaypoint`, `pathfindwalktowaypoint`
- **Breaking your own character for looks:** `noarms`, `nolegs`, `nolimbs`, `nohead`, `rehead`,
  `blockhead`, `blockhats`, `blocktool`, `creeper`, `drophats`, `hatspin`, `unhatspin`,
  `chardelete`, `chardeleteclass`, `clearcharappearance`, `headthrow`, `spasm`, `unspasm`
- **Playing with animations:** `animation`, `animspeed`, `noanim`, `reanim`, `freezeanims`,
  `unfreezeanims`, `copyanimation`, `copyanimationid`, `loopanimation`, `refreshanimations`,
  `allowcustomanim`, `unallowcustomanim`
- **Tool details that belong to the experience:** `droptools`, `droppabletools`,
  `deleteselectedtool`, `removespecifictool`, `unremovespecifictool`, `clearremovespecifictool`
- **Teleporting with the mouse or camera:** `teleporttool`, `mouseteleport`, `clickteleport`,
  `gotocamera`, `clickfor`, `unclickfor`, `clicktype`. The client never decides where someone goes
- **Freecam extras:** `freecampos`, `freecamwaypoint`, `freecamgoto`, `freecamspeed`,
  `notifyfreecamposition`, `copyfreecamposition`
- **Other:** `flashback`, `dncycle`, `undncycle`, `esptransparency`, `breakloops`,
  `showwaypoints`, `hidewaypoints`, `clearwaypoints`, `cleargamewaypoints`, `appearanceid`,
  `copyappearanceid`, `agecheck`, `creatorid`, `copycreatorid`, `copyplaceid`, `copygameid`,
  `savelogs`, `chatlogswebhook`

### About Infinite Yield itself

`discord`, `guiscale`, `hideiy`, `showiy`, `keepiy`, `unkeepiy`, `togglekeepiy`, `addalias`,
`removealias`, `clraliases`, `removeplugin`, `reloadplugin`, `addallplugins`
