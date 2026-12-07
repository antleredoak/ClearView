-- SPDX-License-Identifier: MIT
-- ClearView
-- Elements: the parts of the game's screen that can be hidden, in groups, and
-- the hiding itself.
--
-- A part is one or more of the game's frames, found by name (checked against the
-- frames the Forever client really has). Hiding only ever changes how
-- see-through a frame is (SetAlpha): the one change the game allows on its
-- action bars and unit frames in combat. Nothing is shown, hidden, moved or made
-- to ignore the mouse, so key bindings keep working and the game's own layout is
-- left alone. (So a hidden bar's buttons can still be clicked where they are.)
--
-- The game sometimes changes a frame's opacity itself (chat tabs fade, for one).
-- Each frame's own opacity is remembered when the game sets it, and the hiding
-- is applied on top of it: shown = the game's opacity, hidden = none of it.

local _, ns = ...

local Elements = {}
ns.Elements = Elements

-- ---------------------------------------------------------------------------
-- The parts, in groups
-- ---------------------------------------------------------------------------
-- element: key, label, tip (the settings window's tooltip), frames (names, or a
-- function giving frames), follow (true: its frames are looked for again at
-- every look, 10 times a second while hiding runs), captured (true: captured
-- until the player says otherwise).

-- The names of the chat windows the game has made (it makes more for whisper
-- windows).
local function ChatWindowNames()
	local names = {}
	if type(CHAT_FRAMES) == "table" then
		for _, name in pairs(CHAT_FRAMES) do
			if type(name) == "string" then
				names[#names + 1] = name
			end
		end
	else
		for i = 1, (tonumber(NUM_CHAT_WINDOWS) or 10) do
			names[i] = "ChatFrame" .. i
		end
	end
	return names
end
Elements.ChatWindowNames = ChatWindowNames

-- The chat windows, with their tabs and the box you type in.
local function ChatFrames()
	local list = {}
	for _, name in ipairs(ChatWindowNames()) do
		list[#list + 1] = name
		list[#list + 1] = name .. "Tab"
		list[#list + 1] = name .. "EditBox"
	end
	list[#list + 1] = "GeneralDockManager"
	local frames = {}
	for _, name in ipairs(list) do
		frames[#frames + 1] = _G[name]
	end
	return frames
end

-- The status bars: the game shows its bars in two holders, the one it ranks
-- higher in the first (on Forever a watched reputation outranks experience). So
-- while you level, experience is in the first holder until you watch a faction,
-- then in the second. Each part follows its own bar to the holder showing it
-- (the holder's shownBarIndex), and finds nothing while the bar is not shown.
local STATUS_HOLDERS = { "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }

local function StatusBar(which, fallback)
	return function()
		local info = rawget(_G, "StatusTrackingBarInfo")
		local bars = type(info) == "table" and rawget(info, "BarsEnum")
		local wanted = (type(bars) == "table" and ns.Plain(rawget(bars, which))) or fallback
		local frames = {}
		for _, name in ipairs(STATUS_HOLDERS) do
			local holder = _G[name]
			if type(holder) == "table" and ns.Plain(rawget(holder, "shownBarIndex")) == wanted then
				frames[#frames + 1] = holder
			end
		end
		return frames
	end
end

local CATEGORIES = {
	{
		key = "bars", label = "Action Bars",
		tip = "The game's action bars. Hidden bars still work: their key bindings fire, and their buttons can still be clicked where they are. The game's own Edit Mode setting \"Bar Visible\" still applies on top.",
		elements = {
			{ key = "main", label = "Main Bar", frames = { "MainActionBar" }, captured = true, tip = "Action Bar 1, with its art and page arrows." },
			{ key = "bar2", label = "Bar 2", frames = { "MultiBarBottomLeft" }, captured = true, tip = "Action Bar 2 in Edit Mode." },
			{ key = "bar3", label = "Bar 3", frames = { "MultiBarBottomRight" }, captured = true, tip = "Action Bar 3 in Edit Mode." },
			{ key = "bar4", label = "Bar 4", frames = { "MultiBarRight" }, captured = true, tip = "Action Bar 4 in Edit Mode." },
			{ key = "bar5", label = "Bar 5", frames = { "MultiBarLeft" }, captured = true, tip = "Action Bar 5 in Edit Mode." },
			{ key = "bar6", label = "Bar 6", frames = { "MultiBar5" }, captured = true, tip = "Action Bar 6 in Edit Mode." },
			{ key = "bar7", label = "Bar 7", frames = { "MultiBar6" }, captured = true, tip = "Action Bar 7 in Edit Mode." },
			{ key = "bar8", label = "Bar 8", frames = { "MultiBar7" }, captured = true, tip = "Action Bar 8 in Edit Mode." },
			{ key = "stance", label = "Stance Bar", frames = { "StanceBar" }, captured = true, tip = "Stances, forms, auras and stealth." },
			{ key = "petbar", label = "Pet Bar", frames = { "PetActionBar" }, captured = true, tip = "Your pet's actions." },
			{ key = "totembar", label = "Totem Bar", frames = { "MultiCastActionBarFrame" }, captured = true, tip = "The shaman's totem bar." },
			{ key = "gamepad", label = "Controller Bars", frames = { "GamepadMainActionBarFrame" }, captured = true, tip = "The action bars the game shows when you play with a controller: the bar pages, the friendly, hostile and shortcut target bars, and the two class action buttons." },
		},
	},
	{
		key = "units", label = "Unit Frames",
		tip = "The portraits with health and power.",
		elements = {
			{ key = "player", label = "Player", frames = { "PlayerFrame" }, tip = "Your own portrait, health and power." },
			{ key = "pet", label = "Pet Frame", frames = { "PetFrame" }, tip = "Your pet's portrait and health." },
			{ key = "target", label = "Target", frames = { "TargetFrame" }, tip = "Your target, and its target." },
			{ key = "focus", label = "Focus", frames = { "FocusFrame" }, tip = "Your focus target." },
			{ key = "party", label = "Party", frames = { "PartyFrame", "CompactPartyFrame" }, tip = "Your party's frames." },
			{ key = "raid", label = "Raid", frames = { "CompactRaidFrameContainer", "CompactRaidFrameManager" }, tip = "Raid frames and the raid manager on the left edge." },
		},
	},
	{
		key = "auras", label = "Buffs and Debuffs",
		tip = "The icons of your buffs and debuffs at the top right.",
		elements = {
			{ key = "buffs", label = "Buffs", frames = { "BuffFrame" }, tip = "Your buffs." },
			{ key = "debuffs", label = "Debuffs", frames = { "DebuffFrame" }, tip = "Your debuffs." },
		},
	},
	{
		key = "combat", label = "Combat Tools",
		tip = "The game's own combat helpers.",
		elements = {
			{ key = "cooldowns", label = "Cooldown Manager", frames = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }, tip = "The game's cooldown manager bars and icons." },
			{ key = "swing", label = "Swing Timers", frames = { "SwingTimerMainHandFrame", "SwingTimerOffHandFrame", "SwingTimerRangedFrame" }, tip = "Forever's swing timers." },
			{ key = "meter", label = "Damage Meter", frames = { "DamageMeter" }, tip = "The game's damage meter windows." },
		},
	},
	{
		key = "chat", label = "Chat",
		tip = "The chat windows. Hidden, they come back while you type and for a while after a new message (see \"Hidden chat comes back\" under Settings).",
		elements = {
			{ key = "chatwindows", label = "Chat Windows", frames = ChatFrames, tip = "Every chat window with its tabs and the box you type in. Hidden, they come back while you type and for a while after a new message (see Settings)." },
			{ key = "chatbuttons", label = "Chat Buttons", frames = { "ChatFrameMenuButton", "ChatFrameChannelButton", "ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton", "QuickJoinToastButton" }, tip = "The buttons beside the chat: menu, channels, voice, social. Hidden, they come back with the chat windows." },
		},
	},
	{
		key = "map", label = "Minimap",
		tip = "The minimap with its zone name, clock, mail and tracking, and the buttons of addons on it.",
		elements = {
			{ key = "minimap", label = "Minimap", frames = { "MinimapCluster" }, tip = "The minimap, its zone name, clock, mail and tracking buttons, and other addons' buttons on it (this addon's too)." },
			{ key = "eye", label = "Group Finder Eye", frames = { "QueueStatusButton" }, tip = "The eye that shows you are queued." },
		},
	},
	{
		key = "quests", label = "Quests",
		tip = "The quest tracker.",
		elements = {
			{ key = "tracker", label = "Quest Tracker", frames = { "ObjectiveTrackerFrame" }, tip = "The objectives you track." },
		},
	},
	{
		key = "menu", label = "Menu and Bags",
		tip = "The game's menu buttons and bag buttons at the bottom right.",
		elements = {
			{ key = "micromenu", label = "Micro Menu", frames = { "MicroMenuContainer" }, tip = "Character, spellbook, talents, quest log and the other menu buttons." },
			{ key = "bags", label = "Bag Bar", frames = { "BagsBar" }, tip = "The bag buttons." },
		},
	},
	{
		key = "status", label = "Status Bars",
		tip = "The experience and reputation bars.",
		elements = {
			{ key = "experience", label = "Experience Bar", frames = StatusBar("Experience", 4), follow = true, tip = "Your experience while you level, wherever the game shows it." },
			{ key = "reputation", label = "Reputation Bar", frames = StatusBar("Reputation", 1), follow = true, tip = "The faction you watch, wherever the game shows it." },
		},
	},
}

local list, byKey, categoryByKey = {}, {}, {}
for _, category in ipairs(CATEGORIES) do
	categoryByKey[category.key] = category
	for _, element in ipairs(category.elements) do
		element.category = category
		element.captured = element.captured == true
		element.found = {} -- the frames found on screen now
		list[#list + 1] = element
		byKey[element.key] = element
	end
end

function Elements.Categories()
	return CATEGORIES
end

function Elements.List()
	return list
end

function Elements.Get(key)
	return byKey[key]
end

function Elements.GetCategory(key)
	return categoryByKey[key]
end

-- Whether the game has any of a part's frames right now.
function Elements.Found(element)
	return #element.found > 0
end

-- ---------------------------------------------------------------------------
-- Finding the frames
-- ---------------------------------------------------------------------------

-- A frame of the game this addon may hide: a real frame that the game does not
-- say is forbidden. Only a plain "yes" counts as forbidden: a client that
-- answers nil or a hidden value would otherwise have every frame skipped, and
-- nothing would hide. (Changing a forbidden frame's opacity only fails, and
-- that is caught.)
local function Usable(frame)
	if type(frame) ~= "table" or type(frame.SetAlpha) ~= "function" or type(frame.GetAlpha) ~= "function" then
		return false
	end
	if type(frame.IsForbidden) == "function" and ns.Known(ns.Call(frame.IsForbidden, frame)) == true then
		return false
	end
	return true
end

local function Resolve(spec)
	local frames, seen = {}, {}
	local source = spec
	if type(spec) == "function" then
		source = spec() or {}
	end
	for _, entry in ipairs(source or {}) do
		local frame = entry
		if type(entry) == "string" then
			frame = _G[entry]
		end
		if Usable(frame) and not seen[frame] then
			seen[frame] = true
			frames[#frames + 1] = frame
		end
	end
	return frames
end

-- ---------------------------------------------------------------------------
-- Opacity
-- ---------------------------------------------------------------------------
-- tracked[frame] = { base = the game's own opacity for it, factor = how much of
-- it shows now, 1 to 0 (nil: left to the game) }

local tracked = {}
local applying = false

local function SetAlphaOf(frame, value)
	applying = true
	local ok, err = pcall(frame.SetAlpha, frame, value)
	applying = false
	if not ok then
		ns.ReportOnce("hide", err)
	end
end

-- The game set a frame's opacity: remember it as the frame's own, and keep the
-- hiding on top. A secret opacity is the game's business: it is left alone.
local function OnGameSetAlpha(frame, alpha)
	if applying then
		return
	end
	local rec = tracked[frame]
	local value = ns.Plain(alpha)
	if not rec or not value then
		return
	end
	rec.base = math.max(0, math.min(1, value))
	if rec.factor and rec.factor < 1 then
		SetAlphaOf(frame, rec.base * rec.factor)
	end
end

local function Track(frame)
	local rec = tracked[frame]
	if rec then
		return rec
	end
	local base = ns.Plain(ns.Call(frame.GetAlpha, frame))
	rec = { base = base and math.max(0, math.min(1, base)) or 1 }
	tracked[frame] = rec
	local ok = pcall(hooksecurefunc, frame, "SetAlpha", function(self, alpha)
		local fine, err = pcall(OnGameSetAlpha, self, alpha)
		if not fine then
			ns.ReportOnce("hide", err)
		end
	end)
	rec.hooked = ok
	return rec
end

-- Puts a frame back at the game's own opacity.
local function Release(frame)
	local rec = tracked[frame]
	if rec and rec.factor then
		rec.factor = nil
		SetAlphaOf(frame, rec.base)
	end
end

-- Sets a part: factor 1 shows it, 0 hides it (in between while it fades); nil
-- gives it back to the game.
function Elements.Apply(element, factor)
	for _, frame in ipairs(element.found) do
		if factor == nil then
			Release(frame)
		else
			local rec = Track(frame)
			if rec.factor ~= factor then
				rec.factor = factor
				SetAlphaOf(frame, rec.base * factor)
			end
		end
	end
end

-- Looks for a part's frames again. A frame that is gone from it gets its own
-- opacity back; if another part has it now (the status bars trade holders),
-- that part's hiding is put on it at the next step, in the same frame.
local function Rescan(element)
	local found = Resolve(element.frames)
	local keep = {}
	for _, frame in ipairs(found) do
		keep[frame] = true
	end
	for _, frame in ipairs(element.found) do
		if not keep[frame] then
			Release(frame)
		end
	end
	element.found = found
end

-- Looks for each part's frames again (chat windows come and go; some of the
-- game's frames are made later).
function Elements.Scan()
	for _, element in ipairs(list) do
		Rescan(element)
	end
end

-- Looks again only at the parts that follow a bar between holders (the status
-- bars): cheap, done at every look.
function Elements.Follow()
	for _, element in ipairs(list) do
		if element.follow then
			Rescan(element)
		end
	end
end

-- ---------------------------------------------------------------------------
-- The pointer
-- ---------------------------------------------------------------------------
-- Only asked of the game, never hooked: where the pointer is (IsMouseOver, a
-- frame's own rectangle) and what has the mouse (GetMouseFoci: the frame on
-- top under the pointer that takes the mouse; a hidden part's buttons still
-- do). Both may be asked in combat.

-- What has the mouse: a frame, or nil when nothing does but the 3D world.
function Elements.MouseFocus()
	local foci = ns.Call(GetMouseFoci)
	local focus = type(foci) == "table" and foci[1] or nil
	if type(focus) ~= "table" or focus == WorldFrame then
		return nil
	end
	return focus
end

-- Whether a frame is the given one or lies inside it.
local function Inside(frame, ancestor)
	for _ = 1, 30 do
		if type(frame) ~= "table" then
			return false
		elseif frame == ancestor then
			return true
		end
		frame = ns.Call(frame.GetParent, frame)
	end
	return false
end

-- Whether the pointer is on a part: one of its frames is on screen, and what
-- has the mouse is that frame or a frame inside it (a button on the bar, a
-- damage meter window outside the meter's own rectangle); or nothing but the
-- world has the mouse and the pointer is inside the frame (the gap between two
-- buttons). Something else on top (another window) means no.
function Elements.PointerOver(element, focus)
	for _, frame in ipairs(element.found) do
		if ns.Known(ns.Call(frame.IsVisible, frame)) == true then
			if focus ~= nil then
				if Inside(focus, frame) then
					return true
				end
			elseif ns.Known(ns.Call(frame.IsMouseOver, frame)) == true then
				return true
			end
		end
	end
	return false
end

-- The game's own opacity of a frame and the hiding on it (for tests and diagnosis).
function Elements.Tracked(frame)
	return tracked[frame]
end

-- ---------------------------------------------------------------------------
-- Start
-- ---------------------------------------------------------------------------

function Elements.Init()
	Elements.Scan()
	-- Frames the game makes later: chat windows, frames of the game's own
	-- addons that load when first opened.
	ns.On("PLAYER_ENTERING_WORLD", Elements.Scan)
	ns.On("ADDON_LOADED", Elements.Scan)
	ns.On("UPDATE_CHAT_WINDOWS", Elements.Scan)
	ns.On("UPDATE_FLOATING_CHAT_WINDOWS", Elements.Scan)
end
