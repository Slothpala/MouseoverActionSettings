local _, addonTable = ...
local addon = addonTable.addon
local CR = addonTable.callbackRegistry

--[[
    Gamepad modifier status (WoW Forever only)
    True while the player holds a gamepad modifier that switches the gamepad action bar:
    - the left/right cross bar modifiers (left, right and bottom bar)
    - a targeting modifier (friendly/hostile targeting bar). This uses Blizzard's delayed visual state
      (GamepadTargetingModifierVisualDelay), quick tab targeting doesn't flash the frames.
    Blizzard_Gamepad and Blizzard_GamepadActionBars only load on WoW Forever, the status doesn't exist on Retail.

    The state is updated from hooks, no polling:
    - PageUnit:SetActiveActionBar runs whenever a modifier changes the active bar
      (GamepadActionBarPageUnitMixin:ActionBarModKeyDownStateCheck)
    - GamepadMode.SetTargetModifier catches a targeting modifier that gets released while the bars aren't usable,
      Blizzard doesn't call SetActiveActionBar in that case
    - GamepadMainActionBarFrame OnShow/OnHide: switching between the gamepad and the mouse/keyboard UI
]]

local GamepadMode = _G.GamepadMode
local GamepadMainActionBarFrame = _G.GamepadMainActionBarFrame
local pageUnit = GamepadMainActionBarFrame and GamepadMainActionBarFrame.PageUnit

if not (GamepadMode and GamepadMode.IsLeftModifierDown and GamepadMode.IsRightModifierDown
    and GamepadMode.HasTargetingModifierVisualState and GamepadMode.SetTargetModifier
    and pageUnit and pageUnit.SetActiveActionBar) then
    return
end

addonTable.events["GAMEPAD_MODIFIER_UPDATE"] = false

local eventDelay = 0
local running = false
local hooked = false
local lastState = nil

local function is_modifier_down()
    if not GamepadMainActionBarFrame:IsShown() then
        return false
    end
    return GamepadMode.IsLeftModifierDown() or GamepadMode.IsRightModifierDown() or GamepadMode.HasTargetingModifierVisualState()
end

local function update(force)
    if not running then
        return
    end
    local down = is_modifier_down() == true
    if down == lastState and not force then
        return
    end
    lastState = down
    CR:Fire("GAMEPAD_MODIFIER_UPDATE", down, eventDelay)
    addonTable.events["GAMEPAD_MODIFIER_UPDATE"] = down
end

-- hooks pass the arguments of the hooked function, they must not end up in update(force)
local function on_state_changed()
    update()
end

local gamepad_modifier_status = {}
function gamepad_modifier_status:Start()
    eventDelay = addon.db.profile.EventDelayTimers.GAMEPAD_MODIFIER_UPDATE or 0
    running = true
    if not hooked then
        -- the Mixin is copied into the frame, so the method has to be hooked on the frame itself
        hooksecurefunc(pageUnit, "SetActiveActionBar", on_state_changed)
        hooksecurefunc(GamepadMode, "SetTargetModifier", on_state_changed)
        GamepadMainActionBarFrame:HookScript("OnShow", on_state_changed)
        GamepadMainActionBarFrame:HookScript("OnHide", on_state_changed)
        hooked = true
    end
    update(true)
end

function gamepad_modifier_status:Stop()
    running = false
    lastState = nil
end

CR:RegisterStatusEvent("GAMEPAD_MODIFIER_UPDATE", gamepad_modifier_status)
