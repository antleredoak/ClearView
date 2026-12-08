-- luacheck settings for ClearView (https://github.com/lunarmodules/luacheck)
std = "lua51"
max_line_length = false
exclude_files = { "tests/" }

-- What the addon sets: its saved variables and its slash command.
globals = {
	"ClearViewDB",
	"SLASH_CLEARVIEW1",
	"SLASH_CLEARVIEW2",
	"SlashCmdList",
}

-- What it reads from the game.
read_globals = {
	"AddonCompartmentFrame", "CHAT_FRAMES", "COMBATLOG", "C_AddOns", "C_Texture", "C_Timer",
	"ChatFrameUtil", "ChatTypeInfo", "CreateFrame", "FCF_OpenTemporaryWindow", "GetActionButtonForID", "GetCurrentKeyBoardFocus", "EditModeManagerFrame", "EventRegistry", "GameTooltip", "GetCursorInfo", "GetCursorPosition",
	"GetMinimapShape", "GetMouseFoci", "GetNumGroupMembers", "GetTime", "HasOverrideActionBar",
	"HasVehicleActionBar", "InCombatLockdown", "IsInInstance", "IsInRaid", "MinimalSliderWithSteppersMixin",
	"Minimap", "NUM_CHAT_WINDOWS", "PlaySound", "SOUNDKIT", "UIParent", "UISpecialFrames", "UnitAffectingCombat",
	"UnitCanAttack", "UnitCastingInfo", "UnitChannelInfo", "UnitExists", "UnitHasVehicleUI", "UnitInVehicle",
	"UnitIsDeadOrGhost", "UnitName", "GetRealmName", "WorldFrame", "geterrorhandler", "hooksecurefunc", "issecretvalue", "strtrim", "time",
	"tinsert",
}
