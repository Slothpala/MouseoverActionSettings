local _, addonTable = ...
local addon = addonTable.addon
addonTable.events["WEAPON_DRAWN_UPDATE"] = false
local CR = addonTable.callbackRegistry

local GetSheathState = GetSheathState

-- There is no event for (un)sheathing weapons. ToggleSheath() is hooked for an
-- instant response to the keybind, a light ticker catches automatic changes
-- (entering/leaving combat, casting, emotes, ...).
local POLL_INTERVAL = 0.2

local eventDelay = 0
local lastState = nil
local ticker = nil
local hooked = false
local running = false

local function IsWeaponDrawn()
    -- 1 = sheathed, 2 = melee drawn, 3 = ranged drawn
    local state = GetSheathState()
    return state ~= nil and state > 1
end

local function update(force)
    if not running then
        return
    end
    local drawn = IsWeaponDrawn()
    if drawn == lastState and not force then
        return
    end
    lastState = drawn
    CR:Fire("WEAPON_DRAWN_UPDATE", drawn, eventDelay)
    addonTable.events["WEAPON_DRAWN_UPDATE"] = drawn
end

local function delayedUpdate()
    -- The sheath state changes a moment after ToggleSheath() is called.
    C_Timer.After(0.1, update)
end

local weapon_drawn_status = {}
function weapon_drawn_status:Start()
    eventDelay = addon.db.profile.EventDelayTimers.WEAPON_DRAWN_UPDATE or 0
    running = true
    if not hooked and ToggleSheath then
        hooksecurefunc("ToggleSheath", delayedUpdate)
        hooked = true
    end
    update(true)
    if not ticker then
        ticker = C_Timer.NewTicker(POLL_INTERVAL, function() update() end)
    end
end

function weapon_drawn_status:Stop()
    running = false
    lastState = nil
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

CR:RegisterStatusEvent("WEAPON_DRAWN_UPDATE", weapon_drawn_status)
