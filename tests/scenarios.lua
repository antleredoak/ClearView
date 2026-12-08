-- SPDX-License-Identifier: MIT
-- Scenarios for ClearView. Each runs in a fresh client (see run.py, mock_base.lua, world.lua).

SCENARIOS, SCENARIO_NAMES = {}, {}
local count, failures, allowErrors

local function Scenario(name, fn)
	SCENARIOS[name] = fn
	SCENARIO_NAMES[#SCENARIO_NAMES + 1] = name
end

local function fail(msg) failures[#failures + 1] = msg end
local function ok(cond, msg)
	count = count + 1
	if not cond then fail(msg or "check failed") end
end
local function eq(actual, expected, msg)
	count = count + 1
	if actual ~= expected then
		fail((msg or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	end
end
local function near(actual, expected, eps, msg)
	count = count + 1
	if type(actual) ~= "number" or M.IsSecret(actual) or math.abs(actual - expected) > (eps or 1e-6) then
		fail((msg or "value") .. ": expected about " .. tostring(expected) .. ", got " .. tostring(actual))
	end
end

function RunScenario(name)
	count, failures, allowErrors = 0, {}, false
	local fine, err = xpcall(SCENARIOS[name], debug.traceback)
	if not fine then fail("error: " .. tostring(err)) end
	if not allowErrors and #M.errors > 0 then
		fail("errors reached the error handler: " .. table.concat(M.errors, " | "))
	end
	if not allowErrors and type(ClearViewDB) == "table" and type(ClearViewDB.errors) == "table" and #ClearViewDB.errors > 0 then
		fail("errors logged in ClearViewDB.errors: " .. tostring(ClearViewDB.errors[1].message))
	end
	return #failures == 0, count, failures
end

-- ---------------------------------------------------------------------------
-- Driving
-- ---------------------------------------------------------------------------

-- opts.db: saved data; opts.missing: frame names this client lacks; opts.before:
-- runs before the screen is built and the addon loaded; opts.quick: no settling.
local function Boot(opts)
	opts = opts or {}
	ClearViewDB = opts.db
	for _, name in ipairs(opts.missing or {}) do
		M.missing[name] = true
	end
	if opts.before then opts.before() end
	M.BuildScreen()
	if opts.afterScreen then opts.afterScreen() end
	local ns = M.LoadAddon(ADDON_NAME, ADDON_FILES)
	M.Start(ADDON_NAME)
	if not opts.quick then
		M.Run(2, 0.05)
	end
	return ns
end

local function Slash(text) SlashCmdList.CLEARVIEW(text) end
local function Wait(seconds) M.Run(seconds, 0.05) end

local function A(name)
	local f = _G[name]
	return f and f:GetAlpha()
end
local function Faded(name) return A(name) == 0 end
local function Full(name) return A(name) == 1 end

local function ChatCount(text)
	local n = 0
	for _, line in ipairs(M.chat) do
		if string.find(line, text, 1, true) then n = n + 1 end
	end
	return n
end
local function LastChat() return M.chat[#M.chat] or "" end

local BARS = { "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft", "MultiBar5",
	"MultiBar6", "MultiBar7", "StanceBar", "PetActionBar", "MultiCastActionBarFrame" }
local OTHERS = { "PlayerFrame", "TargetFrame", "BuffFrame", "ChatFrame1", "ChatFrame1Tab", "MinimapCluster", "ObjectiveTrackerFrame",
	"MicroMenuContainer", "BagsBar", "MainStatusTrackingBarContainer", "DamageMeter" }

local function AllBars(check, msg)
	for _, name in ipairs(BARS) do
		ok(check(name), (msg or "bars") .. ": " .. name .. " alpha " .. tostring(A(name)))
	end
end

-- The controller's groups (world.lua builds them as the game does): each
-- group's frames, by the names M.pad keeps.
local PAD_GROUPS = {
	top = { "TopAnchor", "PageTracker", "LeftShoulderBackground", "RightShoulderBackground", "LeftShoulderIcon",
		"RightShoulderIcon", "Selection" },
	left = { "LeftAnchor", "LeftClassAction", "LeftInputPrompt" },
	right = { "RightAnchor", "RightClassAction", "RightInputPrompt" },
	both = { "BottomAnchor" },
}
local function PadAll(side, alpha)
	for _, name in ipairs(PAD_GROUPS[side]) do
		if M.pad[name]:GetAlpha() ~= alpha then return false end
	end
	return true
end
local function PadShown(side) return PadAll(side, 1) end
local function PadHidden(side) return PadAll(side, 0) end
-- Every group of the controller's bars: shown (Full) or hidden (Faded).
local function PadGroups(check, msg)
	for side in pairs(PAD_GROUPS) do
		ok(PadAll(side, check == Full and 1 or 0), (msg or "controller") .. ": the " .. side .. " group")
	end
end
-- Only this group of the controller's bars shows (nil: none does).
local function PadOnly(side, msg)
	for other in pairs(PAD_GROUPS) do
		if other == side then
			ok(PadShown(other), msg .. ": the " .. other .. " group shown")
		else
			ok(PadHidden(other), msg .. ": the " .. other .. " group hidden")
		end
	end
end

-- The settings window, opened.
local function Window(ns)
	if not ns.Options.IsShown() then ns.Options.Toggle() end
	local controls, buttons = ns.Options.Controls()
	return controls, buttons
end

local function Captured(key) return ClearViewDB.captured[key] end

local function Tooltip()
	return table.concat(GameTooltip.lines or {}, "\n")
end

-- ---------------------------------------------------------------------------
-- Start-up and defaults
-- ---------------------------------------------------------------------------

Scenario("defaults: hiding on, the action bars hidden, the rest left to the game", function()
	local ns = Boot()
	AllBars(Faded, "hidden out of combat")
	for _, name in ipairs(OTHERS) do
		eq(A(name), 1, name .. " untouched")
		eq(ns.Elements.Tracked(_G[name]), nil, name .. " not even hooked")
	end
	eq(ns.CountCaptured(), 12, "twelve parts captured: the action bars")
	eq(ns.settings.enabled, true, "hiding on")
	eq(ns.settings.combat, true, "shown in combat")
	eq(ns.Fader.Why(), "hidden", "why")
	eq(ClearViewDB.schema, 1, "schema")
	eq(ChatCount("Right-click"), 0, "welcome waits 5 s")
	Wait(4)
	eq(ChatCount("Right-click|r the minimap button to turn hiding on or off"), 1, "welcome once, names the right-click")
	ok(string.find(LastChat(), "/cv", 1, true) ~= nil, "and the command")
end)

Scenario("hiding takes half a second, coming back 0.15 s", function()
	local ns = Boot({ quick = true })
	Wait(0.25)
	local a = A("MainActionBar")
	ok(a > 0.3 and a < 0.7, "half way after a quarter second: " .. tostring(a))
	Wait(0.3)
	ok(Faded("MainActionBar"), "gone after half a second")
	M.EnterCombat()
	M.Frame(0.016)
	ok(A("MainActionBar") > 0, "starts coming back on the next frame")
	Wait(0.15)
	AllBars(Full, "back within 0.15 s")
	eq(ns.Fader.Why(), "in combat: shown", "why")
end)

Scenario("welcome: only once per account", function()
	Boot()
	Wait(4)
	eq(ChatCount("Right-click|r the minimap button"), 1, "said")
	Boot({ db = ClearViewDB })
	Wait(6)
	eq(ChatCount("Right-click|r the minimap button"), 1, "not on the next login")
	Boot({ db = { welcomed = true, schema = 1 } })
	Wait(6)
	eq(ChatCount("ClearView"), 1, "nothing at all once welcomed")
end)

Scenario("reload in combat starts shown", function()
	Boot({ before = function() M.combat = true end })
	AllBars(Full, "shown")
end)

Scenario("Edit Mode open at login shows everything", function()
	local ns = Boot({ before = function() M.editMode = true end })
	AllBars(Full, "shown for Edit Mode")
	eq(ns.Fader.Why(), "Edit Mode is open: everything shows", "why")
	M.ExitEditMode()
	Wait(0.6)
	AllBars(Faded, "hidden after")
end)

-- ---------------------------------------------------------------------------
-- The rule
-- ---------------------------------------------------------------------------

Scenario("combat: shown, hidden again as the fight ends", function()
	local ns = Boot()
	M.EnterCombat()
	Wait(0.2)
	AllBars(Full, "in combat")
	M.LeaveCombat()
	M.Frame(0.05)
	ok(A("MainActionBar") < 1, "starts hiding at once")
	Wait(0.5)
	AllBars(Faded, "hidden half a second later")
	eq(ns.Fader.Why(), "hidden", "why")
end)

Scenario("combat: with Show in combat off they stay hidden", function()
	local ns = Boot()
	ns.SetFlag("combat", false)
	M.EnterCombat()
	Wait(0.5)
	AllBars(Faded, "hidden in combat")
	eq(ns.Fader.Why(), "hidden", "why")
	ns.SetFlag("combat", true)
	Wait(0.2)
	AllBars(Full, "ticked again in combat: shown")
	M.LeaveCombat()
end)

Scenario("Edit Mode shows the captured parts, hidden again after", function()
	local ns = Boot()
	ns.SetCaptured("minimap", true)
	Wait(0.6)
	ok(Faded("MinimapCluster"), "minimap hidden")
	M.EnterEditMode()
	Wait(0.2)
	AllBars(Full, "Edit Mode")
	ok(Full("MinimapCluster"), "minimap too")
	eq(ns.Fader.Why(), "Edit Mode is open: everything shows", "why")
	M.ExitEditMode()
	Wait(0.6)
	AllBars(Faded, "after")
end)

Scenario("Edit Mode is read from the game if its callback is missed", function()
	local ns = Boot()
	M.editMode = true -- no callback
	Wait(0.3)
	AllBars(Full, "found on the next look")
	M.editMode = false
	Wait(0.7)
	AllBars(Faded, "and back")
end)

Scenario("hiding off at login: nothing is touched, nothing runs", function()
	local ns = Boot({ db = { settings = { enabled = false } } })
	AllBars(Full, "shown")
	for _, name in ipairs(BARS) do
		eq(ns.Elements.Tracked(_G[name]), nil, name .. " not hooked")
	end
	ok(not ns.Fader.IsRunning(), "the driver rests")
	eq(ns.Fader.Why(), "hiding is off", "why")
	M.EnterCombat()
	M.LeaveCombat()
	Wait(1)
	AllBars(Full, "combat changes nothing")
end)

Scenario("off gives everything back at once, at the game's opacity; on again", function()
	local ns = Boot()
	M.GameSetAlpha(MultiBar5, 0.6)
	ok(Faded("MultiBar5"), "still hidden after the game's change")
	ns.SetFlag("enabled", false)
	AllBars(function(n) return n == "MultiBar5" or Full(n) end, "back at once")
	near(A("MultiBar5"), 0.6, 1e-9, "at the game's own 60%")
	ok(not ns.Fader.IsRunning(), "driver rests")
	M.GameSetAlpha(MultiBar5, 0.3)
	near(A("MultiBar5"), 0.3, 1e-9, "left to the game")
	ns.SetFlag("enabled", true)
	ok(ns.Fader.IsRunning(), "driver runs")
	Wait(0.6)
	AllBars(Faded, "hidden again")
end)

-- Only a few things bring the captured parts back, so the player always knows
-- why they show: combat (a setting), Edit Mode, the pointer, the chat and the
-- test. A target, casting, whispers, quests, a spell on the cursor, a vehicle,
-- the group fighting or an instance change nothing.
Scenario("out of combat, only the switch changes what shows", function()
	local ns = Boot()
	ns.SetFlag("hover", false) -- (the pointer brings a part back: its own scenarios)
	Wait(0.6)
	AllBars(Faded, "hidden")
	local steps = {
		{ "an enemy target", function() M.SetTarget({ hostile = true }) end },
		{ "a friendly target", function() M.SetTarget({ hostile = false }) end },
		{ "casting", function() M.StartCast("Hearthstone") end },
		{ "channelling", function() M.StopCast(); M.StartCast("Drink", true) end },
		{ "pointing at the main bar", function() M.Hover(MainActionBar.button) end },
		{ "holding shift, ctrl, alt", function() M.HoldKey("shift", true); M.HoldKey("ctrl", true); M.HoldKey("alt", true) end },
		{ "a whisper", function() M.Chat("CHAT_MSG_WHISPER") end },
		{ "typing", function() M.Type("hello") end },
		{ "quest progress", function() M.Fire("QUEST_WATCH_UPDATE", 1) end },
		{ "a spell on the cursor", function() M.PickUp("spell") end },
		{ "a vehicle", function() M.vehicle = true; M.Fire("UNIT_ENTERED_VEHICLE", "player") end },
		{ "the group fighting", function() M.group = { { combat = true } }; M.Fire("GROUP_ROSTER_UPDATE") end },
		{ "a dungeon", function() M.instance = "party"; M.Fire("ZONE_CHANGED_NEW_AREA") end },
	}
	for _, step in ipairs(steps) do
		step[2]()
		Wait(0.5)
		AllBars(Faded, "still hidden after " .. step[1])
	end
	SlashCmdList.CLEARVIEW("off")
	Wait(0.1)
	AllBars(Full, "the switch shows them")
end)

-- ---------------------------------------------------------------------------
-- The test
-- ---------------------------------------------------------------------------

Scenario("test: with hiding off, hidden for 5 s, then given back", function()
	local ns = Boot({ db = { settings = { enabled = false } } })
	AllBars(Full, "shown")
	eq(ns.Test(), "started", "started")
	ok(ns.Fader.IsRunning(), "driver runs for it")
	Wait(0.6)
	AllBars(Faded, "hidden")
	eq(ns.Fader.Why(), "test: hidden for 5 s more", "why counts down")
	Wait(2)
	eq(ns.Fader.Why(), "test: hidden for 3 s more", "why counts down")
	Wait(2.3)
	AllBars(Faded, "still hidden at 4.9 s")
	Wait(0.3)
	AllBars(Full, "given back after 5 s")
	eq(ns.Fader.Current("main"), nil, "left to the game")
	Wait(0.3)
	ok(not ns.Fader.IsRunning(), "driver rests again")
	eq(ns.Fader.Why(), "hiding is off", "why")
end)

Scenario("test: in combat too; again stops it", function()
	local ns = Boot()
	M.EnterCombat()
	Wait(0.2)
	AllBars(Full, "in combat")
	eq(ns.Test(), "started", "started")
	Wait(0.6)
	AllBars(Faded, "hidden in combat for the test")
	eq(ns.Test(), "stopped", "stopped")
	Wait(0.2)
	AllBars(Full, "back")
	M.LeaveCombat()
	Wait(0.6)
	AllBars(Faded, "hidden after combat as usual")
end)

Scenario("test: refused with nothing captured, or with Edit Mode open", function()
	local ns = Boot()
	M.EnterEditMode()
	eq(ns.Test(), "editmode", "Edit Mode")
	M.ExitEditMode()
	ns.SetGroupCaptured("all", false)
	eq(ns.Test(), "none", "nothing captured")
	eq(ns.Fader.Why(), "nothing is captured", "why")
	ok(ns.Moments.TestLeft() == nil, "no test runs")
	SlashCmdList.CLEARVIEW("test")
	ok(string.find(LastChat(), "nothing is captured", 1, true) ~= nil, "slash says why")
end)

Scenario("test: Edit Mode during a test shows everything", function()
	local ns = Boot({ db = { settings = { enabled = false } } })
	ns.Test()
	Wait(0.6)
	M.EnterEditMode()
	Wait(0.2)
	AllBars(Full, "Edit Mode wins")
	M.ExitEditMode()
	Wait(0.6)
	AllBars(Faded, "the test goes on")
	Wait(5)
	AllBars(Full, "and ends")
end)

-- ---------------------------------------------------------------------------
-- Capturing
-- ---------------------------------------------------------------------------

Scenario("capture: a part, a group, all; a group says all, none or some", function()
	local ns = Boot()
	eq(ns.GroupCaptured("bars"), true, "bars: all")
	eq(ns.GroupCaptured("units"), false, "units: none")
	eq(ns.GroupCaptured("all"), nil, "all: some")
	ok(ns.SetCaptured("player", true), "player")
	eq(ns.GroupCaptured("units"), nil, "units: some")
	Wait(0.6)
	ok(Faded("PlayerFrame"), "player hidden")
	ok(not ns.SetCaptured("nope", true), "unknown part refused")
	ok(not ns.SetGroupCaptured("nope", true), "unknown group refused")
	ns.SetGroupCaptured("units", true)
	Wait(0.6)
	ok(Faded("TargetFrame") and Faded("CompactRaidFrameManager"), "the whole group, every frame")
	ns.SetGroupCaptured("all", true)
	eq(ns.CountCaptured(), 32, "all 32")
	Wait(0.6)
	ok(Faded("ChatFrame2Tab") and Faded("MinimapCluster") and Faded("SecondaryStatusTrackingBarContainer"), "everything")
	ns.SetCaptured("main", false)
	ok(Full("MainActionBar"), "let go: back at once")
	eq(ns.Elements.Tracked(MainActionBar).factor, nil, "left to the game")
	eq(ns.GroupCaptured("bars"), nil, "bars: some")
	ns.SetGroupCaptured("all", false)
	eq(ns.CountCaptured(), 0, "none")
	AllBars(Full, "all back")
end)

Scenario("reset", function()
	local ns = Boot()
	ns.SetGroupCaptured("all", true)
	ns.SetFlag("enabled", false)
	ns.SetFlag("combat", false)
	ns.SetMinimapShown(false)
	ClearViewDB.minimap.angle = 10
	SlashCmdList.CLEARVIEW("reset")
	eq(ns.settings.enabled, true, "hiding on")
	eq(ns.settings.combat, true, "combat")
	eq(ns.CountCaptured(), 12, "the bars")
	eq(Captured("chatwindows"), false, "chat not")
	eq(ClearViewDB.minimap.angle, 285, "button back in its place")
	ok(ClearViewMinimapButton:IsShown(), "and shown")
	ok(string.find(LastChat(), "back to how it came", 1, true) ~= nil, "said")
end)

-- ---------------------------------------------------------------------------
-- The game's own opacity, frames that come and go
-- ---------------------------------------------------------------------------

Scenario("the game's own opacity is kept, and hidden on top of", function()
	local ns = Boot()
	ns.SetCaptured("chatwindows", true)
	Wait(1)
	eq(A("ChatFrame1Tab"), 0, "tab hidden")
	M.GameSetAlpha(ChatFrame1Tab, 0.4) -- the game fades its tab
	eq(A("ChatFrame1Tab"), 0, "stays hidden")
	near(ns.Elements.Tracked(ChatFrame1Tab).base, 0.4, 1e-9, "remembered as the tab's own")
	M.EnterCombat()
	Wait(0.2)
	near(A("ChatFrame1Tab"), 0.4, 1e-9, "shown: the game's own opacity")
	M.GameSetAlpha(ChatFrame1Tab, 1)
	near(A("ChatFrame1Tab"), 1, 1e-9, "shown: the game's change goes through")
	M.LeaveCombat()
	Wait(1)
	M.GameSetAlpha(ChatFrame1Tab, M.Secret(0.7))
	ok(M.IsSecret(A("ChatFrame1Tab")), "a hidden opacity from the game is left alone")
	near(ns.Elements.Tracked(ChatFrame1Tab).base, 1, 1e-9, "and not remembered")
	ns.SetCaptured("chatwindows", false)
	near(A("ChatFrame1Tab"), 1, 1e-9, "given back at the game's last plain opacity")
	M.GameSetAlpha(ChatFrame1Tab, 0.3)
	near(A("ChatFrame1Tab"), 0.3, 1e-9, "left to the game afterwards")
end)

Scenario("a frame's own opacity at the start is kept", function()
	local ns = Boot({ afterScreen = function() MultiBar7.alpha = 0.6 end })
	eq(A("MultiBar7"), 0, "hidden")
	M.EnterCombat()
	Wait(0.2)
	near(A("MultiBar7"), 0.6, 1e-9, "back at its own 60%")
	ns.SetCaptured("bar8", false)
	near(A("MultiBar7"), 0.6, 1e-9, "given back at 60%")
	M.LeaveCombat()
end)

Scenario("a chat window made later is hidden too; one gone is given back", function()
	local ns = Boot()
	ns.SetFlag("chatGame", false) -- (the welcome line at 5 s would bring the chat back for a while)
	ns.SetCaptured("chatwindows", true)
	Wait(1)
	M.AddChatWindow("ChatFrame11")
	Wait(2.2)
	ok(Faded("ChatFrame11") and Faded("ChatFrame11Tab"), "found within two seconds")
	M.AddChatWindow("ChatFrame12")
	M.Fire("UPDATE_FLOATING_CHAT_WINDOWS")
	Wait(0.6)
	ok(Faded("ChatFrame12"), "found on the game's event")
	M.RemoveChatWindow("ChatFrame11")
	Wait(2.2)
	eq(A("ChatFrame11"), 1, "closed window given back")
	ok(Faded("ChatFrame12"), "the other stays")
end)

Scenario("a client without some frames", function()
	local ns = Boot({ missing = { "SwingTimerMainHandFrame", "SwingTimerOffHandFrame", "SwingTimerRangedFrame", "MultiCastActionBarFrame", "QuickJoinToastButton" } })
	ok(not ns.Elements.Found(ns.Elements.Get("swing")), "swing timers not found")
	ok(not ns.Elements.Found(ns.Elements.Get("totembar")), "totem bar not found")
	ok(ns.Elements.Found(ns.Elements.Get("chatbuttons")), "chat buttons found (four of five)")
	ns.SetGroupCaptured("all", true)
	Wait(1)
	ok(Faded("ChatFrameMenuButton"), "the rest hides")
	SlashCmdList.CLEARVIEW("list")
	ok(ChatCount("(not on screen)") >= 1, "list says so")
	SlashCmdList.CLEARVIEW("add swing")
	ok(string.find(LastChat(), "has not put it on screen", 1, true) ~= nil, "the command says so")
	local controls = Window(ns)
	local rows = ns.Options.Rows()
	local r, g, b = rows.swing.text:GetTextColor()
	ok(r == 0.5 and g == 0.5 and b == 0.5, "grey in the window")
	r, g, b = rows.main.text:GetTextColor()
	ok(r == 1 and g == 1 and b == 1, "found ones white")
	M.Hover(rows.swing)
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "not put it on screen", 1, true) ~= nil, "the tooltip says so")
	ok(controls["part:swing"] ~= nil, "still settable")
	M.Unhover()
end)

Scenario("a forbidden frame is never touched", function()
	local ns = Boot({ afterScreen = function() StanceBar.forbidden = true; PetActionBar.secretForbidden = true end })
	eq(A("StanceBar"), 1, "forbidden left alone")
	eq(ns.Elements.Tracked(StanceBar), nil, "not hooked")
	ok(Faded("PetActionBar"), "hidden answer: tried, and it hides")
	ok(Faded("MainActionBar"), "the rest hides")
end)

Scenario("a frame that refuses its opacity: logged once", function()
	Boot({ afterScreen = function()
		rawset(MultiBar6, "SetAlpha", function() error("refused") end)
	end })
	allowErrors = true
	Wait(1)
	local n = 0
	for _, e in ipairs(ClearViewDB.errors) do
		if string.find(e.message, "refused", 1, true) then n = n + 1 end
	end
	eq(n, 1, "logged once")
	eq(#M.errors, 1, "handed to the game once")
	ok(Faded("MainActionBar"), "the rest still hides")
end)

-- ---------------------------------------------------------------------------
-- Saved data
-- ---------------------------------------------------------------------------

Scenario("saved data: anything it does not know is dropped, the rest starts", function()
	local ns = Boot({ db = {
		schema = 7, welcomed = true,
		settings = { enabled = true, hiddenAlpha = 0.2, target = "any" },
		modes = { main = "auto" }, renamedSeen = true, junk = "x",
		captured = { chatwindows = true, gone = true },
		minimap = { angle = 105 },
	} })
	eq(ClearViewDB.modes, nil, "an unknown table dropped")
	eq(ClearViewDB.renamedSeen, nil, "an unknown flag dropped")
	eq(ClearViewDB.junk, nil, "an unknown value dropped")
	eq(ns.settings.hiddenAlpha, nil, "an unknown setting dropped")
	eq(ns.settings.target, nil, "another unknown setting dropped")
	eq(Captured("gone"), nil, "an unknown part dropped")
	eq(ns.settings.enabled, true, "the switch kept")
	eq(ns.settings.combat, true, "a missing setting: the default")
	eq(Captured("chatwindows"), true, "what was captured kept")
	eq(Captured("main"), true, "a missing part: the default")
	eq(ClearViewDB.minimap.angle, 105, "the button's place kept")
	eq(ClearViewDB.schema, 1, "schema")
	ok(Faded("ChatFrame1") and Faded("MainActionBar"), "applied")
	Wait(6)
	eq(#M.chat, 0, "nothing said: " .. table.concat(M.chat, " / ")) -- (the first boot of this scenario)
end)

Scenario("minimap button: a place it was dragged to is kept; none saved is 285", function()
	Boot({ db = { welcomed = true, minimap = { angle = 107.25 } } })
	eq(ClearViewDB.minimap.angle, 107.25, "kept")
	Boot({ db = { welcomed = true } })
	eq(ClearViewDB.minimap.angle, 285, "the default")
	Boot({ db = { welcomed = true, minimap = { angle = 0 / 0 } } })
	eq(ClearViewDB.minimap.angle, 285, "NaN: the default")
end)

Scenario("saved data: broken values are repaired, the rest starts", function()
	local ns = Boot({ db = {
		settings = { enabled = "yes", combat = 0, extra = true },
		captured = { main = "yes", bar2 = false, chatwindows = true, gone = true },
		minimap = { angle = 0 / 0, hide = "yes" },
		errors = "none",
	} })
	local s = ns.settings
	eq(s.enabled, true, "enabled reset")
	eq(s.combat, true, "combat reset")
	eq(s.extra, nil, "unknown setting dropped")
	eq(Captured("main"), true, "wrong type: default")
	eq(Captured("bar2"), false, "kept")
	eq(Captured("chatwindows"), true, "kept")
	eq(Captured("gone"), nil, "unknown part dropped")
	eq(ClearViewDB.minimap.angle, 285, "NaN angle")
	eq(ClearViewDB.minimap.hide, false, "hide made a boolean")
	eq(type(ClearViewDB.errors), "table", "errors list")
	ok(Faded("MainActionBar") and Full("MultiBarBottomLeft") and Faded("ChatFrame1"), "and it runs")
	Boot({ db = { settings = "x", captured = 5, minimap = { angle = -math.huge } } })
	eq(ClearViewDB.minimap.angle, 285, "infinite angle")
	eq(type(ClearViewDB.settings), "table", "settings table")
	eq(Captured("main"), true, "defaults")
end)

Scenario("saved data: kept across a reload", function()
	local ns = Boot()
	ns.SetCaptured("minimap", true)
	ns.SetCaptured("bar2", false)
	ns.SetFlag("combat", false)
	ns.SetFlag("enabled", false)
	ns = Boot({ db = ClearViewDB })
	eq(Captured("minimap"), true, "minimap")
	eq(Captured("bar2"), false, "bar 2")
	eq(ns.settings.combat, false, "combat")
	eq(ns.settings.enabled, false, "off")
	ok(Full("MinimapCluster"), "off, so shown")
end)

-- ---------------------------------------------------------------------------
-- The slash command
-- ---------------------------------------------------------------------------

Scenario("slash: help, status, list", function()
	local ns = Boot()
	SlashCmdList.CLEARVIEW("help")
	ok(ChatCount("version " .. TOC_VERSION) == 1, "help: version")
	for _, word in ipairs({ "/cv on", "/cv test", "/cv add <part>", "remove <part>", "/cv combat on", "/cv minimap on", "/cv status", "/cv reset", "/cv debug", "/cv list" }) do
		ok(ChatCount(word) >= 1, "help names " .. word)
	end
	SlashCmdList.CLEARVIEW("status")
	ok(ChatCount("Hiding: |cff40ff40on|r. Now: hidden.") == 1, "status: on, hidden")
	ok(ChatCount("12 parts of 32 captured") == 1, "status: count")
	ok(ChatCount("Shown in combat: |cff40ff40on|r") == 1, "status: combat")
	SlashCmdList.CLEARVIEW("list")
	ok(ChatCount("|cff40ff40main|r") == 1, "list: main captured in green")
	ok(ChatCount("(Unit Frames): player, pet") == 1, "list: units plain")
	for _, category in ipairs(ns.Elements.Categories()) do
		ok(ChatCount(category.label) >= 1, "list names " .. category.label)
	end
end)

Scenario("slash: on, off, toggle, test", function()
	local ns = Boot()
	SlashCmdList.CLEARVIEW("off")
	eq(ns.settings.enabled, false, "off")
	ok(string.find(LastChat(), "hiding is off: everything shows as usual.", 1, true) ~= nil, "said")
	AllBars(Full, "shown")
	SlashCmdList.CLEARVIEW("on")
	eq(ns.settings.enabled, true, "on")
	ok(string.find(LastChat(), "hiding is on: 12 captured parts are hidden (shown in combat).", 1, true) ~= nil, "said: " .. LastChat())
	SlashCmdList.CLEARVIEW("TOGGLE")
	eq(ns.settings.enabled, false, "toggled off")
	SlashCmdList.CLEARVIEW("toggle")
	eq(ns.settings.enabled, true, "toggled on")
	ns.SetFlag("combat", false)
	ns.SetGroupCaptured("all", false)
	ns.SetCaptured("main", true)
	SlashCmdList.CLEARVIEW("on")
	ok(string.find(LastChat(), "hiding is on: 1 captured part is hidden.", 1, true) ~= nil, "one part, no combat: " .. LastChat())
	ns.SetCaptured("main", false)
	SlashCmdList.CLEARVIEW("on")
	ok(string.find(LastChat(), "nothing is captured", 1, true) ~= nil, "nothing captured")
	ns.SetCaptured("main", true)
	SlashCmdList.CLEARVIEW("off")
	SlashCmdList.CLEARVIEW("test")
	ok(string.find(LastChat(), "hidden for 5 seconds", 1, true) ~= nil, "test started")
	Wait(0.6)
	ok(Faded("MainActionBar"), "hidden")
	SlashCmdList.CLEARVIEW("test")
	ok(string.find(LastChat(), "test stopped", 1, true) ~= nil, "test stopped")
	Wait(0.1)
	ok(Full("MainActionBar"), "back")
end)

Scenario("slash: add, remove for a part, a group, all; refusals", function()
	local ns = Boot()
	SlashCmdList.CLEARVIEW("add chat")
	eq(Captured("chatwindows"), true, "chat group")
	eq(Captured("chatbuttons"), true, "chat group")
	eq(Captured("player"), false, "only that group")
	ok(string.find(LastChat(), "Chat: captured.", 1, true) ~= nil, "said")
	SlashCmdList.CLEARVIEW("remove Main Bar")
	eq(Captured("main"), false, "by its name")
	ok(string.find(LastChat(), "Main Bar: not captured.", 1, true) ~= nil, "said")
	SlashCmdList.CLEARVIEW("capture minimap")
	eq(Captured("minimap"), true, "capture is add")
	SlashCmdList.CLEARVIEW("release eye")
	eq(Captured("eye"), false, "release is remove")
	SlashCmdList.CLEARVIEW("add swing")
	eq(Captured("swing"), true, "a word in its name")
	SlashCmdList.CLEARVIEW("add all")
	eq(ns.CountCaptured(), 32, "all")
	SlashCmdList.CLEARVIEW("remove everything")
	eq(ns.CountCaptured(), 0, "none")
	SlashCmdList.CLEARVIEW("add")
	ok(string.find(LastChat(), "say which part", 1, true) ~= nil, "nothing named")
	SlashCmdList.CLEARVIEW("add bar")
	ok(string.find(LastChat(), "fits several", 1, true) ~= nil, "several")
	ok(string.find(LastChat(), "main", 1, true) ~= nil, "names them")
	SlashCmdList.CLEARVIEW("add %a")
	ok(string.find(LastChat(), "no part or group called \"%a\"", 1, true) ~= nil, "plain matching: " .. LastChat())
	SlashCmdList.CLEARVIEW("add |cffx")
	ok(string.find(LastChat(), "\"||cffx\"", 1, true) ~= nil, "escaped")
	eq(ns.CountCaptured(), 0, "nothing changed by refusals")
end)

Scenario("slash: combat, minimap, reset, unknown commands", function()
	local ns = Boot()
	SlashCmdList.CLEARVIEW("combat")
	ok(string.find(LastChat(), "show in combat: |cff40ff40on|r. Use", 1, true) ~= nil, "combat: says and how")
	SlashCmdList.CLEARVIEW("combat off")
	eq(ns.settings.combat, false, "combat off")
	ok(string.find(LastChat(), "stay hidden in combat too", 1, true) ~= nil, "said")
	SlashCmdList.CLEARVIEW("combat maybe")
	ok(string.find(LastChat(), "/cv combat on", 1, true) ~= nil, "refused, says what to type")
	eq(ns.settings.combat, false, "unchanged")
	SlashCmdList.CLEARVIEW("combat on")
	eq(ns.settings.combat, true, "combat on")
	SlashCmdList.CLEARVIEW("minimap off")
	ok(not ClearViewMinimapButton:IsShown(), "button hidden")
	eq(ClearViewDB.minimap.hide, true, "saved")
	ok(string.find(LastChat(), "still opens the settings", 1, true) ~= nil, "says /cv still works")
	SlashCmdList.CLEARVIEW("minimap")
	ok(string.find(LastChat(), "/cv minimap on", 1, true) ~= nil, "says how")
	SlashCmdList.CLEARVIEW("minimap on")
	ok(ClearViewMinimapButton:IsShown(), "shown")
	SlashCmdList.CLEARVIEW("show bars")
	ok(ChatCount("unknown command \"show\".") == 1, "a word it does not know: unknown")
	eq(ns.CountCaptured(), 12, "and nothing changes")
	SlashCmdList.CLEARVIEW("blah|x")
	ok(ChatCount("unknown command \"blah||x\"") == 1, "unknown, escaped")
	ok(string.find(LastChat(), "/cv debug", 1, true) ~= nil, "then help")
	SlashCmdList.CLEARVIEW("")
	ok(ns.Options.IsShown(), "bare /cv opens the window")
end)

Scenario("slash: before login does nothing", function()
	ClearViewDB = nil
	M.BuildScreen()
	M.LoadAddon(ADDON_NAME, ADDON_FILES)
	SlashCmdList.CLEARVIEW("off")
	eq(#M.chat, 0, "nothing said")
	eq(#M.errors, 0, "no error")
end)

-- ---------------------------------------------------------------------------
-- The minimap button
-- ---------------------------------------------------------------------------

Scenario("minimap button: click opens, right-click turns hiding on and off, tooltip", function()
	local ns = Boot()
	local button = ClearViewMinimapButton
	ok(button ~= nil and button:GetParent() == Minimap, "on the minimap")
	eq(button.displayName, "ClearView", "named for collectors")
	eq(ClearViewDB.minimap.angle, 285, "at 285 degrees")
	button:Click("LeftButton")
	ok(ns.Options.IsShown(), "click opens settings")
	button:Click("LeftButton")
	ok(not ns.Options.IsShown(), "click again closes")
	button.scripts.OnEnter(button)
	local text = Tooltip()
	ok(string.find(text, "Hiding: ON", 1, true) ~= nil, "tooltip on")
	ok(string.find(text, "12 parts captured.", 1, true) ~= nil, "count")
	ok(string.find(text, "Now: hidden", 1, true) ~= nil, "now")
	ok(string.find(text, "Right-click|r to turn hiding off", 1, true) ~= nil, "right-click hint")
	button:Click("RightButton")
	eq(ns.settings.enabled, false, "right-click turns hiding off")
	AllBars(Full, "all back at once")
	ok(string.find(LastChat(), "hiding is off", 1, true) ~= nil, "said")
	button.scripts.OnEnter(button)
	text = Tooltip()
	ok(string.find(text, "Hiding: OFF", 1, true) ~= nil, "tooltip off")
	ok(string.find(text, "Now: hiding is off", 1, true) ~= nil, "now")
	ok(string.find(text, "Right-click|r to turn hiding on", 1, true) ~= nil, "hint")
	button:Click("RightButton")
	eq(ns.settings.enabled, true, "on again")
	Wait(0.6)
	AllBars(Faded, "hidden")
	ns.SetGroupCaptured("all", false)
	ns.SetCaptured("main", true)
	button.scripts.OnEnter(button)
	ok(string.find(Tooltip(), "1 part captured.", 1, true) ~= nil, "one part")
	button.scripts.OnLeave(button)
end)

Scenario("minimap button hidden at login stays hidden", function()
	Boot({ db = { minimap = { hide = true } } })
	ok(not ClearViewMinimapButton:IsShown(), "hidden")
end)

-- ---------------------------------------------------------------------------
-- The settings window
-- ---------------------------------------------------------------------------

Scenario("window: the game's newer look, every part listed", function()
	local ns = Boot()
	local controls, buttons = Window(ns)
	local panel = ClearViewOptions
	ok(ns.Options.modern.frame and ns.Options.modern.checkbox, "newer templates used")
	eq(panel.TitleContainer.TitleText.text, "ClearView", "title")
	eq(panel.PortraitContainer.portrait.texture, "Interface\\AddOns\\ClearView\\Media\\ClearView", "portrait: ClearView's own icon")
	eq(ns.Options.Texts().version.text, "v" .. TOC_VERSION, "version")
	eq(ns.Options.Texts().count.text, "12 of 32 captured", "count")
	local parts, groups = ns.Options.Rows()
	local n = 0
	for _, element in ipairs(ns.Elements.List()) do
		n = n + 1
		local row = parts[element.key]
		ok(row ~= nil and row.text.text == element.label, "listed: " .. element.label)
		ok(row and row:IsVisible() and controls["part:" .. element.key]:IsVisible(), "shown with its box: " .. element.key)
		eq(controls["part:" .. element.key].mark:IsShown(), Captured(element.key), "box shows captured: " .. element.key)
	end
	eq(n, 32, "32 parts")
	for _, category in ipairs(ns.Elements.Categories()) do
		ok(groups[category.key] and groups[category.key].text.text == category.label, "group listed: " .. category.label)
	end
	eq(groups.bars.count.text, "12/12", "bars count")
	eq(groups.units.count.text, "0/6", "units count")
	ok(controls.combat:IsVisible() and controls.minimap:IsVisible(), "settings listed")
	ok(controls.enabled.normalAtlas == "checkbox-minimal", "minimal checkbox")
	eq(buttons.test:GetText(), "Test (5 s)", "test button")
	panel.CloseButton:Click()
	ok(not panel:IsShown(), "own close button")
	local found = false
	for _, name in ipairs(UISpecialFrames) do
		if name == "ClearViewOptions" then found = true end
	end
	ok(found, "Escape closes it")
	ok(panel.movable, "movable")
end)

Scenario("window: every box both ways, and following other changes", function()
	local ns = Boot()
	local controls = Window(ns)
	-- a part
	controls["part:player"]:Click()
	eq(Captured("player"), true, "player captured")
	ok(controls["part:player"].mark:IsShown(), "ticked")
	controls["part:player"]:Click()
	eq(Captured("player"), false, "player let go")
	ok(not controls["part:player"].mark:IsShown(), "unticked")
	-- a group: all, none, some
	local bars = controls["group:bars"]
	ok(bars.mark:IsShown() and bars.mark:GetAlpha() == 1, "bars: full tick")
	bars:Click()
	eq(ns.GroupCaptured("bars"), false, "bars let go")
	ok(not bars.mark:IsShown(), "no tick")
	ok(not controls["part:main"].mark:IsShown(), "its parts follow")
	controls["part:bar2"]:Click()
	ok(bars.mark:IsShown() and bars.mark:GetAlpha() < 1, "some: a dim tick")
	local _, groups = ns.Options.Rows()
	eq(groups.bars.count.text, "1/12", "count follows")
	bars:Click()
	eq(ns.GroupCaptured("bars"), true, "some: a click captures all")
	-- all
	local all = controls["group:all"]
	ok(all.mark:IsShown() and all.mark:GetAlpha() < 1, "all: some")
	all:Click()
	eq(ns.CountCaptured(), 32, "all captured")
	eq(ns.Options.Texts().count.text, "32 of 32 captured", "count")
	all:Click()
	eq(ns.CountCaptured(), 0, "none")
	-- the switch and the settings
	controls.enabled:Click()
	eq(ns.settings.enabled, false, "master off")
	controls.enabled:Click()
	eq(ns.settings.enabled, true, "master on")
	controls.combat:Click()
	eq(ns.settings.combat, false, "combat off")
	controls.combat:Click()
	eq(ns.settings.combat, true, "combat on")
	controls.minimap:Click()
	ok(not ClearViewMinimapButton:IsShown(), "minimap button hidden")
	controls.minimap:Click()
	ok(ClearViewMinimapButton:IsShown(), "shown")
	-- following the slash command and the minimap button
	SlashCmdList.CLEARVIEW("add units")
	ok(controls["part:target"].mark:IsShown() and controls["group:units"].mark:IsShown(), "follows /cv add")
	SlashCmdList.CLEARVIEW("combat off")
	ok(not controls.combat.mark:IsShown(), "follows /cv combat")
	ClearViewMinimapButton:Click("RightButton")
	ok(not controls.enabled.mark:IsShown(), "follows the right-click")
	eq(ns.Options.Texts().master.text, "Hiding: OFF", "and says so")
end)

Scenario("window: a click on a part's name ticks its box", function()
	local ns = Boot()
	Window(ns)
	local parts, groups = ns.Options.Rows()
	parts.focus.scripts.OnMouseUp(parts.focus, "LeftButton")
	eq(Captured("focus"), true, "name click captures")
	parts.focus.scripts.OnMouseUp(parts.focus, "RightButton")
	eq(Captured("focus"), true, "right-click does nothing")
	groups.map.scripts.OnMouseUp(groups.map, "LeftButton")
	eq(ns.GroupCaptured("map"), true, "a group's name too")
end)

Scenario("window: status line and test button", function()
	local ns = Boot()
	local _, buttons = Window(ns)
	local status = ns.Options.Texts().status
	eq(status.text, "Now: hidden", "status")
	M.EnterCombat()
	Wait(0.25)
	eq(status.text, "Now: in combat: shown", "follows within 0.2 s")
	M.LeaveCombat()
	local test = buttons.test
	ok(test:IsEnabled(), "test enabled")
	test:Click()
	ok(ns.Moments.TestLeft() ~= nil, "test runs")
	eq(test:GetText(), "Stop test (5)", "button says stop")
	Wait(2.3)
	eq(test:GetText(), "Stop test (3)", "counts down")
	eq(status.text, "Now: test: hidden for 3 s more", "status too")
	test:Click()
	ok(ns.Moments.TestLeft() == nil, "stopped")
	eq(test:GetText(), "Test (5 s)", "back")
	test:Click()
	Wait(5.3)
	eq(test:GetText(), "Test (5 s)", "back after the test ends")
	ns.SetGroupCaptured("all", false)
	ok(not test:IsEnabled(), "nothing captured: greyed")
	test.scripts.OnEnter(test)
	ok(string.find(Tooltip(), "Nothing is captured yet", 1, true) ~= nil, "tooltip says why")
	test.scripts.OnLeave(test)
	ns.SetCaptured("main", true)
	M.EnterEditMode()
	Wait(0.25)
	ok(not test:IsEnabled(), "Edit Mode: greyed")
	test.scripts.OnEnter(test)
	ok(string.find(Tooltip(), "Edit Mode is open", 1, true) ~= nil, "tooltip says why")
	M.ExitEditMode()
	Wait(0.25)
	ok(test:IsEnabled(), "enabled again")
end)

Scenario("window: hover lights a row and explains it", function()
	local ns = Boot()
	Window(ns)
	local parts, groups = ns.Options.Rows()
	M.Hover(parts.cooldowns)
	ns.Options.UpdateHover()
	ok(parts.cooldowns.hover:IsShown(), "row lit")
	ok(GameTooltip:IsShown() and GameTooltip.lines[1] == "Cooldown Manager", "tooltip title")
	ok(string.find(GameTooltip.lines[2] or "", "cooldown manager", 1, true) ~= nil, "tooltip text")
	M.Hover(groups.bars)
	ns.Options.UpdateHover()
	ok(not parts.cooldowns.hover:IsShown(), "the other one dims")
	ok(string.find(Tooltip(), "captures every part of the group", 1, true) ~= nil, "group title explains its box")
	ClearViewOptions:Hide()
	ok(not groups.bars.hover:IsShown(), "gone on close")
	M.Unhover()
end)

Scenario("window: older client", function()
	local ns = Boot({ before = M.UseLegacyClient })
	local controls, buttons = Window(ns)
	ok(not ns.Options.modern.frame and not ns.Options.modern.checkbox, "fallbacks")
	ok(ClearViewOptions:IsShown(), "opens")
	ok(controls["part:main"]:GetChecked(), "old tick box ticked")
	controls["part:main"]:Click()
	eq(Captured("main"), false, "old tick box works")
	ok(not controls["part:main"]:GetChecked(), "and shows it")
	ok(not controls["group:bars"]:GetChecked(), "some: not ticked")
	local _, groups = ns.Options.Rows()
	eq(groups.bars.count.text, "11/12", "the count tells")
	controls["group:bars"]:Click()
	eq(ns.GroupCaptured("bars"), true, "group box")
	controls.enabled:Click()
	eq(ns.settings.enabled, false, "master")
	buttons.test:Click()
	ok(ns.Moments.TestLeft() ~= nil, "test")
end)

-- About how wide a line of text is in the game's fonts (a little more than the
-- real width, so a name that is close to its room fails here first).
local CHAR_WIDTH = { GameFontHighlightLarge = 8, GameFontNormal = 6.6, GameFontHighlight = 6.6 }
local function TextWidth(fontString)
	return #(fontString:GetText() or "") * (CHAR_WIDTH[fontString.font] or 6.6)
end

-- Everything fits the window at its present size: each column's height, the
-- columns' width, and every row's name in its room (beside its count or its
-- choice).
local function LayoutFits(ns, label)
	Window(ns)
	local used, room, width, widthRoom = ns.Options.Layout()
	eq(#used, 3, "three columns")
	for i, h in ipairs(used) do
		ok(h + 6 <= room, string.format("%s column %d: %d of %d", label, i, h, room))
	end
	ok(width <= widthRoom, string.format("%s width %d of %d", label, width, widthRoom))
	local cut = {}
	for _, row in ipairs(ns.Options.AllRows()) do
		if TextWidth(row.text) > row.text:GetWidth() then
			cut[#cut + 1] = string.format("%s (%d of %d)", row.text:GetText(), TextWidth(row.text), row.text:GetWidth())
		end
	end
	ok(#cut == 0, label .. ": every name has room: " .. table.concat(cut, ", "))
	-- The columns keep a gap between them.
	local left, right = {}, {}
	for _, row in ipairs(ns.Options.AllRows()) do
		local _, _, _, x = row:GetPoint(1)
		local c = row.column
		left[c] = math.min(left[c] or x, x)
		right[c] = math.max(right[c] or 0, x + row:GetWidth())
	end
	for c = 2, 3 do
		ok(left[c] - right[c - 1] >= 6, string.format("%s: a gap between columns %d and %d (%d)", label, c - 1, c, left[c] - right[c - 1]))
	end
end

local function Grip(ns)
	local _, buttons = Window(ns)
	return buttons.resize
end

local function Size()
	return ClearViewOptions:GetWidth(), ClearViewOptions:GetHeight()
end

-- Opens the window and drags its grip until it is w x h.
local function DragTo(ns, w, h)
	local grip = Grip(ns)
	M.DragResize(ClearViewOptions, grip, w, h)
end

Scenario("window: everything fits (newer look), at every size", function()
	local ns = Boot()
	LayoutFits(ns, "default")
	DragTo(ns, 100, 100)
	LayoutFits(ns, "smallest")
	DragTo(ns, 1200, 900)
	LayoutFits(ns, "bigger")
	DragTo(ns, 5000, 5000)
	LayoutFits(ns, "biggest")
end)

Scenario("window: everything fits (older look), at every size", function()
	local ns = Boot({ before = M.UseLegacyClient })
	LayoutFits(ns, "old default")
	DragTo(ns, 100, 100)
	LayoutFits(ns, "old smallest")
	DragTo(ns, 1600, 1100)
	LayoutFits(ns, "old biggest")
end)

-- "After a fight", under Show in combat, needs about 86 px; it once had 72 and
-- was cut short.
Scenario("window: \"After a fight\" has room for its name", function()
	local ns = Boot()
	Window(ns)
	local _, _, _, combatRows = ns.Options.Rows()
	local text = combatRows[1].text
	eq(text:GetText(), "After a fight", "the row")
	ok(text:GetWidth() >= TextWidth(text), string.format("room: %d for %d", text:GetWidth(), TextWidth(text)))
end)

-- A name never runs under what sits on its right: a choice of seconds, or a
-- group's count.
local function NamesClear(ns, label)
	local controls = Window(ns)
	local _, groupRows, chatRows, combatRows, hoverRows = ns.Options.Rows()
	local choiceRows = { combatStay = combatRows[1], hoverStay = hoverRows[1], chatStay = chatRows[#chatRows] }
	for key, row in pairs(choiceRows) do
		local textEnd = 14 + 22 + 4 + row.text:GetWidth()
		local room = row:GetWidth() - 4 - controls[key]:GetWidth()
		ok(textEnd <= room, string.format("%s %s: the name ends at %d, the choice starts at %d", label, key, textEnd, room))
	end
	for key, row in pairs(groupRows) do
		local textEnd = 22 + 4 + row.text:GetWidth()
		local room = row:GetWidth() - 4 - #"12/12" * 6
		ok(textEnd <= room, string.format("%s group %s: the name ends at %d, the count starts at %d", label, key, textEnd, room))
	end
end

Scenario("window: names stop before the choices and the counts, at every size", function()
	local ns = Boot()
	NamesClear(ns, "default")
	DragTo(ns, 100, 100)
	NamesClear(ns, "smallest")
	DragTo(ns, 1600, 1100)
	NamesClear(ns, "biggest")
	ns = Boot({ before = M.UseLegacyClient })
	NamesClear(ns, "old")
	DragTo(ns, 100, 100)
	NamesClear(ns, "old smallest")
end)

Scenario("window: bigger by default; the corner grip resizes it, within limits", function()
	local ns = Boot()
	Window(ns)
	local w, h = Size()
	eq(w, 780, "780 wide")
	eq(h, 650, "650 tall (1.3.0: room for Show on hit or heal)")
	local grip = Grip(ns)
	ok(grip ~= nil, "a grip")
	eq(grip.normal, "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up", "the game's grip")
	eq(grip.pushed, "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down", "pushed")
	eq(grip.highlight, "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight", "lit")
	local point, relativeTo, relativePoint = grip:GetPoint(1)
	ok(point == "BOTTOMRIGHT" and relativeTo == ClearViewOptions and relativePoint == "BOTTOMRIGHT", "in the bottom right corner")
	ok(grip:GetFrameLevel() > ClearViewOptions:GetFrameLevel(), "above the window")
	ok(ClearViewOptions:IsResizable(), "resizable")
	local minW, minH, maxW, maxH = ClearViewOptions:GetResizeBounds()
	ok(minW == 710 and minH == 630 and maxW == 1600 and maxH == 1100, "limits: 710 x 630 to 1600 x 1100")
	grip.scripts.OnEnter(grip)
	ok(string.find(Tooltip(), "bigger or smaller", 1, true) ~= nil, "its tooltip says what it does")
	grip.scripts.OnLeave(grip)
	ok(not GameTooltip:IsShown(), "and goes")
	-- A right-click on the grip does nothing.
	grip.scripts.OnMouseDown(grip, "RightButton")
	eq(ClearViewOptions.sizing, nil, "right button: no sizing")
	local _, _, before = ns.Options.Layout()
	local _, _, _, _, columnBefore = ns.Options.Layout()
	M.DragResize(ClearViewOptions, grip, 1000, 700)
	w, h = Size()
	ok(w == 1000 and h == 700, "dragged to 1000 x 700")
	local _, _, after, widthRoom, columnAfter = ns.Options.Layout()
	ok(columnAfter > columnBefore, string.format("the columns widen with it: %d to %d", columnBefore, columnAfter))
	ok(after > before and after <= widthRoom, "and still fit")
	eq(ClearViewDB.window.width, 1000, "the width saved")
	eq(ClearViewDB.window.height, 700, "the height saved")
	-- The parts' names and the choices moved with the columns.
	local partRows = ns.Options.Rows()
	ok(partRows.main:GetWidth() == columnAfter, "a row is as wide as its column")
	local _, _, _, combatRows = ns.Options.Rows()
	ok(combatRows[1].text:GetWidth() > 100, "After a fight has more room")
	M.DragResize(ClearViewOptions, grip, 100, 100)
	w, h = Size()
	ok(w == 710 and h == 630, "never smaller than 710 x 630")
	M.DragResize(ClearViewOptions, grip, 4000, 4000)
	w, h = Size()
	ok(w == 1600 and h == 1100, "never bigger than 1600 x 1100")
	eq(ClearViewDB.window.width, 1600, "saved within the limits")
end)

Scenario("window: its size is kept across a reload; reset gives the default back", function()
	local ns = Boot()
	DragTo(ns, 900.4, 650.6)
	eq(ClearViewDB.window.width, 900, "whole pixels: width")
	eq(ClearViewDB.window.height, 651, "whole pixels: height")
	ns = Boot({ db = ClearViewDB })
	Window(ns)
	local w, h = Size()
	ok(w == 900 and h == 651, "the same size after a reload")
	LayoutFits(ns, "reloaded")
	Slash("reset")
	w, h = Size()
	ok(w == 780 and h == 650, "reset: 780 x 650")
	eq(next(ClearViewDB.window), nil, "nothing saved")
	LayoutFits(ns, "after reset")
	-- Reset before the window was ever opened: nothing to resize, no error.
	ns = Boot({ db = { welcomed = true, window = { width = 1000, height = 700 } } })
	Slash("reset")
	eq(next(ClearViewDB.window), nil, "nothing saved")
	Window(ns)
	w, h = Size()
	ok(w == 780 and h == 650, "opens at the default")
end)

Scenario("window: a size kept from a bigger screen is made to fit this one", function()
	local ns = Boot({ db = { welcomed = true, window = { width = 1600, height = 1100 } },
		before = function() M.screenW, M.screenH = 1280, 720 end })
	Window(ns)
	local w, h = Size()
	ok(w == 1260 and h == 680, string.format("1260 x 680 on a 1280 x 720 screen: %d x %d", w, h))
	LayoutFits(ns, "small screen")
	ns = Boot({ db = { welcomed = true, window = { width = 1600, height = 1100 } },
		before = function() M.screenW, M.screenH = 800, 500 end })
	Window(ns)
	w, h = Size()
	ok(w == 780 and h == 630, string.format("never below the smallest, even on a tiny screen: %d x %d", w, h))
end)

Scenario("window: a client without resize limits still opens and resizes", function()
	local ns = Boot({ before = function() M.noResizeBounds = true end })
	Window(ns)
	eq(#ClearViewDB.errors, 0, "no error")
	local w = Size()
	eq(w, 780, "opened at its size")
	ok(ClearViewOptions:IsResizable(), "still resizable")
	DragTo(ns, 900, 640)
	eq(ClearViewDB.window.width, 900, "and its size saved")
end)

Scenario("saved data: the window's size is repaired", function()
	local ns = Boot({ db = { welcomed = true, window = { width = "800", height = 0 / 0, x = 3 } } })
	eq(ClearViewDB.window.width, nil, "text: the default")
	eq(ClearViewDB.window.height, nil, "NaN: the default")
	eq(ClearViewDB.window.x, nil, "an unknown key dropped")
	ns = Boot({ db = { welcomed = true, window = { width = 100, height = 99999 } } })
	eq(ClearViewDB.window.width, 710, "too narrow: the smallest")
	eq(ClearViewDB.window.height, 1100, "too tall: the biggest")
	ns = Boot({ db = { welcomed = true, window = { width = 1 / 0, height = 800.4 } } })
	eq(ClearViewDB.window.width, nil, "infinite: the default")
	eq(ClearViewDB.window.height, 800, "whole pixels")
	ns = Boot({ db = { welcomed = true, window = "big" } })
	eq(type(ClearViewDB.window), "table", "not a table: an empty one")
	eq(ns.SetWindowSize(nil, 700), false, "a size with a piece missing is ignored")
	eq(ns.SetWindowSize(0 / 0, 700), false, "NaN is ignored")
	eq(ns.SetWindowSize(800, 1 / 0), false, "infinity is ignored")
	eq(ns.SetWindowSize(-1 / 0, 700), false, "minus infinity too")
	eq(ns.SetWindowSize(M.Secret(900), 700), false, "a secret value too")
	eq(next(ClearViewDB.window), nil, "still nothing saved")
	eq(ns.SetWindowSize(5000, 100), true, "a size out of the limits")
	ok(ClearViewDB.window.width == 1600 and ClearViewDB.window.height == 630, "is saved within them")
	ns.db.window = {}
	Window(ns)
	eq(#ClearViewDB.errors, 0, "no error")
end)

Scenario("window: cannot be built", function()
	local ns = Boot({ before = function() M.failFrames = { ClearViewOptions = true } end })
	allowErrors = true
	ok(not ns.Options.Toggle(), "refused")
	ok(string.find(LastChat(), "/cv help", 1, true) ~= nil, "points at the commands")
	eq(#M.errors, 0, "no error handed on")
	SlashCmdList.CLEARVIEW("")
	ok(string.find(LastChat(), "could not be built", 1, true) ~= nil, "again")
	SlashCmdList.CLEARVIEW("off")
	eq(ns.settings.enabled, false, "the rest still works")
end)

-- ---------------------------------------------------------------------------
-- Combat rules
-- ---------------------------------------------------------------------------

Scenario("never a refused call on the game's frames, through everything", function()
	local ns = Boot()
	-- Every game frame refuses Show, Hide, SetPoint and the like; any call is an error.
	ns.SetGroupCaptured("all", true)
	M.EnterCombat()
	Window(ns)
	SlashCmdList.CLEARVIEW("off")
	SlashCmdList.CLEARVIEW("on")
	SlashCmdList.CLEARVIEW("test")
	Wait(1)
	M.EnterEditMode()
	Wait(0.3)
	M.ExitEditMode()
	M.LeaveCombat()
	Wait(6)
	SlashCmdList.CLEARVIEW("reset")
	Wait(1)
	eq(#M.errors, 0, "no refused call")
	ok(M.hooks and M.hooks >= 31, "hooked on SetAlpha only (" .. tostring(M.hooks) .. ")")
end)

-- ---------------------------------------------------------------------------
-- The switch shows plainly everywhere; errors are told once
-- ---------------------------------------------------------------------------

Scenario("a client that answers nil to IsForbidden still hides", function()
	local ns = Boot({ before = function() M.forbiddenNil = true end })
	AllBars(Faded, "hidden although IsForbidden says nil")
	ok(ns.Elements.Found(ns.Elements.Get("main")), "main bar found")
end)

Scenario("tick boxes show what is saved, the switch says ON or OFF", function()
	local ns = Boot()
	local controls = Window(ns)
	local master = controls.enabled
	ok(master.mark ~= nil, "the box draws its own tick")
	ok(master.mark:IsShown(), "ticked: hiding is on")
	eq(ns.Options.Texts().master.text, "Hiding: ON", "says ON")
	local r, g = ns.Options.Texts().master:GetTextColor()
	ok(r < 0.5 and g > 0.9, "in green")
	master:Click()
	eq(ns.settings.enabled, false, "off")
	ok(not master.mark:IsShown(), "tick gone at once")
	eq(ns.Options.Texts().master.text, "Hiding: OFF", "says OFF")
	r, g = ns.Options.Texts().master:GetTextColor()
	ok(r > 0.9 and g < 0.5, "in red")
	ClearViewOptions:Hide()
	SlashCmdList.CLEARVIEW("on")
	Window(ns)
	ok(master.mark:IsShown(), "reopened after /cv on: ticked")
	eq(ns.Options.Texts().master.text, "Hiding: ON", "and says ON")
	ClearViewOptions:Hide()
	ClearViewMinimapButton:Click("RightButton")
	Window(ns)
	ok(not master.mark:IsShown(), "reopened after the button turned it off: unticked")
end)

Scenario("the minimap button shows on and off plainly", function()
	Boot()
	local button = ClearViewMinimapButton
	ok(not button.icon:IsDesaturated() and button.icon:GetAlpha() == 1 and not button.border:IsDesaturated(), "on: full color")
	button:Click("RightButton")
	ok(button.icon:IsDesaturated(), "off: grey")
	eq(button.icon:GetAlpha(), 0.45, "off: dimmed")
	ok(button.border:IsDesaturated(), "off: grey rim")
	SlashCmdList.CLEARVIEW("on")
	ok(not button.icon:IsDesaturated() and button.icon:GetAlpha() == 1 and not button.border:IsDesaturated(), "on again")
	Boot({ db = { settings = { enabled = false } } })
	ok(ClearViewMinimapButton.icon:IsDesaturated() and ClearViewMinimapButton.icon:GetAlpha() == 0.45, "off at login: shown off")
end)

Scenario("an error is said once in chat", function()
	local ns = Boot({ afterScreen = function()
		rawset(MultiBar6, "SetAlpha", function() error("refused|cff") end)
	end })
	allowErrors = true
	Wait(1)
	eq(ChatCount("ran into an error"), 1, "said once")
	ok(ChatCount("refused||cff") == 1, "escaped")
	ok(ChatCount("/cv debug") >= 1, "points at /cv debug")
	ns.LogError("test", "another")
	eq(ChatCount("ran into an error"), 1, "not again")
end)

Scenario("the error's place is escaped too", function()
	local ns = Boot()
	allowErrors = true
	ns.LogError("x|cffy", "z")
	eq(ChatCount("ran into an error (x||cffy): z"), 1, "escaped")
end)

Scenario("a part that does not stay hidden is reported once", function()
	Boot()
	Wait(1)
	-- Something sets the bar's opacity without going through SetAlpha (the hook cannot see it).
	for _ = 1, 30 do
		rawset(MultiBarBottomLeft, "alpha", 1)
		Wait(0.5)
	end
	eq(ChatCount("Bar 2 did not stay hidden: MultiBarBottomLeft reads 100%, it should be 0%"), 1, "reported once")
	eq(ChatCount("did not stay hidden"), 1, "only that one")
	M.EnterCombat()
	Wait(12)
	eq(ChatCount("did not stay hidden"), 1, "nothing new")
	M.LeaveCombat()
end)

Scenario("the main bar missing is reported once", function()
	Boot({ missing = { "MainActionBar" } })
	Wait(11)
	eq(ChatCount("could not find the game's main action bar"), 1, "reported")
end)

Scenario("/cv debug", function()
	local ns = Boot()
	SlashCmdList.CLEARVIEW("debug")
	ok(ChatCount("debug, version " .. TOC_VERSION) == 1, "version")
	ok(ChatCount("Now: hidden.") == 1, "now")
	ok(ChatCount("Parts found: 32 of 32.") == 1, "found all")
	ok(ChatCount("Main Bar: captured; now 0, going to 0; 1 frame found. MainActionBar reads 0 (own 1, set 0, hooked true, forbidden false boolean)") == 1, "main bar line")
	ok(ChatCount("No errors logged.") == 1, "errors")
	ns.SetCaptured("minimap", true)
	Wait(1)
	SlashCmdList.CLEARVIEW("debug")
	ok(ChatCount("Minimap: captured") == 1, "another captured part described")
	allowErrors = true
	ns.LogError("here", "boom|x")
	SlashCmdList.CLEARVIEW("debug")
	ok(ChatCount("here: boom||x") == 1, "last errors listed, escaped")
end)

-- ---------------------------------------------------------------------------
-- A hidden chat comes back while you type and after a new message
-- ---------------------------------------------------------------------------

-- Chat types players write (the doc's list; the channels are CHANNEL and CHANNEL1..20).
local PLAYER_CHAT = { SAY = true, YELL = true, EMOTE = true, TEXT_EMOTE = true, WHISPER = true, WHISPER_INFORM = true,
	BN_WHISPER = true, BN_WHISPER_INFORM = true, PARTY = true, PARTY_LEADER = true, RAID = true, RAID_LEADER = true,
	RAID_WARNING = true, INSTANCE_CHAT = true, INSTANCE_CHAT_LEADER = true, GUILD = true, OFFICER = true,
	GUILD_DISCORD = true, CHANNEL = true, COMMUNITIES_CHANNEL = true, AFK = true, DND = true, VOICE_TEXT = true }
for i = 1, 20 do PLAYER_CHAT["CHANNEL" .. i] = true end

-- Boots an account that has seen the welcome (no line at 5 s to bring the chat back).
local function BootQuiet(opts)
	opts = opts or {}
	opts.db = opts.db or { welcomed = true, schema = 1 }
	return Boot(opts)
end

local CHAT = { "ChatFrame1", "ChatFrame1Tab", "ChatFrame1EditBox", "ChatFrame2", "ChatFrame2Tab", "GeneralDockManager",
	"ChatFrameMenuButton", "ChatFrameChannelButton", "QuickJoinToastButton" }
local function AllChat(check, msg)
	for _, name in ipairs(CHAT) do
		ok(check(name), (msg or "chat") .. ": " .. name .. " alpha " .. tostring(A(name)))
	end
end
local function ChatHidden(ns)
	ns.SetGroupCaptured("chat", true)
	Wait(0.6)
	AllChat(Faded, "captured: hidden")
end

Scenario("typing brings the hidden chat back, at once; it hides again 10 s after", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	M.Type("")
	M.Frame(0.016)
	ok(ns.Fader.Current("chatwindows") > 0, "on its way the next frame (" .. tostring(ns.Fader.Current("chatwindows")) .. ")")
	Wait(0.2)
	AllChat(Full, "typing: back")
	AllBars(Faded, "the bars stay hidden")
	eq(ns.Fader.Why(), "hidden; chat shows while you type", "why")
	Wait(30)
	AllChat(Full, "still there while typing")
	M.SendTyped(true) -- Escape: nothing sent
	Wait(9.3)
	AllChat(Full, "stays after you stop")
	eq(ns.Fader.Why(), "hidden; chat shows for 1 s more", "why, counting down")
	Wait(1.4)
	AllChat(Faded, "hidden again 10 s after")
	eq(ns.Fader.Why(), "hidden", "why")
	AllBars(Faded, "the bars never came back")
end)

Scenario("a new message brings the chat back for 10 s: players', the game's, other addons'", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	M.Line("ChatFrame1", "WHISPER", "event")
	M.Frame(0.016)
	ok(ns.Fader.Current("chatwindows") > 0, "on its way the next frame")
	Wait(0.3)
	AllChat(Full, "a whisper brings it back")
	AllBars(Faded, "the bars stay hidden")
	Wait(9.3)
	AllChat(Full, "for 10 s")
	Wait(1.2)
	AllChat(Faded, "then hidden")
	local cases = {
		{ "SYSTEM", "number", "a system message" }, { "LOOT", "number", "loot" }, { nil, "none", "a line without a type" },
		{ "MONSTER_SAY", "event", "an NPC" }, { "CHANNEL2", "event", "Trade" }, { "CHANNEL4", "number", "a channel by number" },
		{ "PARTY", "event", "party" }, { "GUILD", "number", "guild by number" }, { "ACHIEVEMENT", "number", "an achievement" },
	}
	for _, case in ipairs(cases) do
		M.Line("ChatFrame1", case[1], case[2])
		Wait(0.3)
		AllChat(Full, case[3])
		Wait(11)
		AllChat(Faded, "hidden again after " .. case[3])
	end
	print("Some addon: hello")
	Wait(0.3)
	AllChat(Full, "another addon's print")
	Wait(11)
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(6)
	M.Line("ChatFrame1", "SYSTEM", "number")
	Wait(9.3)
	AllChat(Full, "the time runs from the last message")
	Wait(1.4)
	AllChat(Faded, "then hidden")
end)

Scenario("whose message: by the event, else the chat type's number", function()
	local ns = BootQuiet()
	local K = ns.Moments.KindOf
	for chatType in pairs(PLAYER_CHAT) do
		eq(K(ChatTypeInfo[chatType].id), "player", chatType .. " by number")
		if not string.match(chatType, "^CHANNEL%d") then
			eq(K(nil, "CHAT_MSG_" .. chatType), "player", chatType .. " by event")
		end
	end
	for _, chatType in ipairs({ "SYSTEM", "LOOT", "MONEY", "SKILL", "COMBAT_XP_GAIN", "MONSTER_YELL", "BN_INLINE_TOAST_ALERT",
		"GUILD_ACHIEVEMENT", "CHANNEL_JOIN", "CHANNEL_NOTICE_USER", "IGNORED", "PING", "BG_SYSTEM_HORDE" }) do
		eq(K(ChatTypeInfo[chatType].id), "game", chatType .. " by number")
		eq(K(nil, "CHAT_MSG_" .. chatType), "game", chatType .. " by event")
	end
	eq(K(ChatTypeInfo.WHISPER.id, "CHAT_MSG_WHISPER"), "player", "a whisper")
	eq(K(ChatTypeInfo.CHANNEL5.id, "CHAT_MSG_CHANNEL"), "player", "a channel")
	eq(K(ChatTypeInfo.CHANNEL5.id, nil), "player", "a channel by number")
	eq(K(ChatTypeInfo.CHANNEL20.id), "player", "channel 20")
	eq(K(ChatTypeInfo.RAID_WARNING.id), "player", "a raid warning")
	eq(K(ChatTypeInfo.SYSTEM.id), "game", "system")
	eq(K(ChatTypeInfo.MONSTER_SAY.id, "CHAT_MSG_MONSTER_SAY"), "game", "an NPC")
	eq(K(ChatTypeInfo.RAID_BOSS_EMOTE.id, "CHAT_MSG_RAID_BOSS_EMOTE"), "game", "a boss")
	eq(K(ChatTypeInfo.CHANNEL_NOTICE.id), "game", "a channel notice")
	eq(K(nil, nil), "game", "nothing")
	eq(K(9999), "game", "an unknown number")
	eq(K(nil, "CHAT_MSG_SAY"), "player", "the event alone")
	eq(K(ChatTypeInfo.SYSTEM.id, "CHAT_MSG_SAY"), "player", "the event wins")
	eq(K(M.Secret(ChatTypeInfo.SAY.id), M.Secret("CHAT_MSG_SAY")), "game", "secret: unreadable, counted as the game's")
	eq(K(0 / 0), "game", "NaN")
	eq(K(ChatTypeInfo.SAY.id, 12), "player", "an event that is not text: the number")
end)

Scenario("typing, player messages and game messages each have their own setting", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	ns.SetFlag("chatPlayers", false)
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(0.6)
	AllChat(Faded, "players off: a whisper leaves it hidden")
	M.Line("ChatFrame1", "SYSTEM", "number")
	Wait(0.3)
	AllChat(Full, "the game's still bring it back")
	ns.SetFlag("chatGame", false)
	Wait(0.6)
	AllChat(Faded, "unticked while it shows: hidden at once")
	ns.SetFlag("chatPlayers", true)
	Wait(0.6)
	AllChat(Full, "ticked again while the whisper's time runs: back")
	Wait(11)
	M.Line("ChatFrame1", "SYSTEM", "number")
	print("Some addon: hello")
	Wait(0.6)
	AllChat(Faded, "game off: system lines and prints leave it hidden")
	ns.SetFlag("chatTyping", false)
	M.Type("hello")
	Wait(0.6)
	AllChat(Faded, "typing off: hidden while typing")
	M.SendTyped()
	Wait(0.3)
	AllChat(Full, "but what you send comes back as a player's message")
	Wait(11)
	ns.SetFlag("chatPlayers", false)
	M.Type("hello")
	M.SendTyped()
	Wait(0.6)
	AllChat(Faded, "all three off: nothing brings it back")
	ns.SetFlag("chatTyping", true)
	Wait(0.3)
	AllChat(Full, "typing ticked again: the time after typing counts")
end)

Scenario("the combat log window does not count", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	M.Line("ChatFrame2", "COMBAT_MISC_INFO", "number")
	M.Line("ChatFrame2", nil, "none")
	Wait(0.6)
	AllChat(Faded, "combat log lines: still hidden")
	M.Line("ChatFrame1", "SYSTEM", "number")
	Wait(0.3)
	AllChat(Full, "a line in the first window does")
end)

Scenario("a combat log that loads after the chat is watched does not count either", function()
	local ns = BootQuiet({ before = function() M.noCombatLog = true end })
	ChatHidden(ns)
	eq(select(5, ns.Moments.ChatInfo()), 2, "both windows watched")
	M.LoadCombatLog()
	M.Line("ChatFrame2", "COMBAT_MISC_INFO", "number")
	Wait(0.6)
	AllChat(Faded, "its lines leave the chat hidden")
	M.Line("ChatFrame1", "SYSTEM", "number")
	Wait(0.3)
	AllChat(Full, "the first window's still count")
end)

Scenario("no combat log: window 2 counts like any other", function()
	local ns = BootQuiet({ before = function() M.noCombatLog = true end })
	ChatHidden(ns)
	M.Line("ChatFrame2", "SYSTEM", "number")
	Wait(0.3)
	AllChat(Full, "without a combat log, window 2 is a chat window like any other")
end)

Scenario("how long it stays: 5 s to 1 min", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	ok(ns.SetStay(30), "30 s")
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(29.5)
	AllChat(Full, "30 s: still there at 29.5 s")
	Wait(1.2)
	AllChat(Faded, "gone after")
	Slash("chat stay 5")
	eq(ns.settings.chatStay, 5, "slash sets 5")
	M.Type("x")
	M.SendTyped(true)
	Wait(4.5)
	AllChat(Full, "5 s after typing")
	Wait(1.2)
	AllChat(Faded, "gone after")
	ok(not ns.SetStay(7), "7 is not a choice")
	ok(not ns.SetStay(0 / 0), "NaN refused")
	ok(not ns.SetStay("10"), "text refused")
	eq(ns.settings.chatStay, 5, "unchanged")
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(0.3)
	ns.SetStay(60)
	Wait(50)
	AllChat(Full, "made longer while it shows: stays longer")
	ns.SetStay(5)
	Wait(0.6)
	AllChat(Faded, "made shorter: hidden at once")
end)

Scenario("only the chat comes back; test, Edit Mode, combat and the switch keep their place", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	ns.SetCaptured("player", true)
	Wait(0.6)
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(0.3)
	AllChat(Full, "message")
	ok(Faded("PlayerFrame"), "a captured unit frame stays hidden")
	ns.Test()
	Wait(0.6)
	AllChat(Faded, "a test hides it even right after a message")
	M.Type("x")
	Wait(0.3)
	AllChat(Full, "typing shows it even during a test")
	ok(string.find(ns.Fader.Why(), "test: hidden for", 1, true) == 1 and string.find(ns.Fader.Why(), "; chat shows while you type", 1, true) ~= nil, "why: " .. ns.Fader.Why())
	ok(Faded("PlayerFrame") and Faded("MainActionBar"), "the rest stays hidden in the test")
	M.SendTyped(true)
	Wait(0.6)
	AllChat(Faded, "typing over: the test hides it again")
	Wait(5)
	ok(ns.Moments.TestLeft() == nil, "test over")
	AllChat(Full, "after the test, the time after typing still runs")
	Wait(6)
	AllChat(Faded, "then hidden")
	-- in combat, with Show in combat off
	ns.SetFlag("combat", false)
	M.EnterCombat()
	Wait(0.6)
	AllChat(Faded, "in combat, kept hidden")
	M.Line("ChatFrame1", "PARTY", "event")
	Wait(0.3)
	AllChat(Full, "a party message in combat brings it back")
	AllBars(Faded, "the bars stay hidden in combat")
	M.LeaveCombat()
	-- Edit Mode shows everything anyway, and the switch gives everything back
	M.EnterEditMode()
	Wait(0.3)
	AllBars(Full, "Edit Mode")
	M.ExitEditMode()
	Slash("off")
	Wait(0.1)
	AllChat(Full, "hiding off")
	eq(ns.Fader.Current("chatwindows"), nil, "left to the game")
	M.Type("x")
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(1)
	eq(ns.Fader.Current("chatwindows"), nil, "typing and messages with hiding off: still the game's")
	ok(not ns.Fader.IsRunning(), "nothing runs")
end)

Scenario("nothing is hooked until a chat part is captured, then once", function()
	local ns = BootQuiet()
	local original = rawget(ChatFrame1, "AddMessage")
	local fcf = FCF_OpenTemporaryWindow
	M.Line("ChatFrame1", "WHISPER", "event")
	M.Type("x")
	Wait(1)
	eq(rawget(ChatFrame1, "AddMessage"), original, "not captured: AddMessage not hooked")
	eq(FCF_OpenTemporaryWindow, fcf, "not captured: whisper windows not hooked")
	eq(select(5, ns.Moments.ChatInfo()), 0, "no window watched")
	M.SendTyped(true)
	ns.SetCaptured("chatbuttons", true)
	local hooked = rawget(ChatFrame1, "AddMessage")
	ok(hooked ~= original, "a chat part captured: hooked")
	ok(FCF_OpenTemporaryWindow ~= fcf, "and the whisper windows")
	ok(rawget(ChatFrame2, "AddMessage") ~= nil, "the combat log window keeps its own")
	local log = rawget(ChatFrame2, "AddMessage")
	eq(select(5, ns.Moments.ChatInfo()), 1, "one window watched (not the combat log)")
	Wait(5)
	ns.SetCaptured("player", true)
	ns.SetCaptured("chatwindows", true)
	Wait(3)
	eq(rawget(ChatFrame1, "AddMessage"), hooked, "hooked once")
	eq(rawget(ChatFrame2, "AddMessage"), log, "the combat log never")
	ns.SetGroupCaptured("chat", false)
	ns.SetCaptured("chatbuttons", true)
	Wait(11)
	ok(Faded("ChatFrameMenuButton"), "buttons hidden")
	eq(A("ChatFrame1"), 1, "the windows are not captured: untouched")
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(0.3)
	ok(Full("ChatFrameMenuButton"), "a message brings the buttons back too")
	eq(ns.Elements.Tracked(ChatFrame1).factor, nil, "the windows still left to the game")
	eq(A("ChatFrame1"), 1, "at their own opacity")
end)

Scenario("a whisper window the game opens is watched in time for its whisper", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	local frame = M.PopoutWhisper()
	M.Frame(0.016)
	ok(ns.Fader.Current("chatwindows") > 0, "the first whisper counts")
	Wait(0.3)
	AllChat(Full, "back")
	Wait(11)
	ok(Faded(frame.name) and Faded(frame.name .. "Tab"), "the new window hides with the rest")
	M.Line(frame.name, "WHISPER", "event")
	Wait(0.3)
	AllChat(Full, "its next whisper too")
	M.AddChatWindow("ChatFrame30")
	M.Fire("UPDATE_CHAT_WINDOWS")
	Wait(11)
	M.Line("ChatFrame30", "SAY", "event")
	Wait(0.3)
	ok(Full("ChatFrame1"), "a window the game made later is watched after its event")
end)

Scenario("a client that does not say when the box gains or loses the keyboard", function()
	local ns = BootQuiet({ before = function() M.noChatCallbacks = true end })
	ChatHidden(ns)
	M.Type("x")
	Wait(0.3)
	AllChat(Full, "typing still seen")
	Wait(30)
	M.SendTyped(true)
	Wait(9.3)
	AllChat(Full, "the time after typing counts from when it stopped")
	Wait(1.4)
	AllChat(Faded, "then hidden")
end)

Scenario("typing with hiding off, then hiding on: the time after counts from when you stopped", function()
	local ns = BootQuiet()
	ns.SetGroupCaptured("chat", true)
	ns.SetFlag("chatGame", false)
	ns.SetFlag("enabled", false)
	M.Type("x")
	Wait(30)
	M.SendTyped(true)
	Wait(3)
	ns.SetFlag("enabled", true)
	Wait(0.3)
	AllChat(Full, "3 s after: still showing")
	Wait(7.3)
	AllChat(Faded, "10 s after: hidden")
end)

Scenario("chat windows the game makes are watched: on its events, and every 2 s", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	M.AddChatWindow("ChatFrame31")
	M.Fire("UPDATE_CHAT_WINDOWS")
	M.Line("ChatFrame31", "SAY", "event")
	Wait(0.3)
	ok(Full("ChatFrame1"), "a line right after UPDATE_CHAT_WINDOWS counts")
	Wait(11)
	M.AddChatWindow("ChatFrame32")
	M.Fire("UPDATE_FLOATING_CHAT_WINDOWS")
	M.Line("ChatFrame32", "SAY", "event")
	Wait(0.3)
	ok(Full("ChatFrame1"), "a line right after UPDATE_FLOATING_CHAT_WINDOWS counts")
	Wait(11)
	M.AddChatWindow("ChatFrame33")
	Wait(2.5)
	M.Line("ChatFrame33", "SAY", "event")
	Wait(0.3)
	ok(Full("ChatFrame1"), "a window made without any event: watched within 2 s")
end)

Scenario("words left in the box keep the chat up", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	M.Type("half a thought")
	M.ClickAway()
	Wait(30)
	AllChat(Full, "clicked away with words in the box: still there")
	M.Type("half a thought")
	M.SendTyped()
	Wait(9.3)
	AllChat(Full, "sent: the usual time after")
	Wait(1.4)
	AllChat(Faded, "then hidden")
	M.Type("")
	M.ClickAway()
	Wait(9.3)
	AllChat(Full, "clicked away with nothing typed: the time after typing")
	Wait(1.4)
	AllChat(Faded, "then hidden")
end)

Scenario("typing seen through the keyboard when the game's chat helper is missing", function()
	local ns = BootQuiet({ before = function() ChatFrameUtil = nil end })
	ChatHidden(ns)
	M.Type("x", "ChatFrame2EditBox")
	Wait(0.3)
	AllChat(Full, "typing in window 2's box")
	Wait(15)
	AllChat(Full, "still, longer than the time after typing")
	M.keyboard = UIParent
	Wait(0.6)
	ok(not ns.Moments.Typing(), "the keyboard elsewhere is not chat")
end)

Scenario("secret messages and a missing ChatTypeInfo", function()
	local ns = BootQuiet()
	ChatHidden(ns)
	ns.SetFlag("chatGame", false)
	M.Line("ChatFrame1", "WHISPER", "event", { secret = true })
	Wait(0.3)
	AllChat(Full, "secret text, plain event: a player's")
	Wait(11)
	M.Line("ChatFrame1", "WHISPER", "event", { secretAll = true })
	Wait(0.6)
	AllChat(Faded, "nothing readable: counted as the game's (off)")
	ns.SetFlag("chatGame", true)
	Wait(0.3)
	AllChat(Full, "game on: shown")
	Wait(11)
	ChatTypeInfo = nil
	ns.SetFlag("chatGame", false)
	M.Line("ChatFrame1", "CHANNEL", "event")
	Wait(0.3)
	AllChat(Full, "no ChatTypeInfo: the event still says")
end)

Scenario("saved chat settings are repaired", function()
	local ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { chatStay = 7, chatTyping = "yes", chatPlayers = false, chatGame = 0 / 0 } } })
	eq(ns.settings.chatStay, 10, "7 is not a choice: 10")
	eq(ns.settings.chatTyping, true, "text: the default")
	eq(ns.settings.chatPlayers, false, "a saved choice kept")
	eq(ns.settings.chatGame, true, "NaN: the default")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { chatStay = 0 / 0 } } })
	eq(ns.settings.chatStay, 10, "NaN: 10")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { chatStay = "20" } } })
	eq(ns.settings.chatStay, 10, "text: 10")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { chatStay = 30 } } })
	eq(ns.settings.chatStay, 30, "a choice kept")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { enabled = true } } })
	eq(ns.settings.chatTyping and ns.settings.chatPlayers and ns.settings.chatGame, true, "settings saved without the chat ones: added, ticked")
	eq(ns.settings.chatStay, 10, "and 10 s")
	ns.SetFlag("chatTyping", false)
	ns.SetStay(60)
	ns.ResetSettings()
	eq(ns.settings.chatTyping, true, "reset: typing")
	eq(ns.settings.chatStay, 10, "reset: 10 s")
end)

Scenario("/cv chat", function()
	local ns = BootQuiet()
	Slash("chat")
	ok(ChatCount("Hidden chat comes back: while you type |cff40ff40on|r, for player messages |cff40ff40on|r, for game messages |cff40ff40on|r; stays 10 s.") == 1, "shows the settings")
	ok(ChatCount("/cv chat stay 10") >= 1, "and how to change them")
	ok(string.find(LastChat(), "/cv add chat", 1, true) ~= nil, "not captured: says how")
	ns.SetGroupCaptured("chat", true)
	Slash("chat")
	ok(string.find(LastChat(), "/cv add chat", 1, true) == nil, "captured: no such line")
	Slash("chat typing off")
	eq(ns.settings.chatTyping, false, "typing off")
	ok(string.find(LastChat(), "while you type: |cffff4040off|r.", 1, true) ~= nil, "said: " .. LastChat())
	Slash("CHAT Players No")
	eq(ns.settings.chatPlayers, false, "players off")
	Slash("chat game 0")
	eq(ns.settings.chatGame, false, "game off")
	Slash("chat system on")
	eq(ns.settings.chatGame, true, "system is game")
	Slash("chat type on")
	eq(ns.settings.chatTyping, true, "type is typing")
	Slash("chat player yes")
	eq(ns.settings.chatPlayers, true, "player is players")
	Slash("chat typing")
	ok(string.find(LastChat(), "/cv chat typing on", 1, true) ~= nil, "no on or off: says how")
	Slash("chat typing maybe")
	ok(string.find(LastChat(), "/cv chat typing on", 1, true) ~= nil, "not on or off: says how")
	eq(ns.settings.chatTyping, true, "unchanged")
	Slash("chat colour on")
	ok(string.find(LastChat(), "no chat setting called \"colour\"", 1, true) ~= nil, "unknown setting: " .. LastChat())
	ok(string.find(LastChat(), "/cv chat players off", 1, true) ~= nil, "and what to type")
	Slash("chat %a on")
	ok(string.find(LastChat(), "\"%a\"", 1, true) ~= nil, "plain words: " .. LastChat())
	Slash("chat |cff on")
	ok(string.find(LastChat(), "\"||cff\"", 1, true) ~= nil, "escaped: " .. LastChat())
	Slash("chat stay 20")
	eq(ns.settings.chatStay, 20, "stay 20")
	ok(string.find(LastChat(), "stays 20 s after", 1, true) ~= nil, "said")
	Slash("chat time 60")
	eq(ns.settings.chatStay, 60, "time is stay")
	ok(string.find(LastChat(), "stays 1 min after", 1, true) ~= nil, "1 min")
	Slash("chat stay 7")
	ok(string.find(LastChat(), "5, 10, 20, 30 or 60", 1, true) ~= nil, "7 refused with the choices")
	Slash("chat stay lots")
	ok(string.find(LastChat(), "/cv chat stay 10", 1, true) ~= nil, "words refused")
	Slash("chat stay")
	eq(ns.settings.chatStay, 60, "refusals change nothing")
	Slash("status")
	ok(string.find(LastChat(), "Hidden chat comes back:", 1, true) ~= nil, "status says it")
	Slash("help")
	ok(ChatCount("/cv chat|r - when a captured chat comes back") == 1, "help names it")
	M.Line("ChatFrame1", "WHISPER", "event")
	M.Type("x")
	Slash("debug")
	ok(ChatCount("Chat: typing |cff40ff40on|r") == 1, "debug: typing")
	ok(ChatCount("1 chat windows watched") == 1, "debug: watched windows")
	ok(ChatCount("last player message 0.0 s ago") == 1, "debug: last player message")
	Slash("reset")
	eq(ns.settings.chatStay, 10, "reset")
end)

Scenario("the window's chat settings", function()
	local ns = BootQuiet()
	local controls = Window(ns)
	local _, _, chatRows = ns.Options.Rows()
	eq(#chatRows, 4, "four chat rows")
	for _, key in ipairs({ "chatTyping", "chatPlayers", "chatGame" }) do
		ok(controls[key] and controls[key]:IsVisible(), key .. " listed")
		ok(controls[key].mark:IsShown(), key .. " ticked by default")
	end
	eq(chatRows[1].text.text, "While you type", "label")
	eq(chatRows[4].text.text, "Stays for", "label")
	-- grey, with a note, while the chat is not captured
	for _, row in ipairs(chatRows) do
		eq(row.text.textColor[1], 0.5, "grey while not captured: " .. row.text.text)
	end
	local title = select(6, ns.Options.Rows())
	eq(title.text.text, "Hidden chat comes back", "the section's title")
	eq(title.text.textColor, nil, "keeps its gold (the game's font colour), not grey")
	M.Hover(title)
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "not captured now", 1, true) ~= nil, "its tooltip notes it too")
	M.Unhover()
	ns.Options.UpdateHover()
	M.Hover(chatRows[2])
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "whispers", 1, true) ~= nil, "tooltip explains")
	ok(string.find(Tooltip(), "not captured now", 1, true) ~= nil, "and says the chat is not captured")
	M.Unhover()
	ns.Options.UpdateHover()
	controls["part:chatwindows"]:Click()
	for _, row in ipairs(chatRows) do
		eq(row.text.textColor[1], 1, "white once captured: " .. row.text.text)
	end
	M.Hover(chatRows[2])
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "not captured now", 1, true) == nil, "no note once captured")
	M.Unhover()
	-- each box both ways
	for _, key in ipairs({ "chatTyping", "chatPlayers", "chatGame" }) do
		controls[key]:Click()
		eq(ns.settings[key], false, key .. " off")
		ok(not controls[key].mark:IsShown(), key .. " unticked")
		controls[key]:Click()
		eq(ns.settings[key], true, key .. " on")
	end
	-- a click on the name ticks the box
	chatRows[3].scripts.OnMouseUp(chatRows[3], "LeftButton")
	eq(ns.settings.chatGame, false, "name click")
	chatRows[3].scripts.OnMouseUp(chatRows[3], "LeftButton")
	-- the choice of time
	local stay = controls.chatStay
	ok(ns.Options.modern.dropdown, "the game's dropdown")
	eq(stay:GetObjectType(), "DropdownButton", "a dropdown")
	ok(stay:IsVisible(), "shown")
	eq(stay.text, "10 s", "says 10 s")
	stay:GenerateMenu()
	local labels = {}
	for _, r in ipairs(stay.radios) do labels[#labels + 1] = r.text end
	eq(table.concat(labels, ","), "5 s,10 s,20 s,30 s,1 min", "the choices, short")
	M.PickMenu(stay, "30 s")
	eq(ns.settings.chatStay, 30, "picked 30 s")
	eq(stay.text, "30 s", "says it")
	M.PickMenu(stay, "1 min")
	eq(ns.settings.chatStay, 60, "picked 1 min")
	-- following the slash command
	Slash("chat stay 5")
	eq(stay.text, "5 s", "follows /cv chat stay")
	Slash("chat players off")
	ok(not controls.chatPlayers.mark:IsShown(), "follows /cv chat players")
	stay.menuOpen = true
	local generated = stay.generated
	Slash("chat stay 20")
	eq(stay.generated, generated, "not rebuilt while its menu is open")
	stay.menuOpen = false
	-- the status line
	Slash("chat players on")
	M.Line("ChatFrame1", "WHISPER", "event")
	Wait(0.25)
	eq(ns.Options.Texts().status.text, "Now: hidden; chat shows for 20 s more", "status line")
	ns.ResetSettings()
	eq(stay.text, "10 s", "follows reset")
end)

