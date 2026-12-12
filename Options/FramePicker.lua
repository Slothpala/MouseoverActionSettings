local addonName, addonTable = ...
local addon = addonTable.addon
local L = LibStub("AceLocale-3.0"):GetLocale(addonName)
local AceGUI = LibStub("AceGUI-3.0")
local ACD = LibStub("AceConfigDialog-3.0")

--[[
    Frame Picker (Tinker Zone)

    Lets the user click a UI element and lists it together with its parent chain and its children.
    Every listed frame can be added to the Parent Frames or Script Regions of the module that is being created.

    Only names the Tinker Zone can resolve are offered (see findFrame in Prototypes/UserModule.lua):
    a global name, or a dot path of parent keys that starts at a frame with a global name.
]]

local _G = _G
local pairs, ipairs, select, type, pcall = pairs, ipairs, select, type, pcall
local tinsert, tremove, tsort, wipe = table.insert, table.remove, table.sort, wipe
local srep, sformat, mmax, mmin, floor = string.rep, string.format, math.max, math.min, math.floor
local CreateFrame = CreateFrame
local EnumerateFrames = EnumerateFrames
local GetCursorPosition = GetCursorPosition
local InCombatLockdown = InCombatLockdown
local UIParent, WorldFrame = UIParent, WorldFrame
-- Retail and WoW Forever both have secret values, the fallback only guards against a missing function
local issecretvalue = issecretvalue or function() return false end

local UPDATE_INTERVAL = 0.1 -- same refresh rate as /fstack
local MAX_DEPTH = 50
local MAX_TOOLTIP_FRAMES = 20
local MAX_CHILDREN = 100

local NAME_WIDTH = 0.6
local CHECKBOX_WIDTH = 0.18
local INDENT = "    "
local LEAF_SPACER = "     "
local ICON_EXPAND = "|A:ui-questtrackerbutton-expand-all:14:14|a"
local ICON_COLLAPSE = "|A:ui-questtrackerbutton-collapse-all:14:14|a"
local ROW_HIGHLIGHT_TEXTURE = 136810 -- Interface\QuestFrame\UI-QuestTitleHighlight

local COLOR_PICKED = "ffffd100"
local COLOR_DISABLED = "ff808080"
local COLOR_INFO = "ff9d9d9d"

local STRATA_ORDER = {
    BACKGROUND = 1,
    LOW = 2,
    MEDIUM = 3,
    HIGH = 4,
    DIALOG = 5,
    FULLSCREEN = 6,
    FULLSCREEN_DIALOG = 7,
    TOOLTIP = 8,
}

-- Never listed or picked, the parent chain of a picked frame stops below them
local blockedFrames = {
    [UIParent] = true,
    [WorldFrame] = true,
}
-- The options window and the picker's own frames: neither they nor their children can be picked
local ownFrames = {}

local overlay, highlight, tooltip

-- pick mode
local isPicking = false
local stack = {}
local stackIndex = 1
local manualSelection = false
local elapsedSinceUpdate = 0
local lastCursorX, lastCursorY

-- list view
local listView
local pickedFrame, rootFrame
local expanded = {}
local selection = {
    parents = {},
    scriptRegions = {},
}
local pathCache = {}

--------------------------------------------------------------------------------
-- Frame helpers
--------------------------------------------------------------------------------

-- Returns nil for secret values so the result can be used in conditions
local function readable(value)
    if issecretvalue(value) then
        return nil
    end
    return value
end

local function isUsableFrame(frame)
    if issecretvalue(frame) or type(frame) ~= "table" or type(frame.IsForbidden) ~= "function" then
        return false
    end
    return readable(frame:IsForbidden()) == false
end

-- Measuring a frame with restricted anchoring (e.g. anchored to a nameplate) raises an error,
-- Blizzard checks IsAnchoringRestricted before GetRect/GetPoint for the same reason
local function canMeasure(frame)
    return readable(frame:IsAnchoringRestricted()) == false
