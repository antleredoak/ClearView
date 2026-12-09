-- SPDX-License-Identifier: MIT
-- ClearView: hide the parts of the screen you pick, with one switch.
--
-- Deliberately simple. You capture parts of the screen (the action bars by
-- default) in the settings window. Right-click the minimap button to turn hiding
-- on or off: on, the captured parts are hidden, and come back only in combat (a
-- setting, and for a while after if you like) and while the game's Edit Mode is
-- open. A part you point at shows, and hides again a moment after the pointer
-- leaves it; a bar shows when you press a key bound to it (with a controller,
-- only the group of buttons in use), and hides again a moment after; a captured
-- chat comes back while you type and for a while after a new message
-- (settings). "Test (5 s)" hides them for five seconds to see what it looks like.
--
-- Core: namespace, saved settings, combat state, events, the minimap button, the slash command.
--   Elements.lua  the parts of the game's screen that can be hidden, in groups;
--                 hiding one keeps the game's own changes to it
--   Moments.lua   Edit Mode, the test, typing and new messages in chat, the
--                 pointer, and key presses
--   Fader.lua     whether the captured parts show now, and the fading
--   Options.lua   the settings window
--
-- What the game allows (WoW Forever, interface 16001):
--   Addons may not show, hide, move or change the mouse handling of the game's
--   action bars and unit frames in combat; they may change how see-through they
--   are. So a hidden part is still there: its key bindings work, and its buttons
--   can still be clicked where they are.

local ADDON_NAME, ns = ...

ns.name = ADDON_NAME
ns.title = "ClearView"
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "dev"
ns.BUTTON_NAME = "ClearViewMinimapButton"

local PREFIX = "|cffffd100ClearView|r: "

-- ---------------------------------------------------------------------------
-- Utilities
-- ---------------------------------------------------------------------------

function ns.Print(msg)
	print(PREFIX .. tostring(msg))
end

