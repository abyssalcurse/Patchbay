# Working on Patchbay

| Folder | What is in it |
|---|---|
| `patchbay.luau`, `lib/` | The mod, a VISE Luau script. It is written in the part of Luau that plain Lua also accepts, so that the tests can run it. `patchbay.luau` has to stay under the 262,144 bytes VISE takes |
| `patchbay_sounds/` | Sounds, made by `tools/make_sounds.js` (radio) and `tools/make_lock_sounds.js` (locks and app) |
| `panel/` | The plugin for shops' alarms, for several controllers and for the page in the pause menu with the keys, buttons and volumes, in C++. `build.ps1` builds and tests it with the Microsoft C++ build tools |
| `setup/` | `Patchbay SETUP.cmd` and the script behind it, which install, update and uninstall the mod. They lie at the top of the zip |
| `tests/` | A small fake city the mod runs in |

Tests, with Node.js, no game needed:

```
node tests/run.js
```

With the VISE bundle folder as an argument it also checks the name and form of every game call. `node tests/all.js <luau.exe> <VISE bundle folder>` runs all of it
in parts side by side, and on the real Luau engine too. `powershell -ExecutionPolicy Bypass -File tests/setup.ps1` tests the setup with pretend VISE folders. `ONLY="safe|cash" node tests/run.js` runs those with these words in their name.

`node tools/make_release.js` builds the downloads into `release/`. The Kite's detailed model is not in here: it is the work of @abyssalcurse and comes only as a locked
download.

A call into the game that goes wrong can close the game, so only those are used that VISE's notes or another mod show to work. The few others are tried under
guard: see `wheel.guarded`.
