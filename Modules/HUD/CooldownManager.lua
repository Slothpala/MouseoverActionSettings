local _, addonTable = ...
local addon = addonTable.addon

--[[
    Blizzard_CooldownViewer (Retail + Forever)
    - The Cooldown Manager consists of four independent Edit Mode systems, all parented to UIParent:
      EssentialCooldownViewer, UtilityCooldownViewer, BuffIconCooldownViewer and BuffBarCooldownViewer.
      Each viewer is its own module, the module name is the name of the viewer frame.
    - Blizzard sets the alpha of each viewer itself (Edit Mode "Opacity",
      EditModeCooldownViewerSystemMixin:UpdateSystemSettingOpacity). While a module is enabled our alpha
      replaces that value: the hook re-applies our alpha whenever Blizzard updates the opacity, and the
      last opacity Blizzard set is restored when the module gets disabled.
    - The viewers are not mouse enabled, the item frames are only mouse enabled while the
      "Show Tooltips" option is on (CooldownViewerItemMixin:SetTooltipsShown). Hooking OnEnter/OnLeave
      would enable mouse motion on the frames, so the modules use the shared poller
      (Utils/MousePoller.lua) and IsMouseOver() on the viewer instead.
    - Items keep their layout slot while hidden (includeAsLayoutChildWhenHidden), so the viewer rect
      (GridLayoutFrame) covers every item.
]]

local VIEWERS = {
    {name = "EssentialCooldownViewer", visibilityEvent = "ESSENTIAL_COOLDOWN_VIEWER_UPDATE"},
    {name = "UtilityCooldownViewer", visibilityEvent = "UTILITY_COOLDOWN_VIEWER_UPDATE"},
    {name = "BuffIconCooldownViewer", visibilityEvent = "BUFF_ICON_COOLDOWN_VIEWER_UPDATE"},
    {name = "BuffBarCooldownViewer", visibilityEvent = "BUFF_BAR_COOLDOWN_VIEWER_UPDATE"},
}

local CooldownViewerSettings = _G.CooldownViewerSettings

local issecretvalue = issecretvalue

local function is_true(value)
    if issecretvalue and issecretvalue(value) then
        return false
    end
    return value == true
end

local function create_module(moduleName, viewer, visibilityEvent)
    local mo_unit = {
        Parents = {viewer},
        pollingFrame = viewer,
        visibilityEvent = visibilityEvent,
        scriptRegions = {},
        statusEvents = {},
    }

    mo_unit = addon:NewMouseoverUnit(mo_unit)

    function mo_unit:IsHovered()
        if not is_true(viewer:IsVisible()) then
            return false
        end
        -- Blizzard shows all viewers while its Cooldown Manager settings are open, keep them visible as well
        if CooldownViewerSettings and is_true(CooldownViewerSettings:IsVisible()) then
            return true
        end
        return is_true(viewer:IsMouseOver())
    end

    -- last opacity Blizzard applied to the viewer, restored when the module gets disabled
    local blizzardAlpha

    local function on_opacity_update()
        blizzardAlpha = viewer:GetAlpha()
        -- a running fade animation overwrites this on its next frame anyway
        viewer:SetAlpha(mo_unit.isShown and mo_unit.maxAlpha or mo_unit.minAlpha)
    end

    local module = addon:NewModule(moduleName)

    function module:OnEnable()
        local dbObj = addon.db.profile[moduleName]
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
            blizzardAlpha = viewer:GetAlpha()
        end
        -- the Mixin is copied into the frame, so the method has to be hooked on the frame itself
        -- the hook is registered through the unit so mo_unit:Disable() turns it off again
        if viewer.UpdateSystemSettingOpacity then
            mo_unit:HookFunc(viewer, "UpdateSystemSettingOpacity", on_opacity_update)
        end
        mo_unit:Enable()
    end

    function module:OnDisable()
        mo_unit:Disable()
        -- mo_unit:Disable() resets the alpha to 1, restore Blizzard's opacity setting instead
        if blizzardAlpha ~= nil and not (issecretvalue and issecretvalue(blizzardAlpha)) then
            viewer:SetAlpha(blizzardAlpha)
        end
    end

    function module:GetMouseoverUnit()
        return mo_unit
    end
end

for _, info in ipairs(VIEWERS) do
    local viewer = _G[info.name]
    if viewer then
        create_module(info.name, viewer, info.visibilityEvent)
    end
end
