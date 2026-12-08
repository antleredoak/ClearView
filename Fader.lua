-- SPDX-License-Identifier: MIT
-- ClearView
-- Fader: whether the captured parts show now, and the fading in and out.
--
-- The rule, in order (the first that applies wins):
--   1. Hiding off and no test running: every part is left to the game.
--   2. Edit Mode open: the captured parts show, so they can be arranged.
--   3. The pointer is on a captured part, or left it within "Hides after"
--      ("Show on mouse-over" ticked): that part shows (even during a test).
--      The same for a key press on a captured bar, within its "Hides after"
--      ("Show on key press" ticked); with a controller, only the group of
--      buttons in use, and while a trigger is held.
--   4. You are typing in chat ("While you type" ticked): the captured chat
--      parts show (you see what you type, even during a test).
--   5. A test running: the captured parts are hidden.
--   6. A new message, or your typing, in the last few seconds ("Hidden chat
--      comes back" settings): the captured chat parts show. Out of combat, a
--      hit or heal on you or your pet within its "Hides after" ("Show on hit
--      or heal" ticked): the Player frame or the Pet Frame shows.
--   7. In combat, or within "After a fight" seconds of its end, with "Show in
--      combat" ticked: the captured parts show.
--   8. Otherwise: the captured parts are hidden.
-- Parts that are not captured are always left to the game. Rule 3 brings back
-- only the part under the pointer or pressed, rules 4 and 6 only the Chat
-- group's parts and the frame hit or healed; everything else follows the
-- other rules. What you do yourself (point, press, type) shows a part even in
-- the test; what merely happens (messages, hits, fights) does not.
--
-- The controller's bars hide as four groups (Elements.Units: a part, or each
-- piece of a part made of pieces): all the same, except under rule 3.
--
-- Hiding fades out over half a second; coming back takes 0.15 s.

local _, ns = ...

local Fader = {}
ns.Fader = Fader

local LOOK_EVERY = 0.1 -- seconds between looks (the pointer, the test's end, Edit Mode, chat, a missed event)
local FADE_IN = 0.15 -- seconds to come back from hidden
local FADE_OUT = 0.5 -- seconds to hide
Fader.FADE_IN, Fader.FADE_OUT = FADE_IN, FADE_OUT

local driver = CreateFrame("Frame")
driver:Hide()

local current = {} -- [unit key] = how much shows now (1 shown, 0 hidden), nil while the game has it
local wanted = {} -- [unit key] = where it is going, nil while the game has it
local moving = false -- something is on its way
local sinceLook = 0
local why = "starting"

-- ---------------------------------------------------------------------------
-- Looking
-- ---------------------------------------------------------------------------

-- Whether the driver has work: hiding on, or a test running.
local function Active(now)
	return ns.settings.enabled or ns.Moments.TestLeft(now) ~= nil
end

local TYPING = "chat shows while you type"

local function Look()
	local s = ns.settings
	local now = GetTime()
	local testLeft = ns.Moments.TestLeft(now)
	local target -- for every captured part: nil (the game's), 1 or 0
	local chat -- why the captured chat parts show although the rest may not
	if not s.enabled and not testLeft then
		target = nil
		why = "hiding is off"
		ns.Moments.ForgetPointer()
		ns.Moments.ForgetKeys()
		ns.Moments.ForgetHits()
	elseif ns.Moments.InEditMode() then
		target = 1
		why = "Edit Mode is open: everything shows"
	else
		local hold, left = ns.Moments.ChatHold(now)
		if testLeft then
			target = 0
			why = string.format("test: hidden for %d s more", math.ceil(testLeft))
			if hold == "typing" then
				chat = TYPING
			end
		else
			local after = s.combat and ns.AfterCombatLeft(now)
			if s.combat and ns.InCombat() then
				target = 1
				why = "in combat: shown"
			elseif after then
				target = 1
				why = string.format("after combat: shown for %d s more", math.ceil(after))
			else
				target = 0
				why = "hidden"
			end
			if hold == "typing" then
				chat = TYPING
			elseif hold then
				chat = string.format("chat shows for %d s more", math.ceil(left))
			end
		end
	end
	local any, anyChat = false, false
	local pointed -- why a part under the pointer (pressed, hit) shows although the rest may not
	local focus = target ~= nil and ns.Elements.MouseFocus() or nil
	if not s.keys then
		ns.Moments.ForgetKeys() -- (presses from before it was turned on do not count)
	elseif target ~= nil then
		ns.Moments.ReadTriggers(now)
	end
	if not s.hits or ns.InCombat() then
		ns.Moments.ForgetHits() -- (none while it is off or in a fight; those before do not count after)
	end
	for _, unit in ipairs(ns.Elements.Units()) do
		local key = unit.key
		if ns.profile.captured[ns.Elements.PartOf(unit).key] then
			any = true
			local hold, left, pressedHold, pressedLeft, hitHold, hitLeft
			if target ~= nil then
				hold, left = ns.Moments.PointerHold(unit, now, focus)
				-- (Asked even under the pointer: a press's time runs on.)
				pressedHold, pressedLeft = ns.Moments.KeyHold(unit, now)
				if not testLeft then
					hitHold, hitLeft = ns.Moments.HitHold(unit, now)
				end
			end
			local isChat = chat ~= nil and unit.category.key == "chat"
			anyChat = anyChat or isChat
			if hold or pressedHold then
				wanted[key] = 1
				if not pointed and target == 0 then
					if hold == "over" then
						pointed = "shown under the pointer: " .. unit.label
					elseif hold then
						pointed = string.format("shown after the pointer: %s, %d s more", unit.label, math.ceil(left))
					elseif pressedHold == "held" then
						pointed = "shown while a trigger is held: " .. unit.label
					else
						pointed = string.format("shown after a key press: %s, %d s more", unit.label, math.ceil(pressedLeft))
					end
				end
			elseif isChat then
				wanted[key] = 1
			elseif hitHold then
				wanted[key] = 1
				if not pointed and target == 0 then
					pointed = string.format("shown after a hit or heal: %s, %d s more", unit.label, math.ceil(hitLeft))
				end
			else
				wanted[key] = target
			end
		else
			wanted[key] = nil
			ns.Moments.ForgetPointer(key)
			ns.Moments.ForgetKeys(key)
			ns.Moments.ForgetHits(key)
		end
	end
	if not any and target ~= nil then
		why = "nothing is captured"
	elseif target == 0 then
		if anyChat then
			why = why .. "; " .. chat
		end
		if pointed then
			why = why .. "; " .. pointed
		end
	end
end

-- ---------------------------------------------------------------------------
-- Fading
-- ---------------------------------------------------------------------------

local function Step(elapsed)
	local still = false
	for _, element in ipairs(ns.Elements.Units()) do
		local key = element.key
		local target = wanted[key]
		local now = current[key]
		if target == nil then
			if now ~= nil then
				current[key] = nil
				ns.Elements.Apply(element, nil)
			end
		else
			if now == nil then
				now = 1 -- the game showed it fully until now
			end
			if now ~= target then
				local delta = elapsed / (target > now and FADE_IN or FADE_OUT)
				if math.abs(target - now) <= delta then
					now = target
				elseif target > now then
					now = now + delta
				else
					now = now - delta
				end
			end
			if now ~= target then
				still = true
			end
			current[key] = now
			-- Touches only frames whose value differs (a frame found since, say).
			ns.Elements.Apply(element, now)
		end
	end
	moving = still
end

local function LookAndStep(elapsed)
	local ok, err = pcall(Look)
	if ok then
		ok, err = pcall(Step, elapsed)
	end
	if not ok then
		ns.ReportOnce("hide", err)
		moving = false
	end
end

driver:SetScript("OnUpdate", function(self, elapsed)
	sinceLook = sinceLook + elapsed
	if sinceLook >= LOOK_EVERY then
		sinceLook = 0
		ns.Safe("follow", ns.Elements.Follow)
		local ok, err = pcall(Look)
		if not ok then
			ns.ReportOnce("look", err)
		end
		moving = true -- a look may have set new targets
	end
	if moving then
		local ok, err = pcall(Step, elapsed)
		if not ok then
			ns.ReportOnce("hide", err)
			moving = false
		end
	end
	-- A test ended while hiding is off: give everything back to the game (a
	-- look may not have run since it ended), then rest.
	if not moving and not Active() then
		LookAndStep(0)
		self:Hide()
	end
end)

-- ---------------------------------------------------------------------------
-- Control
-- ---------------------------------------------------------------------------

-- Something happened (combat, Edit Mode, the switch, the test, a part captured
-- or let go): look again now, not at the next look.
function Fader.Wake()
	if not ns.settings then
		return
	end
	ns.Safe("scan", ns.Elements.Scan)
	ns.Safe("chat", ns.Moments.WatchChat)
	ns.Safe("keys", ns.Moments.WatchKeys)
	sinceLook = 0
	-- With hiding off this gives every part back to the game at once.
	LookAndStep(0)
	if Active() then
		moving = true
		driver:Show()
	else
		driver:Hide()
	end
end

-- A setting changed.
Fader.Refresh = Fader.Wake

-- Something small happened (a chat message, the chat's box gaining or losing
-- the keyboard): look at the next frame rather than the next look. (While the
-- driver rests, hiding is off and nothing needs a look.)
function Fader.Poke()
	sinceLook = LOOK_EVERY
end

-- Why the parts show or not, in a few words.
function Fader.Why()
	return why
end

-- How much of a unit shows now (1 shown, 0 hidden), or nil while the game has it
-- (a part made of pieces: ask for its pieces, "gamepad:right").
function Fader.Current(key)
	return current[key]
end

function Fader.Wanted(key)
	return wanted[key]
end

function Fader.IsRunning()
	return driver:IsShown()
end

-- ---------------------------------------------------------------------------
-- Checking that the hiding took
-- ---------------------------------------------------------------------------
-- Every few seconds: a part that has settled should read the opacity it was
-- given. If one does not, twice running, something else is setting it (another
-- addon, or the game outside SetAlpha): said once per session in chat, with
-- what /cv debug shows. Also said: the main bar not found at all.

local VERIFY_EVERY = 5
local missed = {} -- [element key] = times running a frame of it read wrong
local warned = {}

local function Verify()
	for _, element in ipairs(ns.Elements.Units()) do
		local key = element.key
		local now, target = current[key], wanted[key]
		local wrong
		if now ~= nil and now == target then
			for _, frame in ipairs(element.found) do
				local rec = ns.Elements.Tracked(frame)
				local alpha = ns.Plain(ns.Call(frame.GetAlpha, frame))
				if rec and rec.factor and alpha and math.abs(alpha - rec.base * rec.factor) > 0.02 then
					wrong = wrong or { frame = frame, alpha = alpha, expected = rec.base * rec.factor }
				end
			end
		end
		missed[key] = wrong and (missed[key] or 0) + 1 or 0
		if wrong and missed[key] >= 2 and not warned[key] then
			warned[key] = true
			ns.Print(string.format("%s did not stay hidden: %s reads %d%%, it should be %d%%. Something else keeps setting it. Please type |cffffd100/cv debug|r and send what it says.",
				element.label, tostring(ns.Call(wrong.frame.GetName, wrong.frame) or "a frame"),
				math.floor(wrong.alpha * 100 + 0.5), math.floor(wrong.expected * 100 + 0.5)))
		end
		if key == "main" and ns.profile.captured[key] and not ns.Elements.Found(element) and not warned.missingMain then
			warned.missingMain = true
			ns.Print("could not find the game's main action bar (MainActionBar), so it cannot be hidden. Please type |cffffd100/cv debug|r and send what it says.")
		end
	end
end
Fader.Verify = Verify

-- What /cv debug prints about one unit (a part, or one of the controller's groups).
function Fader.Describe(element)
	local parts = {}
	for i, frame in ipairs(element.found) do
		if i > 3 then
			parts[#parts + 1] = "+" .. (#element.found - 3) .. " more"
			break
		end
		local rec = ns.Elements.Tracked(frame)
		local alpha = ns.Call(frame.GetAlpha, frame)
		local forbidden = ns.Call(frame.IsForbidden, frame)
		parts[#parts + 1] = string.format("%s reads %s (own %s, set %s, hooked %s, forbidden %s %s)",
			tostring(ns.Call(frame.GetName, frame) or "?"),
			ns.IsSecret(alpha) and "hidden" or tostring(ns.Plain(alpha) and math.floor(alpha * 100 + 0.5) / 100),
			rec and tostring(math.floor(rec.base * 100 + 0.5) / 100) or "-",
			rec and tostring(rec.factor) or "none",
			rec and tostring(rec.hooked) or "-",
			ns.IsSecret(forbidden) and "hidden" or tostring(forbidden), type(forbidden))
	end
	return string.format("%s: %s; now %s, going to %s; %d frame%s found. %s",
		element.label, ns.profile.captured[ns.Elements.PartOf(element).key] and "captured" or "not captured", tostring(current[element.key]),
		tostring(wanted[element.key]), #element.found, #element.found == 1 and "" or "s", table.concat(parts, "; "))
end

function Fader.Init()
	local rescan, verify = 0, 0
	-- While it runs: every 2 seconds, look for frames the game made since (chat
	-- windows and so on); every 5, check the hiding took.
	driver:HookScript("OnUpdate", function(_, elapsed)
		rescan = rescan + elapsed
		verify = verify + elapsed
		if rescan >= 2 then
			rescan = 0
			ns.Safe("scan", ns.Elements.Scan)
			ns.Safe("chat", ns.Moments.WatchChat)
			ns.Safe("keys", ns.Moments.WatchKeys)
			moving = true
		end
		if verify >= VERIFY_EVERY then
			verify = 0
			ns.Safe("verify", Verify)
		end
	end)
	Fader.Wake()
end
