# Changelog

## 1.4.0 (2026-12-08)

- Settings for all characters, or one: **Settings for** at the top of the settings window (or `/cv profile all` and `/cv profile character`). **All characters** is how it was: every character of your account shares the same settings. **This character** gives the character you are playing its own, starting as a copy of the shared ones; what is captured, when things come back and the minimap button's place then change for it alone. Going back to All characters keeps its own for next time. Reset puts back only the settings in use. The window's size stays the same for all.

## 1.3.0 (2026-12-08)

- Show on hit or heal: out of combat, a hidden Player frame shows when you are hit, healed, or given mana (or rage or energy) by something, and a hidden Pet Frame when your pet is. Each hides again 5 seconds after the last one (you can change the delay, or turn it off). Health and mana that come back on their own do not count. Only these two frames come back, and only once you have captured them under Unit Frames.
- The settings window is a little taller (650 by default, 630 at its smallest), to fit the two new settings.

## 1.2.0 (2026-12-07)

- Show on key press: a hidden action bar shows when you press a key bound to one of its buttons, and hides again 3 seconds after your last press (you can change the delay, or turn it off). Each bar shows on its own.
- With a controller, only the group of buttons you are using shows: the right trigger's group while you hold the right trigger, the left trigger's with the left, the bottom group with both, the top group with neither (its Interact, Inspect, Back and Jump buttons do not count). The group stays while you hold the trigger and hides 3 seconds after you let go. The shoulder buttons show the top group, where the game puts its targeting bars.
- The Controller Bars now hide group by group, so one group can show while the others stay hidden.
- The settings window is a little taller at its smallest (580 instead of 540), to fit the two new settings.

## 1.1.0 (2026-12-07)

- The controller's action bars (the bars the game shows when you play with a controller) are a part of their own, Controller Bars, captured with the other action bars.
- Status bar 1 and Status bar 2 are now the Experience Bar and the Reputation Bar. Each follows its own bar, wherever the game puts it: the game swaps the two holders when you watch a faction while you level. What you had captured is kept.
- Parts and groups are named in Title Case, as the game's Edit Mode names its frames.
- A new icon, painted in the style of the game's own icons: a brass window cleared through the mist onto a moonlit vale.

## 1.0.1 (2026-12-02)

- The icon now sits in the middle of the minimap button's ring, cut round to fit it, and in the middle of the settings window's round portrait.

## 1.0.0 (2026-12-02)

First release.

- Capture any of 31 parts of the screen, in 9 groups: action bars, unit frames, buffs and debuffs, combat tools, chat, minimap, quest tracker, menu and bags, status bars. The action bars are captured to start with.
- One switch: right-click the minimap button (or `/cv on`, `/cv off`) to hide the captured parts or give them back.
- The captured parts come back in combat, and for a while after a fight if you like; while the game's Edit Mode is open; and one at a time under the pointer, hiding again a moment after it leaves.
- A captured chat comes back while you type and for a while after a new message, from players, the game or other addons. You choose which of these count, and for how long it stays.
- Test (5 s): hides the captured parts for five seconds, to see what it looks like.
- A settings window in the game's own style. It is resizable from its bottom right corner, and it remembers its size.
- `/cv` commands for everything the window does, plus `status`, `list` and `debug`.
- Hiding works by opacity only, so hidden parts keep working: key bindings fire, and their buttons still take clicks where they are.
