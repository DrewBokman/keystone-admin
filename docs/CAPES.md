# Capes

`;cape` puts a cape on players that moves like cloth. A small skeleton in it falls, swings and flutters, keeps its
length, and stays out of the back and the legs. There is nothing to install. If the old add-on `SmartCape` is still in a
folder `Addons`, delete it. Keystone doesn't start it, so capes are never moved twice.

Everyone decides how capes look on their own screen, with `;capes`. Staff can do it on the Settings page of the panel too.
It changes all capes there at once, nobody else sees a difference, and Keystone remembers it. Until somebody chooses, capes
follow their graphics quality: simple at the lowest, smooth above it. How detailed they are follows it either way, see
[the graphics quality](#the-graphics-quality).

| | |
| --- | --- |
| `;capes smooth` | Like cloth, with a mesh and a skeleton. What people start with. |
| `;capes simple` | Three strips that sway a little, for a fraction of the work. What people at the lowest graphics quality start with. |

It has not been verified in Roblox yet. The tests run it in a simulated Roblox, see [what to try](#to-try-in-studio).

## The mesh

The mesh comes from one of two places. The server gets it when the first cape is put on, and until then, or if both
fail, capes are the three strips, moving like cloth. The server's output has one line when something is wrong. It tries
everything three times, and again with the next cape that is put on at least a minute later.

- **An uploaded mesh**, whose number is `Config.CapeMesh`. It has to belong to whoever owns the experience, or be shared
  with it:
  1. In Studio choose File > Import and pick `assets/Cape.glb`.
  2. Set Rig Type to Custom and Scale Unit to Studs, leave the rest, and import.
  3. In the Explorer, open the imported model until you find the **MeshPart**. Select it and copy the number in its
     **`MeshId`**. "Copy asset ID" in the importer or the Toolbox gives the ID of the *model*, which is another number and
     doesn't work.
  4. Write the number into `Config.CapeMesh`, and delete the imported model from Workspace.
- **A mesh that the server makes**, each time it runs, when `Config.CapeMesh` is 0 or can't be used. For that, turn on
  "Allow Mesh / Image APIs" in Studio under Experience Settings > Security. On the Creator Dashboard it is called "Enable
  Mesh / Image APIs", under Configure > Settings. The owner of the experience has to be ID-verified for that.

Each device then loads the mesh itself, and shows the strips until it has it with its bones. When you see strips although
the server said nothing, look at the output of the device, which says why, and tries again every minute. Your own `;capes`
may also be simple, or you haven't chosen and your graphics quality is at its lowest.

## The graphics quality

Capes adjust to the graphics quality that each player set in the Roblox menu, while they move the slider. Nothing jumps
or starts over. A cape that gets less than before sinks down or goes on with fewer updates. Only the style waits until
the slider has stood still for 0.3 seconds, because all meshes have to be made or taken away then.

| | Quality 1 | 2 and 3 | 4 to 6 | 7 and 8 | 9 and 10 |
| --- | --- | --- | --- | --- | --- |
| Style until you choose | simple | smooth | smooth | smooth | smooth |
| **Smooth:** capes that move | 12 | 24 | 40 | 50 | 60 |
| of these at least reduced | 4 | 12 | 32 | 40 | 50 |
| of these full | 0 | 3 | 12 | 20 | 30 |
| Updates a second: low, reduced, full | 15, 30 | 15, 30, 60 | 15, 30, 60 | 20, 30, 60 | 30, 60, 60 |
| of the four closest, on a faster screen | | | | | 120 |
| Move up to, in studs | 80 | 110 | 150 | 190 | 250 |
| Reduced from about, in studs | 45 | 50 | 65 | 90 | 125 |
| Full from about, in studs | | 25 | 33 | 45 | 65 |
| Legs count for capes of others | no | no | full | full | full and reduced |
| Most time in a frame, in milliseconds | 0.3 | 0.6 | 1 | 1.25 | 1.5 |
| **Simple:** capes that sway | 4 | 8 | 12 | 20 | 30 |
| Updates a second | 20 | 30 | 30 | 30 | 60 |
| Up to, in studs | 40 | 50 | 60 | 90 | 120 |

Phones and tablets have the same steps with less in them:

| | Quality 1 | 2 and 3 | 4 to 6 | 7 and 8 | 9 and 10 |
| --- | --- | --- | --- | --- | --- |
| **Smooth:** capes that move | 10 | 18 | 28 | 32 | 36 |
| of these at least reduced | 3 | 7 | 12 | 16 | 20 |
| of these full | 0 | 2 | 4 | 6 | 8 |
| Updates a second: low, reduced, full | 15, 30 | 15, 30, 60 | 15, 30, 60 | 15, 30, 60 | 20, 30, 60 |
| Move up to, in studs | 80 | 110 | 150 | 170 | 190 |
| Legs count for capes of others | no | no | full | full | full |
| Most time in a frame, in milliseconds | 0.3 | 0.5 | 0.8 | 0.9 | 1 |
| **Simple:** capes that sway | 4 | 8 | 12 | 14 | 16 |
| Updates a second | 20 | 30 | 30 | 30 | 30 |
| Up to, in studs | 40 | 50 | 60 | 70 | 80 |

The distances are for a body of normal size and the usual field of view. What really counts is how large a cape is on the
screen.

**Automatic.** Scripts can't read what Roblox chose. Capes then start with the step for 4 to 6 and go by how smoothly the
game runs while there are capes:

- One step less after about 4 seconds with fewer than 45 uneven frames, or with fewer than 27 of any kind. The style
  stays smooth.
- One step more after 20 good seconds, on computers up to the step for 7 and 8, on phones and tablets no further than the
  step they started with. When that turns out to be too much again within 40 seconds, the next try waits twice as
  long, up to about ten minutes. A game that is slow for a moment every few minutes gets its detail back each time.
- An even 30 frames a second is a limit and not a weak device, so it takes nothing away. A single hitch doesn't either,
  and frames don't count while another window is in front.

## What it costs

Every device moves the capes it sees by itself, and nothing is sent. The style that isn't chosen does nothing at all, and
without capes nothing runs.

**Smooth.** How large a cape is on the screen decides how much work it gets, and the quality from what size on:

| | Skeleton | Kept out of |
| --- | --- | --- |
| Full | 3 columns of 4 | back and legs |
| Reduced | 1 column of 4 | back, and legs at the highest quality |
| Low | 1 column of 4 | back |
| Out of sight, too far away, or at rest | not moved | |

When the capes take longer than the time in the table for a while, fewer of them move. On fast screens they get no more
than a tenth of a frame. The player's own cape comes first, always stays clear of the legs, and never gets less because
time is short.

With reduced motion, capes sink down and hang still in both styles and at every quality.

| Bones and joints written in a frame, at 60 frames a second | Quality 1 | 2 and 3 | 4 to 6 | 7 and 8 | 9 and 10 |
| --- | --- | --- | --- | --- | --- |
| Smooth, 1 cape | 2 | 12 | 12 | 12 | 12 |
| Smooth, 40 capes on a computer | 16 | 66 | 192 | 280 | 400 |
| Smooth, 40 capes on touch | 13 | 45 | 80 | 108 | 141 |
| Simple, 1 cape | 1.5 | 1.5 | 1.5 | 1.5 | 3 |
| Simple, 40 capes on a computer | 4.5 | 12 | 18 | 30 | 90 |

Animations may put joints and bones back in any frame. A cape in sight that isn't moved in a frame is therefore looked at
once, and what it had is written again if it is gone.

## Files

| | |
| --- | --- |
| `src/Features/Looks/Server/Commands.luau` | The cape command. Makes the strips. |
| `src/Features/Capes/Server/CapeMesh.luau` | Gets or makes the mesh. |
| `src/Features/Capes/Shared/CapePart.luau` | Loads a mesh and checks that it can be a cape, on the server and on every device. |
| `src/Features/Capes/Shared/CapeShape.luau` | The numbers of the mesh and its bones. After changing them, run `lune run scripts/cape-mesh.luau` to write `assets/Cape.glb` anew, and upload it. |
| `src/Features/Capes/Client/Stores/CapeStyle.luau` | Which style this device shows. |
| `src/Features/Capes/Client/Capes/init.luau` | Finds the capes and hands each to one style. |
| `src/Features/Capes/Client/Capes/Simple.luau` | The simple style. |
| `src/Features/Capes/Client/Capes/Smooth.luau` | The smooth style, with `Mesh` for loading the mesh, `Solver` for how the cloth moves, and `Cloth` for the bones. |
| `src/Features/Capes/Client/Capes/Detail.luau` | Which step of detail this device has now, for both styles. |
| `src/Features/Capes/Client/Capes/Levels.luau` | The numbers of the steps, and how much work each cape gets. |
| `src/Features/Capes/Client/Capes/Pace.luau` | Finds a step by how smoothly the game runs, while the quality is automatic. |
| `src/Features/Capes/Client/Capes/Body.luau` | Reads the body and the strips, for both. |

## To try in Studio

Start with `;capes smooth`, so that the graphics quality doesn't decide which style you see.

- `;cape me` with `Config.CapeMesh` as it is: do both outputs, server and client, stay quiet? Is the cape the right way up?
- Whether the bones bend the mesh is the one thing that no script can find out. If the cape is a stiff board, run this in
  the command bar, in the view of the client. The whole cape has to float three studs behind the back, also while walking:
  ```lua
  local mesh = game.Players.LocalPlayer.Character.KeystoneCape.CapeMesh game:GetService("RunService").PreRender:Connect(function() mesh.KeystoneCape_Top.Transform = CFrame.new(0, 0, 3) end)
  ```
- The same with `Config.CapeMesh = 0` and the Mesh / Image APIs on, with two players, and in the published experience.
- `;capes simple` and `;capes smooth` while walking and while spinning around: does anything jump or flash?
- The graphics quality, in the published experience, because Studio has settings of its own for that. Without having
  chosen a style, set it to manual and drag the slider from one end to the other and back while walking next to others
  with capes: does the cloth change at once, without a jump or a flash? At the lowest it turns into strips. Then the same
  with `;capes smooth`, where it never does.
- Whether scripts see the slider while it moves. In the view of the client:
  ```lua
  local s = UserSettings():GetService("UserGameSettings") s:GetPropertyChangedSignal("SavedQualityLevel"):Connect(function() print(s.SavedQualityLevel) end)
  ```
- Automatic quality on a weak phone, on one with a battery saver that allows 30 frames, and on a good computer.
- The highest quality on a screen with 120 or more pictures a second, with one cape and with many.
- With streaming on, someone with a cape goes far away and comes back.
- R6, R15 and sizes from 0.5 to 3; walking, jumping, sitting, `;fly`, first person, `;invisible`, `;rainbow`.
- Teleports and respawns.
- Many capes on a weak phone with the MicroProfiler, in both styles, at the lowest and the highest quality.
