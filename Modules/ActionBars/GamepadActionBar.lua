--[[Gamepad Action Bar]]--
local _, addonTable = ...
local addon = addonTable.addon

--[[
    Blizzard_GamepadActionBars (WoW Forever only, the module doesn't exist on Retail)
    - GamepadMainActionBarFrame holds every bar of the gamepad UI in its PageUnit: the top, left, right and bottom bar,
      the possess and stance bar, the friendly/hostile targeting and shortcut bars and the two class action buttons.
      Blizzard shows the frame while the gamepad UI is active and hides it in the mouse/keyboard UI.
    - Blizzard never sets the alpha of GamepadMainActionBarFrame itself (only the PageUnit's while a flyout is open)
      and Edit Mode has no opacity setting for it, our alpha doesn't conflict with Blizzard's.
    - Flyouts are reparented to UIParent while open (GamepadFlyoutMixin:AttachToButton), they stay visible
      while the bar is faded out.
    - Mouseover uses OnEnter/OnLeave hooks on the buttons instead of the shared poller: every button already has
      OnEnter/OnLeave scripts (ActionBarButtonTemplate, PetActionButtonMixin on the possess bar), so hooking them
      doesn't change their mouse handling, and unlike the poller it costs nothing while the frame is shown.
      The gamepad HUD cursor is its own frame and doesn't fire OnEnter, gamepad players rely on the
      triggers instead (e.g. GAMEPAD_MODIFIER_UPDATE in Statuses/GamepadModifier.lua).
]]

local GamepadMainActionBarFrame = _G.GamepadMainActionBarFrame
local pageUnit = GamepadMainActionBarFrame and GamepadMainActionBarFrame.PageUnit

if not (pageUnit and pageUnit.actionBars) then
    return
end

-- GamepadActionBarTemplate and GamepadPossessActionBarTemplate: Left/Right.ActionButton1-4
local SIDES = {"Left", "Right"}
local BUTTONS_PER_SIDE = 4

local function collect_buttons()
    local buttons = {}
    local seen = {}
    local function add(button)
        if button and not seen[button] then
            seen[button] = true
            buttons[#buttons + 1] = button
        end
    end
    for _, actionBar in pairs(pageUnit.actionBars) do
        for _, sideKey in ipairs(SIDES) do
            local side = actionBar[sideKey]
            if side then
                for i = 1, BUTTONS_PER_SIDE do
                    add(side["ActionButton" .. i])
                end
            end
        end
    end
    add(pageUnit.LeftClassAction)
    add(pageUnit.RightClassAction)
    return buttons
end

local mo_unit = {
    Parents = {GamepadMainActionBarFrame},
    visibilityEvent = "GAMEPAD_ACTION_BAR_UPDATE",
    scriptRegions = collect_buttons(),
    statusEvents = {},
}

mo_unit = addon:NewMouseoverUnit(mo_unit)

local module = addon:NewModule("GamepadActionBar")

function module:OnEnable()
    local dbObj = addon.db.profile["GamepadActionBar"]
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
    mo_unit:Disable()
end

function module:GetMouseoverUnit()
    return mo_unit
end
