local _, addonTable = ...
local addon = addonTable.addon

--[[
    Blizzard_PersonalResourceDisplay (Retail + WoW Forever, the frame is the same on both clients)
    - PersonalResourceDisplayFrame is an Edit Mode system parented to UIParent. It holds the health bar (HealthBarsContainer),
      the power bar (PowerBar), the alternate power bar (AlternatePowerBar) and the class resource bar (ClassFrameContainer),
      fading the frame fades all of them.
    - The class resource bar is created from a class template on the first OnShow (PersonalResourceDisplayMixin:SetupClassBar),
      reparented to ClassFrameContainer and stored in PersonalResourceDisplayFrame.classFrame. It is the only part that differs:
      Retail: Paladin, Rogue, Death Knight, Mage, Warlock, Monk, Druid and Evoker.
      WoW Forever: only Rogue and Druid (Camelot override of PersonalResourceDisplayMixin:GetClassFrameInfo), their combo points
      are bound to the target (TargetBoundComboPointBarMixin).
      The class bars only set the alpha of their own textures, never of the bar frame, so they always follow our alpha.
    - Blizzard only shows the frame while the display is enabled (CVar nameplateShowSelf) and the Edit Mode "Visibility" setting
      allows it (PersonalResourceDisplayMixin:UpdateShownState), the unit only polls while the frame is shown.
    - Blizzard sets the alpha of the frame itself (Edit Mode "Opacity", EditModePersonalResourceDisplaySystemMixin:UpdateSystemSettingOpacity).
      While the module is enabled our alpha replaces that value: the hook re-applies our alpha whenever Blizzard updates the opacity,
      and the last opacity Blizzard set is restored when the module gets disabled.
    - Only the status bars are mouse motion enabled, on Retail Edit Mode turns that off with "Allow Mouseover Through"
      (PersonalResourceDisplayMixin:SetAllowMouseoverThrough). Hooking OnEnter/OnLeave would enable mouse motion on the bars again,
      so the module uses the shared poller (Utils/MousePoller.lua) and IsMouseOver() instead and leaves the mouse handling untouched.
      The class bar is checked on its own because it can be larger than ClassFrameContainer and stick out of the frame rect.
]]

local PersonalResourceDisplayFrame = _G.PersonalResourceDisplayFrame

if not PersonalResourceDisplayFrame then
    return
end

local issecretvalue = issecretvalue

local function is_true(value)
    if issecretvalue and issecretvalue(value) then
        return false
    end
    return value == true
end

local mo_unit = {
    Parents = {PersonalResourceDisplayFrame},
    pollingFrame = PersonalResourceDisplayFrame,
    visibilityEvent = "PERSONAL_RESOURCE_DISPLAY_UPDATE",
    scriptRegions = {},
    statusEvents = {},
}

mo_unit = addon:NewMouseoverUnit(mo_unit)

function mo_unit:IsHovered()
    local frame = PersonalResourceDisplayFrame
    if not is_true(frame:IsVisible()) then
        return false
    end
    if is_true(frame:IsMouseOver()) then
        return true
    end
    -- nil until the first OnShow and for classes without a class resource bar
    local classFrame = frame.classFrame
    return classFrame ~= nil and is_true(classFrame:IsVisible()) and is_true(classFrame:IsMouseOver())
end

-- last opacity Blizzard applied to the frame, restored when the module gets disabled
local blizzardAlpha

local function on_opacity_update()
    blizzardAlpha = PersonalResourceDisplayFrame:GetAlpha()
    -- a running fade animation overwrites this on its next frame anyway
    PersonalResourceDisplayFrame:SetAlpha(mo_unit.isShown and mo_unit.maxAlpha or mo_unit.minAlpha)
end

local module = addon:NewModule("PersonalResourceDisplay")

function module:OnEnable()
    local dbObj = addon.db.profile["PersonalResourceDisplay"]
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
    if blizzardAlpha == nil then
        blizzardAlpha = PersonalResourceDisplayFrame:GetAlpha()
    end
    -- the Mixin is copied into the frame, so the method has to be hooked on the frame itself
    -- the hook is registered through the unit so mo_unit:Disable() turns it off again
    if PersonalResourceDisplayFrame.UpdateSystemSettingOpacity then
        mo_unit:HookFunc(PersonalResourceDisplayFrame, "UpdateSystemSettingOpacity", on_opacity_update)
    end
    mo_unit:Enable()
end

function module:OnDisable()
    mo_unit:Disable()
    -- mo_unit:Disable() resets the alpha to 1, restore Blizzard's opacity setting instead
    if blizzardAlpha ~= nil and not (issecretvalue and issecretvalue(blizzardAlpha)) then
        PersonalResourceDisplayFrame:SetAlpha(blizzardAlpha)
    end
end

function module:GetMouseoverUnit()
    return mo_unit
end
