local _, addonTable = ...
local addon = addonTable.addon

--[[
    Chat frames (Retail + Forever, Blizzard_ChatFrameBase)

    Fading
    - Every chat frame (CHAT_FRAMES, incl. temporary whisper windows) is faded directly. Its edit box,
      button frame (menu/channel/voice buttons), scroll bar and CombatLogQuickButtonFrame_Custom (ChatFrame2)
      are children and fade with it.
    - QuickJoinToastButton and TextToSpeechButtonFrame are parented to UIParent and are faded directly.

    The addon's alpha settings win over Blizzard's own chat fading
    - Blizzard fades parts of the chat after a mouseover (FCF_FadeIn/OutChatFrame, FCFTab_UpdateAlpha via UIFrameFade):
      tabs, background textures, button frame, scroll bar, dock overflow button.
    - These objects are "pinned": they never go below the alpha they have while hovered, so the visibility
      is controlled by the min/max alpha of this module only. Blizzard can still raise them (e.g. alerting tabs).
      The background textures keep Blizzard's hovered alpha: max(window opacity setting, DEFAULT_CHATFRAME_ALPHA).
    - Tabs and the overflow button are not children of the chat frame. Their alpha is additionally multiplied
      with the alpha of their chat frame (the "leader"), which emulates parent alpha inheritance.
    - Implemented with SetAlpha post hooks only, no writes into Blizzard frames/tables (taint).

    Mouseover
    - Chat frames have enableMouse="false", Blizzard detects mouseover by polling IsMouseOver() in FCF_OnUpdate.
      This module does the same through the shared poller (Utils/MousePoller.lua).

    Edit box
    - ChatFrameUtil.ActivateChat / DeactivateChat (the ChatEdit_* globals are only deprecated aliases
      that exist with the loadDeprecationFallbacks CVar and are not called by Blizzard code).
]]

local next = next
local ipairs = ipairs
local max = math.max

-- same hit rect extension as FCF_OnUpdate, the tabs sit above the chat frame
local CHAT_TOP_OFFSET = 28
-- hovered alpha values used by FCF_FadeInChatFrame / FCF_FadeInScrollbar
local BUTTON_FRAME_HOVER_ALPHA = 1
local SCROLL_BAR_HOVER_ALPHA = 0.6
local SCROLL_TO_BOTTOM_HOVER_ALPHA = 0.65

local fadeFrames = {}       -- mo_unit.Parents, frames that are faded directly
local knownFrames = {}      -- [frame] = true for everything in fadeFrames
local chatFrames = {}       -- [chatFrame] = chatTab or false
local pinned = {}           -- [object] = {leader = frame?, hovered = function(object) -> alpha}
local leaderPinned = {}     -- [leader] = {object, ...}, pinned objects that follow the leader's alpha
local blizzardAlpha = {}    -- [object] = last alpha Blizzard has set
local applying = false      -- guards our own SetAlpha calls

local mo_unit = {
    Parents = fadeFrames,
    visibilityEvent = "CHAT_FRAME_UPDATE",
    -- no script regions, mouseover is polled (see IsHovered)
    scriptRegions = {},
    statusEvents = {},
}

mo_unit = addon:NewMouseoverUnit(mo_unit)

local module = addon:NewModule("ChatFrame")
Mixin(module, addonTable.hooks)

--------------------------
--- Pinned alpha       ---
--------------------------

local function apply_pinned_alpha(object)
    local info = pinned[object]
    local alpha = max(blizzardAlpha[object] or 0, info.hovered(object))
    if info.leader then
        alpha = alpha * info.leader:GetAlpha()
    end
    applying = true
    object:SetAlpha(alpha)
    applying = false
end

local function apply_all_pinned()
    for object in next, pinned do
        apply_pinned_alpha(object)
    end
end

local function on_pinned_set_alpha(object, alpha)
    if applying or not pinned[object] then
        return
    end
    blizzardAlpha[object] = alpha
    apply_pinned_alpha(object)
end

local function on_leader_set_alpha(leader)
    local objects = leaderPinned[leader]
    if not objects then
        return
    end
    for i = 1, #objects do
        apply_pinned_alpha(objects[i])
    end
end

local function restore_pinned()
    applying = true
    for object in next, pinned do
        object:SetAlpha(blizzardAlpha[object] or 1)
    end
    applying = false
