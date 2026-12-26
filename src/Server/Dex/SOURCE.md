# Where Dex comes from

`Dex_Client` and `RemoteSpy.luau` are from New Dex, https://github.com/DrewBokman/NewDex, version 1.5.2.
`scripts/update-dex.sh` reads and rewrites the next line.

Commit: `9b3849912f74339699477501a3cae5c7d274ac31`

`scripts/update-dex.sh <checkout> --diff` shows every line that differs. `init.luau`, `Guard.luau` and
`ServerContext.luau` are Keystone's own, or have moved so far from New Dex that they are kept up by hand.

## Keystone's changes to the client

All files are `--!nonstrict`, end in `.luau` and have Keystone's formatting. The script does that. The rest, by file in
`Dex_Client/main_NewDex`:

- **`Core/Host`** is not part of New Dex. It is the only place that knows how Keystone names its remotes and
  windows.
- **`Stores/Server`**: everything goes through Keystone's `Request` and `Push`, and waits its turn below the server's
  allowance. What is sent for each instance of a selection at the same moment becomes one request, `Batch`. `Server.try`
  says why something failed: missing on the server, refused, or not possible.
- **`Actions/Instances`, `Stores/Properties`**: the server is asked first. This client only makes a change for itself
  when the server didn't refuse it, so nobody sees something that isn't so. Teleporting is always done by the server.
- **`Stores/Logs`, `Extensions/RemoteSpy/Store`, `Boot/Session`**: listen to the kinds `dexlog`, `dexspy` and
  `dexclose`. Messages have ids, so that none is shown twice. The Remote Spy doesn't listen to
  Keystone's remotes.
- **`Extensions/RemoteSpy`**: the switch "Keystone", for calls that the server reports with `Own`. They have no code, and a
  limit of their own in the list.
- **`init.client`, `Shell/LoadingScreen`, `Shell/Goodbye`, `Apps/Explorer/SelectionVisuals`**: display orders below
  1000, where Keystone's interface starts, also for the outline of selected UI. The script waits until all of the copy
  has arrived. No link to a chat server.
- **`Core/Input`, `Shell/Workspace/Screen`, `Components/Menu`**: shortcuts don't reach through Keystone's windows, and
  windows and menus of Dex don't open underneath Keystone's buttons.
- **`Shell/Workspace/init`**: `FloatSize` makes a window shorter if it has to stay below Roblox's buttons, so that its
  bottom doesn't leave a phone's screen. Windows are laid out again when Keystone's buttons come or go.
- **`Shell/Workspace/Keyboard`** is not part of New Dex. The floating window that someone types in goes above the
  on-screen keyboard, and back afterwards.
- **`Apps/Explorer/ClickToSelect`, `Apps/Explorer/init`**: clicks on Keystone's windows select nothing, and Escape that
  left a text box, such as the command bar, keeps the selection.
- **`Extensions/RemoteSpy/Format`**: a name with three `]` in a row can't end a comment in the code that repeats a call.
- **`Boot/Extensions`, `Boot/Windows`, `Apps/Settings`**: what Keystone's script editor needs, which is `Console.Write`,
  `AddSettingsListener`, and `AddUnloadCheck` with `true` once unloading was confirmed. Settings leaves out a section
  whose `Extension` this copy doesn't have.
- **`Data/Changelog`**: without what Keystone doesn't have.
- **`Theme/init`, `Theme/Sounds`**: comments. Sounds are set in `Config.Dex`.
- A few lines elsewhere for selene and the type checker: shadowed names and casts.

`Extensions/CodeExecution` is left out. Keystone's own is in `src/Features/Code/Server/Code/DexEditor` and only added
for people who may run code.

`RemoteSpy.luau` takes functions, `Send` and `Excluded`, instead of a remote and a set. Each player's calls have a share
of the limits for themselves (`SHARE`), and what scripts report without a list of arguments counts as none. `BeginOwn`
and everything called `Own` are for Keystone's own calls, which come from `OwnTraffic.luau`.

Not taken: `Api`, `Config`, ranks, chat commands, the plugin, the module and portable Dex, although the client still
has the code for the last one.

## Updating

1. `git clone https://github.com/DrewBokman/NewDex` next to Keystone, with its history, and `git checkout` the version.
2. `scripts/update-dex.sh ../NewDex`
3. Settle the files that it lists. Nothing in the client may send to the server except through `Stores/Server`, or
   change something before the server answered.
4. Look at the changes to New Dex's own server that it lists, above all to `Actions` and `ServerContext`: what the client
   sends and expects has to match `init.luau` and `ServerContext.luau` here. Keep the checks and limits.
5. Read the new entries in `Data/Changelog`, and leave out what Keystone doesn't have.
6. Look at `VERSION` in `init.client.luau`, and write the version above.
7. `./check.sh`, and look at Dex: `lune run Tests/Preview/capture.luau dex`.

`Tests/NewDex` has New Dex's tests for everything that was taken, changed where Keystone does something else.
`Tests/Dex*.spec.luau` are Keystone's.
