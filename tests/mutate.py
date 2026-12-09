# SPDX-License-Identifier: MIT
"""Mutation check for ClearView: break one line at a time and see that the suite notices.

Usage:  python3 mutate.py --addon <ClearView folder> --ui <wow-ui-source>/Interface/AddOns [--soak 600] [--jobs N]

Not listed, as equivalent in the stand-in:
  - the Edit Mode callbacks' own flag (Moments.InEditMode asks the game first, and the
    stand-in always answers);
  - the Elements.Scan in Fader.Wake (the game's events and the 2-second rescan find
    the same frames);
  - "not started" in the slash command (before login the saved data is not there either);
  - the tick box's value from get() rather than GetChecked() (the game ticks the box
    before OnClick; both agree except on "some", where both tick);
  - ns.Plain on the chat type's number in Moments (the real client refuses a
    secret used as a table key; the stand-in's secret is a table, which Lua allows);
  - the Moments.WatchChat in Fader.Wake (every change that captures the chat
    also runs it through the 2-second rescan and the game's chat-window events, within
    the time a test waits); the focus-gained callback's typedAt (the next look notes the
    typing anyway, and typing shows the chat whatever typedAt says);
  - the hooks on the controller's triggers and shoulder buttons (GamepadMode's
    OnCrossBarModifierChanged and the targeting ones): they only make a held trigger
    show at once; the next look finds it held anyway (a tenth of a second later);
  - the memo of the controller's groups within one look (it saves calls, not
    results), and Down's "down" for the controller's buttons (the stand-in's
    button goes down and up in the same instant, so the press counts either way).
"""
import argparse, concurrent.futures, os, pathlib, shutil, subprocess, sys, tempfile

_p = argparse.ArgumentParser()
_p.add_argument("--addon", required=True)
_p.add_argument("--ui", required=True)
_p.add_argument("--soak", type=int, default=600)
_p.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
_a = _p.parse_args()
SRC = pathlib.Path(_a.addon).resolve()
HERE = pathlib.Path(__file__).resolve().parent
NAME = next(SRC.glob("*.toc")).stem