end

--- Pins an object to (at least) its hovered alpha.
---@param object table frame or texture
---@param hovered function returns the hovered alpha
---@param leader table? the object's alpha is multiplied with the leader's alpha
local function pin(object, hovered, leader)
    if not object or pinned[object] then
        return false
    end
    pinned[object] = {leader = leader, hovered = hovered}
    if leader then
        local objects = leaderPinned[leader] or {}
        objects[#objects + 1] = object
        leaderPinned[leader] = objects
    end
    return true
end

--------------------------
--- Hovered alphas     ---
--------------------------

local function tab_hovered_alpha(chatTab)
    -- mouseover alpha Blizzard has assigned to this tab (selected / normal / alerting)
    local mouseOverAlpha = ChatFrameUtil.GetTabAlphas and ChatFrameUtil.GetTabAlphas(chatTab)
    return mouseOverAlpha or 0
end

local function overflow_button_hovered_alpha()
    return CHAT_FRAME_TAB_SELECTED_MOUSEOVER_ALPHA or 1
end

local function button_frame_hovered_alpha()
    return BUTTON_FRAME_HOVER_ALPHA
end

local function create_texture_hovered_alpha(chatFrame)
    return function()
        -- same as FCF_FadeInChatFrame: max(oldAlpha, DEFAULT_CHATFRAME_ALPHA), oldAlpha = the window opacity setting
        local default = DEFAULT_CHATFRAME_ALPHA or 0.25
        return max(chatFrame.oldAlpha or default, default)
    end
end

local function create_scroll_bar_hovered_alpha(chatFrame, hoverAlpha)
    return function()
        -- Blizzard only fades the scroll bar (and the scroll to bottom button) in while the scroll bar is shown
        local scrollBar = chatFrame.ScrollBar
        if scrollBar and scrollBar:IsShown() then
            return hoverAlpha
        end
        return 0
    end
end

--------------------------
--- Frame collection   ---
--------------------------

local function add_fade_frame(frame)
    if not frame or knownFrames[frame] then
        return false
    end
    knownFrames[frame] = true
    fadeFrames[#fadeFrames + 1] = frame
    return true
end

local function hook_pinned(object)
    -- the alpha Blizzard wants right now (leaders are at full alpha while the module is disabled)
    blizzardAlpha[object] = object:GetAlpha()
    module:HookFunc(object, "SetAlpha", on_pinned_set_alpha)
end

local function hook_leader(chatFrame)
    module:HookFunc(chatFrame, "SetAlpha", on_leader_set_alpha)
end

local function pin_chat_frame(chatFrame, chatTab)
    local newObjects = {}
    local function add(object, hovered, leader)
        if pin(object, hovered, leader) then
            newObjects[#newObjects + 1] = object
        end
    end
    add(chatTab, tab_hovered_alpha, chatFrame)
    add(chatFrame.buttonFrame, button_frame_hovered_alpha)
    add(chatFrame.ScrollBar, create_scroll_bar_hovered_alpha(chatFrame, SCROLL_BAR_HOVER_ALPHA))
    add(chatFrame.ScrollToBottomButton, create_scroll_bar_hovered_alpha(chatFrame, SCROLL_TO_BOTTOM_HOVER_ALPHA))
    local textureHoveredAlpha = create_texture_hovered_alpha(chatFrame)
    local name = chatFrame:GetName()
    for _, suffix in ipairs(CHAT_FRAME_TEXTURES or {}) do
        add(_G[name .. suffix], textureHoveredAlpha)
    end
    return newObjects
end

-- Collects all frames, returns the newly found chat frames and pinned objects
local function collect_frames()
    local newChatFrames, newObjects = {}, {}
    for _, name in ipairs(CHAT_FRAMES or {}) do
        local chatFrame = _G[name]
        if chatFrame and add_fade_frame(chatFrame) then
            local chatTab = _G[name .. "Tab"]
            chatFrames[chatFrame] = chatTab or false
            newChatFrames[#newChatFrames + 1] = chatFrame
            for _, object in ipairs(pin_chat_frame(chatFrame, chatTab)) do
                newObjects[#newObjects + 1] = object
            end
        end
    end
    local dock = GENERAL_CHAT_DOCK
    if dock and dock.overflowButton then
        if pin(dock.overflowButton, overflow_button_hovered_alpha, dock.primary or DEFAULT_CHAT_FRAME) then
            newObjects[#newObjects + 1] = dock.overflowButton
        end
    end
    add_fade_frame(QuickJoinToastButton)
    add_fade_frame(TextToSpeechButtonFrame)
    return newChatFrames, newObjects
end

local function hook_all_frames()
    for chatFrame in next, chatFrames do
        hook_leader(chatFrame)
    end
    for object in next, pinned do
        hook_pinned(object)
    end
    apply_all_pinned()
end

-- New temporary whisper windows (FCF_OpenTemporaryWindow)
local function on_new_chat_frames()
    local newChatFrames, newObjects = collect_frames()
    for _, chatFrame in ipairs(newChatFrames) do
        hook_leader(chatFrame)
    end
    for _, object in ipairs(newObjects) do
        hook_pinned(object)
        apply_pinned_alpha(object)
    end
    if not mo_unit.isShown then
        for _, chatFrame in ipairs(newChatFrames) do
            chatFrame:SetAlpha(mo_unit.minAlpha)
        end
    end
end

--------------------------
--- Mouseover polling  ---
--------------------------

local function is_over(frame)
    return frame and frame:IsVisible() and frame:IsMouseOver()
end

local function is_chat_frame_hovered(chatFrame, chatTab)
    if chatTab and is_over(chatTab) then
        return true
    end
    if not chatFrame:IsVisible() then
        return false
    end
    local topOffset = CHAT_TOP_OFFSET
    local combatLogButtons = CombatLogQuickButtonFrame_Custom
    if combatLogButtons and combatLogButtons:GetParent() == chatFrame and combatLogButtons:IsShown() then
        topOffset = topOffset + combatLogButtons:GetHeight()
    end
    if chatFrame:IsMouseOver(topOffset, -2, -2, 2) then
        return true
    end
    return is_over(chatFrame.buttonFrame)
        or is_over(chatFrame.ScrollBar)
        or is_over(chatFrame.ScrollToBottomButton)
        or is_over(chatFrame.editBox)
end

function mo_unit:IsHovered()
    for chatFrame, chatTab in next, chatFrames do
        if is_chat_frame_hovered(chatFrame, chatTab) then
            return true
        end
    end
    local dock = GENERAL_CHAT_DOCK
    if dock then
        if is_over(dock) then
            return true
        end
        local overflowList = dock.overflowButton and dock.overflowButton.list
        if overflowList and overflowList:IsShown() then
            return true
        end
    end
    if ChatFrameMenuButton and ChatFrameMenuButton.IsMenuOpen and ChatFrameMenuButton:IsMenuOpen() then
        return true
    end
    return is_over(QuickJoinToastButton) or is_over(TextToSpeechButtonFrame)
end

--------------------------
--- Module             ---
--------------------------

function module:OnEnable()
    local dbObj = addon.db.profile["ChatFrame"]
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

    collect_frames()
    hook_all_frames()
    self:HookFunc("FCF_OpenTemporaryWindow", on_new_chat_frames)
    -- FCF_SetWindowAlpha (opacity setting) updates chatFrame.oldAlpha after setting the textures
    self:HookFunc("FCF_SetWindowAlpha", apply_all_pinned)

    -- keep the chat visible while typing
    self:HookFunc(ChatFrameUtil, "ActivateChat", function(editBox)
        if editBox and editBox.disableActivate then
            return
        end
        mo_unit.preventHiding.editBox = true
        mo_unit:Show()
    end)
    self:HookFunc(ChatFrameUtil, "DeactivateChat", function()
        -- ActivateChat deactivates the previous edit box first, check on the next frame
        -- whether chat is still active to avoid a fade out/in flicker when switching edit boxes
        C_Timer.After(0, function()
            if not module:IsEnabled() or ChatFrameUtil.GetActiveWindow() then
                return
            end
            mo_unit.preventHiding.editBox = nil
            mo_unit:Hide()
        end)
    end)

    mo_unit:Enable()
end

function module:OnDisable()
    -- disable the alpha hooks first, so the prototype can restore the faded frames without touching pinned objects
    self:DisableHooks()
    mo_unit:Disable()
    -- hand the pinned objects back to Blizzard's own fading
    restore_pinned()
end

function module:GetMouseoverUnit()
    return mo_unit
end