Scenario("the window's chat settings on an older client", function()
	local ns = BootQuiet({ before = M.UseLegacyClient })
	local controls = Window(ns)
	ok(not ns.Options.modern.dropdown, "no dropdown")
	local stay = controls.chatStay
	eq(stay:GetObjectType(), "Button", "a button")
	eq(stay:GetText(), "10 s", "says 10 s")
	local seen = {}
	for _ = 1, 5 do
		stay:Click()
		seen[#seen + 1] = stay:GetText()
	end
	eq(table.concat(seen, ","), "20 s,30 s,1 min,5 s,10 s", "steps through the choices")
	eq(ns.settings.chatStay, 10, "and saves them")
	controls.chatTyping:Click()
	eq(ns.settings.chatTyping, false, "old tick box")
	ns.settings.chatStay = 7 -- (not a choice: the button starts again from the first)
	stay:Click()
	eq(ns.settings.chatStay, 5, "from an odd value: the first choice")
end)

-- ---------------------------------------------------------------------------
-- "After a fight": how long the captured parts stay after combat
-- ---------------------------------------------------------------------------
-- A setting of its own, apart from the chat's "Stays for"; "At once" by default.

Scenario("after a fight: at once by default, or a few seconds", function()
	local ns = BootQuiet()
	eq(ns.settings.combatStay, 0, "at once by default")
	M.EnterCombat()
	Wait(0.3)
	AllBars(Full, "in combat")
	M.LeaveCombat()
	Wait(0.6)
	AllBars(Faded, "at once: hidden as the fight ends")
	ok(ns.SetCombatStay(5), "5 s")
	M.EnterCombat()
	Wait(0.3)
	M.LeaveCombat()
	Wait(4.5)
	AllBars(Full, "5 s: still there at 4.5 s")
	eq(ns.Fader.Why(), "after combat: shown for 1 s more", "why")
	Wait(1.2)
	AllBars(Faded, "then hidden")
	-- a new fight during the time after
	M.EnterCombat()
	Wait(0.3)
	M.LeaveCombat()
	Wait(3)
	M.EnterCombat()
	eq(ns.AfterCombatLeft(), nil, "no time after while fighting (2 s of the last one were left)")
	Wait(10)
	AllBars(Full, "fighting again")
	eq(ns.Fader.Why(), "in combat: shown", "why")
	M.LeaveCombat()
	Wait(4.5)
	AllBars(Full, "the time runs from the last fight's end")
	Wait(1.2)
	AllBars(Faded, "then hidden")
	-- changed while it runs
	ns.SetCombatStay(30)
	M.EnterCombat()
	M.LeaveCombat()
	Wait(10)
	AllBars(Full, "30 s: there at 10 s")
	ns.SetCombatStay(2)
	Wait(0.6)
	AllBars(Faded, "made shorter: hidden at once")
	-- only with Show in combat
	ns.SetCombatStay(10)
	ns.SetFlag("combat", false)
	M.EnterCombat()
	Wait(0.6)
	M.LeaveCombat()
	Wait(0.6)
	AllBars(Faded, "Show in combat off: hidden in and after the fight")
	ns.SetFlag("combat", true)
	Wait(0.3)
	AllBars(Full, "ticked within the time after: shown for the rest of it")
	-- the test and Edit Mode keep their place
	ns.Test()
	Wait(0.6)
	AllBars(Faded, "a test hides them")
	ns.Test()
	Wait(0.3)
	AllBars(Full, "test stopped: the time after the fight still runs")
	Wait(10)
	AllBars(Faded, "then hidden")
	ok(ns.settings.enabled, "hiding on throughout")
	SlashCmdList.CLEARVIEW("off")
	M.EnterCombat()
	M.LeaveCombat()
	Wait(1)
	eq(ns.Fader.Current("main"), nil, "hiding off: the game's")
	ok(not ns.Fader.IsRunning(), "nothing runs")
end)

Scenario("after a fight: no time after at login, even in a fight's last moments", function()
	local ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { combatStay = 10 } } })
	AllBars(Faded, "out of combat at login: hidden")
	eq(ns.AfterCombatLeft(), nil, "no fight since login")
	M.LeaveCombat()
	Wait(0.6)
	AllBars(Faded, "a fight's end without its start changes nothing")
