local addonName, addonTable = ...
local addon = addonTable.addon
local L = LibStub("AceLocale-3.0"):GetLocale(addonName)
local AceGUI = LibStub("AceGUI-3.0")

--[[
    Tinker Zone Guide
    A movable window that floats next to the options window and explains how custom modules work.
    It is created the first time it is opened.
]]

local WIDTH = 440
local DEFAULT_HEIGHT = 560
local GAP = 8

-- the colors of the Parent Frames and Script Regions headlines match the Create Module info text
local SECTIONS = {
    { title = "guide_basics_title", text = "guide_basics_text", color = "ff7df9ff" },
    { title = "guide_parents_title", text = "guide_parents_text", color = "ffe663a6" },
    { title = "guide_script_regions_title", text = "guide_script_regions_text", color = "fffce6b2" },
    { title = "guide_hook_title", text = "guide_hook_text", color = "ffff6060" },
    { title = "guide_names_title", text = "guide_names_text", color = "ff40e0d0" },
}

local frame
local movedByUser = false

local function addLabel(scroll, text, fontObject)
    local label = AceGUI:Create("Label")
    label:SetFullWidth(true)
    label:SetFontObject(fontObject)
    label:SetText(text)
    scroll:AddChild(label)
end

local function fillContent(scroll)
    scroll:PauseLayout()
    for i, section in ipairs(SECTIONS) do
        if i > 1 then
            addLabel(scroll, " ", GameFontHighlight)
        end
        addLabel(scroll, "|c" .. section.color .. L[section.title] .. "|r", GameFontNormalLarge)
        addLabel(scroll, L[section.text], GameFontHighlight)
    end
    scroll:ResumeLayout()
    scroll:DoLayout()
end

-- same dark look as the options pop-up (PopUpFrame.lua)
local function applySkin(guide)
    for _, texture in pairs({
        guide.NineSlice.TopEdge,
        guide.NineSlice.BottomEdge,
        guide.NineSlice.TopRightCorner,
        guide.NineSlice.TopLeftCorner,
        guide.NineSlice.RightEdge,
        guide.NineSlice.LeftEdge,
        guide.NineSlice.BottomRightCorner,
        guide.NineSlice.BottomLeftCorner,
    }) do
        texture:SetDesaturation(1)
        texture:SetVertexColor(0.1, 0.1, 0.1, 1)
    end
    local background = guide:CreateTexture(nil, "BACKGROUND")
    background:SetPoint("TOPLEFT", guide, "TOPLEFT", 6, -4)
    background:SetPoint("BOTTOMRIGHT", guide, "BOTTOMRIGHT", -1, 3)
    background:SetColorTexture(0, 0, 0, 0.9)
end

-- Next to the options window on the side with enough room, it then follows the options window until the user moves it
local function placeNextToOptions()
    frame:ClearAllPoints()
    local options = addon:GetOptionsFrame()
    if not options:IsShown() then
        frame:SetHeight(DEFAULT_HEIGHT)
        frame:SetPoint("CENTER")
        return
    end
    local left, right = options:GetLeft(), options:GetRight()
    local roomRight = right and (UIParent:GetRight() - right) or 0
    local roomLeft = left or 0
    if roomRight < WIDTH + GAP and roomLeft >= WIDTH + GAP then
        frame:SetPoint("TOPRIGHT", options, "TOPLEFT", -GAP, 0)
        frame:SetPoint("BOTTOMRIGHT", options, "BOTTOMLEFT", -GAP, 0)
    else
        frame:SetPoint("TOPLEFT", options, "TOPRIGHT", GAP, 0)
        frame:SetPoint("BOTTOMLEFT", options, "BOTTOMRIGHT", GAP, 0)
    end
end

local function createGuideFrame()
    local guide = CreateFrame("Frame", "MouseoverActionSettingsTinkerZoneGuide", UIParent, "DefaultPanelFlatTemplate")
    guide:Hide()
    guide:SetWidth(WIDTH)
    guide:SetFrameStrata("DIALOG")
    guide:SetToplevel(true)
    guide:EnableMouse(true)
    guide:SetMovable(true)
    guide:SetDontSavePosition(true)
    guide:SetClampedToScreen(true)
    guide.TitleContainer.TitleText:SetText(L["guide_title"])
    guide.TitleContainer:SetScript("OnMouseDown", function()
        movedByUser = true
        guide:StartMoving()
    end)
    guide.TitleContainer:SetScript("OnMouseUp", function()
        guide:StopMovingOrSizing()
    end)
    local closeButton = CreateFrame("Button", nil, guide, "UIPanelCloseButton")
    closeButton:SetPoint("TOPRIGHT", guide, "TOPRIGHT", 1, 0)
    applySkin(guide)
    -- Esc closes it like the options window
    tinsert(UISpecialFrames, guide:GetName())
    return guide
end

function addon:GetTinkerZoneGuide()
    return frame
end

function addon:ToggleTinkerZoneGuide()
    if frame and frame:IsShown() then
        frame:Hide()
        return
    end
    local isNew = not frame
    if isNew then
        frame = createGuideFrame()
    end
    if not movedByUser then
        placeNextToOptions()
    end
    frame:Show()
    if isNew then
        -- create the text after the window has its size, so the labels wrap at the right width
        local scroll = AceGUI:Create("ScrollFrame")
        scroll:SetLayout("Flow")
        scroll.frame:SetParent(frame)
        scroll.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -32)
        scroll.frame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 12)
        scroll.frame:Show()
        fillContent(scroll)
    end
end
