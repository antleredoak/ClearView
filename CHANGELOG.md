# Changelog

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