end)

Scenario("after a fight: /cv combat stay, status, the switch's line", function()
	local ns = BootQuiet()
	Slash("combat stay 5")
	eq(ns.settings.combatStay, 5, "stay 5")
	ok(string.find(LastChat(), "stay 5 s before they fade.", 1, true) ~= nil, "said: " .. LastChat())
	Slash("combat after 10")
	eq(ns.settings.combatStay, 10, "after is stay")
	Slash("combat time 0")
	eq(ns.settings.combatStay, 0, "time is stay")
	ok(string.find(LastChat(), "hide at once", 1, true) ~= nil, "0: at once")
	Slash("combat stay 7")
	ok(string.find(LastChat(), "0, 2, 5, 10, 20 or 30", 1, true) ~= nil, "7 refused with the choices")
	Slash("combat stay lots")
	ok(string.find(LastChat(), "/cv combat stay 5", 1, true) ~= nil, "words refused")
	eq(ns.settings.combatStay, 0, "refusals change nothing")
	Slash("combat")
	ok(string.find(LastChat(), "/cv combat stay 5", 1, true) ~= nil, "combat alone names stay")
	Slash("combat off")
	Slash("combat stay 20")
	ok(string.find(LastChat(), "once |cffffd100/cv combat on|r shows them in combat", 1, true) ~= nil, "says it needs combat on: " .. LastChat())
	Slash("combat on")
	Slash("status")
	ok(ChatCount("after a fight they hide after 20 s") == 1, "status")
	Slash("on")
	ok(string.find(LastChat(), "(shown in combat, and 20 s after).", 1, true) ~= nil, "the switch's line: " .. LastChat())
	Slash("help")
	ok(ChatCount("/cv combat stay <seconds>") == 1, "help")
	ns.ResetSettings()
	eq(ns.settings.combatStay, 0, "reset: at once")
	Slash("status")
	ok(ChatCount("after a fight they hide at once") == 1, "status: at once")
end)

