local _, addonTable = ...
local addon = addonTable.addon

--[[
    Blizzard_DamageMeter (Retail + Forever)
    - DamageMeter is the Edit Mode system frame and the parent of every session window
      (DamageMeterSessionWindow1..3), so fading it fades all windows incl. their SourceWindows.
    - Blizzard sets the alpha of each session window itself (Edit Mode "Transparency"),
      that is why we only touch the alpha of the DamageMeter frame.
    - Session windows are created on demand and are almost completely covered by mouse enabled
      ScrollBox entries (pooled frames). OnEnter/OnLeave hooks are therefore unreliable here,
      Blizzard itself polls IsMouseOver() in DamageMeterSessionWindowMixin:OnUpdate.
      This module uses the shared poller (Utils/MousePoller.lua) while the meter is shown.
]]

local DamageMeter = _G.DamageMeter

local MAX_SESSION_WINDOWS = 3 -- MAX_DAMAGE_METER_SESSION_WINDOWS in DamageMeter.lua (local)
local SESSION_WINDOW_PREFIX = "DamageMeterSessionWindow"

local issecretvalue = issecretvalue

local function is_true(value)
    if issecretvalue and issecretvalue(value) then
        return false
    end
    return value == true
end

local function is_menu_open(dropdown)
    return dropdown and dropdown.IsMenuOpen and dropdown:IsMenuOpen() or false
end

local function is_session_window_hovered(window)
    if not window or not is_true(window:IsVisible()) then
        return false
    end
    -- IsMouseOver checks the rect, so this also works when the window is set to non interactive
    if is_true(window:IsMouseOver()) then
        return true
    end
    local sourceWindow = window.MinimizeContainer and window.MinimizeContainer.SourceWindow
    if sourceWindow and is_true(sourceWindow:IsVisible()) and is_true(sourceWindow:IsMouseOver()) then
        return true
    end
    -- keep the meter visible while one of its dropdown menus is open
    if is_menu_open(window.SessionDropdown) or is_menu_open(window.DamageMeterTypeDropdown) or is_menu_open(window.SettingsDropdown) then
        return true
    end
    return false
end

local mo_unit = {
    Parents = {DamageMeter},
    pollingFrame = DamageMeter,
    visibilityEvent = "DAMAGE_METER_UPDATE",
    scriptRegions = {},
    statusEvents = {},
}

mo_unit = addon:NewMouseoverUnit(mo_unit)

function mo_unit:IsHovered()
    if not is_true(DamageMeter:IsVisible()) then
        return false
    end
    for i = 1, MAX_SESSION_WINDOWS do
        if is_session_window_hovered(_G[SESSION_WINDOW_PREFIX .. i]) then
            return true
        end
    end
    return false
end

local module = addon:NewModule("DamageMeter")

function module:OnEnable()
    -- Blizzard_DamageMeter can be disabled by the user
    if not DamageMeter then
        return
    end
    local dbObj = addon.db.profile["DamageMeter"]
    if dbObj.useCustomDelay then
        mo_unit.delay = dbObj.delay
    end
    mo_unit.minAlpha = dbObj.minAlpha
    mo_unit.maxAlpha = dbObj.maxAlpha
    if dbObj.useCustomAnimationSpeed then
        mo_unit.animationSpeed_In = dbObj.animationSpeed_In
        mo_unit.animationSpeed_Out = dbObj.animationSpeed_Out
    end
    mo_unit.statusEvents = {}
    for event, _ in pairs(addonTable.events) do
        if dbObj[event] then
            table.insert(mo_unit.statusEvents, event)
        end
    end
    for link, value in pairs(dbObj.links) do
        if value == true then
            addon:LinkMouseoverUnit(mo_unit, link)
        end
    end
    mo_unit:Enable()
end

function module:OnDisable()
    if not DamageMeter then
        return
    end
    mo_unit:Disable()
end

function module:GetMouseoverUnit()
    return mo_unit
end
