-- SPDX-License-Identifier: MIT
-- ClearView
-- The settings window, in the game's own style: a portrait frame with the icon
-- in its corner, and one page listing every part of the screen this addon can
-- hide, in groups, each with a tick box: ticked means captured. Open it by
-- clicking the minimap button or with /cv.
--
--   above the list   the switch: "Hiding: ON" or "OFF" (as the minimap
--                    button's right-click); "Settings for": all characters,
--                    or this character only; and the version
--   the list         three columns of groups; a group's box captures or lets go
--                    of all its parts; a part the game has not put on screen is
--                    named in grey
--   Settings         "Show in combat" and how long they stay "After a fight",
--                    "Show on mouse-over" and when it "Hides after", "Show on
--                    key press" and when it "Hides after", "Show on hit or
--                    heal" and when it "Hides after", "Minimap
--                    button"; under them, when a captured chat comes
--                    back: while you type, for player messages, for game
--                    messages, and how long it stays
--   the bottom bar   what is going on now, and "Test (5 s)"
--
-- The window can be dragged bigger or smaller by the grip in its bottom right
-- corner (its size is remembered); the columns share the width, so the names
-- get more room as it grows.
--
-- It is built from the game's newer templates (portrait frame, minimal tick
-- boxes) where this client has them, and from the older ones where it does
-- not, so it always opens.

local _, ns = ...

local Options = {}
ns.Options = Options

local INSET_TOP, INSET_BOTTOM = 60, 26 -- the inset's place in the window (ButtonFrameTemplate)
-- The icon in the window's portrait: left, right, top, bottom. The opening (x 2
-- to 60, y 0 to 58 of the 62 px picture) shows the icon from 3% to 97%.
local PORTRAIT_COORDS = { 0.03 - 2 * 0.94 / 58, 0.03 + 60 * 0.94 / 58, 0.03, 0.03 + 62 * 0.94 / 58 }
local INSET_SIDES = 10 -- the inset's left and right edges, together
local TOP = 40 -- the list's title line
local COLUMN_LEFT, COLUMN_GAP, COLUMN_RIGHT = 8, 6, 8 -- the columns' margins in the inset
local COUNT_WIDTH = 30 -- room for a group's "n/m" on the right of its title
local GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-" -- the game's resize grip (chat windows)
local columnX, columnWidth = {}, 0 -- each column's left edge in the inset, and their width (from the window's width)
local GROUP_ROW, PART_ROW, GROUP_GAP = 24, 20, 6
local STAY_ROW, STAY_WIDTH = 26, 80 -- a row with a choice of seconds ("Stays for"), and the choice's width
local PROFILE_WIDTH = 130 -- "Settings for": All characters, This character
local BOX = 22 -- the size of a tick box in the list
-- Which groups each column holds (the last one also holds Settings).
local COLUMNS = {
	{ "bars", "status", "menu" },
	{ "units", "auras", "combat", "quests" },
	{ "chat", "map" },
}
local WHITE = { 1, 1, 1 }
local GOLD = { 1, 0.82, 0 }
local GREY = { 0.5, 0.5, 0.5 }

local panel, inset, buildError
local rows = {} -- every row with a tooltip, for the hover highlight
local controls = {} -- [key] = tick box; box.refresh(box) shows the setting
local buttons = {} -- [name] = button
local partRows, groupRows = {}, {} -- [key] = row
local chatRows = {} -- the rows of the chat settings (grey while the chat is not captured)
local combatRows = {} -- the "After a fight" row (grey while "Show in combat" is off)
local hoverRows = {} -- the "Hides after" row (grey while "Show on mouse-over" is off)
local keyRows = {} -- the key press's "Hides after" row (grey while "Show on key press" is off)
local hitRows = {} -- "Show on hit or heal" and its "Hides after" (grey while neither Player nor Pet Frame is captured; the second also while it is off)
local dimRows = {} -- rows that do nothing while another setting is off: row.dimWhen(), row.dimNote
local chatTitle -- the "Hidden chat comes back" title (stays gold)
local columnsUsed = {} -- [column] = pixels used from the inset's top
local statusText, versionText, masterText, countText, testButton, profileText
local hovered, sinceHover, sinceStatus = nil, 0, 0

-- Which of the game's newer templates this client had (for tests and diagnosis).
Options.modern = {}

local function ClickSound()
	if SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
		pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
end

local function HasAtlas(name)
	return ns.AtlasInfo(name) ~= nil
end