Scenario("after a fight: saved value repaired", function()
	local ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { combatStay = 7 } } })
	eq(ns.settings.combatStay, 0, "7: at once")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { combatStay = 0 / 0 } } })
	eq(ns.settings.combatStay, 0, "NaN: at once")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { combatStay = "5" } } })
	eq(ns.settings.combatStay, 0, "text: at once")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { combatStay = 20 } } })
	eq(ns.settings.combatStay, 20, "a choice kept")
	ok(not ns.SetCombatStay(60), "60 is the chat's, not a choice here")
	ok(not ns.SetChoice("nothing", 5), "an unknown setting")
end)

Scenario("after a fight: in the window", function()
	local ns = BootQuiet()
	local controls = Window(ns)
	local _, _, _, combatRows = ns.Options.Rows()
	local after = controls.combatStay
	eq(#combatRows, 1, "one row")
	eq(combatRows[1].text.text, "After a fight", "label")
	ok(after:IsVisible(), "shown")
	eq(after.text, "At once", "says at once")
	after:GenerateMenu()
	local labels = {}
	for _, r in ipairs(after.radios) do labels[#labels + 1] = r.text end
	eq(table.concat(labels, ","), "At once,2 s,5 s,10 s,20 s,30 s", "the choices")
	M.PickMenu(after, "5 s")
	eq(ns.settings.combatStay, 5, "picked 5 s")
	eq(after.text, "5 s", "says it")
	Slash("combat stay 20")
	eq(after.text, "20 s", "follows the slash command")
	eq(combatRows[1].text.textColor[1], 1, "white with Show in combat")
	controls.combat:Click()
	eq(combatRows[1].text.textColor[1], 0.5, "grey without")
	M.Hover(combatRows[1])
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "after a fight ends", 1, true) ~= nil, "tooltip explains")
	ok(string.find(Tooltip(), "Show in combat is off", 1, true) ~= nil, "and says why it is grey")
	M.Unhover()
	controls.combat:Click()
	M.EnterCombat()
	M.LeaveCombat()
	Wait(0.25)
	eq(ns.Options.Texts().status.text, "Now: after combat: shown for 20 s more", "status line")
	ns.ResetSettings()
	eq(after.text, "At once", "follows reset")
end)

