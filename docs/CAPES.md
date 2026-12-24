# Capes

`;cape` puts a cape on players that moves like cloth. A small skeleton in it falls, swings and flutters, keeps its
length, and stays out of the back and the legs. There is nothing to install. If the old add-on `SmartCape` is still in a
folder `Addons`, delete it. Keystone doesn't start it, so capes are never moved twice.

Everyone decides how capes look on their own screen, with `;capes`. Staff can do it on the Settings page of the panel too. It changes all
capes there at once, nobody else sees a difference, and Keystone remembers it.

| | |
| --- | --- |
| `;capes smooth` | Like cloth, with a mesh and a skeleton. What people start with. |
| `;capes simple` | Three strips that sway a little, for a fraction of the work. What people at the lowest graphics quality start with. |

It has not run in Roblox yet. The tests run it in a simulated Roblox, see [what to try](#to-try-in-studio).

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

## What it costs

Every device moves the capes it sees by itself, and nothing is sent. The style that isn't chosen does nothing at all.

**Smooth.** How large a cape is on the screen decides how much work it gets:

| | Skeleton | Updates | Kept out of |
| --- | --- | --- | --- |
| Close | 3 columns of 4 | 60 a second | back and legs |
| Farther | 1 column of 4 | 30 a second | back |
| Far | 1 column of 4 | 15 a second | back |
| Out of sight, over 150 studs away, or at rest | | none | |

A device at the lowest graphics quality moves up to 16 capes and none of them with three columns, touch devices up to 28
with 4 of those, others up to 40 with 12. Roblox doesn't tell scripts the quality while it is automatic, so a weak phone
starts with the numbers for touch. When the capes take longer than 0.4, 0.8 or 1 millisecond of a frame for a while, fewer
of them move. The player's own cape comes first.

**Simple.** The 12 nearest capes within 60 studs sway, 4 at the lowest graphics quality, 30 times a second.

With reduced motion, capes sink down and hang still in both styles.

| Bones and joints written in a frame | 1 cape | 40 capes |
| --- | --- | --- |
| Smooth, computer | 12 | 192 |
| Smooth, touch | 12 | 80 |
| Smooth, lowest quality | 2 | 20 |
| Simple | 1.5 | 18, or 6 at the lowest quality |

Animations may put joints and bones back in any frame. A cape in sight that isn't moved in a frame is therefore looked at
once, and what it had is written again if it is gone.

## Files

| | |
| --- | --- |
| `src/Server/Commands/Looks.luau` | The cape command. Makes the strips. |
| `src/Server/Services/CapeMesh.luau` | Gets or makes the mesh. |
| `src/Shared/CapePart.luau` | Loads a mesh and checks that it can be a cape, on the server and on every device. |
| `src/Shared/CapeShape.luau` | The numbers of the mesh and its bones. After changing them, run `lune run scripts/cape-mesh.luau` to write `assets/Cape.glb` anew, and upload it. |
| `src/Client/Stores/CapeStyle.luau` | Which style this device shows. |
| `src/Client/Capes/init.luau` | Finds the capes and hands each to one style. |
| `src/Client/Capes/Simple.luau` | The simple style. |
| `src/Client/Capes/Smooth.luau` | The smooth style, with `Mesh` for loading the mesh, `Solver` for how the cloth moves, `Levels` for how much work each cape gets, and `Cloth` for the bones. |
| `src/Client/Capes/Body.luau` | Reads the body and the strips, for both. |

## To try in Studio

Start with `;capes smooth`, so that the graphics quality doesn't decide.

- `;cape me` with `Config.CapeMesh` as it is: do both outputs, server and client, stay quiet? Is the cape the right way up?
- Whether the bones bend the mesh is the one thing that no script can find out. If the cape is a stiff board, run this in
  the command bar, in the view of the client. The whole cape has to float three studs behind the back, also while walking:
  ```lua
  local mesh = game.Players.LocalPlayer.Character.KeystoneCape.CapeMesh game:GetService("RunService").PreRender:Connect(function() mesh.KeystoneCape_Top.Transform = CFrame.new(0, 0, 3) end)
  ```
- The same with `Config.CapeMesh = 0` and the Mesh / Image APIs on, with two players, and in the published experience.
- `;capes simple` and `;capes smooth` while walking and while spinning around: does anything jump or flash?
- With streaming on, someone with a cape goes far away and comes back.
- R6, R15 and sizes from 0.5 to 3; walking, jumping, sitting, `;fly`, first person, `;invisible`, `;rainbow`.
- Teleports and respawns.
- Many capes on a weak phone with the MicroProfiler, in both styles.
