<p align="center"><img src="docs/logo.png" width="128" alt="ClearView icon"></p>

# ClearView

Hides your action bars, and any other part of the screen you pick, until you need them: in combat, under the pointer, when you press a key, when you are hit or healed, or when you type or get a message.

Made for **World of Warcraft: Forever** (interface 16001).

## Features

- **Pick what hides.** The settings window lists 32 parts of the screen in 9 groups. Tick a part, a whole group, or everything. The action bars are ticked to start with.

  | Group | Parts |
  |---|---|
  | Action Bars | Main Bar, Bars 2 to 8, Stance Bar, Pet Bar, Totem Bar, Controller Bars |
  | Unit Frames | Player, Pet Frame, Target, Focus, Party, Raid |
  | Buffs and Debuffs | Buffs, Debuffs |
  | Combat Tools | Cooldown Manager, Swing Timers, Damage Meter |
  | Chat | Chat Windows, Chat Buttons |
  | Minimap | Minimap, Group Finder Eye |
  | Quests | Quest Tracker |
  | Menu and Bags | Micro Menu, Bag Bar |
  | Status Bars | Experience Bar, Reputation Bar |

- **One switch.** Right-click the minimap button to turn hiding on or off.
- **They come back when you need them:**
  - **in combat** (on by default), and for a few seconds **after a fight** if you like;
  - while the game's **Edit Mode** is open;
  - **under the pointer**: a hidden part shows while you point at it, then hides again 2 seconds after the pointer leaves (you can change the delay);
  - **on a key press**: a hidden bar shows when you press a key bound to one of its buttons, then hides again 3 seconds after your last press (you can change the delay). With a **controller**, only the group of buttons you are using shows: the right trigger's group while you hold the right trigger, the left trigger's with the left, the bottom group with both, the top group with neither (its Interact, Inspect, Back and Jump buttons do not count);
  - **on a hit or heal**: out of combat, a hidden **Player** frame shows when you are hit, healed, or given mana (or rage or energy) by something, and a hidden **Pet Frame** when your pet is. It hides again 5 seconds after the last one (you can change the delay). Health and mana that come back on their own do not count;
  - a hidden **chat** shows **while you type** and for 10 seconds **after a new message**. You choose whether player messages, the game's messages (and other addons') or your typing count, and how long it stays.
- **Test (5 s)** hides the captured parts for five seconds, so you can see what it looks like.
- **Settings for all characters, or one.** At the top of the settings window, **Settings for** picks **All characters** (the same settings on every character of your account, as before) or **This character**: that character keeps its own, starting as a copy of the shared ones. What is captured, when things come back and the minimap button's place all follow the choice.
- The settings window is in the game's own style. **Drag its bottom right corner** to make it bigger or smaller; it remembers its size.

## Install