-- A frame from one of the game's templates, or nil when this client does not have it.
local function TryFrame(kind, name, parent, template)
	local ok, made = pcall(CreateFrame, kind, name, parent, template)
	if ok and type(made) == "table" then
		return made
	end
	return nil
end

local function Color(fontString, c)
	fontString:SetTextColor(c[1], c[2], c[3])
end

-- ---------------------------------------------------------------------------
-- Tick boxes
-- ---------------------------------------------------------------------------

-- The game's minimal tick box (as in its Settings panel), or the older one. The
-- minimal one draws its own tick, shown from the setting itself, so
-- the tick always matches what is saved.
local function NewCheckbox(parent, size)
	local check
	if HasAtlas("checkbox-minimal") and HasAtlas("checkmark-minimal") then
		check = CreateFrame("CheckButton", nil, parent)
		check:SetSize(size, size)
		check:SetNormalAtlas("checkbox-minimal")
		check:SetPushedAtlas("checkbox-minimal")
		local mark = check:CreateTexture(nil, "OVERLAY")
		mark:SetAtlas("checkmark-minimal")
		mark:SetAllPoints(check)
		mark:Hide()
		check.mark = mark
		Options.modern.checkbox = true
	else
		check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
		check:SetSize(size, size)
		if check.Text then
			check.Text:SetText("")
		end
	end
	return check
end

-- Ticks or unticks a box, its own tick too; "some" shows a dim tick (a group
-- with some of its parts captured).
local function ShowTick(check, value)
	check:SetChecked(value == true)
	if check.mark then
		check.mark:SetShown(value ~= false)
		check.mark:SetAlpha(value == nil and 0.4 or 1)
	end
end

-- A tick box: get() gives its state (true, false, or nil for "some"),
-- set(value) changes it. A click on a box showing "some" ticks it.
local function Checkbox(parent, key, size, get, set)
	local check = NewCheckbox(parent, size)
	check.key = key
	check:SetScript("OnClick", function(self)
		ClickSound()
		local value = get() ~= true
		ShowTick(self, value)
		ns.Safe("options", set, value)
		ShowTick(self, get()) -- what was saved, whatever happened
	end)
	check.refresh = function(self)
		ShowTick(self, get())
	end
	controls[key] = check
	return check
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------

-- A row: lit while the mouse is on it, with its tooltip; a click on its name
-- clicks its box.
-- Places a row in its column, with its name as wide as the column allows
-- (less what sits on its right: a count, a choice).
local function PlaceRow(row)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", inset, "TOPLEFT", columnX[row.column], row.y)
	row:SetSize(columnWidth, row.rowHeight)
	row.text:SetWidth(columnWidth - row.indent - BOX - 8 - row.reserve)
end

-- The columns for a window this wide: they share the inset's width.
local function Columns(width)
	local room = width - INSET_SIDES - COLUMN_LEFT - COLUMN_RIGHT - COLUMN_GAP * 2
	columnWidth = math.floor(room / 3)
	for i = 1, 3 do
		columnX[i] = COLUMN_LEFT + (i - 1) * (columnWidth + COLUMN_GAP)
	end
end

