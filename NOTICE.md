# Third-party software

The model has these licences too, in `src/Licences.luau`.

## Dex

Keystone includes Dex, the explorer opened by `;dex`, in `src/Server/Dex`.

Dex was originally made by Moon (LorekeeperZinnia). It was rebuilt by DrewBokman, with contributions from
the people listed in its About window: SnowyShiro, karl-police, EasternBloxxer, xs4u and GuestDaProtogen.

Keystone's version was taken from [Adonis](https://github.com/Epix-Incorporated/Adonis) and changed to
use Keystone's permissions, remotes and logs. Adonis is distributed under the licence below.

## Flight

`src/Shared/Flight.luau` and `src/Client/Effects/Fly.luau` are based on the flight of Adonis as reworked by
Drew Bokman in [pull request 2236](https://github.com/Epix-Incorporated/Adonis/pull/2236): how it moves,
sweeps and leans, its input actions and how it works with server authority. They were changed to fit
Keystone's effects, commands and settings. Adonis is distributed under the licence below.

## Licence of Adonis

```text
MIT License

Copyright (c) 2016-2026 Sceleratis (https://github.com/Sceleratis), Epix Incorporated, and the Adonis Community.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Lumen

`src/Server/Lumen` is [Lumen](https://github.com/DrewBokman/Lumen), a compiler and virtual machine for Luau made by
Drew Bokman. The modules are unchanged copies of `dist/luau`, made by `scripts/update-lumen.sh`.

Lumen's commit: `5637e495dfb1a8352ea67c215c4c8e26b177bbd5`

```text
MIT License

Copyright (c) 2026 Drew Bokman

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The editor for code, in `src/Shared/CodeEditor`, `src/Shared/Luau` and `src/Server/Code/DexEditor`, comes from the
code execution plugin that DrewBokman made for Dex, and was changed to work in Keystone's interface as well.

## Ideas, without code

- Which commands are worth having was checked against
  [Infinite Yield](https://github.com/EdgeIY/infiniteyield) by EdgeIY (MIT). `docs/MIGRATION.md` lists them.
- How the command bar completes what you type follows Drew Bokman's
  [pull request 2234](https://github.com/Epix-Incorporated/Adonis/pull/2234) for Adonis.
- That a skeleton can move like cloth, in the optional `addons/SmartCape`, comes from
  [SmartBone](https://github.com/CelnakRBLX/SmartBone) and
  [SmartBone 2](https://github.com/smartbone-org/SmartBone-2) (both MIT). The solver there is Keystone's own.