-- Text from elsewhere, made safe to show in chat ("|" starts the game's codes).
local function Echo(text)
	return (string.gsub(tostring(text), "|", "||"))
end
ns.Echo = Echo

local saidError = false
function ns.LogError(where, err)
	local db = ns.db
	if not db then
		return
	end
	local errors = db.errors
	errors[#errors + 1] = { time = time(), version = ns.version, where = tostring(where), message = tostring(err) }
	while #errors > 20 do
		table.remove(errors, 1)
	end
	-- The game shows addon errors only when its "Lua errors" option is on, so
	-- the first one each session is said in chat.
	if not saidError then
		saidError = true
		print(PREFIX .. "ran into an error (" .. Echo(where) .. "): " .. Echo(string.sub(tostring(err), 1, 160))
			.. " |cffffd100/cv debug|r shows more.")
	end
end

-- Runs fn; a failure is logged and handed to the game's error handler, never rethrown.
function ns.Safe(where, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		pcall(ns.LogError, where, err)
		local handler = geterrorhandler and geterrorhandler()
		if handler then
			pcall(handler, err)
		end
	end
	return ok
end

-- For code that runs many times a second: each distinct error is logged once per
-- session, and only the first one is handed to the game's error handler.
local reported = {}
function ns.ReportOnce(where, err)
	local message = tostring(err)
	if reported[message] then
		return
	end
	reported[message] = true
	pcall(ns.LogError, where, message)
	if not reported.handed then
		reported.handed = true
		local handler = geterrorhandler and geterrorhandler()
		if handler then
			pcall(handler, message)
		end
	end
end

-- The game hides some values from addons ("secret values", mostly in combat and
-- in instances): they may be passed on but not compared, added or tested.
local function IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value) == true
end
ns.IsSecret = IsSecret

-- A number that can be used, or nil (missing, secret, NaN).
function ns.Plain(value)
	if type(value) ~= "number" or IsSecret(value) or value ~= value then
		return nil
	end
	return value
end

-- A string that can be used, or nil.
function ns.Text(value)
	if type(value) ~= "string" or IsSecret(value) then
		return nil
	end
	return value
end

-- A yes or no that can be used; nil when it is secret or not a boolean.
function ns.Known(value)
	if IsSecret(value) or type(value) ~= "boolean" then
		return nil
	end
	return value
end

-- Calls a game function; nil if it is missing or fails.
function ns.Call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local result = { pcall(fn, ...) }
	if not result[1] then
		return nil
	end
	return unpack(result, 2, table.maxn(result))
end

-- The game's atlas (a named piece of its art), or nil when this client lacks it.
function ns.AtlasInfo(name)
	local get = C_Texture and C_Texture.GetAtlasInfo
	local info = ns.Call(get, name)
	if type(info) == "table" then
		return info
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
		if not pcall(frame.RegisterEvent, frame, event) then
			pcall(ns.LogError, "register", event)
		end
	end
	list[#list + 1] = fn
end

frame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if list then
		for i = 1, #list do
			ns.Safe(event, list[i], ...)
		end
	end
end)

-- ---------------------------------------------------------------------------
-- In combat
-- ---------------------------------------------------------------------------
-- Your own combat state, from PLAYER_REGEN_DISABLED to PLAYER_REGEN_ENABLED.
-- (InCombatLockdown is not used for this: it only turns true after
-- PLAYER_REGEN_DISABLED has been handled.)

local inCombat = false
local combatEndedAt -- GetTime() when your last fight ended (nil: none since login)

function ns.InCombat()
	return inCombat
end

-- Seconds the captured parts still stay after your last fight ("After a fight"),
-- or nil when that time is over (or you are still fighting).
function ns.AfterCombatLeft(now)
	if inCombat or not combatEndedAt then
		return nil
	end
	local left = combatEndedAt + ns.settings.combatStay - (now or GetTime())
	if left > 0 then
		return left
	end
	return nil
end

-- Reads the state at login (a /reload in combat starts in combat).
function ns.ReadCombat()
	inCombat = ns.Known(ns.Call(UnitAffectingCombat, "player")) == true or InCombatLockdown() == true
end

local function CombatChanged(value)
	if inCombat and not value then
		combatEndedAt = GetTime()
	end
	inCombat = value
	if ns.Fader and ns.settings then
		ns.Fader.Wake()
	end
end

ns.On("PLAYER_REGEN_DISABLED", function()
	CombatChanged(true)
end)

ns.On("PLAYER_REGEN_ENABLED", function()
	CombatChanged(false)
end)

-- ---------------------------------------------------------------------------
-- Saved data
-- ---------------------------------------------------------------------------
-- ClearViewDB (account-wide):
--   settings   enabled (hiding on), combat (captured parts show in combat),
--              combatStay (seconds they stay after a fight; COMBAT_STAY_CHOICES),
--              hover (a part shows under the pointer), hoverStay (seconds it
--              stays after the pointer leaves; HOVER_STAY_CHOICES),
--              keys (a bar shows when a key bound to it is pressed), keyStay
--              (seconds it stays after; KEY_STAY_CHOICES),
--              hits (the Player frame or Pet Frame shows when you or your pet
--              is hit or healed out of combat), hitStay (seconds it stays
--              after; HIT_STAY_CHOICES),
--              chatTyping, chatPlayers, chatGame (a captured chat comes back
--              while you type, for players' messages, for the game's own),
--              chatStay (seconds it stays after; STAY_CHOICES)
--   captured   [part key] = true when the part is captured
--   minimap    the minimap button: angle, hide
--   characters ["Name - Realm"] = a character's own settings (see "Settings for
--              all characters, or this character only" below)
--   window     the settings window's size: width, height (nil: the default)
--   welcomed   the one-time chat line has been shown
--   schema     the layout of this table (1)
--   errors     the last few errors, for diagnosis

ns.DEFAULTS = {
	enabled = true, -- hiding on: the captured parts are hidden
	combat = true, -- the captured parts show while you are in combat
	combatStay = 0, -- ... and this many seconds after the fight ends (0: they hide at once)
	hover = true, -- a captured part shows while the pointer is on it
	hoverStay = 2, -- ... and this many seconds after the pointer leaves it
	keys = true, -- a captured bar shows when you press a key bound to it (a controller: the group in use)
	keyStay = 3, -- ... and this many seconds after the last press (or after you let go of a trigger)
	hits = true, -- out of combat, the Player frame shows when you are hit or healed, the Pet Frame for your pet
	hitStay = 5, -- ... and this many seconds after the last hit or heal
	chatTyping = true, -- a captured chat shows while you type
	chatPlayers = true, -- ... and for a while after a player's message
	chatGame = true, -- ... and after the game's own (system, loot, other addons)
	chatStay = 10, -- seconds the chat stays after the last message or your typing
}

-- The choices for how long things stay (seconds), and how they are written.
ns.STAY_CHOICES = { 5, 10, 20, 30, 60 } -- the chat, after a message or your typing
ns.COMBAT_STAY_CHOICES = { 0, 2, 5, 10, 20, 30 } -- the captured parts, after a fight
ns.HOVER_STAY_CHOICES = { 0, 1, 2, 3, 5, 10 } -- a part, after the pointer leaves it
-- A bar, after the last key press (no "at once": a key press is over before
-- the bar could show).
ns.KEY_STAY_CHOICES = { 1, 2, 3, 5, 10 }
-- The Player frame or Pet Frame, after the last hit or heal (no "at once"
-- either; heals over time tick every few seconds, so 5 by default keeps the
-- frame up between ticks rather than blinking).
ns.HIT_STAY_CHOICES = { 2, 3, 5, 10, 20 }
ns.CHOICES = { chatStay = ns.STAY_CHOICES, combatStay = ns.COMBAT_STAY_CHOICES, hoverStay = ns.HOVER_STAY_CHOICES,
	keyStay = ns.KEY_STAY_CHOICES, hitStay = ns.HIT_STAY_CHOICES }

-- Whether a value is one of a setting's choices.
function ns.IsChoice(key, value)
	for _, choice in ipairs(ns.CHOICES[key] or {}) do
		if value == choice then
			return true
		end
	end
	return false
end

function ns.StayLabel(seconds)
	if seconds == 0 then
		return "At once"
	elseif seconds == 60 then
		return "1 min"
	end
	return tostring(seconds) .. " s"
end

local SCHEMA = 1
local DEFAULT_ANGLE = 285 -- the button's place on the minimap's ring, in degrees (dragging it saves another)
local KNOWN = { settings = true, captured = true, minimap = true, characters = true, window = true, welcomed = true, schema = true,
	errors = true }

-- The settings window's size: the default, and the smallest and largest it may be
-- dragged to (the smallest still fits everything).
ns.WINDOW = { width = 780, height = 650, minWidth = 710, minHeight = 630, maxWidth = 1600, maxHeight = 1100 }

-- A number that is not NaN or infinite.
local function Finite(value)
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- The keys of one set of settings: the shared ones at the top of ClearViewDB,
-- or a character's own in ClearViewDB.characters.
local PROFILE_KEYS = { "settings", "captured", "minimap" }

-- One set of settings made sound: every setting there, of the right kind and
-- one of its choices; every part captured or not; the minimap button's place.
local function RepairProfile(p)
	for _, key in ipairs(PROFILE_KEYS) do
		if type(p[key]) ~= "table" then
			p[key] = {}
		end
	end
	local s = p.settings
	for key in pairs(s) do
		if ns.DEFAULTS[key] == nil then
			s[key] = nil
		end
	end
	for key, default in pairs(ns.DEFAULTS) do
		if type(s[key]) ~= type(default) then
			s[key] = default
		end
	end
	for key in pairs(ns.CHOICES) do
		if not ns.IsChoice(key, s[key]) then
			s[key] = ns.DEFAULTS[key]
		end
	end
	-- Each part: captured or not; keys for parts this version does not know are dropped.
	local captured = p.captured
	-- The status bars' older names (1.0): the first holder was mostly experience.
	-- (The old keys are dropped and odd values repaired just below.)
	for old, new in pairs({ status1 = "experience", status2 = "reputation" }) do
		if captured[new] == nil then
			captured[new] = captured[old]
		end
	end
	for key in pairs(captured) do
		if not ns.Elements.Get(key) then
			captured[key] = nil
		end
	end
	for _, element in ipairs(ns.Elements.List()) do
		if type(captured[element.key]) ~= "boolean" then
			captured[element.key] = element.captured
		end
	end
	if not Finite(p.minimap.angle) then
		p.minimap.angle = DEFAULT_ANGLE
	end
	p.minimap.hide = p.minimap.hide == true
end

-- A copy of a saved value, tables and all (a character's own settings start as
-- a copy of the shared ones, and must not share tables with them).
local function Copy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = Copy(v)
	end
	return out
end

local function CopyProfile(from, to)
	for _, key in ipairs(PROFILE_KEYS) do
		to[key] = Copy(from[key])
	end
end

-- The characters' own settings: entries named "Name - Realm", each with
--   own       true while that character uses its own settings
--   settings, captured, minimap   its own (kept when it goes back to the
--             shared ones, for next time)
local CHARACTER_KEYS = { own = true, settings = true, captured = true, minimap = true }

local function RepairCharacters(db)
	if type(db.characters) ~= "table" then
		db.characters = {}
	end
	local characters = db.characters
	for name, entry in pairs(characters) do
		if type(name) ~= "string" or name == "" or type(entry) ~= "table" then
			characters[name] = nil
		else
			for key in pairs(entry) do
				if not CHARACTER_KEYS[key] then
					entry[key] = nil
				end
			end
			entry.own = entry.own == true or nil
			if type(entry.settings) == "table" or entry.own then
				-- Its own settings: in use, or kept. Own, but lost (a damaged
				-- file): it starts again from the shared ones.
				if type(entry.settings) ~= "table" then
					CopyProfile(db, entry)
				end
				RepairProfile(entry)
			else
				entry.captured, entry.minimap = nil, nil
			end
			if next(entry) == nil then
				characters[name] = nil
			end
		end
	end
end

local function InitDB()
	if type(ClearViewDB) ~= "table" then
		ClearViewDB = {}
	end
	local db = ClearViewDB
	for key in pairs(db) do
		if not KNOWN[key] then
			db[key] = nil
		end
	end
	for _, key in ipairs({ "window", "errors" }) do
		if type(db[key]) ~= "table" then
			db[key] = {}
		end
	end
	RepairProfile(db)
	RepairCharacters(db)
	-- The window's size: a number within the limits, or the default (nil).
	local w = ns.WINDOW
	for _, dim in ipairs({ { "width", w.minWidth, w.maxWidth }, { "height", w.minHeight, w.maxHeight } }) do
		local value = db.window[dim[1]]
		db.window[dim[1]] = Finite(value) and math.floor(math.max(dim[2], math.min(dim[3], value)) + 0.5) or nil
	end
	for key in pairs(db.window) do
		if key ~= "width" and key ~= "height" then
			db.window[key] = nil
		end
	end
	db.welcomed = db.welcomed == true or nil
	db.schema = SCHEMA
	ns.db = db
	ns.UseProfile()
end

-- ---------------------------------------------------------------------------
-- Settings for all characters, or this character only
-- ---------------------------------------------------------------------------
-- The settings at the top of ClearViewDB (settings, captured, minimap) are
-- shared by every character on the account. A character can have its own
-- instead, in ClearViewDB.characters["Name - Realm"]. The first time it takes
-- them, they start as a copy of the shared ones, so nothing changes on screen
-- until something is changed; going back to the shared ones keeps its own for
-- next time. ns.profile is the set in use (ClearViewDB itself, or the
-- character's entry), and ns.settings its settings.

-- This character's name and realm ("Name - Realm"), or nil while the game has
-- not said them yet.
local function CharacterKey()
	local name = ns.Text(ns.Call(UnitName, "player"))
	local realm = ns.Text(ns.Call(GetRealmName))
	if not name or name == "" or not realm or realm == "" then
		return nil
	end
	return name .. " - " .. realm
end

-- Points ns.profile and ns.settings at the settings in use, and the minimap
-- button at its place in them.
function ns.UseProfile()
	local db = ns.db
	ns.character = ns.character or CharacterKey()
	local entry = ns.character and db.characters[ns.character]
	if entry and entry.own and type(entry.settings) == "table" then
		ns.profile = entry
	else
		ns.profile = db
	end
	ns.settings = ns.profile.settings
	local button = ns.button
	if button then
		button.settings = ns.profile.minimap
		ns.MinimapButton.Place(button)
		ns.MinimapButton.SetShown(button, not ns.profile.minimap.hide)
	end
end

-- Whether this character uses its own settings.
function ns.OwnSettings()
	return ns.profile ~= nil and ns.profile ~= ns.db
end

-- How many characters have their own settings in use (for /cv debug).
function ns.CountOwnSettings()
	local n = 0
	for _, entry in pairs(ns.db.characters) do
		if entry.own then
			n = n + 1
		end
	end
	return n
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
-- Every change goes through here: saved, shown at once, and the settings
-- window and the minimap button updated.

-- The minimap button shows whether hiding is on: in color when on; grey,
-- dimmed and with a grey rim when off.
local function ShowButtonState()
	local button = ns.button
	if not button then
		return
	end
	local on = ns.settings.enabled
	if button.icon then
		button.icon:SetDesaturated(not on)
		button.icon:SetAlpha(on and 1 or 0.45)
	end
	if button.border then
		button.border:SetDesaturated(not on)
	end
end
ns.ShowButtonState = ShowButtonState

local function Changed()
	ShowButtonState()
	ns.Fader.Refresh()
	ns.Options.Refresh()
end
ns.Changed = Changed

-- Sets a yes / no setting ("enabled", "combat", "hover", "keys", "hits", "chatTyping", "chatPlayers", "chatGame").
function ns.SetFlag(key, value)
	if type(ns.DEFAULTS[key]) ~= "boolean" then
		return false
	end
	ns.settings[key] = value and true or false
	Changed()
	return true
end

-- Sets a setting with a few choices ("chatStay", "combatStay", "hoverStay", "keyStay", "hitStay") to one of them.
function ns.SetChoice(key, value)
	if not ns.IsChoice(key, value) then
		return false
	end
	ns.settings[key] = value
	Changed()
	return true
end

-- How long a captured chat stays after a message or your typing: one of STAY_CHOICES.
function ns.SetStay(seconds)
	return ns.SetChoice("chatStay", seconds)
end

-- How long the captured parts stay after a fight: one of COMBAT_STAY_CHOICES.
function ns.SetCombatStay(seconds)
	return ns.SetChoice("combatStay", seconds)
end

-- How long a part stays after the pointer leaves it: one of HOVER_STAY_CHOICES.
function ns.SetHoverStay(seconds)
	return ns.SetChoice("hoverStay", seconds)
end

-- How long a bar stays after the last key press: one of KEY_STAY_CHOICES.
function ns.SetKeyStay(seconds)
	return ns.SetChoice("keyStay", seconds)
end

-- How long the Player frame or Pet Frame stays after the last hit or heal: one of HIT_STAY_CHOICES.
function ns.SetHitStay(seconds)
	return ns.SetChoice("hitStay", seconds)
end

-- Hiding on or off (the minimap button's right-click).
function ns.ToggleHiding()
	ns.SetFlag("enabled", not ns.settings.enabled)
	return ns.settings.enabled
end

-- Captures one part, or lets it go.
function ns.SetCaptured(key, value)
	if not ns.Elements.Get(key) then
		return false
	end
	ns.profile.captured[key] = value and true or false
	Changed()
	return true
end

-- The parts of a group, or (group "all") every part.
local function PartsOf(groupKey)
	if groupKey == "all" then
		return ns.Elements.List()
	end
	local category = ns.Elements.GetCategory(groupKey)
	return category and category.elements or nil
end

-- Captures every part of a group, or lets them all go.
function ns.SetGroupCaptured(groupKey, value)
	local list = PartsOf(groupKey)
	if not list then
		return false
	end
	for _, element in ipairs(list) do
		ns.profile.captured[element.key] = value and true or false
	end
	Changed()
	return true
end

-- true when every part of the group is captured, false when none is, nil when some are.
function ns.GroupCaptured(groupKey)
	local all, none = true, true
	for _, element in ipairs(PartsOf(groupKey) or {}) do
		if ns.profile.captured[element.key] then
			none = false
		else
			all = false
		end
	end
	if all then
		return true
	elseif none then
		return false
	end
	return nil
end

-- How many parts are captured.
function ns.CountCaptured()
	local n = 0
	for _, element in ipairs(ns.Elements.List()) do
		if ns.profile.captured[element.key] then
			n = n + 1
		end
	end
	return n
end

-- The settings window's size, as dragged: kept within the limits; nil, NaN
-- or a secret value is ignored.
function ns.SetWindowSize(width, height)
	local w = ns.WINDOW
	width, height = ns.Plain(width), ns.Plain(height)
	if not Finite(width) or not Finite(height) then
		return false
	end
	ns.db.window.width = math.floor(math.max(w.minWidth, math.min(w.maxWidth, width)) + 0.5)
	ns.db.window.height = math.floor(math.max(w.minHeight, math.min(w.maxHeight, height)) + 0.5)
	return true
end

function ns.SetMinimapShown(shown)
	if ns.button then
		ns.MinimapButton.SetShown(ns.button, shown)
	else
		ns.profile.minimap.hide = not shown
	end
	ns.Options.Refresh()
end

-- Settings for all characters (own false) or this character only (own true).
-- The first time a character takes its own, they start as a copy of the
-- shared ones; going back keeps its own for next time. False while the game
-- has not said the character's name.
function ns.SetOwnSettings(own)
	ns.character = ns.character or CharacterKey()
	local key = ns.character
	if not key then
		return false
	end
	local characters = ns.db.characters
	local entry = characters[key]
	if own then
		if not entry then
			entry = {}
			characters[key] = entry
		end
		if type(entry.settings) ~= "table" then
			CopyProfile(ns.db, entry)
		end
		entry.own = true
	elseif entry then
		entry.own = nil
	end
	ns.UseProfile()
	Changed()
	return true
end

-- Everything back to how it came: hiding on, the action bars captured, the
-- minimap button back in its place. Only the settings in use: this
-- character's own, or the shared ones.
function ns.ResetSettings()
	for key, default in pairs(ns.DEFAULTS) do
		ns.settings[key] = default
	end
	for _, element in ipairs(ns.Elements.List()) do
		ns.profile.captured[element.key] = element.captured
	end
	ns.profile.minimap.angle = DEFAULT_ANGLE
	if ns.button then
		ns.MinimapButton.Place(ns.button)
	end
	ns.db.window = {}
	ns.Options.ResetSize()
	ns.SetMinimapShown(true)
	Changed()
end

-- The test: hides the captured parts for five seconds; again stops it.
-- Returns "started", "stopped", "none" (nothing captured) or "editmode".
function ns.Test()
	local result
	if ns.Moments.TestLeft() then
		ns.Moments.StopTest()
		result = "stopped"
	elseif ns.CountCaptured() == 0 then
		result = "none"
	elseif ns.Moments.InEditMode() then
		result = "editmode"
	else
		ns.Moments.StartTest()
		result = "started"
	end
	ns.Options.Refresh()
	return result
end

-- What the test said, in chat (the slash command; the window shows it itself).
local TEST_TEXT = {
	started = "the captured parts are hidden for 5 seconds.",
	stopped = "test stopped.",
	none = "nothing is captured, so there is nothing to hide. Tick parts in the settings window (|cffffd100/cv|r) or type |cffffd100/cv add bars|r.",
	editmode = "Edit Mode is open, and everything shows while it is. Close it first.",
}
ns.TEST_TEXT = TEST_TEXT

-- ---------------------------------------------------------------------------
-- The minimap button
-- ---------------------------------------------------------------------------

-- ClearView's own icon, painted by tests/make_textures.py in the style of the
-- game's icons: a brass window cleared through mist onto a moonlit vale. Addon list,
-- minimap button, window.
local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\"
ns.ICON = MEDIA .. "ClearView"

-- The minimap button's ring art (the game's tracking border) does not have its
-- ring in the middle of the picture: the game's own frames put the icon 31%
-- across and 30% down it (the group loot spec ring, the help plate ring, the
-- world map's tracking pins). The shared button centres the icon on the button,
-- a little below the ring's middle. So the icon goes to the ring's middle,
-- cut round like the ring's opening (the brass window's middle fills it).
local RING_X, RING_Y = 0.3125, 0.297
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
ns.RING_X, ns.RING_Y = RING_X, RING_Y

local function FitIcon(button)
	local icon, border = button.icon, button.border
	local size = border and ns.Plain(border:GetWidth())
	if not icon or not size or size <= 0 then
		return
	end
	icon:ClearAllPoints()
	icon:SetPoint("CENTER", button, "TOPLEFT", size * RING_X, -size * RING_Y)
	icon:SetTexCoord(0.03, 0.97, 0.03, 0.97)
	if type(button.CreateMaskTexture) == "function" and type(icon.AddMaskTexture) == "function" then
		local mask = button:CreateMaskTexture()
		mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(icon)
		icon:AddMaskTexture(mask)
		button.iconMask = mask
	end
end

local function OnOff(value)
	return value and "|cff40ff40on|r" or "|cffff4040off|r"
end
ns.OnOff = OnOff

local function Plural(n, word)
	return n .. " " .. word .. (n == 1 and "" or "s")
end

-- Said when hiding is turned on or off.
local function SayHiding()
	if ns.settings.enabled then
		local n = ns.CountCaptured()
		if n == 0 then
			ns.Print("hiding is on, but nothing is captured. Click the minimap button to pick what hides.")
		else
			local after = ns.settings.combatStay > 0 and (", and " .. ns.StayLabel(ns.settings.combatStay) .. " after") or ""
			ns.Print("hiding is on: " .. Plural(n, "captured part") .. (n == 1 and " is" or " are") .. " hidden"
				.. (ns.settings.combat and (" (shown in combat" .. after .. ").") or "."))
		end
	else
		ns.Print("hiding is off: everything shows as usual.")
	end
end
ns.SayHiding = SayHiding

local function CreateButton()
	ns.button = ns.MinimapButton.Create({
		name = ns.BUTTON_NAME,
		label = ns.title,
		settings = ns.profile.minimap,
		defaultAngle = DEFAULT_ANGLE,
		icon = ns.ICON,
		onClick = function(mouseButton)
			if mouseButton == "RightButton" then
				ns.ToggleHiding()
				SayHiding()
			else
				ns.Options.Toggle()
			end
		end,
		onTooltip = function(tooltip)
			tooltip:SetText(ns.title, 1, 0.82, 0)
			if ns.settings.enabled then
				tooltip:AddLine("Hiding: ON", 0.25, 1, 0.25)
			else
				tooltip:AddLine("Hiding: OFF", 1, 0.25, 0.25)
			end
			local n = ns.CountCaptured()
			tooltip:AddLine(Plural(n, "part") .. " captured.", 1, 1, 1)
			tooltip:AddLine("Now: " .. ns.Fader.Why(), 0.8, 0.8, 0.8)
			tooltip:AddLine(" ")
			tooltip:AddLine("|cffffd100Click|r for settings", 0.8, 0.8, 0.8)
			tooltip:AddLine("|cffffd100Right-click|r to turn hiding " .. (ns.settings.enabled and "off" or "on"), 0.8, 0.8, 0.8)
		end,
	})
	ns.Safe("minimap button", FitIcon, ns.button)
	ShowButtonState()
end

-- ---------------------------------------------------------------------------
-- Start-up
-- ---------------------------------------------------------------------------

local started = false

ns.On("ADDON_LOADED", function(name)
	if name == ADDON_NAME then
		InitDB()
	end
end)

ns.On("PLAYER_LOGIN", function()
	if not ns.db then
		InitDB()
	elseif not ns.character then
		ns.UseProfile() -- the character's name was not known yet when the settings were read
	end
	ns.ReadCombat()
	ns.Elements.Init()
	ns.Moments.Init()
	ns.Fader.Init()
	CreateButton()
	started = true
	if not ns.character then
		-- The game had not said the character's name yet: it is asked again
		-- every 2 seconds for a minute, and its own settings (if it has them)
		-- taken once it answers.
		local tries = 0
		local function Ask()
			tries = tries + 1
			ns.UseProfile()
			if ns.character then
				Changed()
			elseif tries < 30 then
				C_Timer.After(2, function()
					ns.Safe("character", Ask)
				end)
			end
		end
		C_Timer.After(2, function()
			ns.Safe("character", Ask)
		end)
	end
	if not ns.db.welcomed then
		ns.db.welcomed = true
		C_Timer.After(5, function()
			ns.Print("your action bars are hidden while you are out of combat. |cffffd100Right-click|r the minimap button to turn hiding on or off; |cffffd100click|r it (or type |cffffd100/cv|r) to pick what hides.")
		end)
	end
end)

-- ---------------------------------------------------------------------------
-- Slash command
-- ---------------------------------------------------------------------------

local function Y(text)
	return "|cffffd100" .. text .. "|r"
end

local function PrintHelp()
	ns.Print("version " .. ns.version .. ". Commands (" .. Y("/cv") .. " or " .. Y("/clearview") .. "):")
	print("  " .. Y("/cv") .. " - the settings window (also: click the minimap button)")
	print("  " .. Y("/cv on") .. ", " .. Y("off") .. ", " .. Y("toggle") .. " - hiding (also: right-click the minimap button)")
	print("  " .. Y("/cv test") .. " - hide the captured parts for 5 seconds")
	print("  " .. Y("/cv add <part>") .. ", " .. Y("remove <part>") .. " - capture a part, a group or " .. Y("all") .. ", or let it go; " .. Y("/cv list") .. " names them")
	print("  " .. Y("/cv combat on") .. ", " .. Y("off") .. " - captured parts show in combat; " .. Y("/cv combat stay <seconds>")
		.. " - and that long after a fight")
	print("  " .. Y("/cv hover on") .. ", " .. Y("off") .. " - a captured part shows under the pointer; " .. Y("/cv hover stay <seconds>")
		.. " - how long after it leaves")
	print("  " .. Y("/cv keys on") .. ", " .. Y("off") .. " - a captured bar shows when you press a key bound to it; " .. Y("/cv keys stay <seconds>")
		.. " - how long after")
	print("  " .. Y("/cv hits on") .. ", " .. Y("off") .. " - out of combat, the Player frame shows when you are hit or healed, the Pet Frame for your pet; "
		.. Y("/cv hits stay <seconds>") .. " - how long after")
	print("  " .. Y("/cv chat") .. " - when a captured chat comes back: " .. Y("typing") .. ", " .. Y("players") .. ", " .. Y("game")
		.. " " .. Y("on") .. " or " .. Y("off") .. ", " .. Y("stay <seconds>"))
	print("  " .. Y("/cv profile all") .. " or " .. Y("character") .. " - settings shared by all your characters, or this character's own")
	print("  " .. Y("/cv minimap on") .. ", " .. Y("off") .. ", " .. Y("/cv status") .. ", " .. Y("/cv reset") .. ", " .. Y("/cv debug") .. " (what to send when something is wrong)")
end

local function PrintList()
	ns.Print("the parts of the screen, by group (" .. "|cff40ff40green|r: captured, hidden while hiding is on):")
	for _, category in ipairs(ns.Elements.Categories()) do
		local parts = {}
		for _, element in ipairs(category.elements) do
			local name = ns.profile.captured[element.key] and ("|cff40ff40" .. element.key .. "|r") or element.key
			parts[#parts + 1] = name .. (ns.Elements.Found(element) and "" or " |cff999999(not on screen)|r")
		end
		print("  " .. Y(category.key) .. " (" .. category.label .. "): " .. table.concat(parts, ", "))
	end
end

-- "on" / "off" (and a few other ways to say it) as true / false; nil for anything else.
local function ReadOnOff(text)
	text = string.lower(text or "")
	if text == "on" or text == "yes" or text == "1" or text == "true" then
		return true
	elseif text == "off" or text == "no" or text == "0" or text == "false" then
		return false
	end
	return nil
end

-- The part, the group or "all" a player's words name: returns kind ("all",
-- "category", "element"), the thing, or nil and a reason.
local function FindTarget(text)
	text = string.lower(strtrim(text or ""))
	if text == "" then
		return nil, "empty"
	end
	if text == "all" or text == "everything" then
		return "all"
	end
	for _, category in ipairs(ns.Elements.Categories()) do
		if category.key == text or string.lower(category.label) == text then
			return "category", category
		end
	end
	for _, element in ipairs(ns.Elements.List()) do
		if element.key == text or string.lower(element.label) == text then
			return "element", element
		end
	end
	local matches = {}
	for _, category in ipairs(ns.Elements.Categories()) do
		if string.find(string.lower(category.label), text, 1, true) then
			matches[#matches + 1] = { "category", category }
		end
	end
	for _, element in ipairs(ns.Elements.List()) do
		if string.find(string.lower(element.label), text, 1, true) or string.find(element.key, text, 1, true) then
			matches[#matches + 1] = { "element", element }
		end
	end
	if #matches == 1 then
		return matches[1][1], matches[1][2]
	elseif #matches > 1 then
		local names = {}
		for _, m in ipairs(matches) do
			names[#names + 1] = m[2].key
		end
		return nil, "several", names
	end
	return nil, "none"
end

local CAPTURE_WORDS = { add = true, capture = true, remove = false, release = false }

local function HandleCapture(word, value, rest)
	local kind, target, names = FindTarget(rest)
	if not kind then
		if target == "empty" then
			ns.Print("say which part: " .. Y("/cv " .. word .. " bars") .. ", " .. Y("/cv " .. word .. " chat") .. " or " .. Y("/cv " .. word .. " all") .. ". " .. Y("/cv list") .. " names them all.")
		elseif target == "several" then
			ns.Print("\"" .. Echo(rest) .. "\" fits several: " .. table.concat(names, ", ") .. ". Use one of those names.")
		else
			ns.Print("no part or group called \"" .. Echo(rest) .. "\". " .. Y("/cv list") .. " names them all.")
		end
		return
	end
	local what = value and "captured" or "not captured"
	if kind == "all" then
		ns.SetGroupCaptured("all", value)
		ns.Print("every part: " .. what .. ".")
	elseif kind == "category" then
		ns.SetGroupCaptured(target.key, value)
		ns.Print(target.label .. ": " .. what .. ".")
	else
		ns.SetCaptured(target.key, value)
		ns.Print(target.label .. ": " .. what .. "."
			.. (ns.Elements.Found(target) and "" or " (The game has not put it on screen right now.)"))
	end
end

-- How a part shows under the pointer, in one line.
local function HoverLine()
	local s = ns.settings
	return "Shown under the pointer: " .. OnOff(s.hover) .. "; hidden again "
		.. (s.hoverStay > 0 and (ns.StayLabel(s.hoverStay) .. " after it leaves.") or "as soon as it leaves.")
end

-- How a bar shows for a key press, in one line.
local function KeyLine()
	local s = ns.settings
	return "Shown on key press: " .. OnOff(s.keys) .. "; hidden again " .. ns.StayLabel(s.keyStay) .. " after the last press."
end

-- How the Player frame and Pet Frame show for a hit or heal, in one line.
local function HitLine()
	local s = ns.settings
	return "Shown on hit or heal: " .. OnOff(s.hits) .. "; hidden again " .. ns.StayLabel(s.hitStay) .. " after the last one."
end

-- How a captured chat comes back, in one line.
local function ChatLine()
	local s = ns.settings
	return string.format("Hidden chat comes back: while you type %s, for player messages %s, for game messages %s; stays %s.",
		OnOff(s.chatTyping), OnOff(s.chatPlayers), OnOff(s.chatGame), ns.StayLabel(s.chatStay))
end

-- Whose settings are in use, in one line.
local function ProfileLine()
	if ns.OwnSettings() then
		return "Settings: this character's own (" .. Echo(ns.character) .. ")."
	end
	return "Settings: shared by all characters."
end

-- /cv profile: the words for "all characters" (false) and "this character" (true).
local PROFILE_WORDS = {
	all = false, allcharacters = false, shared = false, account = false, everyone = false,
	character = true, thischaracter = true, char = true, me = true, own = true, mine = true,
}

local function HandleProfile(rest)
	local own = PROFILE_WORDS[string.lower(string.gsub(rest or "", "[%s%-_]", ""))]
	if own == nil then
		ns.Print(ProfileLine() .. " Use " .. Y("/cv profile character") .. " to give this character its own, or "
			.. Y("/cv profile all") .. " to share them with all your characters.")
		return
	end
	local had = ns.OwnSettings()
	if not ns.SetOwnSettings(own) then
		ns.Print("the game has not said this character's name yet. Try again in a moment.")
		return
	end
	if own then
		ns.Print("this character (" .. Echo(ns.character) .. ") has its own settings" .. (had and "" or ", starting from the shared ones")
			.. ". Changes now leave your other characters alone; " .. Y("/cv profile all") .. " goes back to the shared ones.")
	else
		ns.Print("this character uses the settings shared by all characters" .. (had and (". Its own are kept for "
			.. Y("/cv profile character") .. ".") or "."))
	end
end

local function PrintStatus()
	ns.Print("version " .. ns.version .. ". Hiding: " .. OnOff(ns.settings.enabled) .. ". Now: " .. ns.Fader.Why() .. ".")
	print("  " .. ProfileLine() .. " (" .. Y("/cv profile") .. ")")
	print(string.format("  %s of %d captured (%s lists them). Shown in combat: %s; after a fight they hide %s.", Plural(ns.CountCaptured(), "part"),
		#ns.Elements.List(), Y("/cv list"), OnOff(ns.settings.combat),
		ns.settings.combatStay > 0 and ("after " .. ns.StayLabel(ns.settings.combatStay)) or "at once"))
	print("  " .. HoverLine())
	print("  " .. KeyLine())
	print("  " .. HitLine())
	print("  " .. ChatLine())
end

-- /cv hover: on, off, or how long a part stays after the pointer leaves.
local function HandleHover(rest)
	local word, value = string.match(string.lower(rest or ""), "^(%S*)%s*(.-)$")
	if word == "stay" or word == "after" or word == "time" then
		local seconds = tonumber(value)
		if not ns.SetHoverStay(seconds) then
			ns.Print("say how many seconds: " .. Y("/cv hover stay 2") .. " (0, 1, 2, 3, 5 or 10; 0 hides it as soon as the pointer leaves).")
			return
		end
		ns.Print(seconds == 0 and "a part under the pointer hides as soon as the pointer leaves."
			or ("a part under the pointer stays " .. ns.StayLabel(seconds) .. " after the pointer leaves."))
		return
	end
	local onoff = ReadOnOff(word)
	if onoff == nil then
		ns.Print(HoverLine() .. " Use " .. Y("/cv hover on") .. " or " .. Y("off") .. "; " .. Y("/cv hover stay 2") .. " sets how long it stays.")
		return
	end
	ns.SetFlag("hover", onoff)
	ns.Print("a captured part shows under the pointer: " .. OnOff(onoff) .. ".")
end

-- /cv keys: on, off, or how long a bar stays after the last key press.
local function HandleKeys(rest)
	local word, value = string.match(string.lower(rest or ""), "^(%S*)%s*(.-)$")
	if word == "stay" or word == "after" or word == "time" then
		local seconds = tonumber(value)
		if not ns.SetKeyStay(seconds) then
			ns.Print("say how many seconds: " .. Y("/cv keys stay 3") .. " (1, 2, 3, 5 or 10).")
			return
		end
		ns.Print("a bar shown by a key press stays " .. ns.StayLabel(seconds) .. " after the last press.")
		return
	end
	local onoff = ReadOnOff(word)
	if onoff == nil then
		ns.Print(KeyLine() .. " Use " .. Y("/cv keys on") .. " or " .. Y("off") .. "; " .. Y("/cv keys stay 3") .. " sets how long it stays.")
		return
	end
	ns.SetFlag("keys", onoff)
	ns.Print("a captured bar shows when you press a key bound to it: " .. OnOff(onoff) .. ".")
end

-- /cv hits: on, off, or how long the Player frame or Pet Frame stays after the last hit or heal.
local function HandleHits(rest)
	local word, value = string.match(string.lower(rest or ""), "^(%S*)%s*(.-)$")
	if word == "stay" or word == "after" or word == "time" then
		local seconds = tonumber(value)
		if not ns.SetHitStay(seconds) then
			ns.Print("say how many seconds: " .. Y("/cv hits stay 5") .. " (2, 3, 5, 10 or 20).")
			return
		end
		ns.Print("the Player frame or Pet Frame stays " .. ns.StayLabel(seconds) .. " after the last hit or heal.")
		return
	end
	local onoff = ReadOnOff(word)
	if onoff == nil then
		ns.Print(HitLine() .. " Use " .. Y("/cv hits on") .. " or " .. Y("off") .. "; " .. Y("/cv hits stay 5") .. " sets how long it stays.")
		return
	end
	ns.SetFlag("hits", onoff)
	local note = ""
	if onoff and not ns.profile.captured.player and not ns.profile.captured.pet then
		note = " (" .. Y("/cv add player") .. " or " .. Y("/cv add pet") .. " captures the frames it shows.)"
	end
	ns.Print("out of combat, the Player frame and Pet Frame show when hit or healed: " .. OnOff(onoff) .. "." .. note)
end

-- /cv chat: which of the chat settings, by the words a player might use.
local CHAT_FLAGS = {
	typing = "chatTyping", type = "chatTyping", typed = "chatTyping",
	players = "chatPlayers", player = "chatPlayers",
	game = "chatGame", system = "chatGame",
}
local CHAT_FLAG_WORDS = { chatTyping = "while you type", chatPlayers = "for player messages", chatGame = "for game messages" }

local function HandleChat(rest)
	local word, value = string.match(string.lower(rest or ""), "^(%S*)%s*(.-)$")
	if word == "" then
		ns.Print(ChatLine())
		print("  " .. Y("/cv chat typing on") .. " or " .. Y("off") .. "; the same with " .. Y("players") .. " and " .. Y("game")
			.. "; " .. Y("/cv chat stay 10") .. " (5, 10, 20, 30 or 60 seconds).")
		if not ns.Moments.ChatCaptured() then
			print("  The chat is not captured now: " .. Y("/cv add chat") .. " hides it.")
		end
		return
	end
	if word == "stay" or word == "time" then
		local seconds = tonumber(value)
		if not ns.SetStay(seconds) then
			ns.Print("say how many seconds: " .. Y("/cv chat stay 10") .. " (5, 10, 20, 30 or 60).")
			return
		end
		ns.Print("hidden chat stays " .. ns.StayLabel(seconds) .. " after the last message or your typing.")
		return
	end
	local key = CHAT_FLAGS[word]
	local onoff = ReadOnOff(value)
	if not key then
		ns.Print("no chat setting called \"" .. Echo(word) .. "\". Use " .. Y("typing") .. ", " .. Y("players") .. ", " .. Y("game")
			.. " or " .. Y("stay") .. ", as in " .. Y("/cv chat players off") .. ".")
		return
	end
	if onoff == nil then
		ns.Print("hidden chat comes back " .. CHAT_FLAG_WORDS[key] .. ": " .. OnOff(ns.settings[key]) .. ". Use "
			.. Y("/cv chat " .. word .. " on") .. " or " .. Y("off") .. ".")
		return
	end
	ns.SetFlag(key, onoff)
	ns.Print("hidden chat comes back " .. CHAT_FLAG_WORDS[key] .. ": " .. OnOff(onoff) .. ".")
end

local function PrintDebug()
	local s = ns.settings
	ns.Print("debug, version " .. ns.version .. ". Hiding " .. OnOff(s.enabled) .. ", running " .. OnOff(ns.Fader.IsRunning())
		.. ", in combat " .. OnOff(ns.InCombat()) .. ", Edit Mode " .. OnOff(ns.Moments.InEditMode()) .. ".")
	print("  Now: " .. Echo(ns.Fader.Why()) .. ".")
	print(string.format("  %s Character: %s; %d with their own settings.", ProfileLine(), Echo(ns.character or "not known yet"),
		ns.CountOwnSettings()))
	local typing, typed, player, game, watched = ns.Moments.ChatInfo()
	local function Ago(seconds)
		return seconds and string.format("%.1f s ago", seconds) or "not seen"
	end
	print(string.format("  Chat: typing %s (last %s); last player message %s, game message %s; %d chat windows watched. %s",
		OnOff(typing), Ago(typed), Ago(player), Ago(game), watched, ChatLine()))
	print("  Pointer: " .. Echo(ns.Moments.HoverInfo()) .. ". " .. HoverLine())
	local pressedLately, hooks, hookable = ns.Moments.KeyInfo()
	print(string.format("  Keys: %s; %d of %d of the game's key functions watched. %s", Echo(pressedLately), hooks, hookable, KeyLine()))
	local hitsLately, hitsSeen = ns.Moments.HitInfo()
	print(string.format("  Hits: %s; %d seen for you or your pet since login. %s", Echo(hitsLately), hitsSeen, HitLine()))
	local found, total, missing = 0, 0, {}
	for _, element in ipairs(ns.Elements.List()) do
		total = total + 1
		if ns.Elements.Found(element) then
			found = found + 1
		else
			missing[#missing + 1] = element.key
		end
	end
	print(string.format("  Parts found: %d of %d%s.", found, total, #missing > 0 and (" (not on screen: " .. table.concat(missing, ", ") .. ")") or ""))
	-- The main bar, the controller's groups while a controller is in use, and
	-- up to five other captured parts outside the action bars.
	local others = 0
	local pad = _G.GamepadMainActionBarFrame
	local controller = type(pad) == "table" and ns.Known(ns.Call(pad.IsVisible, pad)) == true
	for _, unit in ipairs(ns.Elements.Units()) do
		local part = ns.Elements.PartOf(unit)
		local other = unit.category.key ~= "bars" and ns.profile.captured[part.key]
		if unit.key == "main" or (controller and part.key == "gamepad") or (other and others < 5) then
			if other then
				others = others + 1
			end
			print("  " .. Echo(ns.Fader.Describe(unit)))
		end
	end
	local errors = ns.db.errors
	if #errors == 0 then
		print("  No errors logged.")
	else
		print("  Errors logged: " .. #errors .. ". The last ones:")
		for i = math.max(1, #errors - 2), #errors do
			local e = errors[i]
			print("    " .. Echo(e.where) .. ": " .. Echo(string.sub(tostring(e.message), 1, 200)))
		end
	end
end

local function HandleSlash(msg)
	if not ns.db or not started then
		return
	end
	msg = strtrim(msg or "")
	local command, rest = string.match(msg, "^(%S*)%s*(.-)$")
	command = string.lower(command)

	if command == "" or command == "options" or command == "config" or command == "settings" then
		ns.Options.Toggle()
	elseif command == "help" or command == "?" then
		PrintHelp()
	elseif command == "status" then
		PrintStatus()
	elseif command == "list" then
		PrintList()
	elseif command == "debug" then
		PrintDebug()
	elseif command == "on" or command == "off" then
		ns.SetFlag("enabled", command == "on")
		SayHiding()
	elseif command == "toggle" then
		ns.ToggleHiding()
		SayHiding()
	elseif command == "test" then
		ns.Print(TEST_TEXT[ns.Test()])
	elseif CAPTURE_WORDS[command] ~= nil then
		HandleCapture(command, CAPTURE_WORDS[command], rest)
	elseif command == "combat" then
		local word, value = string.match(string.lower(rest), "^(%S*)%s*(.-)$")
		if word == "stay" or word == "after" or word == "time" then
			local seconds = tonumber(value)
			if not ns.SetCombatStay(seconds) then
				ns.Print("say how many seconds: " .. Y("/cv combat stay 5") .. " (0, 2, 5, 10, 20 or 30; 0 hides them at once).")
				return
			end
			if seconds == 0 then
				ns.Print("after a fight, the captured parts hide at once.")
			else
				ns.Print("after a fight, the captured parts stay " .. ns.StayLabel(seconds) .. " before they fade"
					.. (ns.settings.combat and "." or " (once " .. Y("/cv combat on") .. " shows them in combat)."))
			end
			return
		end
		local onoff = ReadOnOff(rest)
		if onoff == nil then
			ns.Print("captured parts show in combat: " .. OnOff(ns.settings.combat) .. ". Use " .. Y("/cv combat on") .. " or " .. Y("off")
				.. "; " .. Y("/cv combat stay 5") .. " keeps them 5 s after a fight.")
			return
		end
		ns.SetFlag("combat", onoff)
		ns.Print("captured parts show in combat: " .. OnOff(onoff) .. (onoff and "." or " (they stay hidden in combat too, while hiding is on)."))
	elseif command == "chat" then
		HandleChat(rest)
	elseif command == "hover" or command == "mouseover" then
		HandleHover(rest)
	elseif command == "keys" or command == "key" or command == "press" then
		HandleKeys(rest)
	elseif command == "hits" or command == "hit" or command == "heal" or command == "heals" then
		HandleHits(rest)
	elseif command == "minimap" then
		local onoff = ReadOnOff(rest)
		if onoff == nil then
			ns.Print("the minimap button is " .. OnOff(not ns.profile.minimap.hide) .. ". Use " .. Y("/cv minimap on") .. " or " .. Y("off") .. ".")
			return
		end
		ns.SetMinimapShown(onoff)
		ns.Print("minimap button: " .. OnOff(onoff) .. (onoff and "." or ". " .. Y("/cv") .. " still opens the settings."))
	elseif command == "profile" or command == "profiles" then
		HandleProfile(rest)
	elseif command == "reset" then
		ns.ResetSettings()
		ns.Print("every setting is back to how it came: hiding on, the action bars captured, shown in combat."
			.. (ns.OwnSettings() and " (This character's own settings; the shared ones are as they were.)" or ""))
	else
		ns.Print("unknown command \"" .. Echo(command) .. "\".")
		PrintHelp()
	end
end

SLASH_CLEARVIEW1 = "/cv"
SLASH_CLEARVIEW2 = "/clearview"
SlashCmdList["CLEARVIEW"] = function(msg)
	ns.Safe("slash", HandleSlash, msg)
end
