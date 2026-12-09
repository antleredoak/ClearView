-- SPDX-License-Identifier: MIT
-- More of the stand-in client for ClearView: the game's frames that can fade (with
-- the calls the game refuses on them), the mouse, units and combat, casting,
-- vehicles, the cursor, instances, modifier keys, chat, Edit Mode, and the
-- newer templates of the settings window. Loaded after mock_base.lua.

-- type() of a secret value is the type of what it hides.
local baseType = type
function type(value)
	if M.IsSecret(value) then
		return baseType(value.secretValue)
	end
	return baseType(value)
end

-- ---------------------------------------------------------------------------
-- Widgets: extra methods
-- ---------------------------------------------------------------------------

local function ClassOf(obj)
	return getmetatable(obj)
end

local sampleTexture = UIParent:CreateTexture()
local sampleFont = UIParent:CreateFontString()
local Texture = ClassOf(sampleTexture)
local FontString = ClassOf(sampleFont)
local frameClasses = {}
for _, kind in ipairs({ "Frame", "Button", "CheckButton", "Slider", "GameTooltip" }) do
	local f = CreateFrame(kind)
	f:Hide()
	frameClasses[#frameClasses + 1] = ClassOf(f)
end

function Texture:SetVertexColor(r, g, b, a) self.vertexColor = { r, g, b, a or 1 } end
function FontString:SetTextColor(r, g, b, a) self.textColor = { r, g, b, a } end
function FontString:GetTextColor() local c = self.textColor or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end

-- UIPanelButtonTemplate: a plain button with SetText.
local applyTemplate = M.ApplyTemplate
function M.ApplyTemplate(frame, name)
	if name == "UIPanelButtonTemplate" then
		return
	end
	return applyTemplate(frame, name)
end

-- ---------------------------------------------------------------------------
-- The mouse
-- ---------------------------------------------------------------------------
-- M.mouseOver: the frame (or region) the mouse is over; it is also over that
-- frame's ancestors. M.focus: what the game says has the mouse (GetMouseFoci),
-- usually the same frame; something lying on top of it otherwise.

-- In the game a frame's IsMouseOver is its own rectangle. Children usually lie
-- inside it (a bar's buttons), so the mouse over a child is over its parent too;
-- a frame marked ownRectOnly has children elsewhere (the damage meter's windows).
local function IsMouseOver(self)
	local f = M.mouseOver
	while f do
		if f == self then return true end
		if self.ownRectOnly then return false end
		f = f.parent
	end
	return false
end
Texture.IsMouseOver = IsMouseOver
for _, class in ipairs(frameClasses) do
	class.IsMouseOver = IsMouseOver
end

function GetMouseFoci()
	local focus = M.focus
	if focus == nil then focus = M.mouseOver end
	if focus == nil then return {} end
	return { focus }
end

function M.Hover(frame, focus)
	M.mouseOver = frame
	M.focus = focus
end
function M.Unhover()
	M.mouseOver = nil
	M.focus = nil
end

-- The player drags a window's resize grip until the window is w x h: the
-- mouse goes down on the grip (the window must start sizing from its corner),
-- the size follows the mouse within the window's bounds, the mouse comes up.
function M.DragResize(frame, grip, w, h)
	local down = grip:GetScript("OnMouseDown")
	assert(down, "DragResize: the grip has no OnMouseDown")
	down(grip, "LeftButton")
	assert(frame.sizing == "BOTTOMRIGHT", "DragResize: the window did not start sizing from its corner")
	local minW, minH, maxW, maxH = frame:GetResizeBounds()
	if frame.bounds then
		w = math.max(minW, math.min(maxW, w))
		h = math.max(minH, math.min(maxH, h))
	end
	frame:SetSize(w, h)
	local up = grip:GetScript("OnMouseUp")
	if up then up(grip, "LeftButton") end
	assert(not frame.sizing, "DragResize: the window kept sizing after the mouse came up")
end

-- ---------------------------------------------------------------------------
-- The newer UI pieces: atlases, Edit Mode, the portrait frame, tab system,
-- minimal slider and dropdown menu templates. M.UseLegacyClient() takes them
-- away, as on a client without them.
-- ---------------------------------------------------------------------------

M.atlases = {
	["checkbox-minimal"] = { 30, 29 },
	["checkmark-minimal"] = { 30, 29 },
	["Options_HorizontalDivider"] = { 380, 2 },
}
C_Texture = {}
function C_Texture.GetAtlasInfo(name)
	local a = not M.noAtlases and M.atlases[name]
	if a then
		return { width = a[1], height = a[2], file = 12345, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 }
	end
	return nil
end

function Texture:SetAtlas(name, useSize)
	assert(rawtype(name) == "string", "SetAtlas: no name")
	assert(M.atlases[name], "SetAtlas: atlas not known to the client: " .. name)
	self.atlas = name
	self.texture = nil
	local a = M.atlases[name]
	if useSize and a then
		self.width, self.height = a[1], a[2]
	end
	return true
end
function Texture:GetAtlas() return self.atlas end

local Frame = ClassOf(CreateFrame("Frame"))
local Button = ClassOf(CreateFrame("Button"))
local CheckButton = ClassOf(CreateFrame("CheckButton"))
function Button:SetNormalAtlas(a) self.normalAtlas = a end
function Button:SetPushedAtlas(a) self.pushedAtlas = a end
function Button:SetFontObject(f) self.font = f end
function CheckButton:SetCheckedTexture(t) self.checkedTexture = t end
CheckButton.SetNormalAtlas, CheckButton.SetPushedAtlas = Button.SetNormalAtlas, Button.SetPushedAtlas
for _, class in ipairs(frameClasses) do
	class.IsForbidden = function(self)
		if self.secretForbidden then return M.Secret(false) end
		if M.forbiddenNil and not self.forbidden then return nil end -- a client that answers nil for "no"
		return self.forbidden == true
	end
end

local function NewClass(name, base)
	local class = { __type = name, __is = { [name] = true } }
	for k, v in pairs(base) do
		if class[k] == nil and k ~= "__type" and k ~= "__is" and k ~= "__index" then class[k] = v end
	end
	for k in pairs(base.__is) do class.__is[k] = true end
	class.__index = class
	return class
end

-- Dropdown buttons: SetupMenu's generator is run into a list of radios; the
-- text is the chosen radio's, or the default text when none is chosen.
local DropdownButton = NewClass("DropdownButton", Button)
function DropdownButton:SetDefaultText(text) self.defaultText = text end
function DropdownButton:SetupMenu(generator)
	self.generator = generator
	if self:IsShown() then self:GenerateMenu() end
end
local function UpdateText(self)
	self.text = nil
	for _, r in ipairs(self.radios) do
		if r.isSelected(r.data) then self.text = r.text end
	end
	if self.text == nil then self.text = self.defaultText end
end
function DropdownButton:GenerateMenu()
	local radios = {}
	local root = {}
	function root:CreateRadio(text, isSelected, setSelected, data)
		radios[#radios + 1] = { text = text, isSelected = isSelected, setSelected = setSelected, data = data }
	end
	self.generator(self, root)
	self.radios = radios
	UpdateText(self)
	self.generated = (self.generated or 0) + 1
end
function DropdownButton:IsMenuOpen() return self.menuOpen == true end
-- The player opens the menu and picks the radio with this text.
function M.PickMenu(dropdown, text)
	dropdown:GenerateMenu()
	dropdown.menuOpen = true
	local found = false
	for _, r in ipairs(dropdown.radios) do
		if r.text == text then
			found = true
			r.setSelected(r.data)
		end
	end
	assert(found, "PickMenu: no choice called " .. tostring(text))
	dropdown.menuOpen = false
	UpdateText(dropdown)
end

local rawCreateFrame = CreateFrame
local extraClasses = { DropdownButton = DropdownButton }
function CreateFrame(kind, name, parent, template)
	if M.failFrames and name and M.failFrames[name] then
		error("CreateFrame failed for " .. name)
	end
	local class = extraClasses[kind]
	if not class then
		return rawCreateFrame(kind, name, parent, template)
	end
	local frame = setmetatable({ name = name, parent = parent, template = template, shown = true }, class)
	M.frames[#M.frames + 1] = frame
	if name then _G[name] = frame end
	if template then
		for t in string.gmatch(template, "[^,%s]+") do M.ApplyTemplate(frame, t) end
	end
	return frame
end

-- EventRegistry: callbacks by event, called with their owner first.
EventRegistry = { callbacks = {} }
function EventRegistry:RegisterCallback(event, fn, owner)
	assert(rawtype(event) == "string" and rawtype(fn) == "function", "RegisterCallback: bad arguments")
	self.callbacks[event] = self.callbacks[event] or {}
	self.callbacks[event][owner or fn] = fn
	return owner
end
function EventRegistry:TriggerEvent(event, ...)
	for owner, fn in pairs(self.callbacks[event] or {}) do
		fn(owner, ...)
	end
end
function M.EnterEditMode()
	M.editMode = true
	EventRegistry:TriggerEvent("EditMode.Enter")
end
function M.ExitEditMode()
	M.editMode = false
	EventRegistry:TriggerEvent("EditMode.Exit")
end

-- The newer templates.
MinimalSliderWithSteppersMixin = {
	Event = { OnValueChanged = "OnValueChanged", OnInteractStart = "OnInteractStart", OnInteractEnd = "OnInteractEnd" },
	Label = { Left = 1, Right = 2, Top = 3, Min = 4, Max = 5 },
}
local modern = {}
modern.ButtonFrameTemplate = function(f)
	f.Inset = CreateFrame("Frame", nil, f)
	f.PortraitContainer = CreateFrame("Frame", nil, f)
	f.PortraitContainer.portrait = f.PortraitContainer:CreateTexture()
	f.TitleContainer = CreateFrame("Frame", nil, f)
	f.TitleContainer.TitleText = f.TitleContainer:CreateFontString(nil, "OVERLAY")
	f.CloseButton = CreateFrame("Button", nil, f)
	f.CloseButton:SetScript("OnClick", function() error("the game's close button: HideUIPanel") end)
	f.SetTitle = function(self, text) self.TitleContainer.TitleText:SetText(text) end
	f.SetPortraitToAsset = function(self, texture) self.PortraitContainer.portrait:SetTexture(texture) end
	f.SetPortraitTexCoord = function(self, ...) self.PortraitContainer.portrait:SetTexCoord(...) end
end
modern.TabSystemTemplate = function(f)
	f.tabs = {}
	function f:AddTab(text)
		local tab = CreateFrame("Button", nil, self)
		tab:SetText(text)
		local id = #self.tabs + 1
		tab:SetScript("OnClick", function() self:SetTab(id, true) end)
		self.tabs[id] = tab
		return id
	end
	function f:SetTabSelectedCallback(fn) self.callback = fn end
	function f:SetTab(id, user)
		if not self.callback(id, user) then
			self.selected = id
			for i, tab in ipairs(self.tabs) do tab:SetEnabled(i ~= id) end
		end
	end
end
modern.MinimalSliderWithSteppersTemplate = function(f)
	f.Slider = CreateFrame("Slider", nil, f)
	f.Back = CreateFrame("Button", nil, f)
	f.Forward = CreateFrame("Button", nil, f)
	f.LeftText = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	f.RightText = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	f.Labels = { f.LeftText, f.RightText }
	f.callbacks = {}
	function f:RegisterCallback(event, fn, owner) self.callbacks[event] = { fn, owner } end
	function f:Init(value, lo, hi, steps, formatters)
		self.Slider:SetMinMaxValues(lo, hi)
		self.Slider:SetValueStep((hi - lo) / steps)
		self.steps = steps
		self.formatters = formatters
		self.Slider:SetValue(value)
		self:FormatValue(value)
		self.Slider:SetScript("OnValueChanged", function(_, v)
			self:FormatValue(v)
			local cb = self.callbacks.OnValueChanged
			if cb then cb[1](cb[2], v) end
		end)
	end
	function f:FormatValue(v)
		for id, fmt in pairs(self.formatters or {}) do
			if self.Labels[id] then self.Labels[id]:SetText(fmt(v)) end
		end
	end
	function f:SetValue(v) self.Slider:SetValue(v) end
	function f:GetValue() return self.Slider:GetValue() end
end
modern.WowStyle1DropdownTemplate = function(f)
	assert(getmetatable(f).__type == "DropdownButton", "WowStyle1DropdownTemplate is a DropdownButton template")
end
local applyTemplate2 = M.ApplyTemplate
function M.ApplyTemplate(frame, name)
	if modern[name] then
		assert(not M.legacy, "CreateFrame: Couldn't find inherited node \"" .. name .. "\"")
		return modern[name](frame)
	end
	return applyTemplate2(frame, name)
end

function M.UseLegacyClient()
	M.legacy = true
	M.noAtlases = true
	MinimalSliderWithSteppersMixin = nil
	AddonCompartmentFrame = nil -- an older minimap: the button's ring art drawn at its older size
end

-- The newer minimap has the addon compartment button (WoW Forever does: dump).
AddonCompartmentFrame = CreateFrame("Button", "AddonCompartmentFrame", UIParent)

-- ---------------------------------------------------------------------------
-- The game's frames that can fade
-- ---------------------------------------------------------------------------
-- Each is a frame of the game: the addon may change its opacity (SetAlpha) and
-- read it, never show, hide, move, re-parent or change it otherwise (the game
-- refuses that on its protected frames in combat; the stand-in refuses it
-- always, so a slip shows up at once).

local REFUSED = {
	"Show", "Hide", "SetShown", "SetPoint", "ClearAllPoints", "SetAllPoints", "SetParent", "EnableMouse",
	"EnableMouseMotion", "SetScale", "SetFrameStrata", "SetFrameLevel", "SetScript", "SetSize", "SetWidth",
	"SetHeight", "RegisterEvent", "UnregisterAllEvents", "UnregisterEvent", "Raise", "SetMovable",
}

M.gameFrames = {}
M.missing = {} -- names to leave out of this client

local function Refuse(frame, label)
	for _, method in ipairs(REFUSED) do
		rawset(frame, method, function()
			error("ADDON_ACTION_BLOCKED: " .. label .. ":" .. method .. "()")
		end)
	end
end

-- Makes one of the game's frames (with a child that takes the mouse, as their buttons do).
function M.GameFrame(name, parent)
	if name and M.missing[name] then return nil end
	local frame = rawCreateFrame("Frame", name, parent or UIParent)
	frame.width, frame.height = 100, 40
	frame.button = rawCreateFrame("Button", name and (name .. "Child"), frame)
	Refuse(frame, name or "an unnamed frame")
	M.gameFrames[#M.gameFrames + 1] = frame
	return frame
end

-- The game shows or hides one of its frames (the addon may not).
function M.GameShow(frame, shown)
	frame.shown = shown and true or false
end

-- The game sets one of its frames' opacity (as UIFrameFadeOut does on chat tabs).
function M.GameSetAlpha(frame, alpha)
	frame:SetAlpha(alpha)
end

M.chatFrames = { "ChatFrame1", "ChatFrame2" }
CHAT_FRAMES = {}
NUM_CHAT_WINDOWS = 10
-- A chat window: its AddMessage is a plain function of the frame, as the game's
-- (ChatFrameMixin:AddMessage, copied into the frame); its box you type in
-- answers HasFocus and GetText.
function M.AddChatWindow(name)
	CHAT_FRAMES[#CHAT_FRAMES + 1] = name
	local frame = M.GameFrame(name)
	if frame then
		rawset(frame, "AddMessage", function(self, text)
			assert(rawtype(self) == "table", "AddMessage: no frame")
			self.lineCount = (self.lineCount or 0) + 1
			self.lastLine = text
		end)
	end
	M.GameFrame(name .. "Tab")
	local box = M.GameFrame(name .. "EditBox")
	if box then
		rawset(box, "HasFocus", function(self) return M.keyboard == self end)
		rawset(box, "GetText", function(self) return self.typed or "" end)
		box.chatFrame = frame
	end
	return frame
end
function M.RemoveChatWindow(name)
	for i, n in ipairs(CHAT_FRAMES) do
		if n == name then table.remove(CHAT_FRAMES, i) break end
	end
end

-- Every frame the addon's parts name, as the Forever client has them.
M.GAME_FRAME_NAMES = {
	"MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft", "MultiBar5", "MultiBar6",
	"MultiBar7", "StanceBar", "PetActionBar", "MultiCastActionBarFrame",
	"PlayerFrame", "PetFrame", "TargetFrame", "FocusFrame", "PartyFrame", "CompactPartyFrame", "CompactRaidFrameContainer",
	"CompactRaidFrameManager", "BuffFrame", "DebuffFrame",
	"EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer",
	"SwingTimerMainHandFrame", "SwingTimerOffHandFrame", "SwingTimerRangedFrame", "DamageMeter",
	"GeneralDockManager", "ChatFrameMenuButton", "ChatFrameChannelButton", "ChatFrameToggleVoiceDeafenButton",
	"ChatFrameToggleVoiceMuteButton", "QuickJoinToastButton", "MinimapCluster", "QueueStatusButton", "ObjectiveTrackerFrame",
	"MicroMenuContainer", "BagsBar", "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer",
	"GamepadMainActionBarFrame",
}

-- The status bars (Blizzard_StatusTrackingBar): the game's list of bars, and
-- which bar each of the two holders shows (by name, or nil for none).
local BARS = { None = -1, Reputation = 1, Honor = 2, Artifact = 3, Experience = 4, Azerite = 5, HouseFavor = 6 }
StatusTrackingBarInfo = { BarsEnum = BARS }
M.statusBars = { "Reputation", "Experience" } -- leveling, with a faction watched: reputation ranks first
function M.StatusBars(first, second)
	M.statusBars = { first, second }
	for i, name in ipairs({ "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }) do
		local holder = _G[name]
		if holder then
			local bar = M.statusBars[i]
			-- The game's own numbers when it has its list (a test may renumber it), else the usual ones.
			local enum = type(StatusTrackingBarInfo) == "table" and StatusTrackingBarInfo.BarsEnum or BARS
			holder.shownBarIndex = bar and enum[bar] or enum.None
			holder.shown = bar ~= nil
		end
	end
end

-- Controller mode (Blizzard_GamepadActionBars): the controller's action bars
-- show only while a controller is in use.
M.gamepad = false
function M.UseGamepad(on)
	M.gamepad = on and true or false
	if GamepadMainActionBarFrame then
		GamepadMainActionBarFrame.shown = M.gamepad
	end
end

-- Frames list their children and regions, in the order they were made (the
-- game's GetChildren and GetRegions). (The children are kept until a frame is
-- made or moves.)
M.childCache, M.parentEpoch = setmetatable({}, { __mode = "k" }), 0
for _, class in ipairs(frameClasses) do
	class.GetChildren = function(self)
		local cache = M.childCache[self]
		if not cache or cache.epoch ~= M.parentEpoch or cache.n ~= #M.frames then
			local list = {}
			for _, f in ipairs(M.frames) do
				if f.parent == self then list[#list + 1] = f end
			end
			cache = { epoch = M.parentEpoch, n = #M.frames, list = list }
			M.childCache[self] = cache
		end
		return unpack(cache.list)
	end
	local setParent = class.SetParent
	class.SetParent = function(self, parent)
		M.parentEpoch = M.parentEpoch + 1
		return setParent(self, parent)
	end
	class.GetRegions = function(self)
		local list = {}
		for _, r in ipairs(self.regionList or {}) do
			if r.parent == self then list[#list + 1] = r end
		end
		return unpack(list)
	end
	local create = class.CreateTexture
	class.CreateTexture = function(self, ...)
		local t = create(self, ...)
		self.regionList = self.regionList or {}
		self.regionList[#self.regionList + 1] = t
		return t
	end
end

-- The game moves one of its frames to another parent (the addon may not).
function M.GameSetParent(frame, parent)
	frame.parent = parent
	M.parentEpoch = M.parentEpoch + 1
end

-- The controller's frame as the game builds it (MainActionBarFrame.xml,
-- ActionBarTemplates.xml, PageUnit.lua): the page unit holds four anchors, each
-- with its bar (top: no trigger, left, right, bottom: both triggers); the
-- target bars are put under the top anchor; the class action buttons and their
-- prompts, the page tracker and the shoulder buttons' art are the page unit's.
-- M.pad holds them by name.
M.pad = {}
local function PadFrame(name, parent, key, label)
	local f = M.GameFrame(name, parent)
	if f and key then rawset(parent, key, f) end
	M.pad[label or key] = f
	return f
end
local function BuildGamepad()
	local root = GamepadMainActionBarFrame
	if not root or M.noPageUnit then
		if root then M.GameFrame("GamepadMainActionBarFramePageUnit", root) end
		return
	end
	local unit = PadFrame("GamepadMainActionBarFramePageUnit", root, "PageUnit")
	-- A bar: its d-pad half (Left, buttons 1-4) and its face buttons' half (Right, 5-8).
	local function Halves(bar)
		local buttons = {}
		for _, half in ipairs({ "Left", "Right" }) do
			local h = rawCreateFrame("Frame", nil, bar)
			rawset(bar, half, h)
			for i = 1, 4 do
				local b = rawCreateFrame("CheckButton", nil, h)
				rawset(h, "ActionButton" .. i, b)
				buttons[#buttons + 1] = b
			end
		end
		rawset(bar, "GetActionButtonByIndex", function(self, index) return buttons[index] end)
	end
	local bars = {}
	rawset(unit, "actionBars", bars)
	for _, side in ipairs({ "Top", "Left", "Right", "Bottom" }) do
		local anchor = PadFrame(unit.name .. side .. "CenteredAnchor", unit, side .. "CenteredAnchor", side .. "Anchor")
		local bar = PadFrame(anchor.name .. side .. "Bar", anchor, "Bar", side .. "Bar")
		Halves(bar)
		bars[string.lower(side) .. "Bar"] = bar
	end
	local top = unit.TopCenteredAnchor
	Halves(PadFrame(top.name .. "StanceBar", top, "StanceBar", "StanceBar"))
	for _, kind in ipairs({ "Friendly", "Hostile", "Shortcuts" }) do
		local bar = PadFrame(unit.name .. kind .. (kind == "Shortcuts" and "ActionBar" or "TargetingActionBar"), unit, kind .. "Bar", kind .. "Bar")
		Halves(bar)
		M.GameSetParent(bar, top)
	end
	PadFrame(unit.name .. "PageTracker", unit, "PageTracker")
	PadFrame(unit.name .. "LeftClassAction", unit, "LeftClassAction")
	PadFrame(unit.name .. "RightClassAction", unit, "RightClassAction")
	PadFrame(nil, unit, "LeftInputPrompt")
	PadFrame(nil, unit, "RightInputPrompt")
	for _, key in ipairs({ "LeftShoulderBackground", "RightShoulderBackground", "LeftShoulderIcon", "RightShoulderIcon" }) do
		local t = unit:CreateTexture()
		rawset(unit, key, t)
		M.pad[key] = t
	end
	-- Edit Mode's highlight (EditModeSystemTemplate), on the controller's frame itself.
	M.pad.Selection = M.GameFrame(nil, root)
	rawset(unit, "GetActiveBar", function() return M.activeBar end)
	-- A face or d-pad button: the active bar's button is pressed (the binding's handler).
	rawset(root, "PressActionButton", function(self, index, button, down)
		if down then
			M.padPressed = { bar = M.activeBar, index = index, button = M.activeBar:GetActionButtonByIndex(index) }
		end
	end)
	M.PickActiveBar()
end

-- The triggers and shoulder buttons (Blizzard_Gamepad HoldBindings.lua, PageUnit.lua):
-- the game chooses the bar the face buttons press: the right trigger's, the left
-- trigger's (it wins), the bottom bar for both; a shoulder button (targeting)
-- puts a target bar in the top bar's place; otherwise the top bar. A bar the
-- game puts in another's place (M.padOverride[side] = the stance bar) is chosen instead.
M.triggers, M.shoulders, M.padOverride = { left = false, right = false }, { left = false, right = false }, {}
function M.PickActiveBar()
	local p = M.pad
	local function Bar(side) return M.padOverride[side] or p[side .. "Bar"] end
	local bar
	if M.triggers.left and M.triggers.right then bar = Bar("Bottom")
	elseif M.triggers.left then bar = Bar("Left")
	elseif M.triggers.right then bar = Bar("Right")
	elseif M.shoulders.left then bar = p.FriendlyBar
	elseif M.shoulders.right then bar = p.HostileBar
	else bar = Bar("Top") end
	M.activeBar = bar
end
GamepadMode = {}
function GamepadMode.OnCrossBarModifierChanged(inMod, down)
	M.triggers[inMod] = down and true or false
	M.PickActiveBar()
end
function GamepadMode.OnLeftTargetModifierChanged(down)
	M.shoulders.left = down and true or false
	M.PickActiveBar()
end
function GamepadMode.OnRightTargetModifierChanged(down)
	M.shoulders.right = down and true or false
	M.PickActiveBar()
end
function GamepadMode.IsLeftModifierDown() return M.triggers.left end
function GamepadMode.IsRightModifierDown() return M.triggers.right end
function GamepadMode.IsTargetingModifierDown(flag) return M.shoulders.left or M.shoulders.right end

-- The player holds or lets go of a trigger ("left", "right") or a shoulder button.
function M.HoldTrigger(side, down)
	GamepadMode.OnCrossBarModifierChanged(side, down)
end
function M.HoldShoulder(side, down)
	if side == "left" then GamepadMode.OnLeftTargetModifierChanged(down) else GamepadMode.OnRightTargetModifierChanged(down) end
end
-- A face or d-pad button, down and up (GAMEPADACTIONBUTTON1-8).
function M.PadButton(index)
	GamepadMainActionBarFrame:PressActionButton(index, "LeftButton", true)
	GamepadMainActionBarFrame:PressActionButton(index, "LeftButton", false)
end
-- The game moves a stance bar into a group's place (GamepadOverrideBarMixin).
function M.PadOverride(side, on)
	local bar = M.pad.StanceBar
	M.padOverride[side] = on and bar or nil
	M.GameSetParent(bar, on and M.pad[side .. "Anchor"] or M.pad.TopAnchor)
	M.PickActiveBar()
end
-- A class action flyout opens: the game moves the button into it (FlyoutRadial.lua).
function M.OpenClassFlyout(side, open)
	local button = M.pad[side .. "ClassAction"]
	if open then
		M.flyout = M.flyout or M.GameFrame("GamepadClassFlyoutStandIn", UIParent)
		M.GameSetParent(button, M.flyout)
	else
		M.GameSetParent(button, GamepadMainActionBarFrame.PageUnit)
	end
end

-- The keyboard's action bar keys (Bindings_Camelot.xml), and the functions they run.
local MULTI_BARS = { "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft", "MultiBar5", "MultiBar6", "MultiBar7" }
M.keyPressed = {}
local function Pushed(button)
	M.keyPressed[#M.keyPressed + 1] = button
end
local function ButtonForID(id)
	if M.override then return M.overrideButtons and M.overrideButtons[id] end
	return M.actionButtons and M.actionButtons[id]
end
GetActionButtonForID = ButtonForID
function ActionButtonDown(id) local b = ButtonForID(id); if b then Pushed(b) end end
function ActionButtonUp(id) end
function MultiActionButtonDown(barName, id) local bar = _G[barName]; if bar then Pushed(bar.button) end end
function MultiActionButtonUp(barName, id) end
local function BuildBindings()
	-- Action Bar 1's buttons sit in containers on MainActionBar (ActionBar.lua); a
	-- vehicle's bar has 6 of its own.
	M.actionButtons, M.overrideButtons = {}, {}
	if MainActionBar then
		for i = 1, 12 do
			local container = M.GameFrame("MainActionBarButtonContainer" .. i, MainActionBar)
			M.actionButtons[i] = M.GameFrame("ActionButton" .. i, container)
		end
	end
	local override = M.GameFrame("OverrideActionBar", UIParent)
	for i = 1, 6 do M.overrideButtons[i] = M.GameFrame("OverrideActionBarButton" .. i, override) end
	if PetActionBar then
		rawset(PetActionBar, "PetActionButtonDown", function(self, id) Pushed(self.button) end)
	end
	if StanceBar then
		rawset(StanceBar, "Select", function(self, id) Pushed(self.button) end)
	end
end
-- A key bound to an action bar button, pressed and let go.
function M.PressKey(command)
	local n = tonumber(string.match(command, "^ACTIONBUTTON(%d+)$") or "")
	if n then ActionButtonDown(n); ActionButtonUp(n) return end
	local bar, b = string.match(command, "^MULTIACTIONBAR(%d)BUTTON(%d+)$")
	if bar then
		MultiActionButtonDown(MULTI_BARS[tonumber(bar)], tonumber(b))
		MultiActionButtonUp(MULTI_BARS[tonumber(bar)], tonumber(b))
		return
	end
	n = tonumber(string.match(command, "^BONUSACTIONBUTTON(%d+)$") or "")
	if n then PetActionBar:PetActionButtonDown(n) return end
	n = tonumber(string.match(command, "^SHAPESHIFTBUTTON(%d+)$") or "")
	if n then StanceBar:Select(n) return end
	error("PressKey: no such key command " .. command)
end

-- The game's UNIT_COMBAT, the event behind the numbers on the portraits
-- (CombatFeedback.lua): whose portrait, what kind ("WOUND", "HEAL",
-- "ENERGIZE", "MISS", ...), flags, the amount (always secret on Forever:
-- ForeverAPI's probe saw only "s,s,s,S,n") and the school.
-- opts: flags, amount, secretUnit, secretKind.
function M.Hit(unit, kind, opts)
	opts = opts or {}
	M.Fire("UNIT_COMBAT", opts.secretUnit and M.Secret(unit) or unit, opts.secretKind and M.Secret(kind) or kind,
		opts.flags or "", M.Secret(opts.amount or 120), 1)
end

-- Builds the game's screen (called by the scenarios' Boot, after any M.missing).
function M.BuildScreen()
	for _, name in ipairs(M.GAME_FRAME_NAMES) do
		M.GameFrame(name)
	end
	if DamageMeter then
		DamageMeter.ownRectOnly = true
		M.GameFrame("DamageMeterSessionWindow1", DamageMeter)
	end
	BuildGamepad()
	BuildBindings()
	M.StatusBars(M.statusBars[1], M.statusBars[2])
	M.UseGamepad(M.gamepad)
	for _, name in ipairs(M.chatFrames) do
		M.AddChatWindow(name)
	end
	DEFAULT_CHAT_FRAME = _G.ChatFrame1
	if not M.noCombatLog then
		COMBATLOG = _G.ChatFrame2
	end
	-- The game's windows for setting up bars (hidden).
	for _, name in ipairs({ "PlayerSpellsFrame", "MacroFrame", "QuickKeybindFrame" }) do
		local w = rawCreateFrame("Frame", name, UIParent)
		w.shown = false
	end
end

-- ---------------------------------------------------------------------------
-- Units, combat, the group
-- ---------------------------------------------------------------------------

M.target = nil -- { hostile, dead, secretHostile, secretDead }
M.group = {} -- { combat, secret } per member (party1.. or raid1..)
M.inRaid = false

local function Secretly(value, secret)
	if secret then return M.Secret(value) end
	return value
end

function UnitExists(token)
	if token == "player" then return true end
	if token == "target" then return M.target ~= nil end
	return false
end
function UnitCanAttack(a, b)
	if b == "target" and M.target then
		return Secretly(M.target.hostile == true, M.target.secretHostile)
	end
	return false
end
function UnitIsDeadOrGhost(token)
	if token == "target" and M.target then
		return Secretly(M.target.dead == true, M.target.secretDead)
	end
	return false
end
function UnitAffectingCombat(token)
	if token == "player" then return M.combat == true end
	local n = tonumber(string.match(token, "^party(%d)$") or string.match(token, "^raid(%d+)$") or "")
	local member = n and M.group[n]
	if member then
		M.groupAsked = (M.groupAsked or 0) + 1
		return Secretly(member.combat == true, member.secret)
	end
	return false
end
function GetNumGroupMembers()
	local n = #M.group
	if n == 0 then return 0 end
	if M.inRaid then return n end
	return n + 1
end
function IsInRaid() return M.inRaid end

function M.SetTarget(data)
	M.target = data
	M.Fire("PLAYER_TARGET_CHANGED")
end

-- You go into combat and out of it, the way the game tells addons.
function M.EnterCombat()
	M.combat = true
	M.Fire("PLAYER_REGEN_DISABLED")
end
function M.LeaveCombat()
	M.combat = false
	M.Fire("PLAYER_REGEN_ENABLED")
end

-- Casting: M.casting or M.channeling is the spell's name while it lasts.
function UnitCastingInfo(token)
	if token == "player" and M.casting then return Secretly(M.casting, M.secretCast), "", 1 end
	return nil
end
function UnitChannelInfo(token)
	if token == "player" and M.channeling then return Secretly(M.channeling, M.secretCast), "", 1 end
	return nil
end
function M.StartCast(name, channel)
	if channel then
		M.channeling = name
		M.Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "Cast-1", 1)
	else
		M.casting = name
		M.Fire("UNIT_SPELLCAST_START", "player", "Cast-1", 1)
	end
end
function M.StopCast()
	local channel = M.channeling ~= nil
	M.casting, M.channeling = nil, nil
	M.Fire(channel and "UNIT_SPELLCAST_CHANNEL_STOP" or "UNIT_SPELLCAST_STOP", "player", "Cast-1", 1)
end

-- Vehicles and the bars the game puts in place of yours.
M.vehicle, M.override = false, false
function UnitHasVehicleUI(token) return token == "player" and M.vehicle end
function UnitInVehicle(token) return token == "player" and M.vehicle end
function HasOverrideActionBar() return M.override end
function HasVehicleActionBar() return M.vehicle end

-- The cursor: M.cursor is what it holds ("spell", "item", "money", ...).
function GetCursorInfo()
	if M.cursor then return Secretly(M.cursor, M.secretCursor), 1234 end
	return nil
end
function M.PickUp(kind)
	M.cursor = kind
	M.Fire("CURSOR_CHANGED", false)
	if kind == "spell" or kind == "item" or kind == "macro" then
		M.grid = true
		M.Fire("ACTIONBAR_SHOWGRID")
	end
end
function M.Drop()
	local had = M.cursor
	M.cursor = nil
	M.Fire("CURSOR_CHANGED", true)
	if had == "spell" or had == "item" or had == "macro" then
		M.grid = false
		M.Fire("ACTIONBAR_HIDEGRID")
	end
end

-- Instances: "none", "party", "raid", "pvp", "arena", "scenario".
M.instance = "none"
function IsInInstance() return M.instance ~= "none", M.instance end

-- Modifier keys.
M.keys = {}
function IsShiftKeyDown() return M.keys.shift == true end
function IsControlKeyDown() return M.keys.ctrl == true end
function IsAltKeyDown() return M.keys.alt == true end
function M.HoldKey(key, down)
	M.keys[key] = down and true or false
	M.Fire("MODIFIER_STATE_CHANGED", string.upper(key), down and 1 or 0)
end

-- ---------------------------------------------------------------------------
-- Chat: messages and typing
-- ---------------------------------------------------------------------------
-- As in the Forever client (Blizzard_ChatFrameBase): every chat type has a
-- number (ChatTypeInfo[type].id, from GetChatTypeIndex). A chat window shows a
-- message with AddMessage: players' messages (and NPC speech) pass the number
-- and the event; the game's own lines pass the number only; print (other
-- addons) passes neither and goes to DEFAULT_CHAT_FRAME. ChatFrame2 is the
-- combat log (IsCombatLog).

local CHAT_TYPES = {
	"SYSTEM", "SAY", "PARTY", "RAID", "GUILD", "OFFICER", "GUILD_DISCORD", "YELL", "WHISPER", "SMART_WHISPER",
	"WHISPER_INFORM", "REPLY", "EMOTE", "TEXT_EMOTE", "MONSTER_SAY", "MONSTER_PARTY", "MONSTER_YELL", "MONSTER_WHISPER",
	"MONSTER_EMOTE", "CHANNEL", "CHANNEL_JOIN", "CHANNEL_LEAVE", "CHANNEL_LIST", "CHANNEL_NOTICE", "CHANNEL_NOTICE_USER",
	"TARGETICONS", "AFK", "DND", "IGNORED", "SKILL", "LOOT", "CURRENCY", "MONEY", "OPENING", "TRADESKILLS", "PET_INFO",
	"COMBAT_MISC_INFO", "COMBAT_XP_GAIN", "COMBAT_HONOR_GAIN", "COMBAT_FACTION_CHANGE", "BG_SYSTEM_NEUTRAL",
	"BG_SYSTEM_ALLIANCE", "BG_SYSTEM_HORDE", "RAID_LEADER", "RAID_WARNING", "RAID_BOSS_WHISPER", "RAID_BOSS_EMOTE",
	"QUEST_BOSS_EMOTE", "ENCOUNTER_EVENT", "FILTERED", "INSTANCE_CHAT", "INSTANCE_CHAT_LEADER", "RESTRICTED",
	"ACHIEVEMENT", "GUILD_ACHIEVEMENT", "PARTY_LEADER", "BN_WHISPER", "BN_WHISPER_INFORM", "BN_ALERT", "BN_BROADCAST",
	"BN_BROADCAST_INFORM", "BN_INLINE_TOAST_ALERT", "BN_INLINE_TOAST_BROADCAST", "BN_INLINE_TOAST_BROADCAST_INFORM",
	"BN_WHISPER_PLAYER_OFFLINE", "PET_BATTLE_COMBAT_LOG", "PET_BATTLE_INFO", "COMMUNITIES_CHANNEL", "VOICE_TEXT",
	"COLLECTED_APPEARANCE", "GUILD_ITEM_LOOTED", "PING",
}
for i = 1, 20 do CHAT_TYPES[#CHAT_TYPES + 1] = "CHANNEL" .. i end
local chatIndex = {}
ChatTypeInfo = {}
for i, chatType in ipairs(CHAT_TYPES) do
	chatIndex[chatType] = i + 2 -- numbers that are not positions in the list
	ChatTypeInfo[chatType] = { r = 1, g = 1, b = 1, id = i + 2 }
end
function GetChatTypeIndex(chatType)
	assert(rawtype(chatType) == "string", "Usage: GetChatTypeIndex(type)")
	return chatIndex[chatType] or 0
end

function IsCombatLog(frame)
	return frame == _G.ChatFrame2 and not M.noCombatLog
end
-- The game's combat log loads (Blizzard_CombatLog names its window).
function M.LoadCombatLog()
	M.noCombatLog = false
	COMBATLOG = _G.ChatFrame2
end

-- What the test sent, whatever the addon makes of it: M.onLine(frame, how,
-- chatType) is called for every message, M.lines counts them.
M.lines = 0
local function Sent(frame, how, chatType)
	M.lines = M.lines + 1
	if M.onLine then M.onLine(frame, how, chatType) end
end

-- A message in a chat window, the way the game's handler adds it.
-- how: "event" (players' messages, NPC speech: the number and the event),
-- "number" (the game's own lines: the number only), "none" (nothing but the text).
-- opts.secret: the text is secret; opts.secretAll: the number and the event too.
local chatInfo = ChatTypeInfo -- (a test may take the global away; the game's handler keeps its own)
function M.Line(frameName, chatType, how, opts)
	opts = opts or {}
	local frame = _G[frameName or "ChatFrame1"]
	local text = "A line"
	if opts.secret or opts.secretAll then text = M.Secret(text) end
	local info = chatInfo[chatType or "SYSTEM"] or chatInfo.SYSTEM
	local number, event = info.id, "CHAT_MSG_" .. (chatType or "SYSTEM")
	if string.match(chatType or "", "^CHANNEL%d+$") then event = "CHAT_MSG_CHANNEL" end
	if opts.secretAll then number, event = M.Secret(number), M.Secret(event) end
	Sent(frame, how, chatType)
	if how == "event" then
		frame:AddMessage(text, info.r, info.g, info.b, number, 1, 2, event, {}, function() end)
	elseif how == "number" then
		frame:AddMessage(text, info.r, info.g, info.b, number)
	else
		frame:AddMessage(text)
	end
end

-- print goes to the chat too (the game's print handler: DEFAULT_CHAT_FRAME:AddMessage).
local basePrint = print
function print(...)
	basePrint(...)
	local frame = DEFAULT_CHAT_FRAME
	if frame and rawtype(frame.AddMessage) == "function" then
		Sent(frame, "none", nil)
		frame:AddMessage(M.chat[#M.chat])
	end
end

-- A chat event: fired (for anything listening), and shown in the first chat
-- window the way the game shows that type.
local PLAYER_EVENT_TYPES = { SAY = true, YELL = true, WHISPER = true, PARTY = true, GUILD = true, CHANNEL = true,
	MONSTER_SAY = true, EMOTE = true }
function M.Chat(event)
	M.Fire(event, "Hello", "Someone-Realm", "", "", "Someone", "", 0, 0, "", 0, 1, "Player-1", 0, false, false, false, false)
	local chatType = string.sub(event, 10)
	M.Line("ChatFrame1", chatType, PLAYER_EVENT_TYPES[chatType] and "event" or "number")
end

-- The game opens a window for a new whisper (whisper mode "popout"), then shows
-- the whisper in it.
M.tempWindows = 10
function FCF_OpenTemporaryWindow(chatType, chatTarget)
	M.tempWindows = M.tempWindows + 1
	return M.AddChatWindow("ChatFrame" .. M.tempWindows)
end
function M.PopoutWhisper()
	local frame = FCF_OpenTemporaryWindow("WHISPER", "Someone")
	M.Line(frame.name, "WHISPER", "event")
	return frame
end

-- Typing: the box you type in (ChatFrameUtil's active window), the keyboard,
-- and the game's callbacks when the box gains or loses the keyboard.
ChatFrameUtil = {}
function ChatFrameUtil.GetActiveWindow() return M.activeBox end
function GetCurrentKeyBoardFocus() return M.keyboard end

-- You press Enter and type.
function M.Type(text, boxName)
	local box = _G[boxName or "ChatFrame1EditBox"]
	M.activeBox = box
	M.keyboard = box
	box.typed = text or ""
	if not M.noChatCallbacks then EventRegistry:TriggerEvent("ChatFrame.OnEditBoxFocusGained", box) end
end
-- You press Enter again: the words go out (and come back as your own message),
-- the box closes. (Escape: the same without the words.)
function M.SendTyped(escape)
	local box = M.activeBox
	local text = box and box.typed or ""
	M.keyboard = nil
	if box then box.typed = "" end
	if not M.noChatCallbacks then EventRegistry:TriggerEvent("ChatFrame.OnEditBoxFocusLost", box) end
	M.activeBox = nil
	if text ~= "" and not escape then
		M.Line("ChatFrame1", "SAY", "event")
	end
end
-- You click somewhere else with words still in the box: it loses the keyboard
-- and stays open (the game deactivates it only when it is empty).
function M.ClickAway()
	local box = M.keyboard
	M.keyboard = nil
	if not M.noChatCallbacks then EventRegistry:TriggerEvent("ChatFrame.OnEditBoxFocusLost", box) end
	if box and (box.typed or "") == "" then M.activeBox = nil end
end
-- Whether you are typing, as the test sees it.
function M.IsTyping()
	return M.keyboard ~= nil or (M.activeBox ~= nil and (M.activeBox.typed or "") ~= "")
end

-- ---------------------------------------------------------------------------
-- Who is playing: the character's name and realm. M.character changes it for
-- the next Boot (logging in another character); nameSecret, nameUnknown and
-- noRealm stand for a game that has not said yet.
-- ---------------------------------------------------------------------------

M.character = { name = "Testchar", realm = "Testrealm" }
function UnitName(token)
	assert(rawtype(token) == "string", "UnitName: a unit token")
	if token ~= "player" then return nil end
	local c = M.character
	if c.nameUnknown then return nil, nil end
	if c.nameEmpty then return "", nil end
	if c.nameSecret then return M.Secret(c.name), nil end
	return c.name, nil
end
function GetRealmName()
	if M.character.noRealm then return "" end
	return M.character.realm
end
