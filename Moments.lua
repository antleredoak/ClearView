-- SPDX-License-Identifier: MIT
-- ClearView
-- Moments: the few things besides the on/off switch that decide whether the
-- captured parts are hidden (kept few, so it is always plain why):
--
--   Edit Mode   while the game's Edit Mode is open everything shows, so it can
--               be arranged
--   the test    "Test (5 s)" (or /cv test) hides every captured part for five
--               seconds, whatever the switch says, then puts things back
--   the chat    the captured chat parts come back while you type, and
--               for a while after you stop or after a new message arrives in a
--               chat window (players' messages and the game's own, each a
--               setting); the rest stays hidden
--   the pointer a captured part shows while the pointer is on it, and
--               for a moment after it leaves ("Hides after", 2 s by default)
--   key presses a captured bar shows when a key bound to it is pressed (with a
--               controller: only the group of buttons in use), and for a
--               moment after ("Hides after", 3 s by default)
--   hits        out of combat, the Player frame shows when you are hit,
--               healed or given mana by something, the Pet Frame when your
--               pet is, and for a while after ("Hides after", 5 s by default)
--
-- Combat is kept in Core (ns.InCombat); whether it shows the parts is a setting.

local _, ns = ...

local Moments = {}
ns.Moments = Moments

local TEST_SECONDS = 5
Moments.TEST_SECONDS = TEST_SECONDS

local editMode = false
local testUntil = 0

local function Wake()
	if ns.Fader then
		ns.Fader.Wake()
	end
end

-- Something small happened in chat: the fader looks again at the next frame.
local function Poke()
	if ns.Fader then
		ns.Fader.Poke()
	end
end

-- Whether the game's Edit Mode is open: asked of the game when it can say,
-- else what its last callback said.
function Moments.InEditMode()
	local manager = EditModeManagerFrame
	if type(manager) == "table" and type(manager.IsEditModeActive) == "function" then
		local active = ns.Known(ns.Call(manager.IsEditModeActive, manager))
		if active ~= nil then
			return active
		end
	end
	return editMode
end

-- Starts the test: the captured parts hide for a few seconds.
function Moments.StartTest(seconds)
	testUntil = GetTime() + (tonumber(seconds) or TEST_SECONDS)
	Wake()
end

function Moments.StopTest()
	testUntil = 0
	Wake()
end