local function NewRow(column, y, height, indent, text, tooltip, font, reserve)
	local row = CreateFrame("Frame", nil, inset)
	row.column, row.y, row.rowHeight, row.indent, row.reserve = column, y, height, indent, reserve or 0
	row.hover = row:CreateTexture(nil, "BACKGROUND")
	row.hover:SetAllPoints(row)
	row.hover:SetColorTexture(1, 1, 1, 0.07)
	row.hover:Hide()
	row.title, row.tooltip = text, tooltip
	row.text = row:CreateFontString(nil, "ARTWORK", font)
	row.text:SetPoint("LEFT", row, "LEFT", indent + BOX + 4, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.text:SetText(text)
	row:EnableMouse(true)
	row:SetScript("OnMouseUp", function(self, mouseButton)
		if mouseButton == "LeftButton" and self.check then
			self.check:Click()
		end
	end)
	PlaceRow(row)
	rows[#rows + 1] = row
	return row
end

local function AddBox(row, indent, check)
	check:SetPoint("LEFT", row, "LEFT", indent, 0)
	row.check = check
end

-- A group's title line: its box captures or lets go of all its parts; the
-- count on the right says how many are captured.
local function GroupRow(column, y, category)
	local row = NewRow(column, y, GROUP_ROW, 0, category.label,
		category.tip .. "\n\nThe box captures every part of the group, or lets them all go.", "GameFontNormal", COUNT_WIDTH)
	AddBox(row, 0, Checkbox(row, "group:" .. category.key, BOX, function()
		return ns.GroupCaptured(category.key)
	end, function(value)
		ns.SetGroupCaptured(category.key, value)
	end))
	row.count = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.count:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	row.category = category
	groupRows[category.key] = row
	return row
end

-- A part: its box (ticked: captured) and its name.
local function PartRow(column, y, element)
	local row = NewRow(column, y, PART_ROW, 14, element.label, element.tip, "GameFontHighlight")
	AddBox(row, 14, Checkbox(row, "part:" .. element.key, BOX - 2, function()
		return ns.profile.captured[element.key] == true
	end, function(value)
		ns.SetCaptured(element.key, value)
	end))
	row.element = element
	partRows[element.key] = row
	return row
end

-- A setting with a box, under the Settings title.
local function SettingRow(column, y, key, text, tooltip, get, set)
	local row = NewRow(column, y, PART_ROW, 14, text, tooltip, "GameFontHighlight")
	AddBox(row, 14, Checkbox(row, key, BOX - 2, get, set))
	return row
end

-- A title without a box (Settings).
local function TitleRow(column, y, text, tooltip)
	local row = NewRow(column, y, GROUP_ROW, -BOX - 4, text, tooltip, "GameFontNormal")
	return row
end

-- The next of a setting's choices (the older client's button steps through them).
local function NextChoice(key)
	local choices = ns.CHOICES[key]
	for i, choice in ipairs(choices) do
		if choice == ns.settings[key] then
			return choices[i % #choices + 1]
		end
	end
	return choices[1]
end

-- A choice of seconds ("chatStay", "combatStay"): the game's dropdown, or on an
-- older client a button that steps through the choices.
local function ChoiceControl(parent, key)
	local dropdown = TryFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if dropdown and type(dropdown.SetupMenu) == "function" and type(dropdown.GenerateMenu) == "function" then
		Options.modern.dropdown = true
		dropdown:SetWidth(STAY_WIDTH)
		dropdown:SetupMenu(function(_, root)
			for _, seconds in ipairs(ns.CHOICES[key]) do
				root:CreateRadio(ns.StayLabel(seconds), function(value)
					return ns.settings[key] == value
				end, function(value)
					ns.Safe("options", ns.SetChoice, key, value)
				end, seconds)
			end
		end)
		dropdown.refresh = function(self)
			if not (type(self.IsMenuOpen) == "function" and self:IsMenuOpen()) then
				self:GenerateMenu()
			end
		end
	else
		if dropdown then
			dropdown:Hide()
		end
		local function ShowChoice(button)
			button:SetText(ns.StayLabel(ns.settings[key]))
		end
		dropdown = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		dropdown:SetSize(STAY_WIDTH, 22)
		dropdown:SetScript("OnClick", function(self)
			ClickSound()
			ns.Safe("options", ns.SetChoice, key, NextChoice(key))
			ShowChoice(self)
		end)
		dropdown.refresh = ShowChoice
	end
	controls[key] = dropdown
	return dropdown
end

-- "Settings for": all characters, or this character only. The game's dropdown,
-- or on an older client a button that switches between the two.
local PROFILE_LABELS = { all = "All characters", character = "This character" }

local function ProfileWord()
	return ns.OwnSettings() and "character" or "all"
end

local function ChooseProfile(word)
	if not ns.SetOwnSettings(word == "character") then
		ns.Print("the game has not said this character's name yet. Try again in a moment.")
	end
end

local function ProfileControl(parent)
	local dropdown = TryFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if dropdown and type(dropdown.SetupMenu) == "function" and type(dropdown.GenerateMenu) == "function" then
		Options.modern.dropdown = true
		dropdown:SetWidth(PROFILE_WIDTH)
		dropdown:SetupMenu(function(_, root)
			for _, word in ipairs({ "all", "character" }) do
				root:CreateRadio(PROFILE_LABELS[word], function(value)
					return ProfileWord() == value
				end, function(value)
					ns.Safe("options", ChooseProfile, value)
				end, word)
			end
		end)
		dropdown.refresh = function(self)
			if not (type(self.IsMenuOpen) == "function" and self:IsMenuOpen()) then
				self:GenerateMenu()
			end
		end
	else
		if dropdown then
			dropdown:Hide()
		end
		local function ShowChoice(button)
			button:SetText(PROFILE_LABELS[ProfileWord()])
		end
		dropdown = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		dropdown:SetSize(PROFILE_WIDTH, 22)
		dropdown:SetScript("OnClick", function(self)
			ClickSound()
			ns.Safe("options", ChooseProfile, ProfileWord() == "all" and "character" or "all")
			ShowChoice(self)
		end)
		dropdown.refresh = ShowChoice
	end
	controls.profile = dropdown
	return dropdown
end

local function ProfileTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText("Settings for", 1, 1, 1)
	GameTooltip:AddLine("All characters: every character on this account has the same settings: what is captured, when it comes back, the minimap button.", 1, 0.82, 0, true)
	GameTooltip:AddLine("This character: " .. (ns.character and ns.Echo(ns.character) or "this character")
		.. " keeps its own. The first time, they start as a copy of the shared ones; going back to All characters keeps them for next time.", 1, 0.82, 0, true)
	GameTooltip:AddLine("The window's size is the same for all.", 0.6, 0.6, 0.6, true)
	GameTooltip:Show()
end

-- Marks a row that does nothing while another setting is off: grey then
-- (unless it keeps its colour, a title), with a note in its tooltip.
local function DimWhen(row, list, when, note, keepColor)
	row.dimWhen, row.dimNote, row.keepColor = when, note, keepColor
	dimRows[#dimRows + 1] = row
	if list then
		list[#list + 1] = row
	end
	return row
end

local function ChatNotCaptured()
	return not ns.Moments.ChatCaptured()
end
local CHAT_NOTE = "The chat is not captured now, so it never hides: tick Chat windows to hide it."

-- Whether neither frame a hit or heal brings back is captured.
local function HitFramesNotCaptured()
	return not ns.profile.captured.player and not ns.profile.captured.pet
end
local HIT_FRAMES_NOTE = "Neither Player nor Pet Frame is captured (under Unit Frames), so a hit or heal brings nothing back."

-- A row with a label and a choice of seconds on its right.
local function ChoiceRow(column, y, key, text, tooltip)
	local row = NewRow(column, y, STAY_ROW, 14, text, tooltip, "GameFontHighlight", STAY_WIDTH + 4)
	ChoiceControl(row, key):SetPoint("RIGHT", row, "RIGHT", -4, 0)
	return row
end

local function BuildList()
	-- The list's title, with every part's box and the count.
	local title = inset:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	title:SetPoint("TOPLEFT", inset, "TOPLEFT", 14, -10)
	title:SetText("Captured parts")
	local all = Checkbox(inset, "group:all", BOX, function()
		return ns.GroupCaptured("all")
	end, function(value)
		ns.SetGroupCaptured("all", value)
	end)
	all:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -10, -8)
	local allText = inset:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	allText:SetPoint("RIGHT", all, "LEFT", -4, 0)
	allText:SetText("All")
	countText = inset:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	countText:SetPoint("RIGHT", allText, "LEFT", -14, 0)
	local divider = inset:CreateTexture(nil, "ARTWORK")
	if HasAtlas("Options_HorizontalDivider") then
		divider:SetAtlas("Options_HorizontalDivider", true)
	else
		divider:SetColorTexture(1, 0.82, 0, 0.25)
		divider:SetHeight(1)
	end
	divider:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -34)
	divider:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -10, -34)

	for column, groups in ipairs(COLUMNS) do
		local y = -TOP
		for i, key in ipairs(groups) do
			if i > 1 then
				y = y - GROUP_GAP
			end
			local category = ns.Elements.GetCategory(key)
			GroupRow(column, y, category)
			y = y - GROUP_ROW
			for _, element in ipairs(category.elements) do
				PartRow(column, y, element)
				y = y - PART_ROW
			end
		end
		columnsUsed[column] = -y
	end

	-- Settings, under the last column.
	local column = #COLUMNS
	local y = -columnsUsed[column] - GROUP_GAP * 2
	TitleRow(column, y, "Settings", "How the captured parts behave while hiding is on.")
	y = y - GROUP_ROW
	SettingRow(column, y, "combat", "Show in combat",
		"While you are in combat the captured parts show; they hide again when the fight ends. Untick to keep them hidden in combat too.",
		function()
			return ns.settings.combat
		end, function(value)
			ns.SetFlag("combat", value)
		end)
	y = y - PART_ROW
	DimWhen(ChoiceRow(column, y, "combatStay", "After a fight",
		"How long the captured parts stay after a fight ends before they fade. \"At once\": they fade as it ends."),
		combatRows, function()
			return not ns.settings.combat
		end, "Show in combat is off: the captured parts stay hidden in fights, so there is nothing to keep after.")
	y = y - STAY_ROW
	SettingRow(column, y, "hover", "Show on mouse-over",
		"A captured part shows while the pointer is on it (its buttons, or the gaps between them), and hides again a moment after the pointer leaves. Not while another window lies on top of it.",
		function()
			return ns.settings.hover
		end, function(value)
			ns.SetFlag("hover", value)
		end)
	y = y - PART_ROW
	DimWhen(ChoiceRow(column, y, "hoverStay", "Hides after",
		"How long a part stays after the pointer leaves it. \"At once\": it hides as soon as the pointer leaves."),
		hoverRows, function()
			return not ns.settings.hover
		end, "Show on mouse-over is off, so the pointer brings nothing back.")
	y = y - STAY_ROW
	SettingRow(column, y, "keys", "Show on key press",
		"A captured action bar shows when you press a key bound to one of its buttons, and hides again a moment after your last press.\n\nWith a controller, only the group of buttons you are using shows: the right trigger's group while you hold the right trigger, the left trigger's with the left, the bottom group with both, the top group with neither (its Interact, Inspect, Back and Jump buttons do not count).",
		function()
			return ns.settings.keys
		end, function(value)
			ns.SetFlag("keys", value)
		end)
	y = y - PART_ROW
	DimWhen(ChoiceRow(column, y, "keyStay", "Hides after",
		"How long a bar stays after your last key press, or after you let go of a controller's trigger."),
		keyRows, function()
			return not ns.settings.keys
		end, "Show on key press is off, so key presses bring nothing back.")
	y = y - STAY_ROW
	DimWhen(SettingRow(column, y, "hits", "Show on hit or heal",
		"Out of combat, the Player frame shows when you are hit, healed, or given mana (or rage, energy) by something, and the Pet Frame when your pet is. It hides again a moment after the last one.\n\nHealth and mana that come back on their own do not count. Only those two frames, and only while they are captured; in combat, Show in combat decides.",
		function()
			return ns.settings.hits
		end, function(value)
			ns.SetFlag("hits", value)
		end), hitRows, HitFramesNotCaptured, HIT_FRAMES_NOTE)
	y = y - PART_ROW
	DimWhen(ChoiceRow(column, y, "hitStay", "Hides after",
		"How long the Player frame or Pet Frame stays after the last hit or heal. Heals over time tick every few seconds: with 2 s the frame can blink between ticks."),
		hitRows, function()
			return not ns.settings.hits or HitFramesNotCaptured()
		end, function()
			if not ns.settings.hits then
				return "Show on hit or heal is off, so hits and heals bring nothing back."
			end
			return HIT_FRAMES_NOTE
		end)
	y = y - STAY_ROW
	SettingRow(column, y, "minimap", "Minimap button",
		"The button on the minimap: click it for this window, right-click it to turn hiding on or off. /cv does the same.",
		function()
			return not ns.profile.minimap.hide
		end, ns.SetMinimapShown)
	y = y - PART_ROW

	-- When a captured chat comes back.
	y = y - GROUP_GAP
	chatTitle = DimWhen(TitleRow(column, y, "Hidden chat comes back",
		"When the chat is captured and hidden, it comes back for these, then hides again. Only the Chat group comes back; the rest stays hidden."),
		nil, ChatNotCaptured, CHAT_NOTE, true)
	y = y - GROUP_ROW
	local function ChatSetting(key, text, tooltip)
		local row = SettingRow(column, y, key, text, tooltip, function()
			return ns.settings[key]
		end, function(value)
			ns.SetFlag(key, value)
		end)
		DimWhen(row, chatRows, ChatNotCaptured, CHAT_NOTE)
		y = y - PART_ROW
	end
	ChatSetting("chatTyping", "While you type",
		"The chat shows while you type in it (press Enter), and stays for the time below after you send or close it.")
	ChatSetting("chatPlayers", "For player messages",
		"Say, yell, whispers, party, raid, guild, and channels such as Trade: the chat shows for a while when someone writes. Lines in the combat log window do not count.")
	ChatSetting("chatGame", "For game messages",
		"The game's own lines (system messages, loot, money, experience, reputation, achievements, NPC speech) and other addons' lines, this one's too.")
	DimWhen(ChoiceRow(column, y, "chatStay", "Stays for",
		"How long the chat stays after the last message, or after you stop typing."), chatRows, ChatNotCaptured, CHAT_NOTE)
	y = y - STAY_ROW
	columnsUsed[column] = -y
end

-- ---------------------------------------------------------------------------
-- Hover: the row under the mouse is lit and shows its tooltip
-- ---------------------------------------------------------------------------

local function SetHovered(row)
	if row == hovered then
		return
	end
	if hovered then
		hovered.hover:Hide()
		if GameTooltip:IsOwned(hovered) then
			GameTooltip:Hide()
		end
	end
	hovered = row
	if row then
		row.hover:Show()
		GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
		GameTooltip:SetText(row.title, 1, 1, 1)
		GameTooltip:AddLine(row.tooltip, 1, 0.82, 0, true)
		if row.element and not ns.Elements.Found(row.element) then
			GameTooltip:AddLine("The game has not put it on screen right now.", 0.6, 0.6, 0.6, true)
		end
		if row.dimWhen and row.dimWhen() then
			local note = row.dimNote
			if type(note) == "function" then
				note = note()
			end
			GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true)
		end
		GameTooltip:Show()
	end
