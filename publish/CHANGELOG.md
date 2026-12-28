# Changelog

## 0.73.5
- **The setup tells you about the Spider's model** if you have made the detailed Kite, but not the detailed Spider yet, and how to get it.
- When you uninstall and have the models deleted too, those of the Spider go as well. Until now they stayed.
- Only the setup has changed.

## 0.73.4
- **The Spider: a second drone, on six legs.** It walks up walls and along ceilings, over cars and up stairs, runs, and jumps one and a half metres high. A wall it jumps at it grabs hold of. **Doors it pushes open:** walk into one, and it swings open away from the Spider. Locked ones stay locked, and it climbs them like a wall. For doors you need VISE 1.1.0 or newer. The first door of a kind it does not know yet stops the picture for a moment, up to half a second, once. Hack from it as from the Kite, leave it hanging in a corner, and go back to it later. Launch it with `G`, by pressing the right stick in the scanner, or from the app.
- **Its needle** knocks out whoever is right in front of it for 20 seconds, guards too: `X` or `R`. At somebody's feet it does not matter which way the Spider looks. Never you.
- The optional models now have one for the Spider too: run `MAKE_DRONE.cmd` again. Without it the Spider is built from things of the game, like the Kite. `-Runner` takes the folder of any runner now.
- If you have changed your keys or buttons, the Spider's make room for yours. All of them can be changed.
- There are two more files in `scripts\lib`, `patchbay_crawler.luau` and `patchbay_spider.luau`: copy the whole folder if you update by hand.

## 0.71.9
- **Squad cars drive off properly.** They leave as a part of the traffic now, with the game's own driving, and get themselves free when they are stuck. Until now one could stay in the middle of the road for good. Cars of a drive-by get the same.
- **Every officer uses their own door.** The second one walks around the car to the passenger's side. Before, both got in at the driver's.
- **No more standing about after an arrest.** Once the cuffs are on, everybody sets off at once. A suspect who stays on their knees is helped up, one who does not follow is sent to the car, and the officers go to their own doors meanwhile.
- **No more run, stop, run:** on the way to somebody and back to the car, officers and suspect go in one go, and stay together by how fast each of them goes.
- **The squad car gets closer.** Whoever you call the police on stays where they are, with a look at their phone, instead of walking away from where the car is going. If the driver falls out on the way they are put back in; before, the car stopped there, however far off.
- An officer who cannot get through to the suspect comes from another side.
- **At the car everybody gets in at the same time.** The suspect takes the back door on the side they come from, the officer with them the front door next to it, and the other one goes around. Whoever is at the wheel then drives.
- **Nobody else rides along.** A passer-by, or a friend of the suspect, who gets into the squad car is sent out again, and its doors are locked once everybody is in. You may sit in it: the officer takes the back seat then, and if you take the wheel, the car is yours.
- There is one more file in `scripts\lib`, `patchbay_custody.luau`: copy the whole folder if you update by hand.
- Only the scripts have changed. `patchbay-panel.asi` is still 2.15.

## 0.71.4
- **Gets along better with other mods.** While VISE's own menu or an app of phone-kit is open, Patchbay ignores all keys and buttons, so typing there no longer opens the scanner, the app or the Kite.
- `U` no longer launches the Kite while you have your phone out. From the app it still does.
- If you open the scanner or the app with buttons that a well-known mod also uses, or give a key to Patchbay that one has, it says so when you set it. `RB` + d-pad left opens VISE's menu and Kerosene too, for example.
- The README has a list of popular mods and how they go together with Patchbay.
- Only the scripts have changed. `patchbay-panel.asi` is still 2.15.

## 0.71.3
- **The setup asks which runner:** with more than one on your PC, `Patchbay SETUP.cmd` lists them by name, Vodka or Tequila for example, with the Patchbay each one has, and you pick. Until now it went on with the one it knew, and never showed a runner that VISE had not run with yet.
- When it is done, `R` takes you back to the list, for the next one. In the menu it is `4`.
- Nothing else has changed: the mod itself is that of 0.71.2.

## 0.71.2
- **Presses that come late or get lost while Patchbay runs:** if its plugin was not loaded, 0.71.1 still had VISE look for your controller, and that could take presses away from the game. Now it never does. Without the plugin a controller's buttons still work in Patchbay, its sticks do not, and the game tells you that the plugin is missing.
- **Cash machines** say how much you have with every bundle you pick up, not only when the last one is gone.
- **Squad cars come with siren and lights** when you call the police on somebody. The game call used for it until now did nothing.
- **Passers-by no longer get arrested too** when you call the police on somebody next to them. People in this game give themselves up when police with drawn guns are close; now those around are told not to, and whoever kneels all the same gets up again and runs.
- Checked against VISE 1.1.0: its source, and all tests with its libraries.
- Only the scripts have changed. `patchbay-panel.asi` is still 2.15.

## 0.71.1
- **Could not move, or open the phone or the map, while Patchbay went on working?** This is for you. To find controllers, Patchbay had VISE look for one all the time, and where none was found, VISE read the input that was meant for the game. This could happen to anybody without an Xbox controller connected. Patchbay now reads controllers from Windows itself and leaves the game's input alone.
- It also no longer looks at every key all the time, which could take presses away from other mods, and VISE's keyboard plugin no longer takes a controller that lies around for one in your hands.
- A button that hangs can no longer keep the phone, jumping and sprinting blocked after the scanner is closed.
- If you wrote `game_input_fallback = on` into `vise.ini` because Patchbay's log or README said so, take that line out again. That advice was wrong.
- `patchbay-panel.asi` is 2.15: copy both folders if you update by hand.

