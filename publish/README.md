# Patchbay

**Hack the city.** A hacking mod for GTA VI story mode, by **@abyssalcurse**.

Point your phone at a car, a passer-by, a camera, an alarm panel, a safe or a cash machine, and take it over. Everything works on the keyboard and on a
controller: Xbox, PS5 (DualSense) and PS4 (DualShock 4), by cable or Bluetooth.

![The Spider climbs over a gate](images/spider_gate.webp)

<table>
<tr><td width="33%"><img src="images/spider_door.webp" alt="The Spider pushes the doors of a bank open"></td><td width="33%"><img src="images/spider_guard.webp" alt="The Spider knocks out a guard"></td><td width="33%"><img src="images/kite_gate.webp" alt="The Kite flies through an archway"></td></tr>
</table>

![Siphoning somebody's bank account on the street](images/game_people.jpg)

<table>
<tr><td width="50%"><img src="images/game_car.jpg" alt="Taking over a car"></td><td width="50%"><img src="images/game_camera.jpg" alt="Looking through the security camera of a bank"></td></tr>
<tr><td width="50%"><img src="images/game_kite.jpg" alt="Flying the Kite over a street"></td><td width="50%"><img src="images/game_atm.jpg" alt="Emptying a cash machine"></td></tr>
<tr><td width="50%"><img src="images/game_alarm.jpg" alt="Switching off the alarm of a pawn shop"></td><td width="50%"><img src="images/game_radar.jpg" alt="The radar of the app on the phone"></td></tr>
</table>

## What you can hack

| | |
|---|---|
| **Cars** | Stall them, make them floor it and swerve, set off the alarm so that people come to look, drive them by remote control, blow them up, unlock parked ones and wipe their tracker |
| **People** | Siphon their bank account into yours, distract them, have the police come and arrest them, or order a hit |
| **Security cameras** | Look through any camera you see, zoom, and jump from one to the next. No camera around? Use a car's dashcam |
| **Shops** | Switch a shop's alarm and cameras off from the street, through the wall. Crack the code of its safe |
| **Cash machines** | Make them spit out their cash, and grab it before passers-by do |
| **The Kite** | Your own drone. Fly it, hack from the air, leave it hanging over a street. Tag guards from above, as you do on foot, and keep them in sight and on the map. Its cell jammer keeps everyone around it from calling the police |
| **The Spider** | A second drone, on six legs. It walks up walls and along ceilings, jumps, pushes doors open, goes where the Kite does not fit, and hacks from there. Leave it hanging in a corner and come back to it later. Its needle knocks out whoever is right in front of it |
| **The app** | An app on your in-game phone with a live radar. Set how far a hack reaches, send it out, and watch it spread through the street. It also loses the police and blacks out the skyline |

![The app on the phone: the radar, a hack spreading out, tools and settings](images/app.png)

Big hacks have a lock in front of them: five minigames, from turning wires to listening for the right digit of a safe. Beat the mark on the clock and the hack
is free. Hacking costs power, which comes back by itself, and leaves a trace: let it fill up and the police know where you are. You can switch that off.

![The five minigames](images/minigames.png)

**Single player only.** Do not take it online.

## Install

### Before you start

- GTA VI, story mode, game build **1.0.2.1**
- [**VISE**](https://github.com/letilav0/VISE) **0.9.8** or later, installed and working. Its page explains how. Start the game once with it: if there is a file `vise.log` in its
  folder afterwards, it works.

### The easy way

1. **Download** `Patchbay-VERSION.zip` from the [newest release](https://github.com/abyssalcurse/Patchbay/releases/latest). Not "Source code": that is for modders.
2. **Close the game.**
3. **Right-click the zip, choose "Extract All..."**, and click Extract. A folder opens.
4. **Double-click `Patchbay SETUP.cmd`** in it and press Enter. It finds your VISE folder, shows it to you, and puts everything in its place. You have more than one runner? Then it lists them, and you type the number of
   the one you want. VISE has to be installed in it first.
5. **Start the game** and load your story.

Windows may say that it "protected your PC", because the script is not signed. Click **More info**, then **Run anyway**. It is plain text: open `patchbay_setup.ps1` in the editor to read what it
does. It touches only files of Patchbay, needs no administrator, and goes online only when you ask it for a newer version. You would rather not? By hand works just as well, see below.

**Update:** `Patchbay SETUP.cmd` is in your VISE folder now. Double-click it and type `2`: it gets the newest version from here, checks it, and installs it. Your settings stay. For another runner type `4`.

**Uninstall:** the same file, `3`. It first shows what it deletes, and asks about your settings.

### By hand

1. **Download** the zip and **close the game**, as above.
2. **Open your VISE folder.** It is the one with `vise.log`, `vise.ini` and `vise_core.dll` in it, and with the folders `plugins` and `scripts`.
3. **Open the zip** with a double click. You see two folders, `plugins` and `scripts`, the setup, and a few text files.
4. **Drag `plugins` and `scripts` into your VISE folder**, onto the ones that are there. Windows puts the files together. It does not delete anything, and nothing of VISE is replaced.

   Only these two, not a folder around them: then everything sits one folder too deep, and nothing happens in the game.
5. **Compare.** It should look like this:

   ```
   your VISE folder
   |-- vise.log, vise.ini, vise_core.dll, ...     (were there before)
   |-- plugins
   |   `-- patchbay-panel.asi
   `-- scripts
       |-- patchbay.luau
       |-- patchbay_sounds                        (a folder with sounds)
       `-- lib
           `-- patchbay_app.luau, patchbay_atms.luau, ...   (16 files that begin with patchbay_)
   ```
6. **Start the game** and load your story.

### Did it work?

Hold `Z`, or press `LB` + d-pad left on a controller: a green panel with your power comes up on the left. Aim at a car or a person, and the list of hacks opens. On your in-game
phone there is a new app, **Patchbay**.

Nothing? Open `vise.log` with the editor and search for `patchbay`. These two lines have to be there:

```
patchbay-panel: ... ready
patchbay: VERSION loaded; ...
```

### If something does not work

| What you see | What to do |
|---|---|
| No line with `patchbay` in `vise.log` | The files are in the wrong place, mostly one folder too deep. Run the setup again, or compare with the picture under "By hand" |
| A runner is not in the list of the setup | VISE is not installed in it yet, or its folder is far down in others: type `0` and pick it yourself |
| `vise.log` is missing, or has an old date | VISE itself does not start. Have a look at its page first |
| `no app`, `no cameras`, `no safes`, `no cash machines`, or a message "copy the whole lib folder" | Files are missing or old. Run the setup again, or copy the whole `scripts` folder again |
| "Needs the new patchbay-panel.asi" when you disarm an alarm | The plugin is missing or old. Some virus scanners take `.asi` files away: look into its quarantine, then copy `plugins` again |
| `this is not the game build 1.0.2.1` | Your game is another version. All but shops' alarms may still work |
| There is no Patchbay in the pause menu | It comes a few seconds after loading. If it stays away, the plugin is missing or older than 2.13: copy the `plugins` folder again. The keys and buttons are in the app too: SETTINGS, Controls |
| The page in the pause menu has no SOUND | The plugin or the scripts are older than 0.70.0. Run the setup again, or copy both folders |
| The pause menu has a second "Settings", and "Mods" and "Exit game" of Vice Patch are gone | That is Patchbay 0.69.0. Update to 0.69.1 or later |
| The scanner does not open | Put your phone away first. On a controller `LB` + d-pad left always works (`L1` on PlayStation), whatever is set |
| You cannot move, or open the phone, the map or the weapon wheel, or the game reacts late, but Patchbay still works | Update to 0.71.2 or later, both the `scripts` and the `plugins` folder. If it is still so, another mod may be doing the same: write `game_input_fallback = off` below `[vise]` in `vise.ini`, start the game again, and tell us with your `vise.log` whether that helped. Other mods may then not hear a PlayStation controller any more; if so, take the line out again |
| "Your controller's sticks do not work in Patchbay" | The plugin is not loaded: copy the `plugins` folder again. VISE before 1.0.0 only has room for a few plugins that run all the time, so if you have a lot of them, update VISE or take one out. Some virus scanners take `.asi` files away |
| The controller does nothing in Patchbay, but works in the game | Update both the `scripts` and the `plugins` folder, as controllers that earlier versions missed are found since 0.67. Then look for lines with `controller:` in `vise.log`: they say how yours is heard. If it says `only the game hears it`, buttons work but sticks do not. If you once wrote `game_input_fallback = on` into `vise.ini` because it said so here, take that line out again. If it says the buttons `count as keys`, switch off Steam Input for the game or its launcher |
| You have a lot of scripts, and Patchbay is not loaded | VISE runs only so many at once. In `vise.ini`, under `[luau]`, raise `max_scripts` |
| The game went down | Copy `vise.log` somewhere **before** you start again, as it is written anew each time, and send it with your report. Patchbay leaves out what it was just trying, so the next start should be fine |

Still stuck? [Open an issue](https://github.com/abyssalcurse/Patchbay/issues) and attach your `vise.log`. Look through it first: folder names in it can
contain your Windows user name.

### Update or remove by hand

To update, the same steps with the new zip. When Windows asks, choose **Replace the files in the destination**. Your settings stay.

To remove it, close the game and delete these, and only these:

- `plugins\patchbay-panel.asi`
- `scripts\patchbay.luau` and the folder `scripts\patchbay_sounds`
- in `scripts\lib`, the 16 files that begin with `patchbay_`. Leave the others: they belong to VISE and other mods
- `Patchbay SETUP.cmd` and `patchbay_setup.ps1`, if they are there
- your settings, if you like: `scripts\.data\patchbay.json`

## Controls

| | Controller | Keyboard |
|---|---|---|
| Scanner | `LB` + d-pad left | hold `Z` |
| Pick a hack, run it | D-pad up / down, `A` | Arrows and `Enter`, or `1` - `9` |
| Next target | D-pad right / left | `T`, or arrows right / left |
| The app | The Patchbay tile on the phone | The tile, or `B` with the phone out |
| In the app | D-pad picks, `A` runs, `LB` / `RB` change the page. On the radar, up / down sets how far a hack reaches | Arrows, `Enter`, `O` / `P` |
| Launch the Kite, or go back to it | `Y` in the scanner | `U` |
| Launch the Spider, or go back to it | press the right stick in the scanner | `G` |
| The Spider: walk, look, run, jump, needle | left stick, right stick, `RT`, `A`, `X` | `W` `A` `S` `D`, `I` `J` `K` `L`, `Left Shift`, `Space`, `R` |
| Fly it | Sticks, `LT` / `RT` down and up | `WASD`, `IJKL`, `Y` / `N` |
| Tag who is in its cross, or take the tag off | D-pad right | `T`, or arrow right |
| Its jammer | `A`; `X` in the scanner while it hangs | `C` |
| Leave it hanging, pack it up | `B`, `Y` | `Backspace`, `U` |
| Remote drive | `RT`, `LT`, left stick; `B` lets go | `WASD`, `Backspace` |

What the buttons do right now is always on the screen. On a PS5 or PS4 controller `L1` is `LB`, `R1` is `RB`, Cross is `A`, Circle is `B`, Square is `X` and Triangle is `Y`; the mod shows them by
their own names and signs.

**Change any key or button:** pick **Patchbay** in the pause menu, which opens a page like the game's own settings right there, or **Controls** in the app under SETTINGS. `Enter` or `A` on a line asks for a new one, `R` or `X` resets it. `LB` + d-pad left always opens the scanner, so you cannot lock yourself out.

**Volume:** the same page in the pause menu has **SOUND**, two times `RB` or `E` from KEYBOARD. Left and right make the dispatch radio, the hacks and the app louder or quieter, from 0 to 150 %, and you hear a sample of what you set.

In the app under SETTINGS you can also change how the scanner
opens, switch off the police trace, and more.

<table>
<tr><td width="19%"><img src="images/game_menu.jpg" alt="Patchbay in the pause menu"></td><td width="81%"><img src="images/game_keys.jpg" alt="The page for keys and buttons"></td></tr>
</table>

## Good to know

- **A crash guard.** What no other mod has done before is tried carefully: if the game goes down over it, Patchbay remembers and leaves it out from then on.
- **Radio calls.** When you call the police you hear dispatch and two units, with subtitles. The lines and the radio sound are ours, spoken by the voices built into
  Windows. To change them, edit and run `tools/make_sounds.js`. Louder, quieter or off: **SOUND** on Patchbay's page in the pause menu.
- **The plugin** only changes the shop whose alarm you switch off, in memory, and puts itself in front of the game's function that raises an alarm. It checks the
  game build first and does nothing on another one. Some virus scanners do not like any `.asi` file; its source is in `panel/`, with the script that builds it.
- **Other mods** that change shops' alarms, or use the same keys, can get in its way. With Vice Patch it shares the pause menu: Patchbay, Mods and Exit game stand side by side.
- Not everything has been tried in every place yet. If something does not work, see [If something does not work](#if-something-does-not-work).
- Without the plugin (`plugins\patchbay-panel.asi`) the rest still works, but shops' alarms cannot be switched off, a controller's sticks do nothing in Patchbay, and there is no page in the pause menu.

## Together with other mods

Checked on 2026-12-27 by searching their source for keys, hooks and files that Patchbay uses too, or by their description where it says so. They were not played together. Something wrong? [Open an issue](https://github.com/abyssalcurse/Patchbay/issues).

| Mod | Together with Patchbay |
|---|---|
| VISE's own menu, Kerosene | Fine. Both open with `RB` + d-pad left, so leave the scanner on `LB` + d-pad left |
| ViceHook with ViceMenu, Modmee Character Editor | Fine. Both open with `RB` + d-pad right |
| Homestead (description) | Fine. It opens with `H` or both sticks pressed, so do not set the scanner to `L3` + `R3` |
| Vice Patch | Fine. If you also have other mods with a line of their own in the pause menu, use Vice Patch 1.2.0 or later: before that its lines get lost then |
| NativeQuit, ExtendedShops, Leonida Outfitters | Fine. Their lines in the pause menu stand next to that of Patchbay |
| Bank Heist Mod | Fine. Both watch the same alarm call, and only the first gets it. `vise.log` then says `the alarm call is not where it should be`. Patchbay still switches off alarms in its other way |
| phone-kit | Fine since 0.71.4: what you type in its apps is not for Patchbay |
| Leonida Dispatch | On duty `LB` + d-pad left also refuses a call or ends a mission. Open the scanner with `Z` then |
| VICEHUSTLING (description) | `LB` + `A` is a deal there. Close the scanner first, or the `A` also runs a hack |
| HelpMe, SorryOfficer, lightbar | Nothing in common |
| GTA VI Spotify Radio, Real Brands, Glove Compartment, Fight Club VI, Mandy Love, Open All Interiors, Real Vehicles Pack (description) | Nothing in common found |

## Better looking drones

By default the Kite and the Spider are put together from things of the game, the way a hacker would. There are far more detailed models of both as an extra download,
`Patchbay-Drone-models`. The game needs them in its own format, which can only be made on your PC with two small files from your own copy of the game. A script does
the work, and its README says how. The models come locked and are not in the source here: they are the work of @abyssalcurse, for Patchbay only.

**You already have the detailed Kite?** The Spider's model is in the same download since 0.73.4, which was called `Patchbay-Kite-model` before. Unpack the new one over
your old folder, so that your two files stay in it, close the game, and run `drone\convert\MAKE_DRONE.cmd` once more, as you did the first time.

![The drone](images/drone.jpg)

## Credits

Made by **@abyssalcurse**. The drone was made by @abyssalcurse with Meshy. The code was written with Claude Code (Anthropic's Claude Opus).

Runs on VISE by letilav0. See [CREDITS.md](CREDITS.md) for everyone whose findings are in it.

The code is under the MIT license, see [LICENSE](LICENSE). The drone model is not: you may use and share its download as part of Patchbay,
unchanged and for free, but not take it out, change it or put it anywhere else. For anything else, ask @abyssalcurse.

Patchbay is a fan project. It is not connected with Rockstar Games or Take-Two Interactive, and contains no files of the game.

portwatch-verify-dxotyo56lq4e