end

local function UpdateHover()
	local over
	for _, row in ipairs(rows) do
		if row:IsVisible() and row:IsMouseOver() then
			over = row
			break
		end
	end
	SetHovered(over)
end
Options.UpdateHover = UpdateHover

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

-- The game's portrait frame with its inset and button bar, or the plain panel.
local function NewWindow()
	local frame = TryFrame("Frame", "ClearViewOptions", UIParent, "ButtonFrameTemplate")
	if frame and type(frame.Inset) == "table" and type(frame.PortraitContainer) == "table" then
		Options.modern.frame = true
		if type(frame.SetPortraitToAsset) == "function" then
			pcall(frame.SetPortraitToAsset, frame, ns.ICON)
			-- The portrait's round opening is 58 px wide in a 62 px picture and
			-- sits 2 px above its middle (the template's mask: +2, 0 to -2, +4):
			-- fit the icon's middle 94% into the opening, centred on it.
			if type(frame.SetPortraitTexCoord) == "function" then
				pcall(frame.SetPortraitTexCoord, frame, PORTRAIT_COORDS[1], PORTRAIT_COORDS[2], PORTRAIT_COORDS[3], PORTRAIT_COORDS[4])
			end
		end
		if type(frame.CloseButton) == "table" then
			frame.CloseButton:SetScript("OnClick", function()
				frame:Hide()
			end)
		end
		return frame, frame.Inset
	end
	if frame then
		frame:Hide()
	end
	frame = CreateFrame("Frame", "ClearViewOptions", UIParent, "DefaultPanelTemplate")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButtonDefaultAnchors")
	close:SetScript("OnClick", function()
		frame:Hide()
	end)
	local area = CreateFrame("Frame", nil, frame)
	area:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -INSET_TOP)
	area:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, INSET_BOTTOM)
	return frame, area