## 0.71.0
- **The Kite tags people:** fly it, get a guard in the cross and press D-pad right, as you do on foot in the game (`T` or arrow right on the keyboard). They get a white marker over the head and a white dot on the map that goes along with them. The tags stay when you leave the Kite, so you can scout a bank from the air and then walk in. The same press takes a tag off again.
- The game's own tags work as before.
- There is one more file in `scripts\lib`, `patchbay_tags.luau`: copy the whole folder if you update by hand.

### Volume controls (0.70.0)
- **Volume controls in the pause menu:** pick Patchbay there and go to SOUND. The dispatch radio, the sounds of the hacks and those of the app each have their own, from 0 to 150 %, and Radio Calls can be switched off there too. Left and right change a volume, on a controller, the keyboard or with the mouse, and you hear a sample as loud as you set it.
- At 0 the radio is silent and the subtitles stay.
- `patchbay-panel.asi` is 2.14: copy both folders if you update by hand.

## 0.69.1
- **With Vice Patch installed, its "Mods" and "Exit game" are back in the pause menu.** Patchbay 0.69.0 had pushed them out and left a second, dead "Settings" there. Now all of them stand side by side.
- **`Patchbay SETUP.cmd`** installs, updates and uninstalls the mod with a double click. By hand works as before.
- On a PlayStation controller the page for keys and buttons says `L1` in its last line too, not `LB`.
- `patchbay-panel.asi` is 2.13: copy both folders if you update by hand.

## 0.69.0
- **Change keys and controller buttons right in the pause menu:** pick Patchbay there, and the page opens in the look of the game's own settings, for keyboard and controller. It is in the app too, under SETTINGS, Controls. A key that is taken changes places with the old one, and all hints on the screen follow. `LB` + d-pad left always opens the scanner.
- One more file in `scripts\lib`, `patchbay_keys.luau`, and a new plugin, `patchbay-panel.asi` 2.12: copy both folders when you update.

### PS5 and PS4 controllers (0.67.0)
- **PS5 and PS4 controllers:** DualSense, DualSense Edge and DualShock 4 work by cable and Bluetooth, sticks and triggers included, whatever the launcher does with them. The screen shows Cross, Circle, Square and Triangle as signs, and L1 to R3 by name.
- With an Xbox and a PlayStation controller connected both work, and the names follow the one you use.

### Controllers (0.66.1)
- **Controllers that did nothing in Patchbay, although the game followed them, work now:** those that only the game hears, as some launchers do with PlayStation ones; an Xbox controller while a PlayStation one is connected too; and any controller while a key or mouse button is held, or while Steam Input sends keys along with the buttons.
- `vise.log` says how your controller is heard, and what to try if part of it is not.
- PlayStation controllers that reach the game that way get their own button names.
- Update the `plugins` folder too: `patchbay-panel.asi` is new.

### The new app (0.66.0)
- **The app is new.** NEARBY has a live radar of the cars and people around you, police and guards in red. Left and right pick a hack, up and down set how far it reaches, and a smaller circle costs less power.
- Hacks from the app spread out from you like a wave: the nearest car is hit first, the furthest a second later. You see it on the radar and in the street.
- TOOLS are tiles that show how things stand, SETTINGS are switches. Icons, sounds, and a button that says what a press does, or why it does nothing.
- In the app the d-pad no longer changes the page: that is `LB` / `RB`, or `O` / `P` on the keyboard.
- More than a hundred new first and last names, most of them common in Florida, and many new jobs and habits.
- There is one more file in `scripts\lib`, `patchbay_app.luau`: copy the whole folder when you update.

## 0.65.3
- A car without a driver of its own no longer swings back and forth in a dip of the road after Accelerate, Swerve or Take the wheel. It comes to rest and stays there.
- A car that cannot get going, because something is in front of it, is left alone after a few seconds.
- The frame around a cash machine or a safe sits around it, not on the ground under it, and that is where you aim.
- What is in plain sight goes before a car behind the wall, for cash machines and safes too.
- A line that stuck out of its window is shorter.

## 0.65.2
- Cars come to a stop after Accelerate, Swerve and Take the wheel. Before, one without a driver of its own could roll on for ever.
- First public release.

## 0.65
- **Cash machines** spit out their cash. Walk over it to pick it up, before passers-by do.
- Siphon and Recharge go through the game's own bank, so paying with BuckMe keeps working afterwards.

## 0.64
- **Safes** with a keypad can be cracked, with a minigame of their own.

## 0.62 - 0.63
- **Cell jammer** for the Kite: nobody around it can call the police, the shop itself included.

## 0.56 - 0.61
- **Alarm panels**: switch a shop's alarm and cameras off from afar, also through walls.
- All connected Xbox controllers work, not only the first.

## Before
- The scanner, the phone app, hacks for cars and people, security cameras, the Kite, four minigames, police arrests and hits.