M = [
    # Settings for all characters, or this character only
    ("Core.lua", "if type(name) ~= \"string\" or name == \"\" or type(entry) ~= \"table\" then", "if type(entry) ~= \"table\" then"),
    ("Core.lua", "\t\t\t\tif not CHARACTER_KEYS[key] then\n\t\t\t\t\tentry[key] = nil", "\t\t\t\tif false then\n\t\t\t\t\tentry[key] = nil"),
    ("Core.lua", "\t\t\tentry.own = entry.own == true or nil", "\t\t\tentry.own = entry.own or nil"),
    ("Core.lua", "\t\t\t\tif type(entry.settings) ~= \"table\" then\n\t\t\t\t\tCopyProfile(db, entry)", "\t\t\t\tif false then\n\t\t\t\t\tCopyProfile(db, entry)"),
    ("Core.lua", "\t\t\tif next(entry) == nil then\n\t\t\t\tcharacters[name] = nil", "\t\t\tif false then\n\t\t\t\tcharacters[name] = nil"),
    ("Core.lua", "\tif entry and entry.own and type(entry.settings) == \"table\" then\n\t\tns.profile = entry", "\tif entry and type(entry.settings) == \"table\" then\n\t\tns.profile = entry"),
    ("Core.lua", "\t\tbutton.settings = ns.profile.minimap\n", "\n"),
    ("Core.lua", "\t\tns.MinimapButton.SetShown(button, not ns.profile.minimap.hide)\n", "\n"),
    ("Core.lua", "\t\tto[key] = Copy(from[key])", "\t\tto[key] = from[key]"),
    ("Core.lua", "\t\tif type(entry.settings) ~= \"table\" then\n\t\t\tCopyProfile(ns.db, entry)", "\t\tif true then\n\t\t\tCopyProfile(ns.db, entry)"),
    ("Core.lua", "\telseif entry then\n\t\tentry.own = nil", "\telseif false then\n\t\tentry.own = nil"),
    ("Core.lua", "\tlocal key = ns.character\n\tif not key then\n\t\treturn false", "\tlocal key = ns.character or \"?\"\n\tif not key then\n\t\treturn false"),
    ("Core.lua", "if not name or name == \"\" or not realm", "if not name or not realm"),
    ("Core.lua", "or not realm or realm == \"\" then", "or not realm then"),
    ("Core.lua", "\t\t\telseif tries < 30 then", "\t\t\telseif false then"),
    ("Core.lua", "\telseif not ns.character then\n\t\tns.UseProfile()", "\telseif false then\n\t\tns.UseProfile()"),
    ("Core.lua", "PROFILE_WORDS[string.lower(string.gsub(rest or \"\", \"[%s%-_]\", \"\"))]", "PROFILE_WORDS[string.lower(rest or \"\")]"),
    ("Core.lua", "minimap = true, characters = true, window = true", "minimap = true, window = true"),
    ("Core.lua", "\tRepairCharacters(db)\n", "\n"),
    ("Core.lua", "(ns.OwnSettings() and \" (This character's own settings", "(false and \" (This character's own settings"),
    ("Options.lua", "\t\t\t\t\treturn ProfileWord() == value", "\t\t\t\t\treturn value == \"all\""),
    ("Options.lua", "ProfileWord() == \"all\" and \"character\" or \"all\"", "\"character\""),
    ("Options.lua", "\tif not ns.SetOwnSettings(word == \"character\") then", "\tif not ns.SetOwnSettings(true) then"),
    # Core: combat, saved data
    ("Core.lua", "\tinCombat = value\n", "\tinCombat = false\n"),
    ("Core.lua", "\tCombatChanged(false)\nend)", "\tCombatChanged(true)\nend)"),
    ("Core.lua", "\t\tif ns.DEFAULTS[key] == nil then\n\t\t\ts[key] = nil", "\t\tif false then\n\t\t\ts[key] = nil"),
    ("Core.lua", "\t\tif type(s[key]) ~= type(default) then", "\t\tif s[key] == nil then"),
    ("Core.lua", "\t\tif not ns.Elements.Get(key) then\n\t\t\tcaptured[key] = nil", "\t\tif false then\n\t\t\tcaptured[key] = nil"),
    ("Core.lua", "if type(captured[element.key]) ~= \"boolean\" then", "if captured[element.key] == nil then"),
    ("Core.lua", "local DEFAULT_ANGLE = 285", "local DEFAULT_ANGLE = 105"),
    ("Core.lua", "\tp.minimap.hide = p.minimap.hide == true", "\tp.minimap.hide = p.minimap.hide"),
    ("Core.lua", "\tif not ns.db.welcomed then\n\t\tns.db.welcomed = true", "\tif not ns.db.welcomed then\n\t\tns.db.welcomed = false"),
    # Core: setters
    ("Core.lua", "\t\tbutton.icon:SetDesaturated(not on)", "\t\tbutton.icon:SetDesaturated(false)"),
    ("Core.lua", "\t\tbutton.icon:SetAlpha(on and 1 or 0.45)", "\t\tbutton.icon:SetAlpha(1)"),
    ("Core.lua", "\t\tbutton.border:SetDesaturated(not on)", "\t\tbutton.border:SetDesaturated(false)"),
    ("Core.lua", "\tns.SetFlag(\"enabled\", not ns.settings.enabled)", "\tns.SetFlag(\"enabled\", true)"),
    ("Core.lua", "\tns.profile.captured[key] = value and true or false\n", "\tns.profile.captured[key] = true\n"),
    ("Core.lua", "\t\t\tnone = false", "\t\t\tnone = none"),
    ("Core.lua", "\tif all then\n\t\treturn true", "\tif all and false then\n\t\treturn true"),
    ("Core.lua", "\t\tns.profile.captured[element.key] = element.captured", "\t\tns.profile.captured[element.key] = false"),
    ("Core.lua", "\tns.profile.minimap.angle = DEFAULT_ANGLE\n\tif ns.button then", "\tif ns.button then"),
    ("Core.lua", "\tif ns.Moments.TestLeft() then\n\t\tns.Moments.StopTest()", "\tif false then\n\t\tns.Moments.StopTest()"),
    ("Core.lua", "\telseif ns.CountCaptured() == 0 then\n\t\tresult = \"none\"", "\telseif false then\n\t\tresult = \"none\""),
    ("Core.lua", "\telseif ns.Moments.InEditMode() then\n\t\tresult = \"editmode\"", "\telseif false then\n\t\tresult = \"editmode\""),
    # Core: words
    ("Core.lua", ".. (ns.settings.combat and (\" (shown in combat\" .. after .. \").\") or \".\"))", ".. \".\")"),
    ("Core.lua", "\t\t\ttooltip:AddLine(\"Hiding: ON\", 0.25, 1, 0.25)", "\t\t\ttooltip:AddLine(\"Hiding: OFF\", 0.25, 1, 0.25)"),
    ("Core.lua", "return (string.gsub(tostring(text), \"|\", \"||\"))", "return tostring(text)"),
    ("Core.lua", "if string.find(string.lower(element.label), text, 1, true) or string.find(element.key, text, 1, true) then",
     "if string.find(string.lower(element.label), text) or string.find(element.key, text) then"),
    ("Core.lua", "\tif not saidError then\n\t\tsaidError = true", "\tif not saidError then\n\t\tsaidError = false"),
    ("Core.lua", "\t\tprint(PREFIX .. \"ran into an error (\" .. Echo(where)", "\t\tprint(PREFIX .. \"ran into an error (\" .. tostring(where)"),
    ("Core.lua", "\telseif command == \"debug\" then\n\t\tPrintDebug()", "\telseif command == \"debug\" then\n\t\tPrintStatus()"),
    ("Core.lua", "\telseif text == \"off\" or text == \"no\"", "\telseif text == \"no\""),
    ("Core.lua", "\t\tns.SetGroupCaptured(target.key, value)", "\t\tns.SetGroupCaptured(\"all\", value)"),
    ("Core.lua", "\t\tns.Print(TEST_TEXT[ns.Test()])", "\t\tns.Test()"),
    # Elements
    ("Elements.lua", "ns.Known(ns.Call(frame.IsForbidden, frame)) == true then", "ns.Known(ns.Call(frame.IsForbidden, frame)) ~= false then"),
    ("Elements.lua", "\tif rec.factor and rec.factor < 1 then\n\t\tSetAlphaOf(frame, rec.base * rec.factor)", "\tif false then\n\t\tSetAlphaOf(frame, rec.base * rec.factor)"),
    ("Elements.lua", "\trec.base = math.max(0, math.min(1, value))", "\trec.base = rec.base"),
    ("Elements.lua", "\tlocal value = ns.Plain(alpha)\n\tif not rec or not value then", "\tlocal value = alpha\n\tif not rec then"),
    ("Elements.lua", "rec = { base = base and math.max(0, math.min(1, base)) or 1 }", "rec = { base = 1 }"),
    ("Elements.lua", "\t\trec.factor = nil\n\t\tSetAlphaOf(frame, rec.base)", "\t\trec.factor = nil\n\t\tSetAlphaOf(frame, 1)"),
    ("Elements.lua", "\t\t\tif rec.factor ~= factor then", "\t\t\tif rec.factor == nil then"),
    ("Elements.lua", "\t\tlist[#list + 1] = name .. \"Tab\"\n", "\n"),
    # Moments
    ("Moments.lua", "\t\tif active ~= nil then\n\t\t\treturn active", "\t\tif false then\n\t\t\treturn active"),
    ("Moments.lua", "testUntil = GetTime() + (tonumber(seconds) or TEST_SECONDS)", "testUntil = GetTime() + 1"),
    ("Moments.lua", "\ttestUntil = 0\n\tWake()", "\tWake()"),
    ("Moments.lua", "\tif left > 0 then\n\t\treturn left", "\tif left > -1 then\n\t\treturn left"),
    # Fader
    ("Fader.lua", "\tif not s.enabled and not testLeft then", "\tif not s.enabled then"),
    ("Fader.lua", "\t\ttarget = 1\n\t\twhy = \"Edit Mode", "\t\ttarget = 0\n\t\twhy = \"Edit Mode"),
    ("Fader.lua", "\t\t\tif s.combat and ns.InCombat() then", "\t\t\tif ns.InCombat() then"),
    ("Fader.lua", "\t\tif ns.profile.captured[ns.Elements.PartOf(unit).key] then\n\t\t\tany = true", "\t\tif true then\n\t\t\tany = true"),
    ("Fader.lua", "local FADE_OUT = 0.5", "local FADE_OUT = 0.05"),
    ("Fader.lua", "local FADE_IN = 0.15", "local FADE_IN = 1"),
    ("Fader.lua", "\t\t\t\tnow = 1 -- the game showed it fully until now", "\t\t\t\tnow = target"),
    ("Fader.lua", "\t\tLookAndStep(0)\n\t\tself:Hide()", "\t\tself:Hide()"),
    ("Fader.lua", "\tif Active() then\n\t\tmoving = true\n\t\tdriver:Show()", "\tif true then\n\t\tmoving = true\n\t\tdriver:Show()"),
    ("Fader.lua", "\tif sinceLook >= LOOK_EVERY then", "\tif false then"),
    ("Fader.lua", "\t\tif wrong and missed[key] >= 2 and not warned[key] then", "\t\tif wrong and missed[key] >= 200 and not warned[key] then"),
    ("Fader.lua", "math.abs(alpha - rec.base * rec.factor) > 0.02 then", "math.abs(alpha - rec.base * rec.factor) > 2 then"),
    ("Fader.lua", "\t\t\twarned[key] = true\n", "\n"),
    ("Fader.lua", "ns.profile.captured[key] and not ns.Elements.Found(element) and not warned.missingMain then", "ns.profile.captured[key] and false and not warned.missingMain then"),
    ("Fader.lua", "\t\tif verify >= VERIFY_EVERY then", "\t\tif verify >= 500 then"),
    # Options
    ("Options.lua", "\t\tlocal value = get() ~= true", "\t\tlocal value = get() == true"),
    ("Options.lua", "\t\tcheck.mark:SetShown(value ~= false)", "\t\tcheck.mark:SetShown(value == true)"),
    ("Options.lua", "\t\tcheck.mark:SetAlpha(value == nil and 0.4 or 1)", "\t\tcheck.mark:SetAlpha(1)"),
    ("Options.lua", "\t\tns.SetGroupCaptured(category.key, value)", "\t\tns.SetGroupCaptured(\"all\", value)"),
    ("Options.lua", "\t\treturn ns.profile.captured[element.key] == true", "\t\treturn true"),
    ("Options.lua", "\t\tif mouseButton == \"LeftButton\" and self.check then", "\t\tif self.check then"),
    ("Options.lua", "\t\tColor(row.text, ns.Elements.Found(row.element) and WHITE or GREY)", "\t\tColor(row.text, WHITE)"),
    ("Options.lua", "\t\trow.count:SetText(n .. \"/\" .. #row.category.elements)", "\t\trow.count:SetText(\"\")"),
    ("Options.lua", "\t\t\tframe.CloseButton:SetScript(\"OnClick\", function()\n\t\t\t\tframe:Hide()", "\t\t\tframe.CloseButton:SetScript(\"OnClick\", function()\n\t\t\t\t-- nothing"),
    ("Options.lua", "\t\ttinsert(UISpecialFrames, \"ClearViewOptions\")", "\t\t-- not closed by Escape"),
    ("Options.lua", "\t\ttestButton:SetEnabled(ns.CountCaptured() > 0 and not ns.Moments.InEditMode())", "\t\ttestButton:SetEnabled(true)"),
    ("Options.lua", "\t\tif sinceStatus >= 0.2 then", "\t\tif false then"),
    ("Options.lua", "\t\tif row.element and not ns.Elements.Found(row.element) then", "\t\tif false then"),
    ("Options.lua", "\t\tmasterText:SetText(\"Hiding: OFF\")", "\t\tmasterText:SetText(\"Hiding: ON\")"),
    ("Options.lua", "\t\tmasterText:SetTextColor(1, 0.3, 0.3)", "\t\tmasterText:SetTextColor(0.25, 1, 0.25)"),
    ("Options.lua", "\t\tns.Safe(\"options\", ns.Test)", "\t\tns.Safe(\"options\", ns.Moments.StopTest)"),
    ("Options.lua", "\t\tend, ns.SetMinimapShown)", "\t\tend, function() end)"),
    ("Options.lua", "\t\t\tns.SetFlag(\"combat\", value)", "\t\t\tns.SetFlag(\"combat\", true)"),
    ("Options.lua", "\tcountText:SetText(ns.CountCaptured() .. \" of \" .. #ns.Elements.List() .. \" captured\")", "\tcountText:SetText(\"\")"),
    # the chat comes back while you type and after a new message
    ("Core.lua", "\tchatTyping = true, -- a captured chat shows while you type", "\tchatTyping = false, -- a captured chat shows while you type"),
    ("Core.lua", "\tchatGame = true, -- ... and after", "\tchatGame = false, -- ... and after"),
    ("Core.lua", "\tchatStay = 10, -- seconds", "\tchatStay = 20, -- seconds"),
    ("Core.lua", "ns.STAY_CHOICES = { 5, 10, 20, 30, 60 }", "ns.STAY_CHOICES = { 5, 10, 20, 30, 60, 7 }"),
    ("Core.lua", "\telseif seconds == 60 then\n\t\treturn \"1 min\"", "\telseif false then\n\t\treturn \"1 min\""),
    ("Core.lua", "\t\tif not ns.IsChoice(key, s[key]) then\n\t\t\ts[key] = ns.DEFAULTS[key]", "\t\tif false then\n\t\t\ts[key] = ns.DEFAULTS[key]"),
    ("Core.lua", "\tif not ns.IsChoice(key, value) then\n\t\treturn false\n\tend\n\tns.settings[key] = value", "\tif value == nil then\n\t\treturn false\n\tend\n\tns.settings[key] = value"),
    ("Core.lua", "\tns.settings[key] = value\n\tChanged()", "\tns.settings[key] = value"),
    ("Core.lua", "\t\tif value == choice then\n\t\t\treturn true", "\t\tif value == value then\n\t\t\treturn true"),
    # after a fight
    ("Core.lua", "\tcombatStay = 0, -- ...", "\tcombatStay = 2, -- ..."),
    ("Core.lua", "ns.COMBAT_STAY_CHOICES = { 0, 2, 5, 10, 20, 30 }", "ns.COMBAT_STAY_CHOICES = { 0, 2, 5, 10, 20, 30, 60 }"),
    ("Core.lua", "\tif seconds == 0 then\n\t\treturn \"At once\"", "\tif false then\n\t\treturn \"At once\""),
    ("Core.lua", "\tif inCombat and not value then\n\t\tcombatEndedAt = GetTime()", "\tif not value then\n\t\tcombatEndedAt = GetTime()"),
    ("Core.lua", "\tif inCombat or not combatEndedAt then\n\t\treturn nil", "\tif not combatEndedAt then\n\t\treturn nil"),
    ("Core.lua", "local left = combatEndedAt + ns.settings.combatStay - (now or GetTime())", "local left = combatEndedAt + 5 - (now or GetTime())"),
    ("Core.lua", "\tif left > 0 then\n\t\treturn left\n\tend\n\treturn nil\nend\n\n-- Reads the state", "\tif left > -1 then\n\t\treturn left\n\tend\n\treturn nil\nend\n\n-- Reads the state"),
    ("Core.lua", "\t\tif word == \"stay\" or word == \"after\" or word == \"time\" then\n\t\t\tlocal seconds", "\t\tif word == \"stay\" then\n\t\t\tlocal seconds"),
    ("Core.lua", "\t\t\tif not ns.SetCombatStay(seconds) then", "\t\t\tif not ns.SetStay(seconds) then"),
    ("Core.lua", "(ns.settings.combat and \".\" or \" (once \"", "(true and \".\" or \" (once \""),
    ("Core.lua", "local after = ns.settings.combatStay > 0 and", "local after = false and"),
    ("Core.lua", "\treturn ns.SetChoice(\"combatStay\", seconds)", "\treturn ns.SetChoice(\"chatStay\", seconds)"),
    ("Fader.lua", "\t\t\tlocal after = s.combat and ns.AfterCombatLeft(now)", "\t\t\tlocal after = ns.AfterCombatLeft(now)"),
    ("Fader.lua", "\t\t\telseif after then\n\t\t\t\ttarget = 1", "\t\t\telseif false then\n\t\t\t\ttarget = 1"),
    ("Options.lua", "\t\t\tbutton:SetText(ns.StayLabel(ns.settings[key]))", "\t\t\tbutton:SetText(ns.StayLabel(ns.settings.chatStay))"),
    ("Options.lua", "\t\t\tfor _, seconds in ipairs(ns.CHOICES[key]) do", "\t\t\tfor _, seconds in ipairs(ns.STAY_CHOICES) do"),
    ("Core.lua", "\tgame = \"chatGame\", system = \"chatGame\",", "\tgame = \"chatPlayers\", system = \"chatGame\","),
    ("Core.lua", "\tif word == \"stay\" or word == \"time\" then", "\tif word == \"stay\" then"),
    ("Core.lua", "\t\tif not ns.Moments.ChatCaptured() then\n\t\t\tprint(", "\t\tif false then\n\t\t\tprint("),
    ("Core.lua", "\t\tns.Print(\"no chat setting called \\\"\" .. Echo(word)", "\t\tns.Print(\"no chat setting called \\\"\" .. word"),
    ("Core.lua", "\tns.SetFlag(key, onoff)\n\tns.Print(\"hidden chat", "\tns.Print(\"hidden chat"),
    ("Core.lua", "\telseif command == \"chat\" then\n\t\tHandleChat(rest)", "\telseif command == \"chat\" then\n\t\tPrintStatus()"),
    ("Core.lua", "\tprint(\"  \" .. ChatLine())\nend", "\tend"),
    # Elements
    ("Elements.lua", "\t\tlist[#list + 1] = name .. \"EditBox\"\n", "\n"),
    # Moments: whose message
    ("Moments.lua", "\tBN_WHISPER = true, BN_WHISPER_INFORM = true, PARTY = true,", "\tBN_WHISPER = true, BN_WHISPER_INFORM = true, PARTY = false,"),
    ("Moments.lua", "\tif text and string.sub(text, 1, 9) == \"CHAT_MSG_\" then", "\tif false then"),
    ("Moments.lua", "\t\t\t\tif n and type(chatType) == \"string\" then\n\t\t\t\t\ttypeOfNumber[n] = chatType", "\t\t\t\tif false then\n\t\t\t\t\ttypeOfNumber[n] = chatType"),
    ("Moments.lua", "(PLAYER_TYPES[chatType] or string.match(chatType, \"^CHANNEL%d+$\"))", "(PLAYER_TYPES[chatType])"),
    ("Moments.lua", "\tif IsCombatLogWindow(frame) then\n\t\treturn\n\tend\n\tlastMessage", "\tif false then\n\t\treturn\n\tend\n\tlastMessage"),
    ("Moments.lua", "\treturn COMBATLOG ~= nil and frame == COMBATLOG", "\treturn false"),
    ("Moments.lua", "\tlastMessage[Moments.KindOf(number, event)] = GetTime()\n\tPoke()", "\tlastMessage[Moments.KindOf(number, event)] = GetTime()"),
    ("Moments.lua", "\tif watched[frame] or type(frame)", "\tif type(frame)"),
    ("Moments.lua", "or IsCombatLogWindow(frame) then\n\t\treturn\n\tend\n\twatched[frame] = true", "then\n\t\treturn\n\tend\n\twatched[frame] = true"),
    ("Moments.lua", "\tif not ChatCaptured() then\n\t\treturn\n\tend\n\tif not watching", "\tif false then\n\t\treturn\n\tend\n\tif not watching"),
    ("Moments.lua", "\t\tif type(FCF_OpenTemporaryWindow) == \"function\" then", "\t\tif false then"),
    ("Moments.lua", "\treturn ns.db ~= nil and ns.GroupCaptured(\"chat\") ~= false", "\treturn ns.db ~= nil and ns.GroupCaptured(\"chat\") == true"),
    # Moments: typing and the time after
    ("Moments.lua", "\tif type(focus) == \"table\" and IsChatBox(focus) then", "\tif false then"),
    ("Moments.lua", "\t\treturn text ~= nil and text ~= \"\"", "\t\treturn false"),
    ("Moments.lua", "\t\tif _G[name .. \"EditBox\"] == box then", "\t\tif _G[name] == box then"),
    ("Moments.lua", "\tif typing then\n\t\ttypedAt = now\n", "\tif typing then\n"),
    ("Moments.lua", "\t\tif s.chatTyping then\n\t\t\treturn \"typing\"", "\t\tif true then\n\t\t\treturn \"typing\""),
    ("Moments.lua", "\tUntil(s.chatTyping, typedAt)\n", "\n"),
    ("Moments.lua", "\tUntil(s.chatPlayers, lastMessage.player)", "\tUntil(s.chatGame, lastMessage.player)"),
    ("Moments.lua", "\tUntil(s.chatGame, lastMessage.game)", "\tUntil(true, lastMessage.game)"),
    ("Moments.lua", "left = math.max(left, at + s.chatStay - now)", "left = math.max(left, at + 10 - now)"),
    ("Moments.lua", "\tif left > 0 then\n\t\treturn \"after\", left", "\tif left > -1 then\n\t\treturn \"after\", left"),
    ("Moments.lua", "\tEventRegistry:RegisterCallback(\"ChatFrame.OnEditBoxFocusLost\", function()\n\t\t\ttypedAt = GetTime()", "\tEventRegistry:RegisterCallback(\"ChatFrame.OnEditBoxFocusLost\", function()\n\t\t\t-- (nothing noted)"),
    ("Moments.lua", "\t\tEventRegistry:RegisterCallback(\"ChatFrame.OnEditBoxFocusGained\", function()\n\t\t\ttypedAt = GetTime()\n\t\t\tPoke()", "\t\tEventRegistry:RegisterCallback(\"ChatFrame.OnEditBoxFocusGained\", function()\n\t\t\ttypedAt = GetTime()"),
    ("Moments.lua", "\tns.On(\"UPDATE_CHAT_WINDOWS\", Moments.WatchChat)", "\t-- (not watched on the game's event)"),
    ("Moments.lua", "\tns.On(\"UPDATE_FLOATING_CHAT_WINDOWS\", Moments.WatchChat)", "\t-- (not watched on the game's event)"),
    # Fader: the rule
    ("Fader.lua", "\t\t\tif hold == \"typing\" then\n\t\t\t\tchat = TYPING\n\t\t\tend\n\t\telse", "\t\t\tif false then\n\t\t\t\tchat = TYPING\n\t\t\tend\n\t\telse"),
    ("Fader.lua", "\t\t\telseif hold then\n\t\t\t\tchat = string.format", "\t\t\telseif false then\n\t\t\t\tchat = string.format"),
    ("Fader.lua", "\tsinceLook = LOOK_EVERY\n", "\n"),
    ("Fader.lua", "\t\t\tns.Safe(\"chat\", ns.Moments.WatchChat)\n\t\t\tns.Safe(\"keys\", ns.Moments.WatchKeys)\n\t\t\tmoving = true", "\t\t\tns.Safe(\"keys\", ns.Moments.WatchKeys)\n\t\t\tmoving = true"),
    # Options: the chat settings
    ("Options.lua", "\t\t\t\t\tns.Safe(\"options\", ns.SetChoice, key, value)", "\t\t\t\t\tns.Safe(\"options\", ns.SetChoice, key, 10)"),
    ("Options.lua", "end, seconds)\n\t\t\tend\n\t\tend)\n\t\tdropdown.refresh = function(self)\n\t\t\tif not (type(self.IsMenuOpen) == \"function\" and self:IsMenuOpen()) then", "end, seconds)\n\t\t\tend\n\t\tend)\n\t\tdropdown.refresh = function(self)\n\t\t\tif true then"),
    ("Options.lua", "\t\t\t\treturn ns.settings[key] == value", "\t\t\t\treturn value == 10"),
    ("Options.lua", "\t\t\treturn choices[i % #choices + 1]", "\t\t\treturn choices[i]"),
    ("Options.lua", "\tChatSetting(\"chatGame\", \"For game messages\",", "\tChatSetting(\"chatPlayers\", \"For game messages\","),
    ("Options.lua", "\t\t\tColor(row.text, row.dimWhen() and GREY or WHITE)", "\t\t\tColor(row.text, WHITE)"),
    ("Options.lua", "\t\tif row.dimWhen and row.dimWhen() then", "\t\tif false then"),
    ("Options.lua", "\t\tif not row.keepColor then\n\t\t\tColor(row.text", "\t\tif true then\n\t\t\tColor(row.text"),
    ("Options.lua", "\t\t\treturn not ns.settings.combat\n\t\tend, \"Show in combat is off", "\t\t\treturn false\n\t\tend, \"Show in combat is off"),
    ("Options.lua", "local function ChatNotCaptured()\n\treturn not ns.Moments.ChatCaptured()", "local function ChatNotCaptured()\n\treturn false"),
    ("Fader.lua", "\t\t\tlocal isChat = chat ~= nil and unit.category.key == \"chat\"", "\t\t\tlocal isChat = chat ~= nil"),
    ("Fader.lua", "\t\tif anyChat then\n\t\t\twhy = why .. \"; \" .. chat", "\t\tif false then\n\t\t\twhy = why .. \"; \" .. chat"),
    ("Core.lua", "\thover = true, -- a captured part", "\thover = false, -- a captured part"),
    ("Core.lua", "\thoverStay = 2, -- ...", "\thoverStay = 3, -- ..."),
    ("Core.lua", "ns.HOVER_STAY_CHOICES = { 0, 1, 2, 3, 5, 10 }", "ns.HOVER_STAY_CHOICES = { 0, 1, 2, 3, 4, 5, 10 }"),
    ("Core.lua", "\treturn ns.SetChoice(\"hoverStay\", seconds)", "\treturn ns.SetChoice(\"combatStay\", seconds)"),
    ("Core.lua", "\telseif command == \"hover\" or command == \"mouseover\" then", "\telseif command == \"hover\" then"),
    ("Core.lua", "\t\tif not ns.SetHoverStay(seconds) then", "\t\tif not ns.SetCombatStay(seconds) then"),
    ("Core.lua", "\tns.SetFlag(\"hover\", onoff)\n", "\n"),
    ("Core.lua", "(s.hoverStay > 0 and (ns.StayLabel(s.hoverStay) .. \" after it leaves.\") or \"as soon as it leaves.\")", "(ns.StayLabel(s.hoverStay) .. \" after it leaves.\")"),
    ("Core.lua", "\tprint(\"  \" .. HoverLine())\n\tprint(\"  \" .. KeyLine())", "\tprint(\"  \" .. KeyLine())"),
    ("Core.lua", "\tprint(\"  Pointer: \" .. Echo(ns.Moments.HoverInfo()) .. \". \" .. HoverLine())\n", "\n"),
    ("Elements.lua", "\tif type(focus) ~= \"table\" or focus == WorldFrame then", "\tif type(focus) ~= \"table\" then"),
    ("Elements.lua", "\tlocal focus = type(foci) == \"table\" and foci[1] or nil", "\tlocal focus = nil"),
    ("Elements.lua", "\t\telseif frame == ancestor then\n\t\t\treturn true", "\t\telseif false then\n\t\t\treturn true"),
    ("Elements.lua", "\t\tframe = ns.Call(frame.GetParent, frame)", "\t\tframe = nil"),
    ("Elements.lua", "\t\tif ns.Known(ns.Call(frame.IsVisible, frame)) == true then\n\t\t\tif focus ~= nil then", "\t\tif true then\n\t\t\tif focus ~= nil then"),
    ("Elements.lua", "\t\t\t\tif Inside(focus, frame) then", "\t\t\t\tif ns.Known(ns.Call(frame.IsMouseOver, frame)) == true then"),
    ("Elements.lua", "\t\t\telseif ns.Known(ns.Call(frame.IsMouseOver, frame)) == true then\n\t\t\t\treturn true", "\t\t\telseif false then\n\t\t\t\treturn true"),
    ("Moments.lua", "\t\tpointer[key] = { over = true }\n\t\treturn s.hover and \"over\" or nil", "\t\tpointer[key] = { over = true }\n\t\treturn \"over\""),
    ("Moments.lua", "\t\trec.over = nil\n\t\trec.leftAt = now", "\t\trec.over = nil"),
    ("Moments.lua", "\tif s.hover and rec and rec.leftAt then", "\tif rec and rec.leftAt then"),
    ("Moments.lua", "local left = rec.leftAt + s.hoverStay - now", "local left = rec.leftAt + 2 - now"),
    ("Moments.lua", "\t\tlocal left = rec.leftAt + s.hoverStay - now\n\t\tif left > 0 then", "\t\tlocal left = rec.leftAt + s.hoverStay - now\n\t\tif left > -1 then"),
    ("Moments.lua", "\tif key then\n\t\tpointer[key] = nil\n\telse\n\t\tpointer = {}", "\tif key then\n\t\tpointer[key] = nil\n\telse\n\t\t-- (kept)"),
    ("Moments.lua", "\tif key then\n\t\tpointer[key] = nil\n\telse", "\tif key then\n\t\t-- (kept)\n\telse"),
    ("Fader.lua", "\t\tns.Moments.ForgetPointer()\n", "\n"),
    ("Fader.lua", "\t\t\tns.Moments.ForgetPointer(key)\n\t\t\tns.Moments.ForgetKeys(key)", "\t\t\tns.Moments.ForgetKeys(key)"),
    ("Fader.lua", "\t\t\t\thold, left = ns.Moments.PointerHold(unit, now, focus)", "\t\t\t\thold, left = nil, nil"),
    ("Fader.lua", "\t\tif pointed then\n\t\t\twhy = why .. \"; \" .. pointed", "\t\tif false then\n\t\t\twhy = why .. \"; \" .. pointed"),
    ("Fader.lua", "\tlocal focus = target ~= nil and ns.Elements.MouseFocus() or nil", "\tlocal focus = nil"),
    ("Options.lua", "\t\t\tns.SetFlag(\"hover\", value)", "\t\t\tns.SetFlag(\"hover\", true)"),
    ("Options.lua", "\t\t\treturn not ns.settings.hover\n\t\tend, \"Show on mouse-over is off", "\t\t\treturn false\n\t\tend, \"Show on mouse-over is off"),
    ("Core.lua", "SLASH_CLEARVIEW1 = \"/cv\"", "SLASH_CLEARVIEW1 = \"/cview\""),
    ("Core.lua", "ns.title = \"ClearView\"", "ns.title = \"ClearVue\""),
    ("Core.lua", "local PREFIX = \"|cffffd100ClearView|r: \"", "local PREFIX = \"|cffffd100ClearVue|r: \""),
    ("Core.lua", "ns.BUTTON_NAME = \"ClearViewMinimapButton\"", "ns.BUTTON_NAME = \"ClearVueMinimapButton\""),
    ("Core.lua", "ns.ICON = MEDIA .. \"ClearView\"", "ns.ICON = MEDIA .. \"Clearview\""),
    ("Core.lua", "local MEDIA = \"Interface\\\\AddOns\\\\\" .. ADDON_NAME", "local MEDIA = \"Interface\\\\AddOns\\\\\" .. \"ClearVue\""),
    # Saved data: only what this version knows
    ("Core.lua", "\t\tif not KNOWN[key] then\n\t\t\tdb[key] = nil", "\t\tif false then\n\t\t\tdb[key] = nil"),
    ("Core.lua", "local SCHEMA = 1", "local SCHEMA = 2"),
    # The settings window: bigger, resizable, its size kept
    ("Core.lua", "ns.WINDOW = { width = 780, height = 650,", "ns.WINDOW = { width = 640, height = 540,"),
    ("Core.lua", "minWidth = 710, minHeight = 630,", "minWidth = 600, minHeight = 630,"),
    ("Core.lua", "maxWidth = 1600, maxHeight = 1100 }", "maxWidth = 1600, maxHeight = 2000 }"),
    ("Core.lua", "{ \"window\", \"errors\" }", "{ \"errors\" }"),
    ("Core.lua", "\t\tdb.window[dim[1]] = Finite(value) and", "\t\tdb.window[dim[1]] = type(value) == \"number\" and"),
    ("Core.lua", "and math.floor(math.max(dim[2], math.min(dim[3], value)) + 0.5) or nil", "and value or nil"),
    ("Core.lua", "\t\tif key ~= \"width\" and key ~= \"height\" then\n\t\t\tdb.window[key] = nil", "\t\tif false then\n\t\t\tdb.window[key] = nil"),
    ("Core.lua", "\tif not Finite(width) or not Finite(height) then\n\t\treturn false", "\tif not width or not height then\n\t\treturn false"),
    ("Core.lua", "\tns.db.window.width = math.floor(math.max(w.minWidth, math.min(w.maxWidth, width)) + 0.5)", "\tns.db.window.width = math.floor(width + 0.5)"),
    ("Core.lua", "\tns.db.window.height = math.floor(math.max(w.minHeight, math.min(w.maxHeight, height)) + 0.5)", "\tns.db.window.height = height"),
    ("Core.lua", "\tns.db.window = {}\n\tns.Options.ResetSize()", "\tns.Options.ResetSize()"),
    ("Core.lua", "\tns.db.window = {}\n\tns.Options.ResetSize()", "\tns.db.window = {}"),
    ("Options.lua", "\tlocal width, height = ns.db.window.width or w.width, ns.db.window.height or w.height", "\tlocal width, height = w.width, w.height"),
    ("Options.lua", "\t\twidth = math.max(w.minWidth, math.min(width, math.floor(screenWidth - 20)))", "\t\twidth = math.min(width, math.floor(screenWidth))"),
    ("Options.lua", "\t\theight = math.max(w.minHeight, math.min(height, math.floor(screenHeight - 40)))", "\t\theight = math.min(height, math.floor(screenHeight - 40))"),
    ("Options.lua", "\tcolumnWidth = math.floor(room / 3)", "\tcolumnWidth = 200"),
    ("Options.lua", "\t\tcolumnX[i] = COLUMN_LEFT + (i - 1) * (columnWidth + COLUMN_GAP)", "\t\tcolumnX[i] = COLUMN_LEFT + (i - 1) * columnWidth"),
    ("Options.lua", "\trow.text:SetWidth(columnWidth - row.indent - BOX - 8 - row.reserve)", "\trow.text:SetWidth(columnWidth - row.indent - BOX - 8)"),
    ("Options.lua", "\"GameFontNormal\", COUNT_WIDTH)", "\"GameFontNormal\")"),
    ("Options.lua", "\"GameFontHighlight\", STAY_WIDTH + 4)", "\"GameFontHighlight\", 30)"),
    ("Options.lua", "local COUNT_WIDTH = 30", "local COUNT_WIDTH = 10"),
    ("Options.lua", "\t\tns.Safe(\"options\", Relayout)", "\t\t-- not laid out again"),
    ("Options.lua", "\tfor _, row in ipairs(rows) do\n\t\tPlaceRow(row)", "\tfor _, row in ipairs({}) do\n\t\tPlaceRow(row)"),
    ("Options.lua", "\tpanel:SetResizable(true)", "\tpanel:SetResizable(false)"),
    ("Options.lua", "\tpcall(panel.SetResizeBounds, panel, w.minWidth, w.minHeight, w.maxWidth, w.maxHeight)", "\t-- no limits"),
    ("Options.lua", "\t\tif mouseButton == \"LeftButton\" then\n\t\t\tpanel:StartSizing", "\t\tif true then\n\t\t\tpanel:StartSizing"),
    ("Options.lua", "\t\t\tpanel:StartSizing(\"BOTTOMRIGHT\")", "\t\t\tpanel:StartMoving()"),
    ("Options.lua", "\t\tpanel:StopMovingOrSizing()\n\t\tns.Safe(\"options\", SaveSize)", "\t\tns.Safe(\"options\", SaveSize)"),
    ("Options.lua", "\t\tpanel:StopMovingOrSizing()\n\t\tns.Safe(\"options\", SaveSize)", "\t\tpanel:StopMovingOrSizing()"),
    ("Options.lua", "\tgrip:SetNormalTexture(GRIP .. \"Up\")", "\tgrip:SetNormalTexture(GRIP .. \"Down\")"),
    ("Options.lua", "\tgrip:SetPoint(\"BOTTOMRIGHT\", panel, \"BOTTOMRIGHT\", -6, 6)", "\tgrip:SetPoint(\"TOPRIGHT\", panel, \"TOPRIGHT\", -6, -6)"),
    ("Options.lua", "\tgrip:SetFrameLevel(panel:GetFrameLevel() + 10)", "\tgrip:SetFrameLevel(panel:GetFrameLevel())"),
    ("Options.lua", "\t\tpanel:SetSize(ns.WINDOW.width, ns.WINDOW.height)", "\t\tpanel:SetSize(ns.WINDOW.minWidth, ns.WINDOW.minHeight)"),
    # The icon centred: in the minimap button's ring, and in the window's portrait
    ("Core.lua", "local RING_X, RING_Y = 0.3125, 0.297", "local RING_X, RING_Y = 0.31, 0.31"),
    ("Core.lua", "\ticon:SetPoint(\"CENTER\", button, \"TOPLEFT\", size * RING_X, -size * RING_Y)", "\ticon:SetPoint(\"CENTER\", button, \"CENTER\", 0, 0)"),
    ("Core.lua", "\ticon:ClearAllPoints()\n\ticon:SetPoint", "\ticon:SetPoint"),
    ("Core.lua", "\ticon:SetTexCoord(0.03, 0.97, 0.03, 0.97)", "\ticon:SetTexCoord(0.05, 0.95, 0.05, 0.95)"),
    ("Core.lua", "\t\ticon:AddMaskTexture(mask)", "\t\t-- not masked"),
    ("Core.lua", "TempPortraitAlphaMask\"\nns.RING_X", "TempPortraitMask\"\nns.RING_X"),
    ("Core.lua", "\t\tmask:SetTexture(ROUND_MASK, \"CLAMPTOBLACKADDITIVE\", \"CLAMPTOBLACKADDITIVE\")", "\t\tmask:SetTexture(ROUND_MASK)"),
    ("Core.lua", "\t\tmask:SetAllPoints(icon)", "\t\tmask:SetAllPoints(button)"),
    ("Core.lua", "\tns.Safe(\"minimap button\", FitIcon, ns.button)\n", "\n"),
    ("Options.lua", "\t\t\t\tpcall(frame.SetPortraitTexCoord, frame, PORTRAIT_COORDS[1], PORTRAIT_COORDS[2], PORTRAIT_COORDS[3], PORTRAIT_COORDS[4])", "\t\t\t\t-- left as it is"),
    ("Options.lua", "local PORTRAIT_COORDS = { 0.03 - 2 * 0.94 / 58, 0.03 + 60 * 0.94 / 58, 0.03, 0.03 + 62 * 0.94 / 58 }", "local PORTRAIT_COORDS = { 0.03 - 2 * 0.94 / 58, 0.03 + 60 * 0.94 / 58, 0, 62 * 0.94 / 58 }"),
    # The controller's action bars, group by group
    ("Elements.lua", "local root = _G.GamepadMainActionBarFrame", "local root = _G.GamepadActionBarEditFrame"),
    ("Elements.lua", "{ key = \"gamepad\", label = \"Controller Bars\", captured = true", "{ key = \"gamepad\", label = \"Controller Bars\", captured = false"),
    ("Elements.lua", "{ key = \"gamepad\", label = \"Controller Bars\"", "{ key = \"gamepad\", label = \"Controller bars\""),
    ("Elements.lua", "left = { parentKeys = { \"LeftCenteredAnchor\", \"LeftClassAction\", \"LeftInputPrompt\" } },", "left = { parentKeys = { \"LeftCenteredAnchor\", \"LeftInputPrompt\" } },"),
    ("Elements.lua", "right = { parentKeys = { \"RightCenteredAnchor\",", "right = { parentKeys = { \"LeftCenteredAnchor\","),
    ("Elements.lua", "both = { parentKeys = { \"BottomCenteredAnchor\" } },", "both = { parentKeys = { \"TopCenteredAnchor\" } },"),
    ("Elements.lua", "local group = groups[sideOf[frame] or \"top\"]", "local group = groups.top"),
    ("Elements.lua", "if type(frame) == \"table\" and frame ~= unit then", "if type(frame) == \"table\" then"),
    ("Elements.lua", "for _, holder in ipairs({ unit, root }) do", "for _, holder in ipairs({ unit }) do"),
    ("Elements.lua", "\t\tAdd(ns.Call(holder.GetRegions, holder))\n", "\n"),
    ("Elements.lua", "\t\tgroups.top[1] = root\n", "\n"),
    ("Elements.lua", "function Elements.Follow()\n\tgamepadGroups = nil", "function Elements.Follow()\n\tlocal _ = gamepadGroups"),
    ("Elements.lua", "piece.part, piece.category, piece.found, piece.follow = element, category, {}, true", "piece.part, piece.category, piece.found, piece.follow = element, category, {}, false"),
    ("Elements.lua", "\t\t\telement.found = found\n", "\n"),
    ("Elements.lua", "\t\t\tif Inside(frame, own) then\n\t\t\t\treturn unit", "\t\t\tif frame == own then\n\t\t\t\treturn unit"),
    ("Elements.lua", "label = \"Controller Bars, right trigger\"", "label = \"Controller Bars, right\""),
    # Key presses
    ("Moments.lua", "\t\tif bar and GameOwnButton(bar, index) then\n\t\t\treturn nil", "\t\tif false then\n\t\t\treturn nil"),
    ("Moments.lua", "ns.Call(button.GetParent, button) == right", "true"),
    ("Moments.lua", "\tif type(top) ~= \"table\" or bar ~= top then", "\tif type(top) ~= \"table\" then"),
    ("Moments.lua", "\tif not ns.settings.keys or not Active() then\n\t\treturn\n\tend\n\tlocal unit = ns.Elements.UnitOf(frame)", "\tif not ns.settings.keys then\n\t\treturn\n\tend\n\tlocal unit = ns.Elements.UnitOf(frame)"),
    ("Moments.lua", "\tlocal unit = ns.Elements.UnitOf(frame)\n\tif unit and ns.profile.captured[ns.Elements.PartOf(unit).key] then", "\tlocal unit = ns.Elements.UnitOf(frame)\n\tif unit then"),
    ("Moments.lua", "\t\t\t\tpressed[piece.key], held[piece.key] = nil, nil\n", "\n"),
    ("Moments.lua", "\t\t\treturn ns.Call(GetActionButtonForID, id)", "\t\t\treturn _G.MainActionBar"),
    ("Moments.lua", "\t\treturn name and _G[name] or nil", "\t\treturn _G.MultiBarBottomLeft"),
    ("Moments.lua", "name = \"PressActionButton\"", "name = \"PressActionButtons\""),
    ("Moments.lua", "{ owner = \"StanceBar\", name = \"Select\"", "{ owner = \"StanceBar\", name = \"SetSelected\""),
    ("Moments.lua", "{ owner = \"PetActionBar\", name = \"PetActionButtonDown\"", "{ owner = \"PetActionBar\", name = \"PetActionButtonUp\""),
    ("Moments.lua", "\tif type(unit) ~= \"table\" then\n\t\treturn root\n\tend\n\tlocal bar", "\tif type(unit) ~= \"table\" then\n\t\treturn nil\n\tend\n\tlocal bar"),
    ("Moments.lua", "\tif ns.Known(ns.Call(mode.IsLeftModifierDown)) or ns.Known(ns.Call(mode.IsRightModifierDown))", "\tif ns.Known(ns.Call(mode.IsLeftModifierDown))"),
    ("Moments.lua", "\t\tor ns.Known(ns.Call(mode.IsTargetingModifierDown)) then", "\t\tor false then"),
    ("Moments.lua", "or ns.Known(ns.Call(root.IsVisible, root)) ~= true then", "then"),
    ("Moments.lua", "\t\tlocal left = at + s.keyStay - now", "\t\tlocal left = at + 3 - now"),
    ("Moments.lua", "\tif held[unit.key] then\n\t\treturn \"held\"", "\tif false then\n\t\treturn \"held\""),
    ("Moments.lua", "\t\tNote(unit, GetTime())\n\t\tPoke()", "\t\tNote(unit, GetTime())"),
    ("Fader.lua", "\t\t\t\tpressedHold, pressedLeft = ns.Moments.KeyHold(unit, now)", "\t\t\t\tpressedHold, pressedLeft = nil, nil"),
    ("Fader.lua", "\t\tns.Moments.ForgetKeys() -- (presses from before it was turned on do not count)", "\t\tlocal _ = 0"),
    ("Fader.lua", "\t\tns.Moments.ForgetPointer()\n\t\tns.Moments.ForgetKeys()", "\t\tns.Moments.ForgetPointer()"),
    ("Fader.lua", "\t\t\tns.Moments.ForgetPointer(key)\n\t\t\tns.Moments.ForgetKeys(key)", "\t\t\tns.Moments.ForgetPointer(key)"),
    ("Fader.lua", "\telseif target ~= nil then\n\t\tns.Moments.ReadTriggers(now)", "\telseif false then\n\t\tns.Moments.ReadTriggers(now)"),
    ("Fader.lua", "pointed = string.format(\"shown after a key press: %s, %d s more\"", "pointed = string.format(\"shown after a press: %s, %d s more\""),
    ("Fader.lua", "pointed = \"shown while a trigger is held: \" .. unit.label", "pointed = \"shown after a key press: \" .. unit.label"),
    ("Fader.lua", "\t\t\tns.Safe(\"chat\", ns.Moments.WatchChat)\n\t\t\tns.Safe(\"keys\", ns.Moments.WatchKeys)", "\t\t\tns.Safe(\"chat\", ns.Moments.WatchChat)"),
    ("Core.lua", "\tkeys = true, -- a captured bar shows", "\tkeys = false, -- a captured bar shows"),
    ("Core.lua", "\tkeyStay = 3, -- ...", "\tkeyStay = 5, -- ..."),
    ("Core.lua", "ns.KEY_STAY_CHOICES = { 1, 2, 3, 5, 10 }", "ns.KEY_STAY_CHOICES = { 0, 1, 2, 3, 5, 10 }"),
    ("Core.lua", "hoverStay = ns.HOVER_STAY_CHOICES,\n\tkeyStay = ns.KEY_STAY_CHOICES, hitStay", "hoverStay = ns.HOVER_STAY_CHOICES,\n\thitStay"),
    ("Core.lua", "elseif command == \"keys\" or command == \"key\" or command == \"press\" then", "elseif command == \"keys\" or command == \"press\" then"),
    ("Core.lua", "minHeight = 630,", "minHeight = 610,"),
    ("Core.lua", "\tprint(string.format(\"  Keys: %s; %d of %d of the game's key functions watched. %s\", Echo(pressedLately), hooks, hookable, KeyLine()))\n", "\n"),
    ("Core.lua", "if unit.key == \"main\" or (controller and part.key == \"gamepad\") or (other and others < 5) then", "if unit.key == \"main\" or (other and others < 5) then"),
    ("Core.lua", "\tprint(\"  \" .. KeyLine())\n", "\n"),
    ("Options.lua", "\tSettingRow(column, y, \"keys\", \"Show on key press\",", "\tSettingRow(column, y, \"keysOn\", \"Show on key press\","),
    ("Options.lua", "\t\t\treturn not ns.settings.keys\n\t\tend, \"Show on key press is off", "\t\t\treturn not ns.settings.hover\n\t\tend, \"Show on key press is off"),
    # Hits and heals (1.3.0): the Player frame or Pet Frame out of combat
    ("Moments.lua", "local HIT_KINDS = { WOUND = \"hit\", HEAL = \"heal\", ENERGIZE = \"power\" }", "local HIT_KINDS = { WOUND = \"hit\", HEAL = \"heal\" }"),
    ("Moments.lua", "local HIT_KINDS = { WOUND = \"hit\", HEAL = \"heal\", ENERGIZE = \"power\" }", "local HIT_KINDS = { WOUND = \"hit\", ENERGIZE = \"power\" }"),
    ("Moments.lua", "local HIT_KINDS = { WOUND = \"hit\", HEAL = \"heal\", ENERGIZE = \"power\" }", "local HIT_KINDS = { WOUND = \"hit\", HEAL = \"heal\", ENERGIZE = \"power\", MISS = \"miss\" }"),
    ("Moments.lua", "{ player = \"player\", vehicle = \"player\", pet = \"pet\" }", "{ player = \"player\", pet = \"pet\" }"),
    ("Moments.lua", "{ player = \"player\", vehicle = \"player\", pet = \"pet\" }", "{ player = \"player\", vehicle = \"player\", pet = \"player\" }"),
    ("Moments.lua", "if not s or not s.hits or not Active() or ns.InCombat() or not ns.profile.captured[key] then", "if not s or not Active() or ns.InCombat() or not ns.profile.captured[key] then"),
    ("Moments.lua", "if not s or not s.hits or not Active() or ns.InCombat() or not ns.profile.captured[key] then", "if not s or not s.hits or ns.InCombat() or not ns.profile.captured[key] then"),
    ("Moments.lua", "if not s or not s.hits or not Active() or ns.InCombat() or not ns.profile.captured[key] then", "if not s or not s.hits or not Active() or not ns.profile.captured[key] then"),
    ("Moments.lua", "if not s or not s.hits or not Active() or ns.InCombat() or not ns.profile.captured[key] then", "if not s or not s.hits or not Active() or ns.InCombat() then"),
    ("Moments.lua", "\thitAt[key], hitKind[key] = GetTime(), word\n\tPoke()", "\thitAt[key], hitKind[key] = GetTime(), word"),
    ("Moments.lua", "local left = at + ns.settings.hitStay - now", "local left = at + 5 - now"),
    ("Moments.lua", "local left = at + ns.settings.hitStay - now\n\t\tif left > 0 then", "local left = at + ns.settings.hitStay - now\n\t\tif left > -1 then"),
    ("Moments.lua", "\t\thitAt[key], hitKind[key] = nil, nil", "\t\thitKind[key] = nil"),
    ("Moments.lua", "\t\thitAt, hitKind = {}, {}", "\t\thitKind = {}"),
    ("Moments.lua", "\tns.On(\"UNIT_COMBAT\", Moments.OnUnitCombat)", "\t-- (not watched)"),
    ("Moments.lua", "\thitsSeen = hitsSeen + 1\n", "\n"),
    ("Moments.lua", "unit.label, hitKind[unit.key] or \"?\", now - at)", "unit.label, \"?\", now - at)"),
    ("Fader.lua", "\t\tns.Moments.ForgetKeys()\n\t\tns.Moments.ForgetHits()", "\t\tns.Moments.ForgetKeys()"),
    ("Fader.lua", "\tif not s.hits or ns.InCombat() then\n\t\tns.Moments.ForgetHits()", "\tif not s.hits then\n\t\tns.Moments.ForgetHits()"),
    ("Fader.lua", "\tif not s.hits or ns.InCombat() then\n\t\tns.Moments.ForgetHits()", "\tif ns.InCombat() then\n\t\tns.Moments.ForgetHits()"),
    ("Fader.lua", "\t\t\t\tif not testLeft then\n\t\t\t\t\thitHold", "\t\t\t\tif true then\n\t\t\t\t\thitHold"),
    ("Fader.lua", "\t\telseif hitHold then\n\t\t\t\twanted[key] = 1", "\t\telseif false then\n\t\t\t\twanted[key] = 1"),
    ("Fader.lua", "\"shown after a hit or heal: %s, %d s more\"", "\"shown after a hit: %s, %d s more\""),
    ("Fader.lua", "\t\t\tns.Moments.ForgetKeys(key)\n\t\t\tns.Moments.ForgetHits(key)", "\t\t\tns.Moments.ForgetKeys(key)"),
    ("Core.lua", "\thits = true, -- out of combat", "\thits = false, -- out of combat"),
    ("Core.lua", "\thitStay = 5, -- ...", "\thitStay = 3, -- ..."),
    ("Core.lua", "ns.HIT_STAY_CHOICES = { 2, 3, 5, 10, 20 }", "ns.HIT_STAY_CHOICES = { 0, 2, 3, 5, 10, 20 }"),
    ("Core.lua", "keyStay = ns.KEY_STAY_CHOICES, hitStay = ns.HIT_STAY_CHOICES }", "keyStay = ns.KEY_STAY_CHOICES }"),
    ("Core.lua", "\treturn ns.SetChoice(\"hitStay\", seconds)", "\treturn ns.SetChoice(\"keyStay\", seconds)"),
    ("Core.lua", "command == \"hit\" or command == \"heal\" or command == \"heals\"", "command == \"hit\" or command == \"heals\""),
    ("Core.lua", "if onoff and not ns.profile.captured.player and not ns.profile.captured.pet then", "if onoff and not ns.profile.captured.player then"),
    ("Core.lua", "\tprint(\"  \" .. HitLine())\n", "\n"),
    ("Core.lua", "\tprint(string.format(\"  Hits: %s; %d seen for you or your pet since login. %s\", Echo(hitsLately), hitsSeen, HitLine()))\n", "\n"),
    ("Core.lua", "height = 650,", "height = 600,"),
    ("Options.lua", "\tDimWhen(SettingRow(column, y, \"hits\", \"Show on hit or heal\",", "\tDimWhen(SettingRow(column, y, \"hitsOn\", \"Show on hit or heal\","),
    ("Options.lua", "\treturn not ns.profile.captured.player and not ns.profile.captured.pet", "\treturn not ns.profile.captured.player"),
    ("Options.lua", "\t\t\treturn not ns.settings.hits or HitFramesNotCaptured()", "\t\t\treturn HitFramesNotCaptured()"),
    ("Options.lua", "\t\t\tif type(note) == \"function\" then\n\t\t\t\tnote = note()", "\t\t\tif false then\n\t\t\t\tnote = note()"),
    ("Options.lua", "\t\t\tif not ns.settings.hits then\n\t\t\t\treturn \"Show on hit or heal is off", "\t\t\tif false then\n\t\t\t\treturn \"Show on hit or heal is off"),
    # The status bars follow their bars between the holders
    ("Elements.lua", "ns.Plain(rawget(holder, \"shownBarIndex\")) == wanted", "ns.Plain(rawget(holder, \"shownBarIndex\")) ~= wanted"),
    ("Elements.lua", "ns.Plain(rawget(holder, \"shownBarIndex\")) == wanted", "ns.Plain(rawget(holder, \"pendingBarToShowIndex\")) == wanted"),
    ("Elements.lua", "frames = StatusBar(\"Experience\", 4)", "frames = StatusBar(\"Experience\", 1)"),
    ("Elements.lua", "frames = StatusBar(\"Reputation\", 1)", "frames = StatusBar(\"Experience\", 4)"),
    ("Elements.lua", "local wanted = (type(bars) == \"table\" and ns.Plain(rawget(bars, which))) or fallback", "local wanted = fallback + 0 * #which"),
    ("Elements.lua", "StatusBar(\"Experience\", 4), follow = true,", "StatusBar(\"Experience\", 4),"),
    ("Elements.lua", "\t\tif unit.follow then\n\t\t\tRescan(unit)", "\t\tif false then\n\t\t\tRescan(unit)"),
    ("Fader.lua", "\t\tns.Safe(\"follow\", ns.Elements.Follow)\n", "\n"),
    ("Elements.lua", "\t\tif not keep[frame] then\n\t\t\tRelease(frame)", "\t\tif false then\n\t\t\tRelease(frame)"),
    ("Core.lua", "\t\tif captured[new] == nil then\n\t\t\tcaptured[new] = captured[old]", "\t\tif true then\n\t\t\tcaptured[new] = captured[old]"),
    ("Core.lua", "\t\t\tcaptured[new] = captured[old]\n", "\n"),
    ("Core.lua", "{ status1 = \"experience\", status2 = \"reputation\" }", "{ status1 = \"reputation\", status2 = \"experience\" }"),
    ("Elements.lua", "label = \"Experience Bar\"", "label = \"Status bar 1\""),
    ("Elements.lua", "key = \"menu\", label = \"Menu and Bags\"", "key = \"menu\", label = \"Menu and bags\""),
]