end

local function getParentFrame(frame)
    local parent = readable(frame:GetParent())
    if isUsableFrame(parent) then
        return parent
    end
end

local function isOwnFrame(frame)
    local current = frame
    for _ = 1, MAX_DEPTH do
        if ownFrames[current] then
            return true
        end
        current = getParentFrame(current)
        if not current then
            return false
        end
    end
    return false
end

local function getDepth(frame)
    local depth = 0
    local current = getParentFrame(frame)
    while current and depth < MAX_DEPTH do
        depth = depth + 1
        current = getParentFrame(current)
    end
    return depth
end

local function collectChildren(result, ...)
    for i = 1, select("#", ...) do
        local child = select(i, ...)
        if isUsableFrame(child) and not blockedFrames[child] and not ownFrames[child] then
            result[#result + 1] = child
        end
    end
    return result
end

local function getChildFrames(frame)
    return collectChildren({}, frame:GetChildren())
end

--------------------------------------------------------------------------------
-- Names the Tinker Zone can resolve
--------------------------------------------------------------------------------

-- The inputs get split on whitespace, commas and semicolons, and paths get resolved on dots
local function isValidSegment(key)
    return type(key) == "string" and key ~= "" and not key:find("[%.%s,;]")
end

local function findParentKey(frame, parent)
    local key = readable(frame:GetParentKey())
    if isValidSegment(key) and readable(parent[key]) == frame then
        return key
    end
    -- frames assigned to a parent field in Lua have no parentKey
    for k, v in pairs(parent) do
        if not issecretvalue(v) and v == frame and isValidSegment(k) then
            return k
        end
    end
end

local function getFramePath(frame, depth)
    local cached = pathCache[frame]
    if cached ~= nil then
        return cached or nil
    end
    depth = depth or 0
    local path
    local name = readable(frame:GetName())
    if isValidSegment(name) and _G[name] == frame then
        path = name
    elseif depth < MAX_DEPTH then
        local parent = getParentFrame(frame)
        local key = parent and findParentKey(frame, parent)
        if key then
            local parentPath = getFramePath(parent, depth + 1)
            if parentPath then
                path = parentPath .. "." .. key
            end
        end
    end
    pathCache[frame] = path or false
    return path
end

local function getDebugName(frame)
    return readable(frame:GetDebugName()) or "?"
end

local function getObjectType(frame)
    return readable(frame:GetObjectType()) or ""
end

local function indexOf(list, value)
    for i, entry in ipairs(list) do
        if entry == value then
            return i
        end
    end
end

--------------------------------------------------------------------------------
-- Highlight and tooltip
--------------------------------------------------------------------------------

local function hideHighlight()
    if highlight then
        highlight:Hide()
        highlight:ClearAllPoints()
    end
end

local function showHighlight(frame)
    -- the highlight is only a visual aid, frames with restricted anchoring don't get one
    if not frame or not canMeasure(frame) then
        hideHighlight()
        return
    end
    highlight:ClearAllPoints()
    if pcall(highlight.SetAllPoints, highlight, frame) then
        highlight:Show()
    else
        hideHighlight()
    end
end

local function createHighlight()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:Hide()
    local r, g, b = 0.25, 0.88, 0.82
    local fill = frame:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(r, g, b, 0.2)
    local edges = {
        { "TOPLEFT", "TOPRIGHT", nil, 2 },
        { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
        { "TOPLEFT", "BOTTOMLEFT", 2, nil },
        { "TOPRIGHT", "BOTTOMRIGHT", 2, nil },
    }
    for _, edge in ipairs(edges) do
        local texture = frame:CreateTexture(nil, "BORDER")
        texture:SetColorTexture(r, g, b, 0.9)
        texture:SetPoint(edge[1])
        texture:SetPoint(edge[2])
        if edge[3] then
            texture:SetWidth(edge[3])
        else
            texture:SetHeight(edge[4])
        end
    end
    return frame
end

--------------------------------------------------------------------------------
-- Pick mode
--------------------------------------------------------------------------------

local function isPickCandidate(frame)
    if blockedFrames[frame] or not isUsableFrame(frame) then
        return false
    end
    if readable(frame:IsVisible()) ~= true or not canMeasure(frame) or readable(frame:IsMouseOver()) ~= true then
        return false
    end
    return not isOwnFrame(frame)
end

local function getSortKey(frame)
    local strata = STRATA_ORDER[readable(frame:GetFrameStrata())] or 0
    local level = readable(frame:GetFrameLevel()) or 0
    -- the deeper frame wins a tie, it is usually the more specific one
    return strata * 1e8 + level * 1e3 + getDepth(frame)
end

-- All visible frames under the cursor, top most first
local function collectFramesUnderCursor()
    local frames, sortKeys = {}, {}
    local frame = EnumerateFrames()
    while frame do
        if isPickCandidate(frame) then
            frames[#frames + 1] = frame
            sortKeys[frame] = getSortKey(frame)
        end
        frame = EnumerateFrames(frame)
    end
    tsort(frames, function(a, b)
        return sortKeys[a] > sortKeys[b]
    end)
    return frames
end

-- Prefer the top most frame that takes mouse input, that's usually the element the user points at
local function getDefaultIndex(frames)
    for i, frame in ipairs(frames) do
        if readable(frame:IsMouseEnabled()) then
            return i
        end
    end
    return 1
end

local function updatePickTooltip()
    tooltip:ClearLines()
    tooltip:AddLine(L["frame_picker_title"], 1, 0.82, 0)
    local count = #stack
    if count == 0 then
        tooltip:AddLine(L["frame_picker_no_frame"], 0.6, 0.6, 0.6)
    else
        local first = mmax(1, mmin(stackIndex - floor(MAX_TOOLTIP_FRAMES / 2), count - MAX_TOOLTIP_FRAMES + 1))
        local last = mmin(count, first + MAX_TOOLTIP_FRAMES - 1)
        if first > 1 then
            tooltip:AddLine("...", 0.6, 0.6, 0.6)
        end
        for i = first, last do
            local frame = stack[i]
            local path = getFramePath(frame)
            local objectType = getObjectType(frame)
            if i == stackIndex then
                tooltip:AddDoubleLine("> " .. (path or getDebugName(frame)), objectType, 0.1, 1, 0.1, 0.1, 1, 0.1)
            elseif path then
                tooltip:AddDoubleLine(path, objectType, 1, 1, 1, 0.6, 0.6, 0.6)
            else
                tooltip:AddDoubleLine(getDebugName(frame), objectType, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5)
            end
        end
        if last < count then
            tooltip:AddLine("...", 0.6, 0.6, 0.6)
        end
    end
    tooltip:Show()
end

local function updatePickDisplay()
    showHighlight(stack[stackIndex])
    updatePickTooltip()
end

local function refreshStack()
    local previous = stack[stackIndex]
    stack = collectFramesUnderCursor()
    local index
    if manualSelection and previous then
        index = indexOf(stack, previous)
    end
    if not index then
        manualSelection = false
        index = getDefaultIndex(stack)
    end
    stackIndex = index
    updatePickDisplay()
end

local function cycleStack(direction)
    local count = #stack
    if count < 2 then
        return
    end
    stackIndex = (stackIndex - 1 + direction) % count + 1
    manualSelection = true
    updatePickDisplay()
end

local function stopPicking()
    if not isPicking then
        return
    end
    isPicking = false
    overlay:Hide()
    tooltip:Hide()
    hideHighlight()
    stack = {}
    addon:GetOptionsFrame():SetAlpha(1)
    local guide = addon:GetTinkerZoneGuide()
    if guide then
        guide:SetAlpha(1)
    end
end

local showListView -- defined in the list view section

local function pickSelectedFrame()
    local frame = stack[stackIndex]
    if not frame then
        return
    end
    stopPicking()
    showListView(frame)
end

local function startPicking()
    if isPicking or InCombatLockdown() then
        return
    end
    isPicking = true
    AceGUI:ClearFocus()
    pathCache = {}
    stack, stackIndex, manualSelection = {}, 1, false
    lastCursorX, lastCursorY = nil, nil
    elapsedSinceUpdate = UPDATE_INTERVAL
    -- hide the options window and the guide without closing them, so the UI behind them can be picked
    addon:GetOptionsFrame():SetAlpha(0)
    local guide = addon:GetTinkerZoneGuide()
    if guide then
        ownFrames[guide] = true
        guide:SetAlpha(0)
    end
    overlay:SetPropagateKeyboardInput(true)
    overlay:Show()
    tooltip:SetOwner(overlay, "ANCHOR_CURSOR_RIGHT")
end

local function onOverlayUpdate(_, elapsed)
    elapsedSinceUpdate = elapsedSinceUpdate + elapsed
    if elapsedSinceUpdate < UPDATE_INTERVAL then
        return
    end
    elapsedSinceUpdate = 0
    local x, y = GetCursorPosition()
    if x == lastCursorX and y == lastCursorY then
        return
    end
    lastCursorX, lastCursorY = x, y
    refreshStack()
end

local function createOverlay()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetAllPoints(UIParent)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:EnableKeyboard(true)
    frame:Hide()

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOP", frame, "TOP", 0, -50)
    title:SetText(L["frame_picker_title"])
    local hint = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    hint:SetPoint("TOP", title, "BOTTOM", 0, -6)
    hint:SetText(L["frame_picker_hint"])
    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetColorTexture(0, 0, 0, 0.75)
    background:SetPoint("TOP", title, "TOP", 0, 10)
    background:SetPoint("BOTTOM", hint, "BOTTOM", 0, -10)

    frame:SetScript("OnShow", function()
        background:SetWidth(mmax(title:GetStringWidth(), hint:GetStringWidth()) + 40)
    end)
    frame:SetScript("OnUpdate", onOverlayUpdate)
    frame:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then
            pickSelectedFrame()
        elseif button == "RightButton" then
            stopPicking()
        end
    end)
    frame:SetScript("OnMouseWheel", function(_, delta)
        -- wheel up moves towards the top most frame
        cycleStack(-delta)
    end)
    frame:SetScript("OnKeyDown", function(self, key)
        local isEscape = key == "ESCAPE"
        -- keyboard propagation is restricted in combat, the options window closes in combat anyway
        if not InCombatLockdown() then
            self:SetPropagateKeyboardInput(not isEscape)
        end
        if isEscape then
            stopPicking()
        end
    end)
    return frame
end

--------------------------------------------------------------------------------
-- List view
--------------------------------------------------------------------------------

local renderList

local function closeListView()
    if not listView then
        return
    end
    hideHighlight()
    tooltip:Hide()
    local view = listView
    listView = nil
    pickedFrame, rootFrame = nil, nil
    wipe(expanded)
    AceGUI:Release(view.scroll)
    for _, button in ipairs(view.buttons) do
        AceGUI:Release(button)
    end
    addon:GetPopUpFrame().scrollContainer.frame:Show()
end

local function returnToCreateView()
    closeListView()
    local popup = addon:GetPopUpFrame()
    popup.title:SetText(L["create_module_name"])
    ACD:Open("MouseOverActionSettings_Options_CreateModule", popup.container)
end

local function applySelection()
    addon:SetCreateModuleFrameLists(selection.parents, selection.scriptRegions)
    returnToCreateView()
end

local function openListView()
    local popup = addon:GetPopUpFrame()
    -- the list replaces the Create Module options until the user applies or cancels
    popup.container:ReleaseChildren()
    popup.scrollContainer.frame:Hide()

    local scroll = AceGUI:Create("ScrollFrame")
    scroll:SetLayout("Flow")
    scroll.frame:SetParent(popup)
    scroll.frame:SetPoint("TOPLEFT", popup, "TOPLEFT", 20, -40)
    scroll.frame:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -20, 60)
    scroll.frame:Show()

    local buttons = {}
    local function addButton(text, onClick)
        local button = AceGUI:Create("Button")
        button:SetText(text)
        button:SetWidth(170)
        button:SetCallback("OnClick", onClick)
        button.frame:SetParent(popup)
        local previous = buttons[#buttons]
        if previous then
            button.frame:SetPoint("LEFT", previous.frame, "RIGHT", 10, 0)
        else
            button.frame:SetPoint("BOTTOMLEFT", popup, "BOTTOMLEFT", 20, 25)
        end
        button.frame:Show()
        buttons[#buttons + 1] = button
    end
    addButton(L["frame_picker_apply"], applySelection)
    addButton(L["frame_picker_pick_again"], startPicking)
    addButton(L["frame_picker_cancel"], returnToCreateView)

    listView = {
        scroll = scroll,
        buttons = buttons,
    }
end

local function showRowTooltip(owner, frame, path, hasChildren)
    tooltip:SetOwner(owner, "ANCHOR_CURSOR_RIGHT")
    if path then
        tooltip:AddLine(L["frame_picker_tooltip_path"], 1, 0.82, 0)
        tooltip:AddLine(path, 1, 1, 1)
    else
        tooltip:AddLine(L["frame_picker_tooltip_no_path"], 1, 0.82, 0, true)
        tooltip:AddLine(getDebugName(frame), 0.6, 0.6, 0.6)
    end
    if hasChildren then
        tooltip:AddLine(L["frame_picker_tooltip_toggle"], 0.1, 1, 0.1)
    end
    tooltip:Show()
end

local function formatRowText(frame, depth, hasChildren, path)
    local icon = LEAF_SPACER
    if hasChildren then
        icon = expanded[frame] and ICON_COLLAPSE or ICON_EXPAND
    end
    local name = path and path:match("([^%.]+)$") or L["frame_picker_no_name"]
    if frame == pickedFrame then
        name = "|c" .. COLOR_PICKED .. name .. "|r"
    elseif not path then
        name = "|c" .. COLOR_DISABLED .. name .. "|r"
    end
    local details = getObjectType(frame)
    if readable(frame:IsVisible()) == false then
        details = details .. ", " .. L["frame_picker_hidden"]
    end
    return srep(INDENT, depth) .. icon .. " " .. name .. "  |c" .. COLOR_INFO .. details .. "|r"
end

local function addCheckBox(scroll, list, path)
    local checkBox = AceGUI:Create("CheckBox")
    checkBox:SetRelativeWidth(CHECKBOX_WIDTH)
    checkBox:SetLabel("")
    checkBox:SetValue(path ~= nil and indexOf(list, path) ~= nil)
    checkBox:SetDisabled(path == nil)
    checkBox:SetCallback("OnValueChanged", function(_, _, value)
        local index = indexOf(list, path)
        if value and not index then
            tinsert(list, path)
        elseif not value and index then
            tremove(list, index)
        end
    end)
    scroll:AddChild(checkBox)
end

local function addRow(scroll, frame, depth, hasChildren)
    local path = getFramePath(frame)
    local label = AceGUI:Create("InteractiveLabel")
    label:SetRelativeWidth(NAME_WIDTH)
    label:SetText(formatRowText(frame, depth, hasChildren, path))
    label:SetHighlight(ROW_HIGHLIGHT_TEXTURE)
    label:SetCallback("OnClick", function()
        if hasChildren then
            expanded[frame] = not expanded[frame] or nil
            renderList()
        end
    end)
    label:SetCallback("OnEnter", function(widget)
        showHighlight(frame)
        showRowTooltip(widget.frame, frame, path, hasChildren)
    end)
    label:SetCallback("OnLeave", function()
        hideHighlight()
        tooltip:Hide()
    end)
    scroll:AddChild(label)
    addCheckBox(scroll, selection.parents, path)
    addCheckBox(scroll, selection.scriptRegions, path)
end

local function addLabel(scroll, text, relativeWidth, fontObject)
    local label = AceGUI:Create("Label")
    if relativeWidth then
        label:SetRelativeWidth(relativeWidth)
    else
        label:SetFullWidth(true)
    end
    if fontObject then
        label:SetFontObject(fontObject)
    end
    label:SetText(text)
    scroll:AddChild(label)
end

local function addNode(scroll, frame, depth)
    local children = getChildFrames(frame)
    addRow(scroll, frame, depth, #children > 0)
    if not expanded[frame] or depth >= MAX_DEPTH then
        return
    end
    for i = 1, mmin(#children, MAX_CHILDREN) do
        addNode(scroll, children[i], depth + 1)
    end
    if #children > MAX_CHILDREN then
        local text = srep(INDENT, depth + 1) .. sformat(L["frame_picker_more_children"], #children - MAX_CHILDREN)
        addLabel(scroll, "|c" .. COLOR_DISABLED .. text .. "|r")
    end
end

function renderList()
    if not listView then
        return
    end
    hideHighlight()
    tooltip:Hide()
    local scroll = listView.scroll
    scroll:PauseLayout()
    scroll:ReleaseChildren()
    pathCache = {}

    local pickedName = getFramePath(pickedFrame) or getDebugName(pickedFrame)
    addLabel(scroll, sformat(L["frame_picker_list_info"], "|c" .. COLOR_PICKED .. pickedName .. "|r"), nil, GameFontHighlight)
    addLabel(scroll, " ")
    addLabel(scroll, L["frame_picker_column_frame"], NAME_WIDTH, GameFontNormal)
    addLabel(scroll, L["frame_picker_column_parent"], CHECKBOX_WIDTH, GameFontNormal)
    addLabel(scroll, L["frame_picker_column_script_region"], CHECKBOX_WIDTH, GameFontNormal)
    addNode(scroll, rootFrame, 0)

    scroll:ResumeLayout()
    scroll:DoLayout()
end

function showListView(frame)
    if not listView then
        openListView()
    end
    pickedFrame = frame
    rootFrame = frame
    wipe(expanded)
    -- expand the chain from the top most parent down to the picked frame, the picked frame included
    local current = frame
    for _ = 1, MAX_DEPTH do
        expanded[current] = true
        rootFrame = current
        local parent = getParentFrame(current)
        if not parent or blockedFrames[parent] then
            break
        end
        current = parent
    end
    addon:GetPopUpFrame().title:SetText(L["frame_picker_list_title"])
    renderList()
end

--------------------------------------------------------------------------------
-- Setup
--------------------------------------------------------------------------------

local function ensureFrames()
    if overlay then
        return
    end
    local optionsFrame = addon:GetOptionsFrame()
    local popup = addon:GetPopUpFrame()
    overlay = createOverlay()
    highlight = createHighlight()
    tooltip = CreateFrame("GameTooltip", "MouseoverActionSettingsFramePickerTooltip", UIParent, "GameTooltipTemplate")
    ownFrames[optionsFrame] = true
    ownFrames[overlay] = true
    ownFrames[highlight] = true
    ownFrames[tooltip] = true
    -- the options window closes in combat, on Esc and when switching tabs: leave the picker with it
    optionsFrame:HookScript("OnHide", stopPicking)
    popup:HookScript("OnHide", function()
        stopPicking()
        closeListView()
    end)
end

function addon:StartFramePicker()
    if InCombatLockdown() then
        return
    end
    ensureFrames()
    selection.parents, selection.scriptRegions = self:GetCreateModuleFrameLists()
    startPicking()
end
