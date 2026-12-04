local _, addonTable = ...
local addon = addonTable.addon
local CR = addonTable.callbackRegistry

--[[
    The containers are not mouse enabled by default, the bars inside of them handle OnEnter (hover text).
    Hooking OnEnter/OnLeave on the containers implicitly enables mouse motion on them, they then catch
    the mouse and the bars never show their hover text (#41).
    This module therefore uses the shared poller (Utils/MousePoller.lua) and leaves the containers untouched.
]]

local containers = {
    MainStatusTrackingBarContainer,
    SecondaryStatusTrackingBarContainer,
}

local mo_unit = {
    Parents = {StatusTrackingBarManager},
    pollingFrame = StatusTrackingBarManager,
    visibilityEvent = "TRACKING_BAR_UPDATE",
    scriptRegions = {},
    statusEvents = {},
}

mo_unit = addon:NewMouseoverUnit(mo_unit)

function mo_unit:IsHovered()
    for i = 1, #containers do
        local container = containers[i]
        if container:IsVisible() and container:IsMouseOver() then
            return true
        end
    end
    return false
end

local module = addon:NewModule("TrackingBarContainer")

function module:OnEnable()
    local dbObj = addon.db.profile["TrackingBarContainer"]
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