Scenario("after a fight: in the window on an older client", function()
	local ns = BootQuiet({ before = M.UseLegacyClient })
	local controls = Window(ns)
	local after = controls.combatStay
	eq(after:GetObjectType(), "Button", "a button")
	eq(after:GetText(), "At once", "at once")
	local seen = {}
	for _ = 1, 6 do
		after:Click()
		seen[#seen + 1] = after:GetText()
	end
	eq(table.concat(seen, ","), "2 s,5 s,10 s,20 s,30 s,At once", "steps through")
	ok(controls.chatStay ~= after, "its own button")
	eq(ns.settings.chatStay, 10, "the chat's untouched")
end)

-- ---------------------------------------------------------------------------
-- A hidden part shows under the pointer, and hides 2 s after it leaves
-- ---------------------------------------------------------------------------

Scenario("pointing at a hidden part shows it; 2 s after the pointer leaves it hides", function()
	local ns = BootQuiet()
	AllBars(Faded, "hidden")
	eq(ns.settings.hover, true, "on by default")
	eq(ns.settings.hoverStay, 2, "2 s by default")
	M.Hover(MainActionBar.button)
	Wait(0.3)
	ok(Full("MainActionBar"), "the main bar shows under the pointer")
	ok(Faded("MultiBarBottomLeft") and Faded("MultiBar5"), "only that part")
	eq(ns.Fader.Why(), "hidden; shown under the pointer: Main Bar", "why")
	Wait(20)
	ok(Full("MainActionBar"), "as long as the pointer stays")
	M.Unhover()
	Wait(1.7)
	ok(Full("MainActionBar"), "still there 1.7 s after the pointer left")
	eq(ns.Fader.Why(), "hidden; shown after the pointer: Main Bar, 1 s more", "why, counting down")
	Wait(1.1)
	ok(Faded("MainActionBar"), "hidden 2 s after (and the fade)")
	eq(ns.Fader.Why(), "hidden", "why")
	-- from one part to the next
	M.Hover(MultiBarBottomLeft.button)
	Wait(0.3)
	M.Hover(MultiBarBottomRight.button)
	Wait(0.3)
	ok(Full("MultiBarBottomLeft") and Full("MultiBarBottomRight"), "the one just left lingers while the next shows")
	Wait(2.5)
	ok(Faded("MultiBarBottomLeft") and Full("MultiBarBottomRight"), "then only the one under the pointer")
	M.Unhover()
	Wait(2.8)
	AllBars(Faded, "all hidden again")
end)

Scenario("what counts as pointing at a part", function()
	local ns = BootQuiet()
	ns.SetCaptured("meter", true)
	ns.SetCaptured("minimap", true)
	Wait(0.6)
	-- the gap between two buttons: nothing has the mouse but the world
	M.Hover(MainActionBar, WorldFrame)
	Wait(0.3)
	ok(Full("MainActionBar"), "the gap between buttons (the world has the mouse)")
	M.Unhover()
	Wait(2.8)
	-- another window on top of the part
	local cover = CreateFrame("Frame", "SomeAddonWindow", UIParent)
	M.Hover(MainActionBar, cover)
	Wait(0.6)
	ok(Faded("MainActionBar"), "something else on top: no")
	-- a frame inside a part, outside its rectangle (a damage meter window)
	M.Hover(DamageMeterSessionWindow1)
	Wait(0.3)
	ok(Full("DamageMeter"), "a damage meter window shows the meter")
	ok(not DamageMeter:IsMouseOver(), "(though the meter's own rectangle is elsewhere)")
	M.Unhover()
	Wait(2.8)
	ok(Faded("DamageMeter"), "hidden again")
	-- a part the game has hidden
	M.GameShow(MainActionBar, false)
	M.Hover(MainActionBar.button)
	Wait(0.6)
	ok(Faded("MainActionBar") and ns.Fader.Current("main") == 0, "a part the game hid: pointing does nothing")
	M.GameShow(MainActionBar, true)
	Wait(0.3)
	ok(Full("MainActionBar"), "shown by the game again, under the pointer: shows")
	M.Unhover()
	-- the settings window over a part
	Wait(2.8)
	Window(ns)
	M.Hover(MainActionBar, ClearViewOptions)
	Wait(0.6)
	ok(Faded("MainActionBar"), "the settings window on top: no")
	-- GetMouseFoci missing or odd
	M.Unhover()
	local foci = GetMouseFoci
	GetMouseFoci = nil
	M.mouseOver = MainActionBar
	Wait(0.3)
	ok(Full("MainActionBar"), "no GetMouseFoci: the rectangle alone")
	GetMouseFoci = function() return "odd" end
	Wait(0.3)
	ok(Full("MainActionBar"), "an odd answer: the rectangle alone")
	GetMouseFoci = foci
	M.Unhover()
end)

Scenario("Show on mouse-over off, and how long it stays", function()
	local ns = BootQuiet()
	ns.SetFlag("hover", false)
	M.Hover(MainActionBar.button)
	Wait(0.6)
	ok(Faded("MainActionBar"), "off: pointing does nothing")
	ns.SetFlag("hover", true)
	Wait(0.3)
	ok(Full("MainActionBar"), "ticked while pointing: shows")
	ok(ns.SetHoverStay(0), "at once")
	M.Unhover()
	Wait(0.7)
	ok(Faded("MainActionBar"), "at once: hidden as the pointer leaves")
	ok(ns.SetHoverStay(10), "10 s")
	M.Hover(MainActionBar.button)
	Wait(0.3)
	M.Unhover()
	Wait(9.5)
	ok(Full("MainActionBar"), "10 s: still there at 9.5 s")
	Wait(1.3)
	ok(Faded("MainActionBar"), "then hidden")
	M.Hover(MainActionBar.button)
	Wait(0.3)
	M.Unhover()
	Wait(1)
	ns.SetHoverStay(1)
	Wait(0.6)
	ok(Faded("MainActionBar"), "made shorter while it stays: hidden at once")
	M.Hover(MainActionBar.button)
	Wait(0.3)
	M.Unhover()
	Wait(0.3)
	ns.SetFlag("hover", false)
	Wait(0.6)
	ok(Faded("MainActionBar"), "unticked while it stays: hidden at once")
	ok(not ns.SetHoverStay(4), "4 is not a choice")
	ok(not ns.SetHoverStay(0 / 0), "NaN refused")
	eq(ns.settings.hoverStay, 1, "unchanged")
end)

Scenario("the pointer keeps its place: test, combat, chat, not captured, hiding off", function()
	local ns = BootQuiet()
	ns.Test()
	Wait(0.6)
	M.Hover(MainActionBar.button)
	Wait(0.3)
	ok(Full("MainActionBar"), "pointing shows a part even during the test")
	ok(Faded("MultiBarBottomLeft"), "the rest stays hidden in the test")
	ok(string.find(ns.Fader.Why(), "test: hidden for", 1, true) == 1 and string.find(ns.Fader.Why(), "; shown under the pointer: Main Bar", 1, true) ~= nil, "why: " .. ns.Fader.Why())
	M.Unhover()
	Wait(6)
	-- in combat, with Show in combat off
	ns.SetFlag("combat", false)
	M.EnterCombat()
	Wait(0.6)
	AllBars(Faded, "in combat, kept hidden")
	M.Hover(MultiBar5.button)
	Wait(0.3)
	ok(Full("MultiBar5"), "pointing in combat shows the part")
	M.Unhover()
	M.LeaveCombat()
	Wait(2.8)
	-- a part not captured is never touched
	M.Hover(PlayerFrame.button)
	Wait(0.6)
	eq(ns.Fader.Current("player"), nil, "not captured: left to the game")
	eq(ns.Elements.Tracked(PlayerFrame), nil, "not even hooked")
	-- captured while the pointer is on it: shows; let go: the game's
	ns.SetCaptured("player", true)
	Wait(0.3)
	ok(Full("PlayerFrame"), "captured under the pointer: shows")
	ns.SetCaptured("player", false)
	M.Unhover()
	ns.SetCaptured("player", true)
	Wait(0.6)
	ok(Faded("PlayerFrame"), "let go and captured again after the pointer left: nothing stale")
	-- chat: pointing at the chat brings it back
	ns.SetGroupCaptured("chat", true)
	ns.SetFlag("chatGame", false)
	Wait(0.6)
	M.Hover(ChatFrame1)
	Wait(0.3)
	ok(Full("ChatFrame1") and Full("ChatFrame1Tab") and Full("ChatFrame1EditBox"), "the chat under the pointer")
	ok(Faded("ChatFrameMenuButton"), "the chat buttons are their own part")
	M.Unhover()
	Wait(2.8)
	-- hiding off: the game's; nothing stale when it comes back on
	M.Hover(MainActionBar.button)
	Wait(0.3)
	ns.SetFlag("enabled", false)
	Wait(0.1)
	M.Unhover()
	Wait(0.5)
	ns.SetFlag("enabled", true)
	Wait(0.6)
	ok(Faded("MainActionBar"), "hiding back on after the pointer left while off: hidden")
	-- Edit Mode still shows everything
	M.EnterEditMode()
	Wait(0.3)
	AllBars(Full, "Edit Mode")
	M.ExitEditMode()
end)

Scenario("/cv hover", function()
	local ns = BootQuiet()
	Slash("hover")
	ok(string.find(LastChat(), "Shown under the pointer: |cff40ff40on|r; hidden again 2 s after it leaves.", 1, true) ~= nil, "shows it: " .. LastChat())
	ok(string.find(LastChat(), "/cv hover stay 2", 1, true) ~= nil, "and how to change it")
	Slash("hover off")
	eq(ns.settings.hover, false, "off")
	ok(string.find(LastChat(), "under the pointer: |cffff4040off|r.", 1, true) ~= nil, "said")
	Slash("mouseover on")
	eq(ns.settings.hover, true, "mouseover is hover")
	Slash("hover stay 5")
	eq(ns.settings.hoverStay, 5, "stay 5")
	ok(string.find(LastChat(), "stays 5 s after the pointer leaves", 1, true) ~= nil, "said")
	Slash("hover after 0")
	eq(ns.settings.hoverStay, 0, "after is stay")
	ok(string.find(LastChat(), "as soon as the pointer leaves", 1, true) ~= nil, "0: at once")
	Slash("hover")
	ok(string.find(LastChat(), "hidden again as soon as it leaves.", 1, true) ~= nil, "shown as at once: " .. LastChat())
	Slash("hover time 10")
	eq(ns.settings.hoverStay, 10, "time is stay")
	Slash("hover stay 4")
	ok(string.find(LastChat(), "0, 1, 2, 3, 5 or 10", 1, true) ~= nil, "4 refused with the choices")
	Slash("hover maybe")
	ok(string.find(LastChat(), "/cv hover on", 1, true) ~= nil, "not on or off: says how")
	eq(ns.settings.hover, true, "unchanged")
	eq(ns.settings.hoverStay, 10, "unchanged")
	local before = ChatCount("Shown under the pointer: |cff40ff40on|r; hidden again 10 s after it leaves.")
	Slash("status")
	eq(ChatCount("Shown under the pointer: |cff40ff40on|r; hidden again 10 s after it leaves."), before + 1, "status says it")
	Slash("help")
	ok(ChatCount("/cv hover on|r, |cffffd100off|r - a captured part shows under the pointer") == 1, "help")
	M.Hover(MainActionBar.button)
	Wait(0.3)
	Slash("debug")
	ok(ChatCount("Pointer: Main Bar (under it)") == 1, "debug: under it")
	M.Unhover()
	Wait(0.5)
	Slash("debug")
	ok(ChatCount("Main Bar (left 0.") == 1, "debug: left")
	Slash("reset")
	eq(ns.settings.hoverStay, 2, "reset: 2 s")
	eq(ns.settings.hover, true, "reset: on")
end)

Scenario("saved pointer settings are repaired", function()
	local ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { hover = "yes", hoverStay = 4 } } })
	eq(ns.settings.hover, true, "text: the default")
	eq(ns.settings.hoverStay, 2, "4: 2 s")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { hover = false, hoverStay = 0 / 0 } } })
	eq(ns.settings.hover, false, "kept")
	eq(ns.settings.hoverStay, 2, "NaN: 2 s")
	ns = BootQuiet({ db = { welcomed = true, schema = 1, settings = { hoverStay = 0 } } })
	eq(ns.settings.hoverStay, 0, "at once kept")
end)

Scenario("the window's pointer settings", function()
	local ns = BootQuiet()
	local controls = Window(ns)
	local _, _, _, _, hoverRows = ns.Options.Rows()
	ok(controls.hover:IsVisible() and controls.hover.mark:IsShown(), "Show on mouse-over, ticked")
	local stay = controls.hoverStay
	eq(hoverRows[1].text.text, "Hides after", "label")
	eq(stay.text, "2 s", "says 2 s")
	stay:GenerateMenu()
	local labels = {}
	for _, r in ipairs(stay.radios) do labels[#labels + 1] = r.text end
	eq(table.concat(labels, ","), "At once,1 s,2 s,3 s,5 s,10 s", "the choices")
	M.PickMenu(stay, "5 s")
	eq(ns.settings.hoverStay, 5, "picked")
	Slash("hover stay 1")
	eq(stay.text, "1 s", "follows the slash command")
	eq(hoverRows[1].text.textColor[1], 1, "white while on")
	controls.hover:Click()
	eq(ns.settings.hover, false, "box off")
	ok(not controls.hover.mark:IsShown(), "unticked")
	eq(hoverRows[1].text.textColor[1], 0.5, "Hides after grey while off")
	M.Hover(hoverRows[1])
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "after the pointer leaves", 1, true) ~= nil, "tooltip explains")
	ok(string.find(Tooltip(), "Show on mouse-over is off", 1, true) ~= nil, "and why it is grey")
	M.Unhover()
	ns.Options.UpdateHover()
	controls.hover:Click()
	eq(ns.settings.hover, true, "box on")
	-- pointing at a part shows in the status line; pointing at the window does not count
	M.Hover(MainActionBar.button)
	Wait(0.25)
	eq(ns.Options.Texts().status.text, "Now: hidden; shown under the pointer: Main Bar", "status line")
	M.Hover(controls.hover)
	Wait(1.3)
	eq(ns.Options.Texts().status.text, "Now: hidden", "the window's own rows are not a part")
	ns.ResetSettings()
	eq(stay.text, "2 s", "follows reset")
end)