-- Seconds the test still runs (nil when no test runs).
function Moments.TestLeft(now)
	local left = testUntil - (now or GetTime())
	if left > 0 then
		return left
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- The chat
-- ---------------------------------------------------------------------------
-- Typing is asked of the game: a chat box has the keyboard, or the box you
-- typed in (ChatFrameUtil's active window) still holds words you have not sent
-- (you clicked elsewhere halfway through). The game's
-- own callbacks when that box gains or loses the keyboard make the fader look
-- at once, and mark when you stopped.
--
-- A new message is seen by hooking each chat window's AddMessage
-- (hooksecurefunc: it runs after the game's own and changes nothing), and only
-- once a chat part is captured. Messages in the combat log window do not count.
-- Whose message it is comes from what the game passes with it: the event for
-- players' messages, the chat type's number for the game's own; a message with
-- neither (another addon's, or this one's) counts as the game's. The message
-- itself is never read (in instances it may be secret).

-- Chat types that players write. The channels (General, Trade, ...) are
-- "CHANNEL" with the event, "CHANNEL1" to "CHANNEL20" by number.
local PLAYER_TYPES = {
	SAY = true, YELL = true, EMOTE = true, TEXT_EMOTE = true, WHISPER = true, WHISPER_INFORM = true,
	BN_WHISPER = true, BN_WHISPER_INFORM = true, PARTY = true, PARTY_LEADER = true, RAID = true,
	RAID_LEADER = true, RAID_WARNING = true, INSTANCE_CHAT = true, INSTANCE_CHAT_LEADER = true, GUILD = true,
	OFFICER = true, GUILD_DISCORD = true, CHANNEL = true, COMMUNITIES_CHANNEL = true, AFK = true, DND = true,
	VOICE_TEXT = true,
}

local lastMessage = {} -- [kind: "player" or "game"] = GetTime() of the last message
local typedAt -- GetTime() when you were last seen typing
local watched = {} -- [chat window] = true once its messages are watched
local watching = false -- the hook on new whisper windows is in place
local typeOfNumber -- [chat type's number] = chat type, from the game's ChatTypeInfo

-- Whether the captured parts include the chat (one of its parts is enough).
local function ChatCaptured()
	return ns.db ~= nil and ns.GroupCaptured("chat") ~= false
end
Moments.ChatCaptured = ChatCaptured

-- Whether a chat window is the combat log: the game's combat log names its
-- window COMBATLOG once it has loaded (its own IsCombatLog says the same).
local function IsCombatLogWindow(frame)
	return COMBATLOG ~= nil and frame == COMBATLOG
end

-- The chat type of a message: from its event ("CHAT_MSG_WHISPER": "WHISPER"),
-- else from the type's number; nil when neither can be read.
local function ChatTypeOf(number, event)
	local text = ns.Text(event)
	if text and string.sub(text, 1, 9) == "CHAT_MSG_" then
		return string.sub(text, 10)
	end
	number = ns.Plain(number)
	if not number then
		return nil
	end
	if not typeOfNumber or not next(typeOfNumber) then
		typeOfNumber = {}
		if type(ChatTypeInfo) == "table" then
			for chatType, info in pairs(ChatTypeInfo) do
				local n = type(info) == "table" and ns.Plain(info.id) or nil
				if n and type(chatType) == "string" then
					typeOfNumber[n] = chatType
				end
			end
		end
	end
	return typeOfNumber[number]
end

-- Whose message: "player" or "game".
function Moments.KindOf(number, event)
	local chatType = ChatTypeOf(number, event)
	if chatType and (PLAYER_TYPES[chatType] or string.match(chatType, "^CHANNEL%d+$")) then
		return "player"
	end
	return "game"
end

-- A chat window got a message: AddMessage(text, r, g, b, number, accessID, typeID, event, ...).
local function OnMessage(frame, _, _, _, _, number, _, _, event)
	if IsCombatLogWindow(frame) then
		return
	end
	lastMessage[Moments.KindOf(number, event)] = GetTime()
	Poke()
end

local function Watch(frame)
	if watched[frame] or type(frame) ~= "table" or type(frame.AddMessage) ~= "function" or IsCombatLogWindow(frame) then
		return
	end
	watched[frame] = true
	local ok, err = pcall(hooksecurefunc, frame, "AddMessage", function(self, ...)
		local fine, problem = pcall(OnMessage, self, ...)
		if not fine then
			ns.ReportOnce("chat", problem)
		end
	end)
	if not ok then
		ns.ReportOnce("chat", err)
	end
end

-- Watches every chat window for new messages, once a chat part is captured.
-- Called on every change, every couple of seconds while hiding runs, and when
-- the game makes chat windows.
function Moments.WatchChat()
	if not ChatCaptured() then
		return
	end
	if not watching then
		watching = true
		-- A whisper window the game opens for a new whisper gets that whisper
		-- right after it is made: watch it as soon as it is.
		if type(FCF_OpenTemporaryWindow) == "function" then
			local ok, err = pcall(hooksecurefunc, "FCF_OpenTemporaryWindow", function()
				ns.Safe("chat", Moments.WatchChat)
			end)
			if not ok then
				ns.ReportOnce("chat", err)
			end
		end
	end
	for _, name in ipairs(ns.Elements.ChatWindowNames()) do
		Watch(_G[name])
	end
end

-- Whether a frame is one of the chat windows' boxes you type in.
local function IsChatBox(box)
	for _, name in ipairs(ns.Elements.ChatWindowNames()) do
		if _G[name .. "EditBox"] == box then
			return true
		end
	end
	return false
end

-- Whether you are typing in chat: a chat box has the keyboard, or the box you
-- last typed in (the game's active one) still holds words you have not sent.
function Moments.Typing()
	local focus = ns.Call(GetCurrentKeyBoardFocus)
	if type(focus) == "table" and IsChatBox(focus) then
		return true
	end
	local box = type(ChatFrameUtil) == "table" and ns.Call(ChatFrameUtil.GetActiveWindow) or nil
	if type(box) == "table" then
		local text = ns.Text(ns.Call(box.GetText, box))
		return text ~= nil and text ~= ""
	end
	return false
end

-- Whether the chat settings hold the captured chat parts up now: "typing" while
-- you type (with "While you type" ticked), or "after" and the seconds left (after
-- you stopped typing, or after a new message); nil when nothing holds them.
-- Also notes when you are typing, so the time after it counts from the end.
function Moments.ChatHold(now)
	local s = ns.settings
	now = now or GetTime()
	local typing = Moments.Typing()
	if typing then
		typedAt = now
		if s.chatTyping then
			return "typing"
		end
	end
	local left = 0
	local function Until(on, at)
		if on and at then
			left = math.max(left, at + s.chatStay - now)
		end
	end
	Until(s.chatTyping, typedAt)
	Until(s.chatPlayers, lastMessage.player)
	Until(s.chatGame, lastMessage.game)
	if left > 0 then
		return "after", left
	end
	return nil
end

-- For /cv debug: typing now, seconds since you typed, since a player's and
-- the game's last message (nil: not seen), and how many chat windows are watched.
function Moments.ChatInfo(now)
	now = now or GetTime()
	local n = 0
	for _ in pairs(watched) do
		n = n + 1
	end
	local function Ago(at)
		return at and (now - at) or nil
	end
	return Moments.Typing(), Ago(typedAt), Ago(lastMessage.player), Ago(lastMessage.game), n
end

-- ---------------------------------------------------------------------------
-- The pointer
-- ---------------------------------------------------------------------------
-- Looked at with every look of the fader (ten times a second while hiding is
-- on or a test runs), for the captured parts only: whether the pointer is on
-- each, and when it left. Forgotten for a part that is let go, and for all
-- while hiding is off and no test runs, so nothing stale comes back later.

local pointer = {} -- [part key] = { over = true } or { leftAt = GetTime() when the pointer left }

-- Whether the pointer holds a unit up now (a part, or one of the controller's
-- groups): "over" while it is on it (with "Show on mouse-over" ticked), or
-- "after" and the seconds left once it has left; nil otherwise. focus: what
-- has the mouse (Elements.MouseFocus).
function Moments.PointerHold(element, now, focus)
	local s = ns.settings
	local key = element.key
	if ns.Elements.PointerOver(element, focus) then
		pointer[key] = { over = true }
		return s.hover and "over" or nil
	end
	local rec = pointer[key]
	if rec and rec.over then
		rec.over = nil
		rec.leftAt = now
	end
	if s.hover and rec and rec.leftAt then
		local left = rec.leftAt + s.hoverStay - now
		if left > 0 then
			return "after", left
		end
	end
	return nil
end

-- Forgets the pointer on one part (let go), or on all (hiding off).
function Moments.ForgetPointer(key)
	if key then
		pointer[key] = nil
	else
		pointer = {}
	end
end

-- For /cv debug: the parts under the pointer, or left in the last seconds.
function Moments.HoverInfo(now)
	now = now or GetTime()
	local parts = {}
	for _, unit in ipairs(ns.Elements.Units()) do
		local rec = pointer[unit.key]
		if rec and rec.over then
			parts[#parts + 1] = unit.label .. " (under it)"
		elseif rec and rec.leftAt then
			parts[#parts + 1] = string.format("%s (left %.1f s ago)", unit.label, now - rec.leftAt)
		end
	end
	return #parts > 0 and table.concat(parts, ", ") or "on no captured part"
end

-- ---------------------------------------------------------------------------
-- Key presses
-- ---------------------------------------------------------------------------
-- A key bound to a button of a captured bar shows that bar, and it hides again
-- "Hides after" seconds after the last press. The game runs one of its own
-- functions for each such key (its key bindings call them); each is hooked
-- (hooksecurefunc: the game's function runs first, unchanged, and the press
-- itself is never touched), and says which bar was used:
--
--   ActionButtonDown        Action Bar 1's keys: the button the game uses for
--                           that slot (on a vehicle's bar: not a part, nothing)
--   MultiActionButtonDown   Bars 2 to 8: the bar, by its name
--   PetActionButtonDown     the pet bar; Select: the stance bar
--   PressActionButton       a controller's face and d-pad buttons: the bar the
--                           game pressed, the one its triggers chose (not the
--                           top bar's face buttons: Interact, Inspect, Back, Jump)
--   the triggers            a controller's triggers and shoulder buttons, held
--
-- With a controller only that bar's group shows (Elements: the controller's
-- groups): the right trigger's group while you hold the right trigger, and so
-- on; a group used ends the others' time (holding both triggers shows the
-- bottom group alone, though one trigger went down first). While a trigger or
-- shoulder button is held, the group of the bar the game has chosen stays
-- (asked of the game at every look, so a missed release cannot keep it up),
-- and it hides "Hides after" seconds after you let go.
-- Presses count while hiding is on or a test runs, for captured parts only.

local pressed = {} -- [unit key] = GetTime() of the last press (or of the last look a trigger held it)
local held = {} -- [unit key] = true while a trigger holds it up (as of the last look)
local hooked = {} -- [hook's place in KEY_HOOKS] = true once hooked (or found not hookable)
local hooks = 0 -- how many are in place

-- The bar the controller's buttons press now (the game chooses it by the triggers held).
local function ActiveBar()
	local root = _G.GamepadMainActionBarFrame
	local unit = type(root) == "table" and rawget(root, "PageUnit") or nil
	if type(unit) ~= "table" then
		return root
	end
	local bar = ns.Call(unit.GetActiveBar, unit)
	if type(bar) == "table" then
		return bar
	end
	return nil
end

local function Active()
	return ns.settings.enabled or Moments.TestLeft() ~= nil
end

-- Notes a press on a unit. Of a part made of pieces (the controller's groups)
-- only the last one pressed shows: the others' time ends.
local function Note(unit, now)
	local part = unit.part
	if part then
		for _, piece in ipairs(part.pieces) do
			if piece ~= unit then
				pressed[piece.key], held[piece.key] = nil, nil
			end
		end
	end
	pressed[unit.key] = now
end

-- A key used a bar of the game, or a button on it.
local function Press(frame)
	if not ns.settings.keys or not Active() then
		return
	end
	local unit = ns.Elements.UnitOf(frame)
	if unit and ns.profile.captured[ns.Elements.PartOf(unit).key] then
		Note(unit, GetTime())
		Poke()
	end
end
Moments.Press = Press

local function Down(down)
	if down then
		return ActiveBar()
	end
	return nil
end

-- With no trigger held, the top bar's face buttons are the game's own Interact,
-- Inspect, Back and Jump (MainActionBarFrame.lua, SetupNonbindableActions), not
-- actions on a bar: pressing them shows nothing.
local function GameOwnButton(bar, index)
	local root = _G.GamepadMainActionBarFrame
	local unit = type(root) == "table" and rawget(root, "PageUnit") or nil
	local bars = type(unit) == "table" and rawget(unit, "actionBars") or nil
	local top = type(bars) == "table" and rawget(bars, "topBar") or nil
	if type(top) ~= "table" or bar ~= top then
		return false
	end
	local button = ns.Call(top.GetActionButtonByIndex, top, index)
	local right = rawget(top, "Right")
	return type(button) == "table" and type(right) == "table" and ns.Call(button.GetParent, button) == right
end

-- owner: the game's table holding the function (nil: a global function); press:
-- what was used, from the function's own arguments (nil: nothing to show).
local KEY_HOOKS = {
	{ name = "ActionButtonDown", press = function(id)
		-- (nil while the game's vehicle bar has the keys and no button for this one)
		if type(GetActionButtonForID) == "function" then
			return ns.Call(GetActionButtonForID, id)
		end
		return _G.MainActionBar
	end },
	{ name = "MultiActionButtonDown", press = function(barName)
		local name = ns.Text(barName)
		return name and _G[name] or nil
	end },
	{ owner = "PetActionBar", name = "PetActionButtonDown", press = function(self)
		return self
	end },
	{ owner = "StanceBar", name = "Select", press = function(self)
		return self
	end },
	{ owner = "GamepadMainActionBarFrame", name = "PressActionButton", press = function(_, index, _, down)
		local bar = Down(down)
		if bar and GameOwnButton(bar, index) then
			return nil
		end
		return bar
	end },
	{ owner = "GamepadMode", name = "OnCrossBarModifierChanged", press = function(_, down)
		return Down(down)
	end },
	{ owner = "GamepadMode", name = "OnLeftTargetModifierChanged", press = Down },
	{ owner = "GamepadMode", name = "OnRightTargetModifierChanged", press = Down },
}

local function Pressed(spec, ...)
	local frame = spec.press(...)
	if frame then
		Press(frame)
	end
end

-- Hooks each of the game's functions a key press runs, once it has them (the
-- controller's come with its own addon). Called at start and with every rescan.
function Moments.WatchKeys()
	for i, spec in ipairs(KEY_HOOKS) do
		local owner = spec.owner and _G[spec.owner]
		local holder = _G
		if spec.owner then
			holder = owner
		end
		if not hooked[i] and type(holder) == "table" and type(holder[spec.name]) == "function" then
			hooked[i] = true
			local function OnPress(...)
				local fine, err = pcall(Pressed, spec, ...)
				if not fine then
					ns.ReportOnce("keys", err)
				end
			end
			local ok, err
			if spec.owner then
				ok, err = pcall(hooksecurefunc, owner, spec.name, OnPress)
			else
				ok, err = pcall(hooksecurefunc, spec.name, OnPress)
			end
			if ok then
				hooks = hooks + 1
			else
				ns.ReportOnce("keys", err)
			end
		end
	end
end

-- At every look: whether a controller's trigger or shoulder button is held,
-- and which group it holds up (the group of the bar the game has chosen).
function Moments.ReadTriggers(now)
	held = {}
	if not ns.settings.keys then
		return
	end
	local root = _G.GamepadMainActionBarFrame
	local mode = _G.GamepadMode
	if type(root) ~= "table" or type(mode) ~= "table" or ns.Known(ns.Call(root.IsVisible, root)) ~= true then
		return
	end
	if ns.Known(ns.Call(mode.IsLeftModifierDown)) or ns.Known(ns.Call(mode.IsRightModifierDown))
		or ns.Known(ns.Call(mode.IsTargetingModifierDown)) then
		local unit = ns.Elements.UnitOf(ActiveBar())
		if unit and ns.profile.captured[ns.Elements.PartOf(unit).key] then
			Note(unit, now)
			held[unit.key] = true
		end
	end
end

-- Whether a key holds a unit up now: "held" while a trigger holds it, or
-- "after" and the seconds left after the last press; nil otherwise.
function Moments.KeyHold(unit, now)
	local s = ns.settings
	if not s.keys then
		return nil
	end
	if held[unit.key] then
		return "held"
	end
	local at = pressed[unit.key]
	if at then
		local left = at + s.keyStay - now
		if left > 0 then
			return "after", left
		end
	end
	return nil
end

-- Forgets the presses on one unit (let go), or on all (hiding off).
function Moments.ForgetKeys(key)
	if key then
		pressed[key], held[key] = nil, nil
	else
		pressed, held = {}, {}
	end
end

-- For /cv debug: the units pressed in the last seconds or held, and how many
-- of the game's functions are hooked of how many.
function Moments.KeyInfo(now)
	now = now or GetTime()
	local parts = {}
	for _, unit in ipairs(ns.Elements.Units()) do
		if held[unit.key] then
			parts[#parts + 1] = unit.label .. " (held)"
		elseif pressed[unit.key] and now - pressed[unit.key] < 30 then
			parts[#parts + 1] = string.format("%s (%.1f s ago)", unit.label, now - pressed[unit.key])
		end
	end
	return #parts > 0 and table.concat(parts, ", ") or "none lately", hooks, #KEY_HOOKS
end

-- ---------------------------------------------------------------------------
-- Hits and heals
-- ---------------------------------------------------------------------------
-- Out of combat, the Player frame shows when you are hit, healed, or given
-- mana (rage, energy) by something, and the Pet Frame when your pet is; each
-- hides again "Hides after" seconds after its last one. The game tells addons
-- with UNIT_COMBAT, the event behind the numbers on those portraits
-- (CombatFeedback.lua): whose portrait and what kind are plain words, the
-- amount is always secret and is never read. Health and mana that come back
-- on their own raise no such event, and the values themselves are secret to
-- addons (UnitHealth, UnitPower), so nothing else is watched.
--
-- Counted while hiding is on or a test runs, out of combat, for captured
-- parts. Forgotten when a fight starts ("Show in combat" decides then), for a
-- part let go, while hiding is off, and while the setting is off. They never
-- show anything during the test (they happen to you; you do not do them).

-- The kinds that change what the portrait shows: a hit (also one fully
-- absorbed: the amount that would tell is secret), a heal, power gained. A
-- miss, dodge, parry, block, resist or immunity changes nothing.
local HIT_KINDS = { WOUND = "hit", HEAL = "heal", ENERGIZE = "power" }
-- Whose portrait: the Player frame shows you (or the vehicle you drive), the Pet Frame your pet.
local HIT_PARTS = { player = "player", vehicle = "player", pet = "pet" }
Moments.HIT_KINDS, Moments.HIT_PARTS = HIT_KINDS, HIT_PARTS

local hitAt = {} -- [part key] = GetTime() of the last hit or heal that counts
local hitKind = {} -- [part key] = its kind, in a word, for /cv debug
local hitsSeen = 0 -- UNIT_COMBAT for you or your pet since login, misses too, counted or not (for /cv debug)

-- UNIT_COMBAT(unit, kind, flags, amount, school).
function Moments.OnUnitCombat(unit, kind)
	local key = HIT_PARTS[ns.Text(unit) or ""]
	if not key then
		return
	end
	hitsSeen = hitsSeen + 1
	local word = HIT_KINDS[ns.Text(kind) or ""]
	local s = ns.settings
	if not word then
		return
	end
	if not s or not s.hits or not Active() or ns.InCombat() or not ns.profile.captured[key] then
		return
	end
	hitAt[key], hitKind[key] = GetTime(), word
	Poke()
end

-- Whether a hit or heal holds a unit up now: "after" and the seconds left; nil
-- otherwise. (With the setting off or in a fight there is none: the fader
-- forgets them all first, in the same look.)
function Moments.HitHold(unit, now)
	local at = hitAt[unit.key]
	if at then
		local left = at + ns.settings.hitStay - now
		if left > 0 then
			return "after", left
		end
	end
	return nil
end

-- Forgets the hits on one part (let go), or on all (hiding off, a fight, the setting off).
function Moments.ForgetHits(key)
	if key then
		hitAt[key], hitKind[key] = nil, nil
	else
		hitAt, hitKind = {}, {}
	end
end

-- For /cv debug: the parts hit or healed in the last seconds, and how many times
-- the game has told of a hit, heal or miss on you or your pet since login.
function Moments.HitInfo(now)
	now = now or GetTime()
	local parts = {}
	for _, unit in ipairs(ns.Elements.Units()) do
		local at = hitAt[unit.key]
		if at and now - at < 30 then
			parts[#parts + 1] = string.format("%s (%s, %.1f s ago)", unit.label, hitKind[unit.key] or "?", now - at)
		end
	end
	return #parts > 0 and table.concat(parts, ", ") or "none lately", hitsSeen
end

-- ---------------------------------------------------------------------------
-- Start
-- ---------------------------------------------------------------------------

function Moments.Init()
	Moments.WatchKeys()
	local manager = EditModeManagerFrame
	if type(manager) == "table" and type(manager.IsEditModeActive) == "function" then
		editMode = ns.Known(ns.Call(manager.IsEditModeActive, manager)) == true
	end
	if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
		EventRegistry:RegisterCallback("EditMode.Enter", function()
			editMode = true
			Wake()
		end, Moments)
		EventRegistry:RegisterCallback("EditMode.Exit", function()
			editMode = false
			Wake()
		end, Moments)
		-- The chat's box gains or loses the keyboard (the game says so itself).
		EventRegistry:RegisterCallback("ChatFrame.OnEditBoxFocusGained", function()
			typedAt = GetTime()
			Poke()
		end, Moments)
		EventRegistry:RegisterCallback("ChatFrame.OnEditBoxFocusLost", function()
			typedAt = GetTime()
			Poke()
		end, Moments)
	end
	ns.On("UPDATE_CHAT_WINDOWS", Moments.WatchChat)
	ns.On("UPDATE_FLOATING_CHAT_WINDOWS", Moments.WatchChat)
	ns.On("UNIT_COMBAT", Moments.OnUnitCombat)
end