end

-- The bottom bar: what is going on, and the test button's words.
local function RefreshStatus()
	if not statusText then
		return
	end
	statusText:SetText("Now: " .. ns.Fader.Why())
	local left = ns.Moments.TestLeft()
	if left then
		testButton:SetText(string.format("Stop test (%d)", math.ceil(left)))
		testButton:SetEnabled(true)
	else
		testButton:SetText(string.format("Test (%d s)", ns.Moments.TEST_SECONDS))
		testButton:SetEnabled(ns.CountCaptured() > 0 and not ns.Moments.InEditMode())
	end
end

local function TestTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText("Test", 1, 1, 1)
	local line = "Hides every captured part for " .. ns.Moments.TEST_SECONDS .. " seconds, whether hiding is on or off, then puts things back. Click again to stop."
	if ns.CountCaptured() == 0 then
		line = line .. "\n\nNothing is captured yet: tick parts in the list."
	elseif ns.Moments.InEditMode() then
		line = line .. "\n\nEdit Mode is open, and everything shows while it is."
	end
	GameTooltip:AddLine(line, 1, 0.82, 0, true)
	GameTooltip:Show()
end

-- Lays the rows out again for the window's width (it was resized).
local function Relayout()
	local width = ns.Plain(panel:GetWidth())
	if not width then
		return
	end
	Columns(width)
	for _, row in ipairs(rows) do
		PlaceRow(row)
	end
