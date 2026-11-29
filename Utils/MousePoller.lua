--[[
    Shared mouseover poller for MouseoverUnits whose frames don't deliver reliable OnEnter/OnLeave
    (mouse disabled frames like the chat frames, or frames covered by pooled child frames like the damage meter).
    Blizzard uses the same IsMouseOver() polling approach in FCF_OnUpdate and DamageMeterSessionWindowMixin:OnUpdate.

    Usage: a MouseoverUnit implements unit:IsHovered() and calls Poller:Register(unit) / Poller:Unregister(unit).
    The poller calls unit:OnMouseEnter() / unit:OnMouseLeave() when the hover state changes.

    Cost control:
    - one shared ticker for all units, it only runs while at least one unit is registered
    - when the cursor hasn't moved, the checks are skipped and only forced every FORCE_INTERVAL seconds
      (catches frames that appear/disappear/move under a resting cursor)
]]
local _, addonTable = ...
addonTable.mousePoller = {}
local Poller = addonTable.mousePoller

local next = next
local GetCursorPosition = GetCursorPosition
local C_Timer_NewTicker = C_Timer.NewTicker

local POLL_INTERVAL = 0.1
local FORCE_INTERVAL = 0.5

local units = {}
local ticker
local lastX, lastY
local sinceForced = 0

local function update_unit(unit)
    local hovered = unit:IsHovered() == true
    if hovered == unit.pollHovered then
        return
    end
    unit.pollHovered = hovered
    if hovered then
        unit:OnMouseEnter()
    else
        unit:OnMouseLeave()
    end
end

local function poll()
    local x, y = GetCursorPosition()
    sinceForced = sinceForced + POLL_INTERVAL
    if x == lastX and y == lastY and sinceForced < FORCE_INTERVAL then
        return
    end
    lastX, lastY = x, y
    sinceForced = 0
    -- callbacks must not register new units while iterating (removing is fine)
    for unit in next, units do
        update_unit(unit)
    end
end

local function force_next_poll()
    lastX, lastY = nil, nil
end

function Poller:Register(unit)
    if units[unit] then
        return
    end
    units[unit] = true
    unit.pollHovered = false
    force_next_poll()
    if not ticker then
        ticker = C_Timer_NewTicker(POLL_INTERVAL, poll)
    end
end

--- Stops polling the unit.
---@param unit table MouseoverUnit
---@param silent boolean? if true, a hovered unit won't receive OnMouseLeave (used when disabling the unit)
function Poller:Unregister(unit, silent)
    if not units[unit] then
        return
    end
    units[unit] = nil
    if unit.pollHovered then
        unit.pollHovered = false
        if not silent then
            unit:OnMouseLeave()
        end
    end
    if next(units) == nil and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function Poller:IsRegistered(unit)
    return units[unit] == true
end