Scenario("the window's pointer settings on an older client", function()
	local ns = BootQuiet({ before = M.UseLegacyClient })
	local controls = Window(ns)
	local stay = controls.hoverStay
	eq(stay:GetText(), "2 s", "2 s")
	local seen = {}
	for _ = 1, 6 do
		stay:Click()
		seen[#seen + 1] = stay:GetText()
	end
	eq(table.concat(seen, ","), "3 s,5 s,10 s,At once,1 s,2 s", "steps through")
	controls.hover:Click()
	eq(ns.settings.hover, false, "old tick box")
end)

-- ---------------------------------------------------------------------------
-- The controller's action bars, and the status bars by name
-- ---------------------------------------------------------------------------

-- The user's report (1.0.1, 2026-12-07): "we also did not account for the new
-- controller support action bars, those dont get hidden."
Scenario("controller bars: captured with the action bars, hidden like them, group by group", function()
	local ns = Boot({ before = function() M.UseGamepad(true) end })
	eq(Captured("gamepad"), true, "captured by default")
	ok(ns.Elements.Found(ns.Elements.Get("gamepad")), "found")
	eq(ns.Elements.Get("gamepad").category.key, "bars", "in the Action Bars group")
	eq(ns.Elements.Get("gamepad").label, "Controller Bars", "named")
	Wait(1)
	PadGroups(Faded, "hidden out of combat")
	ok(Full("GamepadMainActionBarFrame") and M.pad.PageUnit:GetAlpha() == 1, "the controller's frame itself is left as the game has it")
	eq(ns.Elements.Tracked(GamepadMainActionBarFrame), nil, "not even hooked")
	M.EnterCombat()
	Wait(1)
	PadGroups(Full, "back in combat")
	M.LeaveCombat()
	Wait(1)
	PadGroups(Faded, "hidden again")
	M.Hover(M.pad.RightBar)
	Wait(0.5)
	ok(PadShown("right"), "under the pointer: the right trigger's group shown")
	ok(PadHidden("top") and PadHidden("left") and PadHidden("both"), "the other groups stay hidden")
	M.Unhover()
	Wait(3)
	PadGroups(Faded, "2 s after: hidden")
	Slash("remove controller")
	Wait(1)
	PadGroups(Full, "let go: the game's own opacity")
	eq(Captured("gamepad"), false, "remembered")
end)

Scenario("controller bars: hidden frame without a controller, no error; shown once one is used", function()
	local ns = Boot()
	ok(not GamepadMainActionBarFrame.shown, "no controller: the game keeps it hidden")
	ok(ns.Elements.Found(ns.Elements.Get("gamepad")), "still found")
	Wait(1)
	M.UseGamepad(true)
	Wait(1)
	PadGroups(Faded, "a controller picked up: the bars stay hidden")
	eq(#ClearViewDB.errors, 0, "no error")
end)

-- The user's ask (2026-12-07): Status bar 1 and 2 become "Experience Bar" and
-- "Reputation Bar". On Forever the game ranks a watched reputation above
-- experience, so the two bars change holders: each part follows its bar.
Scenario("status bars: Experience Bar and Reputation Bar follow their bars between the holders", function()
	local ns = Boot({ db = { welcomed = true, captured = { experience = true, reputation = false } } })
	eq(ns.Elements.Get("experience").label, "Experience Bar", "named")
	eq(ns.Elements.Get("reputation").label, "Reputation Bar", "named")
	-- Leveling with a faction watched: reputation in the first holder, experience in the second.
	Wait(1)
	ok(Faded("SecondaryStatusTrackingBarContainer"), "experience (second holder): hidden")
	ok(Full("MainStatusTrackingBarContainer"), "reputation (first holder): left alone")
	-- The faction unwatched: experience moves to the first holder.
	M.StatusBars("Experience", nil)
	Wait(1)
	ok(Faded("MainStatusTrackingBarContainer"), "experience followed to the first holder")
	ok(Full("SecondaryStatusTrackingBarContainer"), "the second holder given back")
	eq(ns.Elements.Found(ns.Elements.Get("reputation")), false, "no reputation bar: not found")
	-- Watched again: back to the second.
	M.StatusBars("Reputation", "Experience")
	Wait(1)
	ok(Faded("SecondaryStatusTrackingBarContainer") and Full("MainStatusTrackingBarContainer"), "and back")
	-- Max level: only reputation, in the first holder; it is not captured.
	M.StatusBars("Reputation", nil)
	Wait(1)
	ok(Full("MainStatusTrackingBarContainer"), "reputation not captured: shown")
	eq(ns.Elements.Found(ns.Elements.Get("experience")), false, "no experience bar: not found")
	Slash("add reputation")
	Wait(1)
	ok(Faded("MainStatusTrackingBarContainer"), "captured: hidden")
	Slash("list")
	ok(ChatCount("experience |cff999999(not on screen)|r") == 1 or ChatCount("experience|r |cff999999(not on screen)|r") == 1, "list: experience not on screen")
	eq(#ClearViewDB.errors, 0, "no error")
end)

Scenario("status bars: both captured, swapping holders never shows them", function()
	local ns = Boot({ db = { welcomed = true, captured = { experience = true, reputation = true } } })
	Wait(1)
	ok(Faded("MainStatusTrackingBarContainer") and Faded("SecondaryStatusTrackingBarContainer"), "both hidden")
	for _, pair in ipairs({ { "Experience", nil }, { "Reputation", "Experience" }, { nil, nil }, { "Reputation", nil } }) do
		M.StatusBars(pair[1], pair[2])
		Wait(0.2)
		for i, name in ipairs({ "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }) do
			if pair[i] then
				ok(Faded(name), (pair[i] or "none") .. " in holder " .. i .. ": hidden")
			end
		end
	end
end)

Scenario("status bars: a client without the game's bar list still finds them", function()
	local ns = Boot({ db = { welcomed = true, captured = { experience = true } }, before = function() StatusTrackingBarInfo = nil end })
	Wait(1)
	ok(Faded("SecondaryStatusTrackingBarContainer"), "experience (4) found by its usual number")
	eq(#ClearViewDB.errors, 0, "no error")
end)

Scenario("status bars: the game's own numbers for its bars are used", function()
	local ns = Boot({ db = { welcomed = true, captured = { experience = true, reputation = false } }, before = function()
		StatusTrackingBarInfo = { BarsEnum = { None = -1, Reputation = 21, Experience = 24 } }
	end })
	Wait(1)
	eq(SecondaryStatusTrackingBarContainer.shownBarIndex, 24, "(the game numbers experience 24 here)")
	ok(Faded("SecondaryStatusTrackingBarContainer"), "experience found by the game's number: hidden")
	ok(Full("MainStatusTrackingBarContainer"), "reputation (21): left alone")
end)

Scenario("saved data: the status bars' older names are carried over", function()
	Boot({ db = { welcomed = true, captured = { status1 = true, status2 = false, main = false } } })
	eq(Captured("experience"), true, "status1 (mostly experience): experience")
	eq(Captured("reputation"), false, "status2: reputation")
	eq(Captured("status1"), nil, "old name gone")
	eq(Captured("status2"), nil, "old name gone")
	eq(Captured("main"), false, "the rest kept")
	Boot({ db = { welcomed = true, captured = { status1 = true, experience = false } } })
	eq(Captured("experience"), false, "a new name already saved wins")
	eq(Captured("status1"), nil, "old name gone")
	Boot({ db = { welcomed = true, captured = { status1 = "yes" } } })
	eq(Captured("experience"), false, "a broken old value: the default")
end)

Scenario("labels: parts and groups in Title Case, like the game's Edit Mode", function()
	local ns = BootQuiet()
	local lower = {}
	local function Check(label)
		for word in string.gmatch(label, "%S+") do
			if word ~= "and" and string.find(word, "^%l") then
				lower[#lower + 1] = label
				return
			end
		end
	end
	for _, category in ipairs(ns.Elements.Categories()) do
		Check(category.label)
		for _, element in ipairs(category.elements) do
			Check(element.label)
		end
	end
	ok(#lower == 0, "every word capitalised but \"and\": " .. table.concat(lower, ", "))
end)

-- ---------------------------------------------------------------------------
-- The name, the icon, the commands
-- ---------------------------------------------------------------------------

Scenario("the name everywhere the player sees it", function()
	local ns = BootQuiet()
	eq(ADDON_NAME, "ClearView", "the folder")
	eq(ns.title, "ClearView", "the title")
	ok(string.find(TOC_VERSION, "^%d+%.%d+%.%d+$") ~= nil, "the version, x.y.z: " .. TOC_VERSION)
	eq(ns.version, TOC_VERSION, "the version is the .toc's")
	Slash("status")
	ok(string.find(LastChat(), "ClearView", 1, true) == nil, "(the status's second line has no prefix)")
	Slash("help")
	ok(ChatCount("|cffffd100ClearView|r: version " .. TOC_VERSION .. ". Commands (|cffffd100/cv|r or |cffffd100/clearview|r):") == 1, "the chat prefix and the version")
	eq(ClearViewMinimapButton ~= nil, true, "the minimap button's frame")
	ClearViewMinimapButton.scripts.OnEnter(ClearViewMinimapButton)
	eq(GameTooltip.lines[1], "ClearView", "the button's tooltip")
	Window(ns)
	eq(ClearViewOptions.TitleContainer.TitleText.text, "ClearView", "the window's title")
	local found = false
	for _, name in ipairs(UISpecialFrames) do
		if name == "ClearViewOptions" then found = true end
	end
	ok(found, "Escape closes it")
	ok(type(ClearViewDB) == "table" and ClearViewDB.settings ~= nil, "ClearViewDB")
end)

Scenario("ClearView's own icon on the minimap button and in the window", function()
	local ns = BootQuiet()
	local path = "Interface\\AddOns\\ClearView\\Media\\ClearView"
	eq(ns.ICON, path, "the icon's path, in the addon's own folder")
	eq(ClearViewMinimapButton.icon.texture, path, "the minimap button shows it")
	Window(ns)
	eq(ClearViewOptions.PortraitContainer.portrait.texture, path, "the window's portrait")
end)

-- The user's report (1.0.0, 2026-12-02): the icon on the minimap button and in
-- the window's portrait is not centred.
local function IconCentre(button)
	local point, relativeTo, relativePoint, x, y = button.icon:GetPoint(1)
	return point, relativeTo, relativePoint, x, y
end

Scenario("the minimap icon sits round in the middle of the button's ring", function()
	local ns = BootQuiet()
	local button = ClearViewMinimapButton
	eq(button.border:GetWidth(), 50, "the newer minimap: the ring art at 50 px")
	local point, relativeTo, relativePoint, x, y = IconCentre(button)
	ok(point == "CENTER" and relativeTo == button and relativePoint == "TOPLEFT", "placed from the button's corner")
	near(x, 50 * 0.3125, 0.01, "31% across the ring art (15.6 px), as the game's own frames place icons in it")
	near(y, -50 * 0.297, 0.01, "30% down it (14.9 px): not the button's middle (15.5)")
	eq(button.icon:GetNumPoints(), 1, "one anchor")
	local c = button.icon.texCoord
	ok(c and c[1] == 0.03 and c[2] == 0.97 and c[3] == 0.03 and c[4] == 0.97, "its middle 94%, so the round cut is all icon")
	eq(button.icon:GetNumMaskTextures(), 1, "cut round")
	local mask = button.icon.masks[1]
	eq(mask.texture, "Interface\\CharacterFrame\\TempPortraitAlphaMask", "by the game's round mask")
	ok(mask.wrap[1] == "CLAMPTOBLACKADDITIVE" and mask.wrap[2] == "CLAMPTOBLACKADDITIVE", "nothing outside the circle")
	local mp, mrel = mask:GetPoint(1)
	ok(mrel == button.icon, "over the icon exactly")
	eq(button.icon.texture, ns.ICON, "the icon")
	-- Still dims when hiding is off.
	Slash("off")
	ok(button.icon:IsDesaturated() and button.icon:GetAlpha() == 0.45, "off: grey and dimmed")
end)

Scenario("the minimap icon on an older minimap: the ring art at 53 px", function()
	local ns = Boot({ db = { welcomed = true }, before = M.UseLegacyClient })
	local button = ClearViewMinimapButton
	eq(button.border:GetWidth(), 53, "the older size")
	local _, _, _, x, y = IconCentre(button)
	near(x, 53 * 0.3125, 0.01, "31% across")
	near(y, -53 * 0.297, 0.01, "30% down")
	eq(button.icon:GetNumPoints(), 1, "one anchor (the older layout's corner anchor is gone)")
	eq(button.icon:GetNumMaskTextures(), 1, "cut round")
	eq(#ClearViewDB.errors, 0, "no error")
end)

Scenario("the window's portrait: the icon's middle in the middle of the round opening", function()
	local ns = BootQuiet()
	Window(ns)
	local c = ClearViewOptions.PortraitContainer.portrait.texCoord
	ok(c ~= nil, "the portrait's coordinates are set")
	local left, right, top, bottom = c[1], c[2], c[3], c[4]
	-- The template: a 62 px picture, its round opening from x 2 to 60 and y 0 to 58.
	local function X(u) return (u - left) / (right - left) * 62 end
	local function Y(v) return (v - top) / (bottom - top) * 62 end
	near(X(0.5), 31, 0.01, "across: the opening's middle (31)")
	near(Y(0.5), 29, 0.01, "down: the opening's middle (29), not the picture's (31)")
	near((2 - 0) / 62 * (right - left) + left, 0.03, 0.001, "the opening starts 3% into the icon")
	near(58 / 62 * (bottom - top) + top, 0.97, 0.001, "and ends 3% before its edge")
	near(right - left, bottom - top, 1e-9, "not stretched")
end)

Scenario("one spelling, ClearView, in everything the player reads", function()
	local ns = BootQuiet()
	eq(ns.title, "ClearView", "the title")
	Slash("help")
	Slash("status")
	Slash("list")
	Slash("chat")
	Slash("hover")
	Slash("debug")
	Window(ns)
	ClearViewMinimapButton.scripts.OnEnter(ClearViewMinimapButton)
	local said = table.concat(M.chat, "\n") .. "\n" .. Tooltip() .. "\n" .. tostring(ClearViewOptions.TitleContainer.TitleText.text)
	ok(string.find(said, "Clear View", 1, true) == nil, "no \"Clear View\" with a space anywhere")
	ok(string.find(said, "ClearView", 1, true) ~= nil, "ClearView is named")
end)

Scenario("/cv and /clearview, and only those", function()
	local ns = BootQuiet()
	eq(SLASH_CLEARVIEW1, "/cv", "/cv")
	eq(SLASH_CLEARVIEW2, "/clearview", "/clearview")
	eq(rawget(_G, "SLASH_CLEARVIEW3"), nil, "no third")
	Slash("off")
	eq(ns.settings.enabled, false, "the command works")
	Slash("help")
	ok(ChatCount("|cffffd100/cv test|r") == 1, "help shows /cv in its lines")
end)

Scenario("a new account: the welcome once, nothing else", function()
	Boot()
	Wait(4)
	eq(#M.chat, 1, "one line: " .. table.concat(M.chat, " / "))
	ok(ChatCount("(or type |cffffd100/cv|r) to pick what hides") == 1, "the welcome names /cv")
	eq(ClearViewDB.welcomed, true, "remembered")
	Boot({ db = ClearViewDB })
	Wait(6)
	eq(#M.chat, 1, "nothing more on the next login")
end)

-- ---------------------------------------------------------------------------
-- Key presses: a bar shows when a key bound to it is pressed
-- ---------------------------------------------------------------------------

-- The user's ask (1.1.0, 2026-12-07): "on keybind or press where an action is
-- set to an action bar, the input should make the bar show up".
Scenario("keys: Action Bar 1's key shows the main bar alone, until 3 s after the last press", function()
	local ns = Boot()
	eq(ns.settings.keys, true, "on by default")
	eq(ns.settings.keyStay, 3, "3 s by default")
	Wait(1)
	AllBars(Faded, "hidden")
	M.PressKey("ACTIONBUTTON3")
	eq(M.keyPressed[#M.keyPressed], ActionButton3, "the game pressed its button (the key still works)")
	M.Frame(0.05)
	ok(A("MainActionBar") > 0, "on its way the next frame")
	Wait(0.3)
	ok(Full("MainActionBar"), "the main bar shows")
	for _, name in ipairs(BARS) do
		if name ~= "MainActionBar" then ok(Faded(name), name .. " stays hidden") end
	end
	ok(string.find(ns.Fader.Why(), "shown after a key press: Main Bar", 1, true) ~= nil, "why: " .. ns.Fader.Why())
	Wait(2)
	ok(Full("MainActionBar"), "2.3 s after: still shown")
	M.PressKey("ACTIONBUTTON12")
	Wait(2.5)
	ok(Full("MainActionBar"), "a second press: 3 s from that one")
	Wait(1.2)
	ok(Faded("MainActionBar"), "3 s after the last press: hidden")
	eq(ns.Fader.Why(), "hidden", "why")
	Slash("keys stay 1")
	M.PressKey("ACTIONBUTTON1")
	Wait(0.3)
	ok(Full("MainActionBar"), "1 s: shown")
	Wait(1.4)
	ok(Faded("MainActionBar"), "1 s after the press (and the fade): hidden")
	Slash("keys stay 10")
	M.PressKey("ACTIONBUTTON1")
	Wait(8)
	ok(Full("MainActionBar"), "10 s: shown 8 s after")
end)

Scenario("keys: bars 2 to 8, the pet bar and the stance bar each show alone", function()
	Boot()
	Wait(1)
	local KEYS = {
		MULTIACTIONBAR1BUTTON1 = "MultiBarBottomLeft", MULTIACTIONBAR2BUTTON4 = "MultiBarBottomRight",
		MULTIACTIONBAR3BUTTON12 = "MultiBarRight", MULTIACTIONBAR4BUTTON2 = "MultiBarLeft", MULTIACTIONBAR5BUTTON1 = "MultiBar5",
		MULTIACTIONBAR6BUTTON6 = "MultiBar6", MULTIACTIONBAR7BUTTON7 = "MultiBar7", BONUSACTIONBUTTON3 = "PetActionBar",
		SHAPESHIFTBUTTON2 = "StanceBar",
	}
	for command, bar in pairs(KEYS) do
		M.PressKey(command)
		Wait(0.3)
		for _, name in ipairs(BARS) do
			if name == bar then
				ok(Full(name), command .. ": " .. name .. " shows")
			else
				ok(Faded(name), command .. ": " .. name .. " stays hidden")
			end
		end
		PadGroups(Faded, command .. ": the controller's bars")
		Wait(3.5)
		ok(Faded(bar), command .. ": hidden again")
	end
end)

Scenario("keys: a vehicle's bar has the keys: nothing shows; a key with no button: nothing", function()
	local ns = Boot()
	Wait(1)
	M.override = true
	M.PressKey("ACTIONBUTTON2")
	eq(M.keyPressed[#M.keyPressed], OverrideActionBarButton2, "the vehicle's button was pressed")
	M.PressKey("ACTIONBUTTON9")
	Wait(0.5)
	AllBars(Faded, "no part shows")
	eq(ns.Fader.Why(), "hidden", "why")
	M.override = false
end)

Scenario("keys: not captured, hiding off, Show on key press off: nothing, and not kept for later", function()
	local ns = Boot()
	Wait(1)
	Slash("remove main")
	M.PressKey("ACTIONBUTTON1")
	Wait(0.5)
	eq(ns.Fader.Current("main"), nil, "not captured: left to the game")
	Slash("add main")
	Wait(0.7)
	ok(Faded("MainActionBar"), "captured again a moment later: the earlier press does not count")
	Slash("remove main")
	M.PressKey("ACTIONBUTTON1")
	Slash("add main")
	Wait(0.7)
	ok(Faded("MainActionBar"), "captured again at once: a press while it was let go does not count")
	M.PressKey("ACTIONBUTTON1")
	Wait(0.3)
	ok(Full("MainActionBar"), "a press: shown")
	Slash("remove main")
	Slash("add main")
	Wait(0.7)
	ok(Faded("MainActionBar"), "let go and captured again at once: hidden, the press forgotten")
	M.PressKey("ACTIONBUTTON1")
	Slash("off")
	Slash("on")
	Wait(0.7)
	ok(Faded("MainActionBar"), "hiding off and on again at once: hidden, the press forgotten")
	Slash("off")
	M.PressKey("ACTIONBUTTON1")
	Wait(0.5)
	Slash("on")
	Wait(0.7)
	ok(Faded("MainActionBar"), "a press while hiding was off does not count once it is on")
	Slash("keys off")
	eq(ns.settings.keys, false, "turned off")
	M.PressKey("ACTIONBUTTON1")
	Wait(0.5)
	ok(Faded("MainActionBar"), "off: a press shows nothing")
	Slash("keys on")
	Wait(0.5)
	ok(Faded("MainActionBar"), "turned on again: the press from before does not count")
	M.PressKey("ACTIONBUTTON1")
	Wait(0.5)
	ok(Full("MainActionBar"), "on: shown")
	M.PressKey("ACTIONBUTTON1")
	Slash("keys off")
	Wait(0.7)
	ok(Faded("MainActionBar"), "turned off while shown: hides")
	Slash("keys on")
	M.PressKey("ACTIONBUTTON1")
	Slash("keys off")
	Slash("keys on")
	Wait(0.7)
	ok(Faded("MainActionBar"), "off and on again at once: the press from before is forgotten")
end)

Scenario("keys: what you do yourself: shown in the test, and in combat with Show in combat off", function()
	local ns = Boot()
	Wait(1)
	Slash("test")
	M.PressKey("ACTIONBUTTON1")
	Wait(0.5)
	ok(Full("MainActionBar"), "a press in the test shows the bar")
	ok(Faded("MultiBarBottomLeft"), "the rest stays hidden")
	Wait(5)
	Slash("off")
	Slash("test")
	M.PressKey("MULTIACTIONBAR1BUTTON1")
	Wait(0.5)
	ok(Full("MultiBarBottomLeft"), "hiding off, the test running: a press counts")
	Wait(5)
	ok(Full("MultiBarBottomLeft") and ns.Fader.Current("bar2") == nil, "the test over: the game's")
	Slash("on")
	Slash("combat off")
	M.EnterCombat()
	Wait(0.7)
	AllBars(Faded, "in combat, Show in combat off: hidden")
	M.PressKey("ACTIONBUTTON4")
	Wait(0.5)
	ok(Full("MainActionBar"), "a press in combat shows the bar")
	M.LeaveCombat()
	Edit = nil
end)

-- The user (2026-12-07): "the right trigger activates this grouping shown in the
-- screenshot, theres also a grouping on the left side. ideally we'd only display
-- the one associated to the side/group."
Scenario("controller: holding the right trigger shows only its group, until 3 s after letting go", function()
	local ns = Boot({ before = function() M.UseGamepad(true) end })
	Wait(1)
	PadGroups(Faded, "hidden")
	M.HoldTrigger("right", true)
	Wait(0.3)
	PadOnly("right", "right trigger held")
	AllBars(Faded, "the keyboard's bars")
	ok(string.find(ns.Fader.Why(), "shown while a trigger is held: Controller Bars, right trigger", 1, true) ~= nil, "why: " .. ns.Fader.Why())
	Wait(6)
	PadOnly("right", "held for 6 s: still")
	M.PadButton(6)
	eq(M.padPressed.bar, M.pad.RightBar, "the game pressed the right trigger's bar")
	eq(M.padPressed.button:GetParent(), M.pad.RightBar.Right, "a face button: with a trigger held, an action")
	M.HoldTrigger("right", false)
	Wait(2.5)
	PadOnly("right", "let go 2.5 s ago")
	Wait(1.2)
	PadGroups(Faded, "3 s after letting go (and the fade)")
	M.HoldTrigger("left", true)
	Wait(0.3)
	PadOnly("left", "left trigger held")
	M.HoldTrigger("left", false)
	Wait(3.8)
	M.HoldTrigger("left", true)
	M.HoldTrigger("right", true)
	Wait(0.3)
	PadOnly("both", "both triggers held")
	M.HoldTrigger("left", false)
	M.HoldTrigger("right", false)
	Wait(3.8)
	PadGroups(Faded, "let go")
end)

Scenario("controller: a button with no trigger shows the top group; shoulder buttons the top group too", function()
	local ns = Boot({ before = function() M.UseGamepad(true) end })
	Wait(1)
	-- The top bar's face buttons are the game's own (Interact, Inspect, Back, Jump).
	for index = 5, 8 do
		M.PadButton(index)
		eq(M.padPressed.button:GetParent(), M.pad.TopBar.Right, "button " .. index .. " is one of the top bar's face buttons")
	end
	Wait(0.5)
	PadGroups(Faded, "Interact, Inspect, Back or Jump: nothing shows")
	M.PadButton(3)
	eq(M.padPressed.bar, M.pad.TopBar, "the game pressed the top bar")
	Wait(0.3)
	PadOnly("top", "a d-pad button")
	ok(string.find(ns.Fader.Why(), "shown after a key press: Controller Bars, no trigger", 1, true) ~= nil, "why: " .. ns.Fader.Why())
	Wait(3.5)
	PadGroups(Faded, "3 s after")
	M.HoldShoulder("left", true)
	Wait(0.3)
	PadOnly("top", "a shoulder button held: its target bar takes the top bar's place")
	Wait(5)
	PadOnly("top", "held 5 s: still")
	M.HoldShoulder("left", false)
	Wait(3.8)
	PadGroups(Faded, "let go")
	-- Held in a frame where the game says nothing: the next look still sees it.
	M.triggers.right = true
	M.PickActiveBar()
	Wait(0.3)
	PadOnly("right", "a trigger the hook did not see: the look finds it")
	M.triggers.right = false
	M.PickActiveBar()
	Wait(3.8)
	PadGroups(Faded, "and its release")
end)

Scenario("controller: a stance bar the game puts in the right group's place shows with that group", function()
	Boot({ before = function() M.UseGamepad(true) end })
	Wait(1)
	M.PadOverride("Right", true)
	M.HoldTrigger("right", true)
	eq(M.activeBar, M.pad.StanceBar, "the game chose the stance bar")
	Wait(0.3)
	PadOnly("right", "its group shows")
	M.HoldTrigger("right", false)
	Wait(3.5)
	M.PadOverride("Right", false)
	M.PadButton(1)
	eq(M.activeBar, M.pad.TopBar, "back in the top group's place")
	Wait(0.3)
	PadOnly("top", "a press")
	Wait(3.8)
	-- In the top bar's place, its face buttons are stances, not Jump and the like.
	M.PadOverride("Top", true)
	M.PadButton(7)
	eq(M.padPressed.bar, M.pad.StanceBar, "the stance bar pressed")
	Wait(0.3)
	PadOnly("top", "a face button of a stance bar in the top bar's place")
	M.PadOverride("Top", false)
end)

Scenario("controller: a class action button in its open flyout keeps the game's opacity", function()
	local ns = Boot({ before = function() M.UseGamepad(true) end })
	Wait(1)
	ok(M.pad.LeftClassAction:GetAlpha() == 0, "hidden with its group")
	M.OpenClassFlyout("Left", true)
	Wait(0.3)
	eq(M.pad.LeftClassAction:GetAlpha(), 1, "in the flyout: the game's own opacity")
	ok(PadHidden("right") and PadHidden("top"), "the rest stays hidden")
	M.OpenClassFlyout("Left", false)
	Wait(0.7)
	eq(M.pad.LeftClassAction:GetAlpha(), 0, "back in its place: hidden with its group")
	eq(#ClearViewDB.errors, 0, "no error")
end)

Scenario("controller: no controller in use: a trigger is not looked at (its press counts once)", function()
	local ns = Boot()
	Wait(1)
	M.HoldTrigger("right", true)
	Wait(0.3)
	eq(ns.Fader.Current("gamepad:right"), 1, "the press itself counts (the game hides the frame anyway)")
	Wait(4)
	eq(ns.Fader.Current("gamepad:right"), 0, "held, but the controller's bars are not on screen: not held up")
	M.HoldTrigger("right", false)
end)

Scenario("controller: Show on key press off: triggers and buttons bring nothing back", function()
	Boot({ before = function() M.UseGamepad(true) end })
	Wait(1)
	Slash("keys off")
	M.HoldTrigger("right", true)
	M.PadButton(1)
	Wait(0.5)
	PadGroups(Faded, "off")
	Slash("keys on")
	Wait(0.3)
	PadOnly("right", "on again, still held: its group shows")
	M.HoldTrigger("right", false)
	Wait(3.5)
end)

Scenario("controller: a client without the groups: the whole frame shows for any press", function()
	local ns = Boot({ before = function()
		M.UseGamepad(true)
		M.noPageUnit = true
	end, afterScreen = function()
		rawset(GamepadMainActionBarFrame, "PressActionButton", function() end)
	end })
	Wait(1)
	ok(Faded("GamepadMainActionBarFrame"), "hidden as one")
	M.PadButton(1)
	Wait(0.3)
	ok(Full("GamepadMainActionBarFrame"), "a press: shown")
	Wait(3.5)
	ok(Faded("GamepadMainActionBarFrame"), "and hidden again")
	M.noPageUnit = nil
end)

Scenario("keys: the game's functions missing, late, odd or failing: no error", function()
	local ns = Boot({ missing = { "PetActionBar", "StanceBar" }, before = function()
		M.UseGamepad(true)
		M.savedMode = GamepadMode
		GamepadMode = nil
		M.savedGetButton = GetActionButtonForID
		GetActionButtonForID = nil
	end })
	Wait(1)
	M.PressKey("ACTIONBUTTON1")
	Wait(0.3)
	ok(Full("MainActionBar"), "no GetActionButtonForID: Action Bar 1's keys show the main bar")
	MultiActionButtonDown("MultiBar5", 1)
	Wait(0.3)
	ok(Full("MultiBar5"), "bar 6")
	-- The controller's triggers come later (their addon loads after this one): hooked at the next rescan.
	GamepadMode = M.savedMode
	Wait(2.5)
	M.HoldTrigger("left", true)
	Wait(0.3)
	PadOnly("left", "GamepadMode made later: watched")
	M.HoldTrigger("left", false)
	Wait(3.8)
	-- A pet bar the game makes later: found and watched at the next rescan.
	M.missing.PetActionBar = nil
	M.GameFrame("PetActionBar")
	rawset(PetActionBar, "PetActionButtonDown", function(self) end)
	Wait(2.5)
	M.PressKey("BONUSACTIONBUTTON1")
	Wait(0.3)
	ok(Full("PetActionBar"), "a pet bar made later: its keys show it")
	-- A bar name the game hides: nothing, no error.
	MultiActionButtonDown(M.Secret("MultiBar6"), 1)
	-- The active bar cannot be read.
	rawset(M.pad.PageUnit, "GetActiveBar", function() error("no bar") end)
	M.PadButton(1)
	M.HoldTrigger("right", true)
	Wait(0.5)
	ok(Faded("MultiBar6"), "a hidden name: nothing")
	PadGroups(Faded, "no active bar: nothing shows")
	M.HoldTrigger("right", false)
	GetActionButtonForID = M.savedGetButton
	eq(#ClearViewDB.errors, 0, "no error")
end)

Scenario("keys: the settings window: Show on key press and its Hides after", function()
	local ns = Boot()
	local controls = Window(ns)
	ok(controls.keys ~= nil and controls.keyStay ~= nil, "a tick box and a choice of seconds")
	eq(controls.keys:GetChecked(), true, "ticked")
	local _, _, _, _, _, _, keyRows = ns.Options.Rows()
	eq(#keyRows, 1, "its Hides after row")
	eq(keyRows[1].title, "Hides after", "named")
	ok(string.find(keyRows[1].tooltip, "trigger", 1, true) ~= nil, "its tooltip names the controller's triggers")
	local keysRow = controls.keys:GetParent()
	ok(string.find(keysRow.tooltip, "only the group of buttons you are using", 1, true) ~= nil, "Show on key press explains the controller")
	eq(controls.keyStay.text, "3 s", "3 s")
	M.PickMenu(controls.keyStay, "5 s")
	eq(ns.settings.keyStay, 5, "picked 5 s")
	local labels = {}
	for _, r in ipairs(controls.keyStay.radios) do labels[#labels + 1] = r.text end
	eq(table.concat(labels, ","), "1 s,2 s,3 s,5 s,10 s", "the choices")
	controls.keys:Click()
	eq(ns.settings.keys, false, "unticked")
	ns.Options.Refresh()
	eq(keyRows[1].text.textColor[1], 0.5, "Hides after grey while it is off")
	Slash("keys on")
	ns.Options.Refresh()
	eq(controls.keys:GetChecked(), true, "the slash command ticks it")
	eq(keyRows[1].text.textColor[1], 1, "and Hides after white")
	LayoutFits(ns, "with the key rows")
	-- At the smallest size too.
	local _, buttons = ns.Options.Controls()
	M.DragResize(ClearViewOptions, buttons.resize, 100, 100)
	LayoutFits(ns, "the smallest window")
end)

Scenario("keys: the slash command", function()
	local ns = Boot()
	Slash("keys")
	ok(string.find(LastChat(), "Shown on key press: |cff40ff40on|r; hidden again 3 s after the last press.", 1, true) ~= nil, "says: " .. LastChat())
	Slash("keys stay 10")
	eq(ns.settings.keyStay, 10, "10 s")
	ok(string.find(LastChat(), "stays 10 s after the last press", 1, true) ~= nil, "said")
	Slash("keys stay 0")
	eq(ns.settings.keyStay, 10, "0 refused")
	ok(string.find(LastChat(), "/cv keys stay 3", 1, true) ~= nil, "and says what to type")
	Slash("keys stay soon")
	eq(ns.settings.keyStay, 10, "words refused")
	Slash("key off")
	eq(ns.settings.keys, false, "/cv key off")
	Slash("keys maybe")
	ok(string.find(LastChat(), "Use |cffffd100/cv keys on|r", 1, true) ~= nil, "an odd word: says what to type")
	local before = ChatCount("Shown on key press: |cffff4040off|r")
	Slash("status")
	eq(ChatCount("Shown on key press: |cffff4040off|r"), before + 1, "status has the line")
	Slash("help")
	ok(ChatCount("|cffffd100/cv keys on|r") >= 1, "help names it")
	Slash("reset")
	eq(ns.settings.keys, true, "reset: on")
	eq(ns.settings.keyStay, 3, "reset: 3 s")
	M.UseGamepad(true)
	M.PressKey("ACTIONBUTTON1")
	Slash("debug")
	ok(ChatCount("Keys: Main Bar (") == 1, "debug: the last press")
	ok(ChatCount("8 of 8 of the game's key functions watched") == 1, "debug: every key function watched")
	ok(ChatCount("Controller Bars, right trigger: captured") == 1, "debug: the controller's groups while one is used")
end)

Scenario("saved data: Show on key press and its seconds are repaired", function()
	local ns = Boot({ db = { welcomed = true, settings = { keys = "yes", keyStay = 0 } } })
	eq(ns.settings.keys, true, "not a yes or no: the default")
	eq(ns.settings.keyStay, 3, "0 is not a choice: the default")
	ns = Boot({ db = { welcomed = true, settings = { keys = false, keyStay = 7 } } })
	eq(ns.settings.keys, false, "kept")
	eq(ns.settings.keyStay, 3, "7 is not a choice")
	ns = Boot({ db = { welcomed = true, settings = { keyStay = 0 / 0 } } })
	eq(ns.settings.keyStay, 3, "NaN")
	ns = Boot({ db = { welcomed = true, settings = { keyStay = 10 } } })
	eq(ns.settings.keyStay, 10, "a choice is kept")
	ns = Boot({ db = { welcomed = true, settings = { hover = true } } })
	eq(ns.settings.keys, true, "an older account: on")
end)

-- ---------------------------------------------------------------------------
-- Hits and heals (1.3.0)
-- ---------------------------------------------------------------------------
-- The user (2026-12-08): "we'd like things to pop-back up from being hidden if
-- something is adjusting a stat such as health or mana for example. like if
-- you're out of combat but got regened by a healer or damaged by something but
-- not in combat things should pop back up as if they were hovered over." Then,
-- of "just the frame that shows the change" or "everything you've captured":
-- "yeah lets go with that first one".

local UNIT_FRAMES = { "PlayerFrame", "PetFrame" }
-- Only this unit frame shows (nil: neither); the action bars stay hidden.
local function OnlyFrame(name, msg)
	for _, other in ipairs(UNIT_FRAMES) do
		if other == name then
			ok(Full(other), msg .. ": " .. other .. " shows, alpha " .. tostring(A(other)))
		else
			ok(Faded(other), msg .. ": " .. other .. " stays hidden, alpha " .. tostring(A(other)))
		end
	end
	AllBars(Faded, msg .. ": the bars stay hidden")
end
local function BootHits(opts)
	local ns = Boot(opts)
	Slash("add player")
	Slash("add pet")
	Wait(1)
	return ns
end

Scenario("hits: a hit or heal out of combat shows the Player frame alone, until 5 s after the last one", function()
	local ns = BootHits()
	eq(ns.settings.hits, true, "on by default")
	eq(ns.settings.hitStay, 5, "5 s by default")
	OnlyFrame(nil, "at rest")
	M.Hit("player", "WOUND")
	M.Frame(0.05)
	ok(A("PlayerFrame") > 0, "on its way the next frame")
	Wait(0.3)
	OnlyFrame("PlayerFrame", "hit")
	ok(string.find(ns.Fader.Why(), "shown after a hit or heal: Player, 5 s more", 1, true) ~= nil, "why: " .. ns.Fader.Why())
	Wait(4.2)
	ok(Full("PlayerFrame"), "4.5 s after: still shown")
	M.Hit("player", "HEAL", { flags = "CRITICAL" })
	Wait(4.5)
	ok(Full("PlayerFrame"), "healed: 5 s from the heal")
	Wait(1.2)
	ok(Faded("PlayerFrame"), "5 s after the last one: hidden")
	eq(ns.Fader.Why(), "hidden", "why")
	M.Hit("player", "ENERGIZE")
	Wait(0.3)
	OnlyFrame("PlayerFrame", "given mana")
	Wait(5.5)
	OnlyFrame(nil, "and hidden again")
	M.Hit("pet", "WOUND")
	Wait(0.3)
	OnlyFrame("PetFrame", "the pet hit")
	ok(string.find(ns.Fader.Why(), "shown after a hit or heal: Pet Frame", 1, true) ~= nil, "why: " .. ns.Fader.Why())
	Wait(5.5)
	M.Hit("vehicle", "WOUND")
	Wait(0.3)
	OnlyFrame("PlayerFrame", "the vehicle you drive (the Player frame shows it)")
	Wait(5.5)
	M.Hit("player", "WOUND", { flags = "ABSORB", amount = 0 })
	Wait(0.3)
	ok(Full("PlayerFrame"), "a hit fully absorbed counts too (its amount is secret)")
	Wait(5.5)
	Slash("hits stay 2")
	M.Hit("player", "HEAL")
	Wait(1.8)
	ok(Full("PlayerFrame"), "2 s: shown")
	Wait(0.9)
	ok(Faded("PlayerFrame"), "2 s after (and the fade): hidden")
	Slash("hits stay 20")
	M.Hit("pet", "HEAL")
	Wait(18)
	ok(Full("PetFrame"), "20 s: shown 18 s after")
end)

Scenario("hits: a heal over time keeps the frame up between its ticks", function()
	local ns = BootHits()
	local lowest = 1
	for tick = 1, 5 do
		M.Hit("player", "HEAL")
		for i = 1, 30 do
			M.Frame(0.1)
			if tick > 1 or i > 10 then lowest = math.min(lowest, A("PlayerFrame")) end
		end
	end
	ok(lowest > 0.99 or ns.Fader.Current("player") == nil, "ticks every 3 s: never dims after the first, lowest " .. lowest)
	Wait(5.5)
	ok(Faded("PlayerFrame"), "the heal over: hidden")
end)

Scenario("hits: misses, other units, health and mana that come back on their own: nothing", function()
	local ns = BootHits()
	for _, kind in ipairs({ "MISS", "DODGE", "PARRY", "BLOCK", "RESIST", "IMMUNE", "EVADE", "DEFLECT", "REFLECT", "ABSORB", "INTERRUPT" }) do
		M.Hit("player", kind)
		M.Hit("pet", kind)
	end
	for _, unit in ipairs({ "target", "focus", "party1", "raid3", "nameplate4", "partypet1", "PLAYER" }) do
		M.Hit(unit, "WOUND")
		M.Hit(unit, "HEAL")
	end
	-- Regeneration: the bars change, the game says only whose.
	for _ = 1, 5 do
		M.Fire("UNIT_HEALTH", "player")
		M.Fire("UNIT_POWER_UPDATE", "player", "MANA")
		M.Fire("UNIT_POWER_FREQUENT", "pet", "FOCUS")
		M.Fire("UNIT_HEAL_PREDICTION", "player")
		Wait(0.2)
	end
	-- Odd payloads: secret words, missing ones, numbers.
	M.Hit("player", "WOUND", { secretUnit = true })
	M.Hit("player", "HEAL", { secretKind = true })
	M.Fire("UNIT_COMBAT")
	M.Fire("UNIT_COMBAT", "player")
	M.Fire("UNIT_COMBAT", 1, 2, 3, 4, 5)
	M.Fire("UNIT_COMBAT", {}, "WOUND")
	Wait(0.5)
	OnlyFrame(nil, "nothing that counts")
	eq(ns.Fader.Why(), "hidden", "why")
	local _, seen = ns.Moments.HitInfo()
	eq(seen, 24, "counted for /cv debug: the 24 on you or your pet (misses, odd words), nothing else")
end)

Scenario("hits: in combat they bring nothing back, and a fight forgets those before it", function()
	local ns = BootHits()
	Slash("combat off")
	M.EnterCombat()
	Wait(0.7)
	OnlyFrame(nil, "in combat, Show in combat off")
	M.Hit("player", "WOUND")
	M.Hit("pet", "HEAL")
	Wait(0.5)
	OnlyFrame(nil, "a hit in combat")
	M.LeaveCombat()
	Wait(0.7)
	OnlyFrame(nil, "the fight over: the hits in it do not count")
	M.EnterCombat()
	Wait(0.3)
	M.Hit("player", "HEAL")
	M.LeaveCombat()
	Wait(0.5)
	ok(Faded("PlayerFrame"), "a heal in the very last moment of a fight does not count either")
	M.Hit("player", "HEAL")
	Wait(0.5)
	ok(Full("PlayerFrame"), "a heal after it: shown")
	M.EnterCombat()
	Wait(0.7)
	ok(Faded("PlayerFrame"), "a fight starts: hidden (Show in combat off)")
	M.LeaveCombat()
	Wait(0.7)
	ok(Faded("PlayerFrame"), "and over within 5 s of the heal: the heal before it is forgotten")
	Slash("combat on")
	M.EnterCombat()
	M.Hit("pet", "WOUND")
	Wait(0.7)
	ok(Full("PlayerFrame") and Full("PetFrame"), "Show in combat on: everything shows in combat")
	M.LeaveCombat()
	Wait(0.7)
	OnlyFrame(nil, "after it (no After a fight): hidden, the hit in the fight forgotten")
	Slash("combat stay 5")
	M.EnterCombat()
	M.LeaveCombat()
	Wait(2)
	M.Hit("player", "WOUND")
	Wait(0.5)
	ok(Full("PlayerFrame"), "After a fight: shown")
	Wait(3.5)
	ok(Full("PlayerFrame") and Faded("PetFrame"), "the fight's time over: the hit's time holds the Player frame alone: "
		.. tostring(A("PlayerFrame")) .. ", " .. tostring(A("PetFrame")))
end)

Scenario("hits: not captured, hiding off, Show on hit or heal off, the test: nothing, and not kept for later", function()
	local ns = Boot()
	Wait(1)
	eq(ns.Fader.Current("player"), nil, "not captured by default: the game's")
	M.Hit("player", "WOUND")
	Slash("add player")
	Wait(0.7)
	ok(Faded("PlayerFrame"), "captured just after a hit: the hit before does not count")
	Slash("remove player")
	M.Hit("player", "WOUND")
	Slash("add player")
	Wait(0.7)
	ok(Faded("PlayerFrame"), "a hit while it was let go does not count")
	M.Hit("player", "WOUND")
	Wait(0.3)
	ok(Full("PlayerFrame"), "a hit: shown")
	Slash("remove player")
	Slash("add player")
	Wait(0.7)
	ok(Faded("PlayerFrame"), "let go and captured again at once: hidden, the hit forgotten")
	M.Hit("player", "WOUND")
	Slash("off")
	Slash("on")
	Wait(0.7)
	ok(Faded("PlayerFrame"), "hiding off and on again at once: the hit forgotten")
	Slash("off")
	M.Hit("player", "HEAL")
	Wait(0.5)
	eq(ns.Fader.Current("player"), nil, "hiding off: the game's")
	Slash("on")
	Wait(0.7)
	ok(Faded("PlayerFrame"), "a heal while hiding was off does not count once it is on")
	Slash("hits off")
	eq(ns.settings.hits, false, "turned off")
	M.Hit("player", "WOUND")
	Wait(0.5)
	ok(Faded("PlayerFrame"), "off: a hit shows nothing")
	M.Hit("player", "WOUND")
	Slash("hits on")
	Wait(0.5)
	ok(Faded("PlayerFrame"), "a hit while it was off, turned on at once: does not count")
	Slash("hits off")
	Slash("hits on")
	Wait(0.5)
	ok(Faded("PlayerFrame"), "turned on again: the hit from before does not count")
	M.Hit("player", "WOUND")
	Wait(0.5)
	ok(Full("PlayerFrame"), "on: shown")
	Slash("hits off")
	Wait(0.7)
	ok(Faded("PlayerFrame"), "turned off while shown: hides")
	M.Hit("player", "WOUND")
	Wait(0.3)
	Slash("hits off")
	Slash("hits on")
	Wait(0.7)
	ok(Faded("PlayerFrame"), "off and on again at once: the hit before is forgotten")
	-- The test: what happens to you does not show in it.
	Slash("test")
	M.Hit("player", "WOUND")
	Wait(0.5)
	ok(Faded("PlayerFrame"), "a hit in the test: still hidden")
	M.Hover(PlayerFrame)
	Wait(0.3)
	ok(Full("PlayerFrame"), "(the pointer, what you do, still shows it in the test)")
	M.Unhover()
	Wait(3)
	ok(Faded("PlayerFrame"), "and hides again in the test")
	Slash("test")
	Wait(0.5)
	ok(Full("PlayerFrame"), "the test stopped within 5 s of the hit: the hit's time shows it")
end)

Scenario("hits: the settings window: Show on hit or heal and its Hides after", function()
	local ns = Boot()
	local controls = Window(ns)
	ok(controls.hits ~= nil and controls.hitStay ~= nil, "a tick box and a choice of seconds")
	eq(controls.hits:GetChecked(), true, "ticked")
	local _, _, _, _, _, _, _, hitRows = ns.Options.Rows()
	eq(#hitRows, 2, "two rows")
	eq(hitRows[1].title, "Show on hit or heal", "named")
	eq(hitRows[2].title, "Hides after", "and its Hides after")
	eq(controls.hits:GetParent(), hitRows[1], "the box in its row")
	ok(string.find(hitRows[1].tooltip, "Player frame", 1, true) ~= nil and string.find(hitRows[1].tooltip, "Pet Frame", 1, true) ~= nil,
		"its tooltip names the two frames")
	ok(string.find(hitRows[1].tooltip, "come back on their own do not count", 1, true) ~= nil, "and says regeneration does not count")
	ok(string.find(hitRows[2].tooltip, "blink", 1, true) ~= nil, "Hides after: why not too short")
	eq(controls.hitStay.text, "5 s", "5 s")
	local labels = {}
	for _, r in ipairs(controls.hitStay.radios) do labels[#labels + 1] = r.text end
	eq(table.concat(labels, ","), "2 s,3 s,5 s,10 s,20 s", "the choices")
	M.PickMenu(controls.hitStay, "10 s")
	eq(ns.settings.hitStay, 10, "picked 10 s")
	-- Neither frame captured (as it comes): both rows grey, and the tooltip says why.
	ns.Options.Refresh()
	eq(hitRows[1].text.textColor[1], 0.5, "grey while neither frame is captured")
	eq(hitRows[2].text.textColor[1], 0.5, "its Hides after too")
	M.Hover(hitRows[1])
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "Neither Player nor Pet Frame is captured", 1, true) ~= nil, "the tooltip says why: " .. Tooltip())
	M.Unhover()
	ns.Options.UpdateHover()
	local partRows = ns.Options.Rows()
	partRows.pet.check:Click()
	eq(Captured("pet"), true, "the Pet Frame captured from the list")
	eq(hitRows[1].text.textColor[1], 1, "white once one is")
	eq(hitRows[2].text.textColor[1], 1, "its Hides after too")
	controls.hits:Click()
	eq(ns.settings.hits, false, "unticked")
	eq(hitRows[1].text.textColor[1], 1, "the box's row stays white")
	eq(hitRows[2].text.textColor[1], 0.5, "Hides after grey while it is off")
	M.Hover(hitRows[2])
	ns.Options.UpdateHover()
	ok(string.find(Tooltip(), "Show on hit or heal is off", 1, true) ~= nil, "its tooltip says why: " .. Tooltip())
	M.Unhover()
	ns.Options.UpdateHover()
	Slash("hits on")
	eq(controls.hits:GetChecked(), true, "the slash command ticks it")
	eq(hitRows[2].text.textColor[1], 1, "and Hides after white")
	LayoutFits(ns, "with the hit rows")
	local _, buttons = ns.Options.Controls()
	M.DragResize(ClearViewOptions, buttons.resize, 100, 100)
	LayoutFits(ns, "the smallest window")
	local used, room = ns.Options.Layout()
	ok(used[3] + 6 <= room and used[3] + 6 + 20 > room, string.format("the smallest height is no taller than it needs: %d of %d", used[3], room))
end)

Scenario("hits: the legacy client's window has them too", function()
	local ns = Boot({ before = function() M.UseLegacyClient() end })
	local controls = Window(ns)
	ok(controls.hits ~= nil and controls.hitStay ~= nil, "a box and a button")
	eq(controls.hitStay:GetText(), "5 s", "the button says 5 s")
	controls.hitStay:Click()
	eq(ns.settings.hitStay, 10, "a click: the next choice")
	eq(controls.hitStay:GetText(), "10 s", "and says so")
	ns.SetHitStay(20)
	controls.hitStay:Click()
	eq(ns.settings.hitStay, 2, "after the last: the first")
	LayoutFits(ns, "legacy")
end)

Scenario("hits: the slash command", function()
	local ns = Boot()
	Slash("hits")
	ok(string.find(LastChat(), "Shown on hit or heal: |cff40ff40on|r; hidden again 5 s after the last one.", 1, true) ~= nil, "says: " .. LastChat())
	Slash("hits stay 10")
	eq(ns.settings.hitStay, 10, "10 s")
	ok(string.find(LastChat(), "stays 10 s after the last hit or heal", 1, true) ~= nil, "said")
	Slash("hits stay 0")
	eq(ns.settings.hitStay, 10, "0 refused")
	ok(string.find(LastChat(), "/cv hits stay 5", 1, true) ~= nil and string.find(LastChat(), "(2, 3, 5, 10 or 20)", 1, true) ~= nil, "and says what to type")
	Slash("hits stay soon")
	eq(ns.settings.hitStay, 10, "words refused")
	Slash("heal off")
	eq(ns.settings.hits, false, "/cv heal off")
	Slash("hit on")
	eq(ns.settings.hits, true, "/cv hit on")
	ok(string.find(LastChat(), "/cv add player", 1, true) ~= nil, "nothing captured: says how to capture the frames")
	Slash("add pet")
	Slash("heals off")
	Slash("hits on")
	ok(string.find(LastChat(), "/cv add player", 1, true) == nil, "the Pet Frame captured: no such note")
	Slash("hits maybe")
	ok(string.find(LastChat(), "Use |cffffd100/cv hits on|r", 1, true) ~= nil, "an odd word: says what to type")
	Slash("hits |cffff0000x")
	ok(string.find(LastChat(), "|cffff0000", 1, true) == nil, "no color code echoed")
	local before = ChatCount("Shown on hit or heal: |cff40ff40on|r")
	Slash("status")
	eq(ChatCount("Shown on hit or heal: |cff40ff40on|r"), before + 1, "status has the line")
	Slash("help")
	ok(ChatCount("|cffffd100/cv hits on|r") >= 1, "help names it")
	Slash("reset")
	eq(ns.settings.hits, true, "reset: on")
	eq(ns.settings.hitStay, 5, "reset: 5 s")
	Slash("add player")
	Wait(1)
	M.Hit("player", "HEAL")
	M.Hit("player", "MISS")
	M.Hit("target", "WOUND")
	Slash("debug")
	ok(ChatCount("Hits: Player (heal, ") == 1, "debug: the last heal")
	ok(ChatCount("2 seen for you or your pet since login") == 1, "debug: how many the game told of")
	ok(ChatCount("Shown on hit or heal: |cff40ff40on|r; hidden again 5 s after the last one.") >= 2, "debug: the setting")
end)

Scenario("saved data: Show on hit or heal and its seconds are repaired", function()
	local ns = Boot({ db = { welcomed = true, settings = { hits = 1, hitStay = 0 } } })
	eq(ns.settings.hits, true, "not a yes or no: the default")
	eq(ns.settings.hitStay, 5, "0 is not a choice: the default")
	ns = Boot({ db = { welcomed = true, settings = { hits = false, hitStay = 7 } } })
	eq(ns.settings.hits, false, "kept")
	eq(ns.settings.hitStay, 5, "7 is not a choice")
	ns = Boot({ db = { welcomed = true, settings = { hitStay = 0 / 0 } } })
	eq(ns.settings.hitStay, 5, "NaN")
	ns = Boot({ db = { welcomed = true, settings = { hitStay = 20 } } })
	eq(ns.settings.hitStay, 20, "a choice is kept")
	ns = Boot({ db = { welcomed = true, settings = { keys = true, keyStay = 3 } } })
	eq(ns.settings.hits, true, "an older account: on")
	eq(ns.settings.hitStay, 5, "and 5 s")
	ns = Boot({ db = { welcomed = true, window = { height = 600 } } })
	eq(ClearViewDB.window.height, 630, "a height kept from 1.2.0's smallest is raised to the new smallest")
end)

-- ---------------------------------------------------------------------------
-- Settings for all characters, or this character only
-- ---------------------------------------------------------------------------

local ME = "Testchar - Testrealm"
local function Login(name, realm)
	M.character = { name = name or "Testchar", realm = realm or "Testrealm" }
end

Scenario("characters: shared by default; one character takes its own, starting from the shared ones", function()
	Login()
	local ns = Boot({ db = { welcomed = true } })
	eq(ns.OwnSettings(), false, "shared by default")
	eq(next(ClearViewDB.characters), nil, "no character has anything of its own yet")
	ns.SetFlag("combat", false)
	ns.SetCaptured("player", true)
	Wait(1)
	ok(Faded("MainActionBar"), "the shared settings hide the bars")
	Slash("profile character")
	eq(ns.OwnSettings(), true, "own")
	local mine = ClearViewDB.characters[ME]
	ok(mine ~= nil and mine.own == true, "saved under the character's name and realm")
	eq(mine.settings.combat, false, "started as a copy of the shared settings")
	eq(mine.captured.player, true, "and of what is captured")
	ok(mine.settings ~= ClearViewDB.settings and mine.captured ~= ClearViewDB.captured and mine.minimap ~= ClearViewDB.minimap,
		"a copy, not the same tables")
	Wait(1)
	ok(Faded("MainActionBar"), "nothing changes on screen when taking them")
	ok(string.find(LastChat(), "starting from the shared ones", 1, true) ~= nil, "says where they came from")
	Slash("remove bars")
	ns.SetFlag("combat", true)
	Wait(1)
	ok(Full("MainActionBar"), "its own: the bars let go show")
	eq(ClearViewDB.captured.main, true, "the shared ones still capture the bars")
	eq(ClearViewDB.settings.combat, false, "and keep their own combat setting")
	eq(mine.captured.main, false, "its own let them go")

	-- A reload: the same character keeps its own.
	ns = Boot({ db = ClearViewDB })
	eq(ns.OwnSettings(), true, "own after a reload")
	eq(ns.settings.combat, true, "its own setting")
	Wait(1)
	ok(Full("MainActionBar"), "its own after a reload: the bars show")

	-- Another character on the same account: the shared ones.
	Login("Alt", "Testrealm")
	ns = Boot({ db = ClearViewDB })
	eq(ns.OwnSettings(), false, "another character: shared")
	eq(ns.settings.combat, false, "the shared setting")
	ok(ns.profile.captured == ClearViewDB.captured, "the shared captures")
	eq(ClearViewDB.characters["Alt - Testrealm"], nil, "nothing saved for a character that did not ask")
	-- The same name on another realm is another character.
	Login("Testchar", "Otherrealm")
	ns = Boot({ db = ClearViewDB })
	eq(ns.OwnSettings(), false, "same name, another realm: shared")

	-- Back to the first: its own; then back to the shared ones, keeping its own.
	Login()
	ns = Boot({ db = ClearViewDB })
	eq(ns.OwnSettings(), true, "the first character again: own")
	Slash("profile all")
	eq(ns.OwnSettings(), false, "shared again")
	mine = ClearViewDB.characters[ME]
	eq(mine.own, nil, "no longer in use")
	eq(mine.captured.main, false, "but kept")
	ok(string.find(LastChat(), "Its own are kept", 1, true) ~= nil, "says they are kept")
	ok(ns.profile.captured == ClearViewDB.captured, "the shared captures in use again")
	Slash("profile character")
	eq(ns.settings.combat, true, "taken again: the kept ones, not a new copy")
	eq(ClearViewDB.characters[ME].captured.main, false, "the kept captures")
	ok(ns.profile.captured == ClearViewDB.characters[ME].captured, "in use")
end)

Scenario("characters: the minimap button follows the settings in use", function()
	Login()
	local ns = Boot({ db = { welcomed = true, minimap = { angle = 200 }, characters = {
		[ME] = { own = true, settings = {}, captured = {}, minimap = { angle = 40, hide = true } } } } })
	eq(ns.OwnSettings(), true, "own")
	ok(ns.button.settings == ClearViewDB.characters[ME].minimap, "the button keeps its place in this character's settings")
	eq(ns.button:IsShown(), false, "hidden in its own")
	local ownPoint = { ns.button:GetPoint(1) }
	Slash("profile all")
	ok(ns.button.settings == ClearViewDB.minimap, "the shared place")
	eq(ns.button:IsShown(), true, "shown in the shared ones")
	local sharedPoint = { ns.button:GetPoint(1) }
	ok(ownPoint[4] ~= sharedPoint[4] or ownPoint[5] ~= sharedPoint[5], "moved to the shared place")
	eq(ClearViewDB.characters[ME].minimap.hide, true, "its own stays hidden for next time")
	Slash("minimap off")
	eq(ClearViewDB.minimap.hide, true, "hiding it now hides the shared one")
	Slash("profile character")
	eq(ns.button:IsShown(), false, "own: hidden")
	Slash("minimap on")
	eq(ClearViewDB.characters[ME].minimap.hide, false, "showing it changes its own")
	eq(ClearViewDB.minimap.hide, true, "not the shared one")
end)

Scenario("characters: reset puts back only the settings in use", function()
	Login()
	local ns = Boot({ db = { welcomed = true, settings = { combat = false, hoverStay = 10 } } })
	Slash("profile character")
	Slash("remove all")
	Slash("reset")
	eq(ns.OwnSettings(), true, "still its own")
	eq(ns.settings.combat, true, "its own back to how they came")
	eq(ClearViewDB.characters[ME].captured.main, true, "its captures too")
	eq(ClearViewDB.settings.combat, false, "the shared ones untouched")
	eq(ClearViewDB.settings.hoverStay, 10, "all of them")
	ok(string.find(LastChat(), "This character's own settings", 1, true) ~= nil, "says whose")
	Slash("profile all")
	Slash("reset")
	eq(ClearViewDB.settings.combat, true, "shared: the shared ones back")
	ok(string.find(LastChat(), "This character's own", 1, true) == nil, "nothing about its own")
end)

Scenario("characters: /cv profile", function()
	Login()
	local ns = Boot({ db = { welcomed = true } })
	Slash("profile")
	ok(string.find(LastChat(), "Settings: shared by all characters.", 1, true) ~= nil, "says whose")
	ok(string.find(LastChat(), "/cv profile character", 1, true) ~= nil, "and how to change it")
	for _, words in ipairs({ "this character", "Character", "me", "own", "char" }) do
		Slash("profile all")
		Slash("profile " .. words)
		eq(ns.OwnSettings(), true, "\"" .. words .. "\": its own")
	end
	for _, words in ipairs({ "all characters", "shared", "ALL", "account" }) do
		Slash("profile character")
		Slash("profile " .. words)
		eq(ns.OwnSettings(), false, "\"" .. words .. "\": shared")
	end
	Slash("profile maybe|cffff0000")
	eq(ns.OwnSettings(), false, "a refusal changes nothing")
	ok(string.find(LastChat(), "/cv profile all", 1, true) ~= nil, "says what to type")
	Slash("profiles character")
	eq(ns.OwnSettings(), true, "profiles works too")
	ok(string.find(LastChat(), "Testchar - Testrealm", 1, true) ~= nil, "names the character")
	Slash("profile character")
	ok(string.find(LastChat(), "starting from", 1, true) == nil, "already its own: nothing about a copy")
	local before = ChatCount("Settings: this character's own (Testchar - Testrealm).")
	Slash("status")
	eq(ChatCount("Settings: this character's own (Testchar - Testrealm)."), before + 1, "status says whose")
	Slash("debug")
	ok(ChatCount("1 with their own settings") == 1, "debug counts them")
	Slash("help")
	ok(ChatCount("/cv profile all") >= 1 and ChatCount("this character's own") >= 1, "help lists it")
end)

Scenario("characters: the name not known yet", function()
	Login()
	M.character.nameUnknown = true
	local ns = Boot({ db = { welcomed = true, settings = { combat = false }, characters = {
		[ME] = { own = true, settings = { combat = true } } } } })
	eq(ns.OwnSettings(), false, "the shared ones until the game says who is playing")
	Slash("profile character")
	ok(string.find(LastChat(), "has not said this character's name yet", 1, true) ~= nil, "a refusal says why")
	eq(ns.OwnSettings(), false, "and changes nothing")
	M.character.nameUnknown = nil
	Wait(3)
	eq(ns.OwnSettings(), true, "a moment after login its own are taken")
	eq(ns.settings.combat, true, "its own setting")
	-- A secret name (as in some places) counts as not known; nothing breaks.
	Login()
	M.character.nameSecret = true
	ns = Boot({ db = ClearViewDB })
	eq(ns.OwnSettings(), false, "secret: shared")
	Slash("profile character")
	eq(ns.OwnSettings(), false, "secret: refused")
	M.character.nameSecret = nil
	-- A realm not known yet either.
	Login()
	M.character.noRealm = true
	ns = Boot({ db = ClearViewDB })
	eq(ns.OwnSettings(), false, "no realm: shared")
	Slash("profile character")
	eq(ns.OwnSettings(), false, "no realm: refused")
	eq(ClearViewDB.characters["Testchar - "], nil, "nothing saved under a name without its realm")
	Login()
	M.character.nameEmpty = true
	ns = Boot({ db = ClearViewDB })
	Slash("profile character")
	eq(ns.OwnSettings(), false, "an empty name: refused")
	eq(ClearViewDB.characters[" - Testrealm"], nil, "nothing saved without a name")
	-- Not known when the addon loads, known at login: its own at once.
	Login()
	M.character.nameUnknown = true
	ClearViewDB = { welcomed = true, characters = { [ME] = { own = true, settings = { combat = false } } } }
	M.BuildScreen()
	ns = M.LoadAddon(ADDON_NAME, ADDON_FILES)
	M.Fire("ADDON_LOADED", ADDON_NAME)
	eq(ns.OwnSettings(), false, "at load: not known, shared")
	M.character.nameUnknown = nil
	M.Fire("PLAYER_LOGIN")
	eq(ns.OwnSettings(), true, "at login: its own, at once")
	eq(ns.settings.combat, false, "its own setting")
	Login()
end)

Scenario("characters: saved data repaired", function()
	Login()
	local ns = Boot({ db = { welcomed = true, characters = "x" } })
	eq(type(ClearViewDB.characters), "table", "not a table: an empty list")
	eq(ns.OwnSettings(), false, "shared")
	ns = Boot({ db = { welcomed = true, settings = { combat = false }, captured = { player = true }, characters = {
		[5] = { own = true, settings = {} },
		[""] = { own = true, settings = {} },
		["A - R"] = "x",
		["B - R"] = { own = 1 },
		[ME] = { own = true, junk = 1 },
		["D - R"] = { own = true, settings = { combat = "x", hoverStay = 7, nonsense = 1 }, captured = { main = 3, nothing = true },
			minimap = { angle = 0 / 0, hide = "yes" } },
		["E - R"] = { settings = { hover = false } },
	} } })
	local c = ClearViewDB.characters
	eq(c[5], nil, "a key that is not a name: dropped")
	eq(c[""], nil, "an empty name: dropped")
	eq(c["A - R"], nil, "not a table: dropped")
	eq(c["B - R"], nil, "not own, nothing kept: dropped")
	eq(c[ME].junk, nil, "unknown keys dropped")
	eq(c[ME].settings.combat, false, "own but lost: a copy of the shared ones")
	eq(c[ME].captured.player, true, "and of their captures")
	eq(ns.OwnSettings(), true, "and in use")
	local d = c["D - R"]
	eq(d.settings.combat, true, "a wrong kind: the default")
	eq(d.settings.hoverStay, 2, "not a choice: the default")
	eq(d.settings.nonsense, nil, "unknown settings dropped")
	eq(d.captured.main, true, "not a yes or no: as it comes")
	eq(d.captured.nothing, nil, "unknown parts dropped")
	eq(d.minimap.angle, 285, "NaN angle: the default")
	eq(d.minimap.hide, false, "hide: a yes or no")
	eq(c["E - R"].own, nil, "kept, not in use")
	eq(c["E - R"].settings.hover, false, "kept settings kept")
	eq(c["E - R"].captured.main, true, "and made whole")
	-- An older file (1.3.0): no characters at all.
	ns = Boot({ db = { welcomed = true, schema = 1, settings = { combat = false }, captured = { main = false } } })
	eq(ns.OwnSettings(), false, "an older file: shared")
	eq(ns.settings.combat, false, "its settings kept")
	eq(ClearViewDB.captured.main, false, "and its captures")
end)

Scenario("characters: Settings for in the window", function()
	Login()
	local ns = Boot({ db = { welcomed = true, settings = { hover = false } } })
	local controls, buttons = Window(ns)
	local profile = controls.profile
	ok(profile ~= nil, "a Settings for choice")
	eq(profile.text, "All characters", "shows All characters")
	eq(ns.Options.Texts().profile:GetText(), "Settings for", "its name")
	M.PickMenu(profile, "This character")
	eq(ns.OwnSettings(), true, "picking This character gives it its own")
	eq(profile.text, "This character", "and says so")
	controls.hover:Click()
	eq(ClearViewDB.characters[ME].settings.hover, true, "the window changes its own")
	eq(ClearViewDB.settings.hover, false, "not the shared ones")
	ok(controls.hover:GetChecked() == true, "and shows its own")
	M.PickMenu(profile, "All characters")
	eq(ns.OwnSettings(), false, "back to the shared ones")
	ok(controls.hover:GetChecked() == false, "the window shows the shared ones at once")
	Slash("profile character")
	eq(profile.text, "This character", "follows the slash command")
	buttons.profileHover:GetScript("OnEnter")(buttons.profileHover)
	local tip = Tooltip()
	ok(string.find(tip, "Testchar - Testrealm", 1, true) ~= nil, "the tooltip names the character")
	ok(string.find(tip, "start as a copy", 1, true) ~= nil, "and says how it starts")
	buttons.profileHover:GetScript("OnLeave")(buttons.profileHover)
	-- An older client: a button that switches between the two.
	Login()
	ns = Boot({ db = { welcomed = true }, before = M.UseLegacyClient })
	controls = Window(ns)
	eq(controls.profile:GetText(), "All characters", "older client: says All characters")
	controls.profile:Click()
	eq(ns.OwnSettings(), true, "a click gives it its own")
	eq(controls.profile:GetText(), "This character", "and says so")
	controls.profile:Click()
	eq(ns.OwnSettings(), false, "another click: shared")
end)

-- ---------------------------------------------------------------------------
-- Soak: random steps, checked against what should show
-- ---------------------------------------------------------------------------

local function Rng(seed)
	local state = seed
	return function(n)
		state = (state * 1103515245 + 12345) % 2147483648
		return math.floor(state / 65536) % n + 1 -- the high bits: the low ones alternate
	end
end


-- What is captured in the settings in use (the soak switches between the
-- shared settings and the character's own).
local soakNs
local function SoakCaptured()
	return soakNs and soakNs.profile.captured or ClearViewDB.captured
end

-- The chat as the doc describes it, kept by the test from what it sent: when
-- you stopped typing, and the last player's and game's message that the addon
-- can see (in a watched window, the combat log aside, once the chat has been
-- captured).
local function ChatModel()
	local c = { everCaptured = false }
	function c.Note()
		c.everCaptured = c.everCaptured or SoakCaptured().chatwindows or SoakCaptured().chatbuttons
	end
	function c.OnLine(frame, how, chatType)
		c.Note()
		if not c.everCaptured or frame == _G.ChatFrame2 then return end
		if how ~= "none" and chatType and PLAYER_CHAT[chatType] then
			c.player = M.now
		else
			c.game = M.now
		end
	end
	-- When the chat settings stop holding the chat up (nil: nothing holds it).
	function c.HeldUntil(s)
		local last
		local function Consider(on, at)
			if on and at and (not last or at + s.chatStay > last) then last = at + s.chatStay end
		end
		Consider(s.chatTyping, c.typedEnd)
		Consider(s.chatPlayers, c.player)
		Consider(s.chatGame, c.game)
		return last
	end
	return c
end

-- Whether the pointer is on a part, as the doc says: one of its frames is on
-- screen, and what has the mouse is that frame or lies inside it; or nothing
-- but the world has the mouse and the pointer is inside the frame.
local function PointerOn(element)
	local focus = M.focus
	if focus == nil then focus = M.mouseOver end
	if focus == WorldFrame then focus = nil end
	for _, frame in ipairs(element.found) do
		-- (A controller group's frames are the page unit's and the controller
		-- frame's own: one the game has just moved away is not, whatever the
		-- addon found before its next look.)
		local moved = element.part and frame.parent ~= M.pad.PageUnit and frame.parent ~= GamepadMainActionBarFrame
		if frame:IsVisible() and not moved then
			if focus then
				local f = focus
				while f do
					if f == frame then return true end
					f = f.parent
				end
			elseif frame:IsMouseOver() then
				return true
			end
		end
	end
	return false
end

-- The pointer as the doc describes it, kept by the test: for each captured
-- part while hiding is on or a test runs, whether the pointer is on it and
-- when it left (forgotten when the part is let go, or hiding is off).
local function PointerModel()
	local p = { state = {} }
	function p.Update(active)
		for _, element in ipairs(M.ns.Elements.Units()) do
			local key = element.key
			if not active or not SoakCaptured()[(element.part or element).key] then
				p.state[key] = nil
			elseif PointerOn(element) then
				p.state[key] = { over = true }
			elseif p.state[key] and p.state[key].over then
				p.state[key] = { leftAt = M.now }
			end
		end
	end
	function p.Holds(key, s)
		local rec = p.state[key]
		if not rec or not s.hover then return false end
		return rec.over or (rec.leftAt ~= nil and M.now < rec.leftAt + s.hoverStay)
	end
	-- When the holds after the pointer left end.
	function p.Ends(s)
		local ends = {}
		for _, rec in pairs(p.state) do
			if rec.leftAt then ends[#ends + 1] = rec.leftAt + s.hoverStay end
		end
		return ends
	end
	return p
end

-- Key presses as the doc describes them, kept by the test from what it
-- pressed: a press on a captured bar (Show on key press ticked, while hiding
-- is on or a test runs) shows it until "Hides after" after; with a controller,
-- the group of the bar the game pressed, and while a trigger or shoulder
-- button is held (and the controller's frame is on screen), the group of the
-- bar the game has chosen, until "Hides after" after the release. A
-- controller group used ends the other groups' time. Forgotten for parts let
-- go, while hiding is off and no test runs, and while Show on key press is off.
local function KeysModel()
	local k = { at = {}, held = nil }
	local MULTI = { "bar2", "bar3", "bar4", "bar5", "bar6", "bar7", "bar8" }
	local ANCHORS = { top = "TopAnchor", left = "LeftAnchor", right = "RightAnchor", both = "BottomAnchor" }
	-- The controller's group a bar of the game sits in.
	local function GroupOf(bar)
		for side, label in pairs(ANCHORS) do
			if bar and bar.parent == M.pad[label] then return "gamepad:" .. side end
		end
	end
	local function PartKey(key) return string.match(key, "^(%w+)") end
	local function Counts(key, testing)
		local s = M.ns.settings
		return s.keys and (s.enabled or testing) and SoakCaptured()[PartKey(key)] == true
	end
	local function Note(key)
		if PartKey(key) == "gamepad" then
			for other in pairs(k.at) do
				if PartKey(other) == "gamepad" then k.at[other] = nil end
			end
		end
		k.at[key] = M.now
	end
	local function Press(key, testing)
		if key and Counts(key, testing) then Note(key) end
	end
	-- A keyboard key, by its binding.
	function k.Command(command, testing)
		local key
		if string.match(command, "^ACTIONBUTTON") then
			key = not M.override and "main" or nil
		elseif string.match(command, "^MULTIACTIONBAR") then
			key = MULTI[tonumber(string.match(command, "^MULTIACTIONBAR(%d)"))]
		elseif string.match(command, "^BONUS") then
			key = "petbar"
		else
			key = "stance"
		end
		Press(key, testing)
	end
	-- A controller's button, or a trigger or shoulder button going down: the
	-- bar the game has chosen.
	function k.Pad(testing, index)
		if index and index >= 5 and M.activeBar == M.pad.TopBar then return end -- Interact, Inspect, Back, Jump
		Press(GroupOf(M.activeBar), testing)
	end
	-- After each step: the hold, and what is forgotten.
	function k.Update(testing)
		local s = M.ns.settings
		local held
		if s.keys and (s.enabled or testing) and GamepadMainActionBarFrame:IsVisible()
			and (M.triggers.left or M.triggers.right or M.shoulders.left or M.shoulders.right) then
			local key = GroupOf(M.activeBar)
			if key and Counts(key, testing) then held = key end
		end
		if k.held and k.held ~= held then k.at[k.held] = M.now end
		if held then Note(held) end
		k.held = held
		for key in pairs(k.at) do
			if not Counts(key, testing) then k.at[key] = nil end
		end
	end
	function k.Holds(key, s)
		if not s.keys then return false end
		if k.held == key then return true end
		local at = k.at[key]
		return at ~= nil and M.now < at + s.keyStay
	end
	function k.Ends(s)
		local ends = {}
		for _, at in pairs(k.at) do ends[#ends + 1] = at + s.keyStay end
		return ends
	end
	return k
end

-- Hits and heals as the doc describes them, kept by the test from what it
-- sent: a hit, a heal or power gained (WOUND, HEAL, ENERGIZE) on you or the
-- vehicle you drive (the Player frame) or on your pet (the Pet Frame), out of
-- combat, while hiding is on or a test runs, with Show on hit or heal ticked
-- and that frame captured, shows it until "Hides after" after; never during
-- the test, never in combat. Forgotten when a fight starts, for parts let go,
-- while hiding is off and no test runs, and while Show on hit or heal is off.
local function HitsModel()
	local h = { at = {} }
	local PARTS = { player = "player", vehicle = "player", pet = "pet" }
	local KINDS = { WOUND = true, HEAL = true, ENERGIZE = true }
	local function Counts(key, testing)
		local s = M.ns.settings
		return s.hits and (s.enabled or testing) and not M.combat and SoakCaptured()[key] == true
	end
	function h.Hit(unit, kind, testing, secret)
		local key = not secret and PARTS[unit]
		if key and KINDS[kind] and Counts(key, testing) then h.at[key] = M.now end
	end
	function h.Update(testing)
		for key in pairs(h.at) do
			if not Counts(key, testing) then h.at[key] = nil end
		end
	end
	function h.Holds(key, s)
		if not s.hits or M.combat then return false end
		local at = h.at[key]
		return at ~= nil and M.now < at + s.hitStay
	end
	function h.Ends(s)
		local ends = {}
		for _, at in pairs(h.at) do ends[#ends + 1] = at + s.hitStay end
		return ends
	end
	return h
end

-- What a part should show once settled: nil (the game's), 1 or 0. The rule,
-- written again here from the doc, not from the addon.
local function Expected(element, s, testing, chat, pointer, keys, hits)
	if not SoakCaptured()[(element.part or element).key] then return nil end
	if not s.enabled and not testing then return nil end
	if M.editMode then return 1 end
	if pointer and pointer.Holds(element.key, s) then return 1 end
	if keys and keys.Holds(element.key, s) then return 1 end
	local isChat = element.category.key == "chat"
	if isChat and s.chatTyping and M.IsTyping() then return 1 end
	if testing then return 0 end
	local held = chat and chat.HeldUntil(s)
	if isChat and held and M.now < held then return 1 end
	if hits and hits.Holds(element.key, s) then return 1 end
	if s.combat and M.combat then return 1 end
	if s.combat and chat and chat.combatEnd and M.now < chat.combatEnd + s.combatStay then return 1 end
	return 0
end

Scenario("soak: random steps, every part where it should be", function()
	local chat = ChatModel()
	M.onLine = chat.OnLine
	local pointer = PointerModel()
	local keys = KeysModel()
	local hits = HitsModel()
	local wasTyping = false
	local ns = Boot({ before = function() M.UseGamepad(true) end })
	soakNs = ns
	local rnd = Rng(SOAK_SEED)
	local parts = ns.Elements.List()
	local elements = ns.Elements.Units()
	local hitSeen = 0 -- checks where the Player frame or Pet Frame showed only for a hit or heal
	local keySeen = 0 -- checks where a part showed only for a key press or a held trigger
	local padSeen = 0 -- ... of them, one of the controller's groups
	local testUntil -- when the test the soak started ends
	local function Testing() return testUntil ~= nil and M.now < testUntil end
	local function PressAKey()
		local commands = { "ACTIONBUTTON" .. rnd(12), "MULTIACTIONBAR" .. rnd(7) .. "BUTTON" .. rnd(12),
			"BONUSACTIONBUTTON" .. rnd(10), "SHAPESHIFTBUTTON" .. rnd(6) }
		local command = commands[rnd(#commands)]
		M.PressKey(command)
		keys.Command(command, Testing())
	end
	local function HitSomething()
		local unit = ({ "player", "player", "pet", "pet", "vehicle", "target", "party1" })[rnd(7)]
		local kind = ({ "WOUND", "WOUND", "HEAL", "ENERGIZE", "MISS", "DODGE", "IMMUNE" })[rnd(7)]
		local secret = rnd(10) == 1
		M.Hit(unit, kind, { secretUnit = secret })
		hits.Hit(unit, kind, Testing(), secret)
	end
	local chatSeen = 0 -- checks where the chat showed and the rest was hidden
	local pointerSeen = 0 -- checks where a part showed only for the pointer
	local checks = 0
	local hoverables = {}
	for _, frame in ipairs(M.gameFrames) do hoverables[#hoverables + 1] = frame end
	local ACTIONS = {
		function() if M.combat then M.LeaveCombat() else M.EnterCombat() end end,
		function() if M.combat then M.LeaveCombat() else M.EnterCombat() end end,
		function() ns.SetFlag("combat", not ns.settings.combat) end,
		function() ns.SetFlag("enabled", not ns.settings.enabled) end,
		function() ClearViewMinimapButton:Click("RightButton") end,
		function() SlashCmdList.CLEARVIEW(({ "on", "off", "toggle" })[rnd(3)]) end,
		function() if M.editMode then M.ExitEditMode() else M.EnterEditMode() end end,
		function() M.editMode = not M.editMode end, -- a missed callback
		function()
			local result = ns.Test()
			if result == "started" then testUntil = M.now + 5 elseif result == "stopped" then testUntil = nil end
		end,
		function() ns.SetCaptured(parts[rnd(#parts)].key, rnd(3) ~= 1) end,
		function()
			local cats = ns.Elements.Categories()
			ns.SetGroupCaptured(rnd(6) == 1 and "all" or cats[rnd(#cats)].key, rnd(2) == 1)
		end,
		function()
			local frame = M.gameFrames[rnd(#M.gameFrames)]
			if rnd(5) == 1 then M.GameSetAlpha(frame, M.Secret(0.5)) else M.GameSetAlpha(frame, (rnd(5) - 1) / 4) end
		end,
		function() M.GameShow(hoverables[rnd(#hoverables)], rnd(5) ~= 1) end,
		function()
			if #CHAT_FRAMES > 2 and rnd(2) == 1 then M.RemoveChatWindow(CHAT_FRAMES[#CHAT_FRAMES])
			else M.AddChatWindow("ChatFrame" .. (10 + rnd(5))) end
		end,
		-- The settings window: opened and dragged to a size (its columns always
		-- fit), or closed.
		function()
			if ns.Options.IsShown() and rnd(3) == 1 then
				ns.Options.Toggle()
				return
			end
			if not ns.Options.IsShown() then ns.Options.Toggle() end
			local _, buttons = ns.Options.Controls()
			M.DragResize(ClearViewOptions, buttons.resize, 600 + rnd(1100), 450 + rnd(750))
			local used, room, width, widthRoom = ns.Options.Layout()
			ok(width <= widthRoom and used[3] + 6 <= room, "the window fits at " .. ClearViewOptions:GetWidth() .. " x " .. ClearViewOptions:GetHeight())
		end,
		-- Things that must not change what shows.
		function() M.SetTarget(rnd(2) == 1 and { hostile = true } or nil) end,
		function() if M.casting or M.channeling then M.StopCast() else M.StartCast("Spell", rnd(2) == 1) end end,
		-- The pointer: on a frame, in the gap of one (the world has the
		-- mouse), under something else on top, away; its settings.
		function() M.Hover(hoverables[rnd(#hoverables)]) end,
		function() M.Hover(hoverables[rnd(#hoverables)]) end,
		function() M.Hover(hoverables[rnd(#hoverables)].button) end,
		function()
			local frame = hoverables[rnd(#hoverables)]
			local k = rnd(3)
			M.Hover(frame, k == 1 and WorldFrame or (k == 2 and UIParent or frame.button))
		end,
		function() M.Unhover() end,
		function() M.Unhover() end,
		function() ns.SetFlag("hover", rnd(4) ~= 1) end,
		function() ns.SetHoverStay(ns.HOVER_STAY_CHOICES[rnd(#ns.HOVER_STAY_CHOICES)]) end,
		function() local k = ({ "shift", "ctrl", "alt" })[rnd(3)]; M.HoldKey(k, not M.keys[k]) end,
		function() M.Chat("CHAT_MSG_WHISPER") end,
		function() if M.cursor then M.Drop() else M.PickUp("spell") end end,
		-- The chat: typing, messages of every kind, its settings.
		function()
			if M.keyboard then
				if rnd(3) == 1 then M.ClickAway() else M.SendTyped(rnd(4) == 1) end
			else
				M.Type(rnd(3) == 1 and "" or "hello")
			end
		end,
		function()
			local kinds = { { "WHISPER", "event" }, { "SAY", "event" }, { "CHANNEL2", "event" }, { "SYSTEM", "number" },
				{ "LOOT", "number" }, { "MONSTER_SAY", "event" }, { nil, "none" }, { "GUILD", "number" } }
			local k = kinds[rnd(#kinds)]
			M.Line(rnd(5) == 1 and "ChatFrame2" or "ChatFrame1", k[1], k[2], { secret = rnd(4) == 1 })
		end,
		function() M.Line("ChatFrame1", "WHISPER", "event") end,
		function()
			local key = ({ "chatTyping", "chatPlayers", "chatGame" })[rnd(3)]
			ns.SetFlag(key, not ns.settings[key])
		end,
		function() ns.SetStay(ns.STAY_CHOICES[rnd(#ns.STAY_CHOICES)]) end,
		-- After a fight.
		function() ns.SetCombatStay(ns.COMBAT_STAY_CHOICES[rnd(#ns.COMBAT_STAY_CHOICES)]) end,
		function() ns.SetGroupCaptured("chat", rnd(4) ~= 1) end,
		-- Key presses: the keyboard's bars, a controller's buttons, triggers and
		-- shoulder buttons, and the settings.
		PressAKey, PressAKey, PressAKey,
		function()
			local index = rnd(8)
			M.PadButton(index)
			keys.Pad(Testing(), index)
		end,
		function()
			local side = rnd(2) == 1 and "left" or "right"
			local down = not M.triggers[side]
			M.HoldTrigger(side, down)
			if down then keys.Pad(Testing()) end
		end,
		function()
			local side = rnd(2) == 1 and "left" or "right"
			local down = not M.shoulders[side]
			M.HoldShoulder(side, down)
			if down then keys.Pad(Testing()) end
		end,
		function()
			for _, side in ipairs({ "left", "right" }) do
				if M.triggers[side] then M.HoldTrigger(side, false) end
				if M.shoulders[side] then M.HoldShoulder(side, false) end
			end
		end,
		function() ns.SetFlag("keys", rnd(4) ~= 1) end,
		function() ns.SetKeyStay(ns.KEY_STAY_CHOICES[rnd(#ns.KEY_STAY_CHOICES)]) end,
		function() M.UseGamepad(not M.gamepad) end,
		function()
			if M.overrideSide then
				M.PadOverride(M.overrideSide, false)
				M.overrideSide = nil
			else
				M.overrideSide = ({ "Top", "Left", "Right", "Bottom" })[rnd(4)]
				M.PadOverride(M.overrideSide, true)
			end
		end,
		function()
			local side = rnd(2) == 1 and "Left" or "Right"
			M.OpenClassFlyout(side, M.pad[side .. "ClassAction"].parent == M.pad.PageUnit)
		end,
		function() M.override = not M.override end,
		-- Hits and heals out of combat (and in it), the frames they show, the settings.
		HitSomething, HitSomething, HitSomething, HitSomething,
		function() ns.SetCaptured(rnd(2) == 1 and "player" or "pet", rnd(4) ~= 1) end,
		function() ns.SetFlag("hits", rnd(4) ~= 1) end,
		function() ns.SetHitStay(ns.HIT_STAY_CHOICES[rnd(#ns.HIT_STAY_CHOICES)]) end,
	}
	-- Quiet again (otherwise the walk would rarely see a part hidden): out of
	-- combat, Edit Mode closed, hiding on, some parts captured.
	local function Calm()
		if M.combat then M.LeaveCombat() end
		if M.editMode then M.ExitEditMode() end
		if rnd(2) == 1 then ns.SetFlag("enabled", true) end
		if rnd(3) == 1 then ns.SetCaptured(parts[rnd(#parts)].key, true) end
	end
	for _ = 1, 6 do ACTIONS[#ACTIONS + 1] = Calm end
	local seen = { game = 0, shown = 0, hidden = 0 }
	local wasFighting = false
	for step = 1, SOAK_STEPS do
		local action = rnd(#ACTIONS)
		ACTIONS[action]()
		-- Every so often, settings for all characters or this character's own
		-- (other captures, other settings), outside the random walk so that it
		-- visits the same states as before.
		if step % 97 == 0 then
			ns.SetOwnSettings(not ns.OwnSettings())
		end
		chat.Note()
		-- When your last fight ended (the Calm step ends one too).
		if wasFighting and not M.combat then chat.combatEnd = M.now end
		wasFighting = M.combat
		-- The pointer and the keys, as the addon will see them from its next look.
		pointer.Update(ns.settings.enabled or (testUntil ~= nil and M.now < testUntil))
		keys.Update(Testing())
		hits.Update(Testing())
		-- When you stopped typing.
		local typing = M.IsTyping()
		if wasTyping and not typing then chat.typedEnd = M.now end
		wasTyping = typing
		LAST_ACTIONS = LAST_ACTIONS or {}
		table.insert(LAST_ACTIONS, action)
		if #LAST_ACTIONS > 6 then table.remove(LAST_ACTIONS, 1) end
		if not M.editMode and ns.Moments.InEditMode() then fail("step " .. step .. ": Edit Mode stuck") end
		-- On the way: every value between 0 and 1, and never moving away from where it is going.
		local before, target = {}, {}
		for _, element in ipairs(elements) do
			before[element.key] = ns.Fader.Current(element.key)
			target[element.key] = ns.Fader.Wanted(element.key)
		end
		for _ = 1, rnd(4) do
			M.Frame(0.05)
			for _, element in ipairs(elements) do
				local key = element.key
				local cur, want = ns.Fader.Current(key), ns.Fader.Wanted(key)
				if cur ~= nil then
					if cur < -1e-9 or cur > 1 + 1e-9 then
						fail("step " .. step .. ": " .. key .. " out of range " .. cur)
					elseif want ~= nil and want == target[key] and before[key] ~= nil
						and math.abs(cur - want) > math.abs(before[key] - want) + 1e-9 then
						fail(string.format("step %d: %s moved away from %s: %s to %s", step, key, want, before[key], cur))
					end
				end
				before[key], target[key] = cur, want
			end
		end
		-- Settle: a fade takes at most half a second (and the next look 0.1 s);
		-- a test ending soon is waited out.
		M.Run(0.7, 0.05)
		-- The same for the time the chat stays after a message or typing.
		for _ = 1, 4 do
			local near
			local fightUntil = chat.combatEnd and (chat.combatEnd + ns.settings.combatStay) or -1e9
			local ends = { testUntil or -1e9, chat.HeldUntil(ns.settings) or -1e9, fightUntil }
			for _, at in ipairs(pointer.Ends(ns.settings)) do ends[#ends + 1] = at end
			for _, at in ipairs(keys.Ends(ns.settings)) do ends[#ends + 1] = at end
			for _, at in ipairs(hits.Ends(ns.settings)) do ends[#ends + 1] = at end
			for _, at in ipairs(ends) do
				if math.abs(at - M.now) < 0.7 then near = math.max(near or at, at) end
			end
			if not near then break end
			M.Run(math.max(0, near - M.now) + 0.7, 0.05)
		end
		local testing = testUntil ~= nil and M.now < testUntil
		if testUntil and not testing then testUntil = nil end
		if not ns.settings.enabled and not testing then pointer.Update(false) end -- (a test ended with hiding off)
		keys.Update(testing)
		hits.Update(testing)
		local restHidden = false
		for _, element in ipairs(elements) do
			if element.category.key ~= "chat" and Expected(element, ns.settings, testing, chat, pointer, keys, hits) == 0 then restHidden = true end
		end
		for _, element in ipairs(elements) do
			local want = Expected(element, ns.settings, testing, chat, pointer, keys, hits)
			if want == 1 and not testing and hits.Holds(element.key, ns.settings) and Expected(element, ns.settings, testing, chat, nil) == 0 then
				hitSeen = hitSeen + 1
			end
			if want == 1 and pointer.Holds(element.key, ns.settings) and Expected(element, ns.settings, testing, chat, nil) == 0 then
				pointerSeen = pointerSeen + 1
			end
			if want == 1 and keys.Holds(element.key, ns.settings) and Expected(element, ns.settings, testing, chat, nil) == 0 then
				keySeen = keySeen + 1
				if element.part then padSeen = padSeen + 1 end
			end
			if element.key == "chatwindows" and want == 1 and restHidden then chatSeen = chatSeen + 1 end
			local have = ns.Fader.Current(element.key)
			checks = checks + 1
			local kind = want == nil and "game" or (want == 1 and "shown" or "hidden")
			seen[kind] = seen[kind] + 1
			if want == nil then
				if have ~= nil then
					fail(string.format("step %d: %s should be left to the game, is %s", step, element.key, tostring(have)))
				end
			elseif have == nil or math.abs(have - want) > 1e-9 then
				fail(string.format("step %d: %s is %s, expected %s (wanted %s; running %s, hiding %s, test %s, Edit Mode %s, combat %s, show in combat %s)",
					step, element.key, tostring(have), tostring(want), tostring(ns.Fader.Wanted(element.key)), tostring(ns.Fader.IsRunning()),
					tostring(ns.settings.enabled), tostring(testing), tostring(M.editMode), tostring(M.combat), tostring(ns.settings.combat)))
			end
			for _, frame in ipairs(element.found) do
				local rec = ns.Elements.Tracked(frame)
				local alpha = frame:GetAlpha()
				if rec and not M.IsSecret(alpha) then
					local expect = rec.base * (have or 1)
					if math.abs(alpha - expect) > 1e-9 then
						fail(string.format("step %d: %s frame %s alpha %s, expected %s", step, element.key, tostring(frame.name), tostring(alpha), tostring(expect)))
					end
				end
			end
		end
		if #failures > 0 then
			fail("stopped at step " .. step .. "; last actions " .. table.concat(LAST_ACTIONS, ","))
			break
		end
		if #M.errors > 0 then
			fail("step " .. step .. ": " .. M.errors[1])
			break
		end
	end
	-- The walk spent real time in every state: left to the game, shown, hidden.
	SOAK_SEEN = seen
	for kind, n in pairs(seen) do
		ok(n >= checks / 20, string.format("soak: only %d of %d checks %s", n, checks, kind))
	end
	-- ... and a fair share of steps with the chat back while the rest stays hidden.
	SOAK_SEEN.chat = chatSeen
	ok(chatSeen >= SOAK_STEPS / 20, string.format("soak: the chat held up in only %d of %d steps", chatSeen, SOAK_STEPS))
	SOAK_SEEN.pointer = pointerSeen
	ok(pointerSeen >= SOAK_STEPS / 20, string.format("soak: a part shown for the pointer in only %d checks of %d steps", pointerSeen, SOAK_STEPS))
	SOAK_SEEN.keys = keySeen
	ok(keySeen >= SOAK_STEPS / 40, string.format("soak: a part shown for a key in only %d checks of %d steps", keySeen, SOAK_STEPS))
	ok(keySeen - padSeen >= SOAK_STEPS / 200, string.format("soak: a keyboard's bar shown for a key in only %d checks of %d steps", keySeen - padSeen, SOAK_STEPS))
	SOAK_SEEN.hits = hitSeen
	ok(hitSeen >= SOAK_STEPS / 100, string.format("soak: a frame shown for a hit or heal in only %d checks of %d steps", hitSeen, SOAK_STEPS))
	SOAK_SEEN.pad = padSeen
	ok(padSeen >= SOAK_STEPS / 200, string.format("soak: a controller group shown for a key in only %d checks of %d steps", padSeen, SOAK_STEPS))
	M.onLine = nil
	count = count + checks
end)
