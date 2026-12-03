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

-- Whether the pointer holds a part up now: "over" while it is on the part (with
-- "Show on mouse-over" ticked), or "after" and the seconds left once it has
-- left; nil otherwise. focus: what has the mouse (Elements.MouseFocus).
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
	for _, element in ipairs(ns.Elements.List()) do
		local rec = pointer[element.key]
		if rec and rec.over then
			parts[#parts + 1] = element.label .. " (under it)"
		elseif rec and rec.leftAt then
			parts[#parts + 1] = string.format("%s (left %.1f s ago)", element.label, now - rec.leftAt)
		end
	end
	return #parts > 0 and table.concat(parts, ", ") or "on no captured part"
end

-- ---------------------------------------------------------------------------
-- Start
-- ---------------------------------------------------------------------------

function Moments.Init()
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
end