- From **CurseForge**: install it for the **Forever** game version.
- From **GitHub**: download `ClearView-<version>.zip` from the [Releases](https://github.com/antleredoak/ClearView/releases) page and unzip it into the folder below.
- By hand: put the `ClearView` folder in `World of Warcraft\_forever_\Interface\AddOns`, then start the game (or restart it if it was running).

## Use

- **Click** the minimap button for the settings; **right-click** it to turn hiding on or off. Drag it to move it around the minimap.
- About five seconds after your first login, one line in chat tells you this.

### Commands

`/cv` or `/clearview`:

| Command | What it does |
|---|---|
| `/cv` | Opens the settings window |
| `/cv on`, `off`, `toggle` | Turns hiding on or off |
| `/cv test` | Hides the captured parts for 5 seconds |
| `/cv add <part>`, `remove <part>` | Captures a part, a group or `all`, or lets it go |
| `/cv list` | Names every part and group, captured ones in green |
| `/cv combat on`, `off` | Captured parts show in combat, or stay hidden |
| `/cv combat stay <seconds>` | How long they stay after a fight: 0, 2, 5, 10, 20 or 30 |
| `/cv hover on`, `off` | A captured part shows under the pointer, or not |
| `/cv hover stay <seconds>` | How long it stays after the pointer leaves: 0, 1, 2, 3, 5 or 10 |
| `/cv keys on`, `off` | A captured bar shows when you press a key bound to it, or not |
| `/cv keys stay <seconds>` | How long it stays after the last press: 1, 2, 3, 5 or 10 |
| `/cv hits on`, `off` | Out of combat, the Player frame and Pet Frame show when hit or healed, or not |
| `/cv hits stay <seconds>` | How long they stay after the last hit or heal: 2, 3, 5, 10 or 20 |
| `/cv chat` | What brings a captured chat back: `typing`, `players`, `game` with `on` or `off`, and `stay <5, 10, 20, 30 or 60>` |
| `/cv profile all`, `character` | Settings shared by all your characters, or this character's own |
| `/cv minimap on`, `off` | Shows or hides the minimap button |
| `/cv status` | What is hiding now, and why |
| `/cv reset` | Every setting back to how it came (the settings in use: this character's own, or the shared ones) |
| `/cv debug` | What to send when something is wrong |
| `/cv help` | The list of commands |

## What the game allows

- In combat, addons may not show, hide, move or change the mouse handling of the game's action bars and unit frames. They may change how see-through they are. So ClearView hides by **opacity only**: a hidden part is still there. Its **key bindings work**, and its **buttons still take clicks** where they are.
- A frame the game marks as forbidden is never touched.
- Key presses are seen through the game's own functions for its action bar keys (`ActionButtonDown`, `MultiActionButtonDown`, the pet and stance bars', and the controller's), watched after they have run: ClearView never changes or blocks a key press. A key that does not go through the game's action bar keys (a `/click` macro, another addon's key bindings) is not seen.
- The controller's class action button is left as the game has it while its flyout is open.
- Addons may not read your health or mana on WoW Forever, even out of combat: the game keeps those numbers secret. Hits and heals are seen through the event behind the numbers on the portraits (`UNIT_COMBAT`), which says whose portrait and what kind (a hit, a heal, power gained), never how much. So a hit that was fully absorbed brings the frame back too, and a miss, dodge or parry does not. Health and mana that come back on their own raise no such event.
- Another window lying on top of a hidden part stops the pointer from bringing it back.
- The combat log window's lines do not bring the chat back. ClearView never reads what a message says, only whose it is.
- A part another addon has moved somewhere else, or replaced, may not be found. `/cv list` marks parts that are not on screen.

## Privacy

ClearView saves only its own settings, account-wide, in `ClearViewDB` in your SavedVariables folder: which parts are captured, the settings, where the minimap button sits, the same again for each character that has its own (under its name and realm), the settings window's size, and the last 20 errors it met (for `/cv debug`). It sends nothing anywhere: no chat messages, no addon messages, no network.

## Development

The `tests` folder runs the addon in a stand-in client, offline (it is left out of the package, as are `docs`, `tools` and the dot-files):

- `run.py`: every scenario, plus a random soak. Needs Python 3 and [lupa](https://pypi.org/project/lupa/) (Lua 5.1).
- `static.py`: checks every function, widget method, template, font, event and texture the addon names against the client, using [ForeverAPI](https://github.com/zmarotrix/ForeverAPI) and Blizzard's UI source ([wow-ui-source](https://github.com/Gethe/wow-ui-source), branch `forever`).
- `mutate.py`: breaks one line at a time and checks the suite notices.
- `make_textures.py`: draws the icon; `--check` compares it with the shipped file, and `--png docs/logo.png` writes the 512 px logo.

The tools are pinned in `tests/requirements.txt`. The game's API and UI source go next to the repository, not in it:

```
pip install -r tests/requirements.txt
git clone --depth 1 https://github.com/zmarotrix/ForeverAPI ../ForeverAPI
git clone --depth 1 --branch forever https://github.com/Gethe/wow-ui-source ../wow-ui-source
python3 tests/run.py --addon . --ui ../wow-ui-source/Interface/AddOns
python3 tests/static.py --addon . --api ../ForeverAPI/docs/api.json --ui ../wow-ui-source/Interface/AddOns
python3 tests/mutate.py --addon . --ui ../wow-ui-source/Interface/AddOns
luacheck .
python3 tools/package.py          # dist/ClearView-<version>.zip, the files players install
```

### Builds and releases

`main` changes only through pull requests. GitHub Actions (`.github/workflows/build.yml`) runs all of the above on every pull request into `main` and again on every merge: the scenarios, two 10,000-step soaks, the check against the client, luacheck, the icon check, the zip built and tested again unzipped, and the mutation tests. A pull request can be merged once *Tests and package* and *Mutation tests* have passed. The zip is kept with each run, and each run's page sums up the numbers.

To release:

1. On a branch, raise `## Version:` in `ClearView.toc` and add a `## <version> (<date>)` entry at the top of `CHANGELOG.md`.
2. Open a pull request into `main`. Once the tests pass, the workflow pushes the tag `v<version>-alpha.<n>` (a new one for each new push to the pull request), CurseForge builds an alpha file from it, and a comment on the pull request says how to get it: in the CurseForge app, right-click ClearView, *Release Type*, *Alpha*; or the zip from the run.
3. Try the alpha in game, then merge. The workflow tests `main` again, pushes the tag `v<version>` and publishes a GitHub release on it, with the zip and the changelog entry as its notes; CurseForge builds the release from that tag.

A version that is released already is not released again: a pull request that does not raise the version makes no alpha, and merging it releases nothing.

CurseForge builds its own files from those tags: the repository's webhook calls CurseForge's packager on every push, and the packager packages pushed tags only (a tag with `alpha` in its name is an alpha, one with `beta` a beta, any other a release). It follows `.pkgmeta`: the `ClearView` folder, without `tests`, `docs`, `tools` and the dot-files, with `CHANGELOG.md` as the file's changelog. `tools/package.py` follows the same rules and refuses a file holding one of the packager's replacement keywords (the words between two `@` signs in [CurseForge's packaging guide](https://support.curseforge.com/support/solutions/articles/9000197281-automatic-packaging)), so both zips hold the same files. The `## Interface: 16001` line is what marks the file for WoW Forever.

## License and credits

MIT; see [LICENSE](LICENSE). Credits are in [CREDITS.md](CREDITS.md).

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc. in the U.S. and/or other countries. ClearView is not affiliated with or endorsed by Blizzard Entertainment.