end

-- Remembers the window's size (after a drag of the grip).
local function SaveSize()
	ns.SetWindowSize(ns.Plain(panel:GetWidth()), ns.Plain(panel:GetHeight()))
end

local function Build()
	panel, inset = NewWindow()
	panel:Hide()
	local w = ns.WINDOW
	local width, height = ns.db.window.width or w.width, ns.db.window.height or w.height
	-- Never bigger than the screen (a size kept from a bigger screen), but never
	-- smaller than everything needs either.
	local screenWidth, screenHeight = ns.Plain(UIParent:GetWidth()), ns.Plain(UIParent:GetHeight())
	if screenWidth and screenWidth > 0 then
		width = math.max(w.minWidth, math.min(width, math.floor(screenWidth - 20)))
	end
	if screenHeight and screenHeight > 0 then
		height = math.max(w.minHeight, math.min(height, math.floor(screenHeight - 40)))
	end
	panel:SetSize(width, height)
	Columns(width)
	panel:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
	panel:SetFrameStrata("DIALOG")
	panel:SetToplevel(true)
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:SetClampedToScreen(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
	end)
	if type(panel.SetTitle) == "function" then
		panel:SetTitle(ns.title)
	end
	if UISpecialFrames then
		tinsert(UISpecialFrames, "ClearViewOptions") -- Escape closes it
	end

	-- Above the list: the switch, and the version.
	local master = Checkbox(panel, "enabled", 30, function()
		return ns.settings.enabled
	end, function(value)
		ns.SetFlag("enabled", value)
	end)
	master:SetPoint("TOPLEFT", panel, "TOPLEFT", 62, -26)
	masterText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	masterText:SetPoint("LEFT", master, "RIGHT", 2, 0)
	local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hint:SetPoint("LEFT", masterText, "RIGHT", 12, 0)
	hint:SetText("(right-click the minimap button does the same)")
	versionText = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	versionText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -36)
	versionText:SetText("v" .. tostring(ns.version))
	-- Left of the version: whose settings these are.
	local profile = ProfileControl(panel)
	profile:SetPoint("RIGHT", versionText, "LEFT", -12, 0)
	profileText = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	profileText:SetPoint("RIGHT", profile, "LEFT", -6, 0)
	profileText:SetText("Settings for")
	local profileHover = CreateFrame("Frame", nil, panel)
	profileHover:SetPoint("TOPLEFT", profileText, "TOPLEFT", -4, 6)
	profileHover:SetPoint("BOTTOMRIGHT", profileText, "BOTTOMRIGHT", 4, -6)
	profileHover:EnableMouse(true)
	profileHover:SetScript("OnEnter", ProfileTooltip)
	profileHover:SetScript("OnLeave", function(self)
		if GameTooltip:IsOwned(self) then
			GameTooltip:Hide()
		end
	end)
	buttons.profileHover = profileHover

	BuildList()

	-- The bar under the inset: what is going on now, and the test.
	statusText = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	statusText:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 14, 9)
	testButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	testButton:SetSize(130, 22)
	testButton:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -26, 4)
	testButton:SetScript("OnClick", function()
		ClickSound()
		ns.Safe("options", ns.Test)
		RefreshStatus()
	end)
	testButton:SetScript("OnEnter", TestTooltip)
	testButton:SetScript("OnLeave", function(self)
		if GameTooltip:IsOwned(self) then
			GameTooltip:Hide()
		end
	end)
	buttons.test = testButton

	-- The grip in the bottom right corner: drag it to make the window bigger or
	-- smaller (never smaller than everything needs).
	panel:SetResizable(true)
	pcall(panel.SetResizeBounds, panel, w.minWidth, w.minHeight, w.maxWidth, w.maxHeight)
	local grip = CreateFrame("Button", nil, panel)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -6, 6)
	grip:SetFrameLevel(panel:GetFrameLevel() + 10) -- above the window's border
	grip:SetNormalTexture(GRIP .. "Up")
	grip:SetHighlightTexture(GRIP .. "Highlight")
	grip:SetPushedTexture(GRIP .. "Down")
	grip:SetScript("OnMouseDown", function(_, mouseButton)
		if mouseButton == "LeftButton" then
			panel:StartSizing("BOTTOMRIGHT")
		end
	end)
	grip:SetScript("OnMouseUp", function()
		panel:StopMovingOrSizing()
		ns.Safe("options", SaveSize)
	end)
	grip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Drag to make the window bigger or smaller.", 1, 1, 1)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function(self)
		if GameTooltip:IsOwned(self) then
			GameTooltip:Hide()
		end
	end)
	buttons.resize = grip

	-- Hooked, not set: the game's frame may have scripts of its own.
	panel:HookScript("OnSizeChanged", function()
		ns.Safe("options", Relayout)
	end)
	panel:HookScript("OnShow", function()
		Options.Refresh()
	end)
	panel:HookScript("OnHide", function()
		SetHovered(nil)
	end)
	panel:HookScript("OnUpdate", function(_, elapsed)
		sinceHover = sinceHover + elapsed
		sinceStatus = sinceStatus + elapsed
		if sinceHover >= 0.05 then
			sinceHover = 0
			UpdateHover()
		end
		if sinceStatus >= 0.2 then
			sinceStatus = 0
			RefreshStatus()
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Showing the settings
-- ---------------------------------------------------------------------------

function Options.Refresh()
	if not panel then
		return
	end
	for _, control in pairs(controls) do
		ns.Safe("options", control.refresh, control)
	end
	-- A part the game has not put on screen is named in grey.
	for _, row in pairs(partRows) do
		Color(row.text, ns.Elements.Found(row.element) and WHITE or GREY)
	end
	-- Rows that do nothing while another setting is off are grey: the chat's
	-- while no chat part is captured, "After a fight" while "Show in combat" is
	-- off, each "Hides after" while its "Show on mouse-over", "Show on key
	-- press" or "Show on hit or heal" is off, and the hits' rows while neither
	-- Player nor Pet Frame is captured.
	for _, row in ipairs(dimRows) do
		if not row.keepColor then
			Color(row.text, row.dimWhen() and GREY or WHITE)
		end
	end
	for _, row in pairs(groupRows) do
		local n = 0
		for _, element in ipairs(row.category.elements) do
			if ns.profile.captured[element.key] then
				n = n + 1
			end
		end
		row.count:SetText(n .. "/" .. #row.category.elements)
		Color(row.text, GOLD)
	end
	countText:SetText(ns.CountCaptured() .. " of " .. #ns.Elements.List() .. " captured")
	if ns.settings.enabled then
		masterText:SetText("Hiding: ON")
		masterText:SetTextColor(0.25, 1, 0.25)
	else
		masterText:SetText("Hiding: OFF")
		masterText:SetTextColor(1, 0.3, 0.3)
	end
	RefreshStatus()
end

-- Opens or closes the window. If it cannot be built on this client, says so and
-- points at the slash commands.
function Options.Toggle()
	if not panel and not buildError then
		local ok, err = pcall(Build)
		if not ok then
			buildError = tostring(err)
			pcall(ns.LogError, "options", err)
			if panel then
				pcall(panel.Hide, panel)
			end
			panel = nil
			statusText = nil
		end
	end
	if buildError then
		ns.Print("the settings window could not be built (" .. buildError .. "). |cffffd100/cv help|r lists the same settings as commands.")
		return false
	end
	panel:SetShown(not panel:IsShown())
	return true
end

function Options.IsShown()
	return panel ~= nil and panel:IsShown()
end

-- Every tick box, by its key ("enabled", "combat", "hover", "keys", "hits", "minimap",
-- "chatTyping", "chatPlayers", "chatGame", "part:<part>", "group:<group>",
-- "group:all"), the choices of seconds ("combatStay", "hoverStay", "keyStay", "hitStay", "chatStay":
-- a dropdown, or on an older client a button), "profile" (Settings for), and
-- the buttons, by name (for tests and diagnosis).
function Options.Controls()
	return controls, buttons
end

-- Each part's row and each group's title row, by key, the chat settings' rows,
-- the "After a fight" row, the pointer's "Hides after" row, the chat settings'
-- title, the key press's "Hides after" row, and "Show on hit or heal" with its
-- "Hides after" (for tests).
function Options.Rows()
	return partRows, groupRows, chatRows, combatRows, hoverRows, chatTitle, keyRows, hitRows
end

-- How tall each column's content is and the room the inset has for it, how
-- wide the columns reach and the room for that, and the columns' width (for
-- tests).
function Options.Layout()
	local used = {}
	for i, h in ipairs(columnsUsed) do
		used[i] = h
	end
	return used, panel:GetHeight() - INSET_TOP - INSET_BOTTOM, columnX[#columnX] + columnWidth,
		panel:GetWidth() - INSET_SIDES, columnWidth
end

-- Every row with a name (for tests: does each name have room?).
function Options.AllRows()
	return rows
end

-- The portrait's texture coordinates (for tests).
function Options.PortraitCoords()
	return PORTRAIT_COORDS
end

-- Back to the default size (the reset).
function Options.ResetSize()
	if panel then
		panel:SetSize(ns.WINDOW.width, ns.WINDOW.height)
	end
end

-- The lines of text the window writes itself (for tests and diagnosis).
function Options.Texts()
	return { status = statusText, version = versionText, master = masterText, count = countText, profile = profileText }
end