def Try(item):
    i, (fname, old, new) = item
    tmp = pathlib.Path(tempfile.mkdtemp()) / NAME
    try:
        shutil.copytree(SRC, tmp, ignore=shutil.ignore_patterns("tests"))
        text = (tmp / fname).read_text()
        if text.count(old) != 1:
            return i, f"pattern found {text.count(old)} times in {fname}: {old[:60]!r}"
        (tmp / fname).write_text(text.replace(old, new))
        r = subprocess.run([sys.executable, str(HERE / "run.py"), "--addon", str(tmp), "--ui", _a.ui, "--soak", str(_a.soak)],
                           capture_output=True, text=True)
        return i, None if r.returncode != 0 else f"NOT caught: {fname}: {old[:80]!r}"
    finally:
        shutil.rmtree(tmp.parent, ignore_errors=True)


# The suite must pass unbroken at this soak length first, or every mutation would
# look caught (a soak coverage floor not met at 600 steps once did just that).
_base = subprocess.run([sys.executable, str(HERE / "run.py"), "--addon", str(SRC), "--ui", _a.ui, "--soak", str(_a.soak)],
                       capture_output=True, text=True)
if _base.returncode != 0:
    print(_base.stdout[-2000:])
    sys.exit(f"the unbroken suite fails at --soak {_a.soak}: fix that first")

with concurrent.futures.ThreadPoolExecutor(max_workers=_a.jobs) as pool:
    results = sorted(pool.map(Try, enumerate(M, 1)))
missed = [(i, why) for i, why in results if why]
for i, why in missed:
    print(f"{i}: {why}")
print(f"{len(M) - len(missed)} of {len(M)} caught")
sys.exit(1 if missed else 0)
