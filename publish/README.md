# Patchbay

**Hack the city.** A hacking mod for GTA VI story mode, by **@abyssalcurse**.

Point your phone at a car, a passer-by, a camera, an alarm panel, a safe or a cash machine, and take it over. Everything works on the keyboard and on a
controller, Xbox and PlayStation.

![Siphoning somebody's bank account on the street](images/game_people.jpg)

<table>
<tr><td width="50%"><img src="images/game_car.jpg" alt="Taking over a car"></td><td width="50%"><img src="images/game_camera.jpg" alt="Looking through the security camera of a bank"></td></tr>
<tr><td width="50%"><img src="images/game_kite.jpg" alt="Flying the Kite over a street"></td><td width="50%"><img src="images/game_atm.jpg" alt="Emptying a cash machine"></td></tr>
<tr><td width="50%"><img src="images/game_alarm.jpg" alt="Switching off the alarm of a pawn shop"></td><td width="50%"><img src="images/game_phone.jpg" alt="The app on the in-game phone"></td></tr>
</table>

## What you can hack

| | |
|---|---|
| **Cars** | Stall them, make them floor it and swerve, set off the alarm so that people come to look, drive them by remote control, blow them up, unlock parked ones and wipe their tracker |
| **People** | Siphon their bank account into yours, distract them, have the police come and arrest them, or order a hit |
| **Security cameras** | Look through any camera you see, zoom, and jump from one to the next. No camera around? Use a car's dashcam |
| **Shops** | Switch a shop's alarm and cameras off from the street, through the wall. Crack the code of its safe |
| **Cash machines** | Make them spit out their cash, and grab it before passers-by do |
| **The Kite** | Your own drone. Fly it, hack from the air, leave it hanging over a street. Its cell jammer keeps everyone around it from calling the police |
| **The app** | An app on your in-game phone that hacks everything in a circle around you, loses the police or blacks out the skyline |

Big hacks have a lock in front of them: five minigames, from turning wires to listening for the right digit of a safe. Beat the mark on the clock and the hack
is free. Hacking costs power, which comes back by itself, and leaves a trace: let it fill up and the police know where you are. You can switch that off.

![The five minigames](images/minigames.png)

## What you need

- GTA VI, story mode, game build **1.0.2.1**
- [**VISE**](https://github.com/letilav0/VISE) **0.9.8** or later, the script loader

**Single player only.** Do not take it online.

## Install

1. Close the game.
2. Unzip into the folder VISE is installed in, the one with `vise.log`. The `scripts` and `plugins` folders in the zip go onto the ones that are there. Nothing
   of VISE is replaced: all files of this mod are named `patchbay`.
3. Start the game. `vise.log` then has a line `patchbay: ... loaded`.

**Update** the same way. **Remove** it by deleting everything named `patchbay` in `scripts`, `scripts\lib` and `plugins`.

Without the plugin (`plugins\patchbay-panel.asi`) the rest still works, but shops' alarms cannot be switched off.

## Controls

| | Controller | Keyboard |
|---|---|---|
| Scanner | `LB` + d-pad left | hold `Z` |
| Pick a hack, run it | D-pad up / down, `A` | Arrows and `Enter`, or `1` - `9` |
| Next target | D-pad right / left | `T`, or arrows right / left |
| The app | The Patchbay tile on the phone | The tile, or `B` with the phone out |
| Launch the Kite, or go back to it | `Y` in the scanner | `U` |
| Fly it | Sticks, `LT` / `RT` down and up | `WASD`, `IJKL`, `Y` / `N` |
| Its jammer | `A`; `X` in the scanner while it hangs | `C` |
| Leave it hanging, pack it up | `B`, `Y` | `Backspace`, `U` |
| Remote drive | `RT`, `LT`, left stick; `B` lets go | `WASD`, `Backspace` |

What the buttons do right now is always on the screen. PlayStation buttons are shown by their own names. In the app under SETTINGS you can change how the scanner
opens, switch off the police trace, and more.

## Good to know

- **A crash guard.** What no other mod has done before is tried carefully: if the game goes down over it, Patchbay remembers and leaves it out from then on.
- **Radio calls.** When you call the police you hear dispatch and two units, with subtitles. The lines and the radio sound are ours, spoken by the voices built into
  Windows. To change them, edit and run `tools/make_sounds.js`. To switch them off: "Radio calls" in SETTINGS.
- **The plugin** only changes the shop whose alarm you switch off, in memory, and puts itself in front of the game's function that raises an alarm. It checks the
  game build first and does nothing on another one. Some virus scanners do not like any `.asi` file; its source is in `panel/`, with the script that builds it.
- **Other mods** that change shops' alarms, or use the same keys, can get in its way.
- Not everything has been tried in every place yet. If something does not work, look at the lines with `patchbay` in `vise.log` and send them along.

## A better looking Kite

By default the drone is put together from things of the game, the way a hacker would. There is a far more detailed model as an extra download,
`Patchbay-Kite-model`. The game needs it in its own format, which can only be made on your PC with two small files from your own copy of the game. A script does the
work, and its README says how. The model comes locked and is not in the source here: it is the work of @abyssalcurse, for Patchbay only.

![The drone](images/drone.jpg)

## Credits

Made by **@abyssalcurse**. The drone was made by @abyssalcurse with Meshy. The code was written with Claude Code (Anthropic's Claude Opus).

Runs on VISE by letilav0. See [CREDITS.md](CREDITS.md) for everyone whose findings are in it.

The code is under the MIT license, see [LICENSE](LICENSE). The drone model is not: you may use and share its download as part of Patchbay,
unchanged and for free, but not take it out, change it or put it anywhere else. For anything else, ask @abyssalcurse.

Patchbay is a fan project. It is not connected with Rockstar Games or Take-Two Interactive, and contains no files of the game.

portwatch-verify-dxotyo56lq4e
