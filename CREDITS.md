# Credits

## Original work

All of ClearView's code, its tests and its icon are original, by AntleredOak, under the MIT license (see [LICENSE](LICENSE)). The icon (`Media/ClearView.tga`, and `docs/logo.png` at 512 px: a brass window cleared through mist onto a moonlit vale, painted in the style of the game's own icons) is drawn from scratch by `tests/make_textures.py`; it uses no game art.

ClearView uses no libraries. The minimap button (`MinimapButton.lua`) is its own small code, shared with the author's other addons.

## The game's own art and templates

Used by name while the game runs; none of it is shipped with the addon. All of it belongs to Blizzard Entertainment.

- The minimap button's frame: the game's tracking-button border, background and highlight (file IDs 136430, 136467, 136477).
- The settings window: the templates `ButtonFrameTemplate`, `WowStyle1DropdownTemplate`, `UIPanelButtonTemplate`, and on older clients `DefaultPanelTemplate` and `UICheckButtonTemplate`; the atlases `checkbox-minimal`, `checkmark-minimal` and `Options_HorizontalDivider`; the chat window's resize grip (`Interface\ChatFrame\UI-ChatIM-SizeGrabber-Up`, `-Down` and `-Highlight`); the tick-box sound.
- The round mask that cuts the icon to fit the minimap button's ring (`Interface\CharacterFrame\TempPortraitAlphaMask`).

## Facts taken from other projects

No code was copied from these. They were read for facts about the client.

- [ForeverAPI](https://github.com/zmarotrix/ForeverAPI) by Maro (MIT): which functions, events and widget methods WoW Forever has, which return secret values, which are restricted in combat, and a dump of the frames the game has at login.
- Blizzard's interface code, as published in [wow-ui-source](https://github.com/Gethe/wow-ui-source) (branch `forever`): the names of the frames ClearView can hide, the templates and atlases above, Edit Mode's callbacks, how chat lines and the chat box reach the chat windows, which of the game's functions its action bar keys and the controller's buttons and triggers run, how the controller's bars are grouped, and which events the Player and Pet frames use for the numbers on their portraits (`UNIT_COMBAT`, and its kinds in `CombatFeedback.lua`).

## Test tools

- [lupa](https://pypi.org/project/lupa/): runs the addon in Lua 5.1 from Python, in a stand-in client written for these tests.
- [luacheck](https://github.com/lunarmodules/luacheck): static checks of the Lua code.
- [Pillow](https://python-pillow.org/) and [NumPy](https://numpy.org/): draw the icon.
