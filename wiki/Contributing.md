![Contributing](images/header-contributing.svg)

This page is for everyone who wants to change Keystone itself: how to get the code, run the tests and see what you made.

You don't need any of this to use Keystone. To add a command to your own game, see [Adding commands](Adding-Commands.md).

## Something is wrong?

Open an [issue](https://github.com/DrewBokman/keystone-admin/issues). Say what you did, what happened, and what you expected. The server's output helps a lot. Leave out names of players and anything secret.

Did you find a way around the permissions or the anti-cheat? Don't write about it in public. [SECURITY.md](https://github.com/DrewBokman/keystone-admin/blob/main/SECURITY.md) says what to do instead.

## Get the code

1. Install [Rokit](https://github.com/rojo-rbx/rokit), which fetches the right version of each tool.
2. Get the code and the tools:

   ```sh
   git clone https://github.com/DrewBokman/keystone-admin.git
   cd keystone-admin
   rokit install
   ```

3. Run all checks:

   ```sh
   ./check.sh
   ```

The first run needs the internet, to get Roblox's types. `check.sh` is a shell script. On Windows, run it in WSL or Git Bash.

## What check.sh does

It is the same that runs for every pull request: formatting (StyLua), lints (Selene), types (luau-lsp), all tests (Lune), and the build (Rojo). It also fails when a generated file is out of date:

| After you changed | Run |
| --- | --- |
| a command | `lune run scripts/commands.luau` |
| a `require`, or added a module | `lune run scripts/parts.luau` |
| something in `src/Fragments` | `lune run scripts/fragments.luau` |

## The wiki

These pages are in the folder `wiki`. Change them there and not on the wiki itself, because every push to `main` that changes them puts them on the wiki again. `scripts/wiki.sh check` finds dead links and missing pictures, and [scripts/wiki-art](https://github.com/DrewBokman/keystone-admin/blob/main/scripts/wiki-art/README.md) draws the moving headers.

## Tests

Tests are in `Tests` and need no Studio. They run the real code in a simulated Roblox. For one file, or only the tests with a word in their name:

```sh
lune run Tests/API.spec.luau
lune run Tests/API.spec.luau wiki
```

What they can't show is physics, animations and real devices. Try those in Studio: run `rojo serve`, and connect with the Rojo plugin in an empty place.

## See the interface without Studio

The preview tool paints the real interface to pictures:

```sh
lune run Tests/Preview/capture.luau
lune run Tests/Preview/capture.luau panel
```

The first lists the scenes, and the second paints those with "panel" in their name into `Tests/Preview/out`. It needs Node.js with Playwright and its Chromium. [Its README](https://github.com/DrewBokman/keystone-admin/blob/main/Tests/Preview/README.md) has the rest.

## Where things are

| Folder | |
| --- | --- |
| `src/Features` | A folder for each feature, such as `Tsunami`, `Bots` or `Reports`, with all that belongs to it |
| `src/Server` | What decides and is used by many features |
| `src/Client` | The interface, and what many effects are made of |
| `src/Shared` | What both sides use |
| `src/Config.luau` | The settings that owners edit |
| `Tests` | The tests, the simulated Roblox and the preview tool |
| `docs` | The long references |

[docs/ARCHITECTURE.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/ARCHITECTURE.md) explains how it fits together, and has [a map of the features](https://github.com/DrewBokman/keystone-admin/blob/main/docs/ARCHITECTURE.md#where-things-are). Its part [Adding things](https://github.com/DrewBokman/keystone-admin/blob/main/docs/ARCHITECTURE.md#adding-things) says what a new command, setting, sound or effect needs.

## Add a feature

1. Make a folder in `src/Features` with the name of the feature.
2. Put its commands into `Server/Commands.luau` in it. The module returns a list, and Keystone loads it by itself. Look at `src/Features/Tornado` for a small one that has everything.
3. Put what players see into `Client`, and what both sides need into `Shared`. Nothing in `Server` ever gets to a player's device.
4. Require other modules by a path: `require("@Server/Effects")`, `require("@Client/Theme")`, `require("./Beside")`.
5. Run `lune run scripts/parts.luau` and `lune run scripts/commands.luau`.

## Before you open a pull request

1. Keep it to one thing.
2. Add a test for what you changed.
3. Run `./check.sh`, and see that nothing fails.
4. If it changes how something looks, add a picture from the preview tool or from Studio.
5. Say what you tried in Studio, and what you couldn't try.

Three rules for the code:

- **Never trust the device.** Whatever a client sends is checked on the server.
- **Text that people write for others goes through the filter,** with one a minute per person.
- **Leave copies alone.** `src/Server/Lumen` is copied from another project without changes. Changes to Dex are written down in [SOURCE.md](https://github.com/DrewBokman/keystone-admin/blob/main/src/Server/Dex/SOURCE.md).

Keystone is under the [MIT license](https://github.com/DrewBokman/keystone-admin/blob/main/LICENSE).

## See also

[All pages](Home.md#all-pages) · [How it works](How-It-Works.md) · [Credits](Credits.md)
