# SmartCape

An optional add-on for [Keystone](../../README.md): capes that move like cloth. A small skeleton in the cape falls,
swings and flutters, keeps its length, and stays out of the back and the legs.

Keystone doesn't contain any of it. Without the add-on `;cape` gives a plain cape of three strips that sways a little,
and there is no setting, no warning and nothing sent to players. With it, `;cape` and `;uncape` stay as they are.

It has not run in Roblox yet. The tests run it in a simulated Roblox, see [what to try](#to-try-in-studio).

## Install

1. Get `KeystoneSmartCape.rbxm` from the CI run, or build it here:
   `rojo build model.project.json -o KeystoneSmartCape.rbxm`.
2. In Studio, drag the file into the `Keystone` folder in ServerScriptService. It is a folder called `Addons` with
   `SmartCape` in it, and belongs next to `Config`. That is all.

Or have both in one file: `rojo build full.project.json -o Keystone.rbxm`. With `rojo serve`, use `test.project.json`
here. Keystone's own project takes away what it doesn't know, and so this folder too.

To have the best look, also do one of these. Until then the strips of the plain cape move like cloth, and the server's
output says why.

- **Turn on the Mesh / Image APIs.** The server then makes the mesh itself each time it starts. The switch is called
  "Allow Mesh / Image APIs" in Studio, under Experience Settings > Security, and "Enable Mesh / Image APIs" on the
  Creator Dashboard, under Configure > Settings.
- **Or upload the mesh once:**
  1. In Studio choose File > Import and pick `Cape.glb` from this folder.
  2. Set Rig Type to Custom and Scale Unit to Studs, leave the rest, and import.
  3. In the Explorer, open the imported model and the model in it. Select the MeshPart there and copy the number in its
     `MeshId`. The IDs of the models are other ones.
  4. Write it as `Mesh` in `SmartCape.Settings`. The mesh has to belong to whoever owns the experience.
  5. Delete the imported model from Workspace. Only the number is needed.

## Turn off or remove

`Enabled = false` in `SmartCape.Settings` keeps it out of the game: players get nothing of it. Deleting the `Addons`
folder removes it for good. Capes are plain again after the next start of the server in both cases.

| Setting | |
| --- | --- |
| `Enabled` | The switch for all of it, `true` or `false`. Anything else counts as `false`. |
| `Mesh` | The number of the uploaded mesh, or 0. |
| `Collisions` | Keeps capes out of the legs. |
| `MostCapes` | The most capes that move at once on a device, from 0. |

A setting that can't be used is reported in the server's output.

## What it costs

Every device moves the capes it sees by itself, and nothing is sent. How large a cape is on the screen decides how much
work it gets:

| | Skeleton | Updates | Kept out of |
| --- | --- | --- | --- |
| Close | 3 columns of 4 | 60 a second | back and legs |
| Farther | 1 column of 4 | 30 a second | back |
| Far | 1 column of 4 | 15 a second | back |
| Out of sight, over 150 studs away, or at rest | | none | |

A device whose player has picked the lowest graphics quality moves up to 16 capes and none of them with three columns,
touch devices up to 28 with 4 of those, others up to 40 with 12. Roblox doesn't tell scripts the quality while it is
automatic, so a weak phone starts with the numbers for touch. When the capes take longer than 0.4, 0.8 or 1 millisecond
of a frame for a while, fewer of them move. The player's own cape comes first. With reduced motion all of them sink down
and hang still.

Animations may put joints and bones back in any frame. A cape in sight that isn't moved in a frame is therefore looked at
once, and what it had is written again if it is gone.

## Files

| | |
| --- | --- |
| `src/init.luau` | What Keystone starts: puts the client and the mesh into what players get. |
| `src/Shape.luau` | The numbers of the mesh and its bones. After changing them, write `Cape.glb` anew. |
| `src/Mesh.luau` | Gets or makes the mesh on the server. |
| `src/Client/Solver.luau` | How the cloth moves. Knows no instances. |
| `src/Client/Levels.luau` | Which cape gets how much work. |
| `src/Client/Body.luau`, `Cloth.luau`, `Main.client.luau` | Reads the body, moves the bones, and runs it all. |
| `make-mesh.luau` | Writes `Cape.glb`: `lune run addons/SmartCape/make-mesh.luau`. |
| `test.project.json` | A place with Keystone and the add-on, for `rojo serve`. |

The tests are in `Tests/SmartCape`.

## To try in Studio

- The mesh the server makes: does it appear on a second device, the right way up, and do its bones move it?
- `Cape.glb` through the importer, with its number in `Settings`.
- R6, R15 and sizes from 0.5 to 3; walking, jumping, sitting, `;fly`, first person, `;invisible`, `;rainbow`.
- Teleports, respawns, and capes that stream out and in.
- Many capes on a weak phone with the MicroProfiler.

## Licence

MIT, the text is in `src/License.txt` and so in the model as well. The idea of moving bones like this comes from
[SmartBone](https://github.com/CelnakRBLX/SmartBone) and
[SmartBone 2](https://github.com/smartbone-org/SmartBone-2), both MIT. No code of theirs is used.
