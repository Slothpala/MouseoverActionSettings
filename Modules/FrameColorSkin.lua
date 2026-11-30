local _, addonTable = ...

if not C_AddOns.IsAddOnLoaded("FrameColor") then
  return
end

-- Only register the skin for the FrameColor API version it is written for (see API.md of FrameColor).
local API = FrameColor.API
if type(API) ~= "table" or API.VERSION ~= 1 then
  return
end

local options = {
  name = "_MouseoverActionSettings",
  displayedName = "Mouseover Action Settings",
  order = 1,
  category = "AddonSkins",
  colors = {
    ["main"] = {
      name = "",
      order = 1,
      rgbaValues = API.GetDefaultColor("main"),
    },
    ["background"] = {
      name = "",
      order = 2,
      rgbaValues = API.GetDefaultColor("background"),
    },
    ["controls"] = {
      order = 4,
      name = "",
      rgbaValues = API.GetDefaultColor("controls"),
    },
    ["tabs"] = {
      order = 5,
      name = "",
      rgbaValues = API.GetDefaultColor("tabs"),
    },
  }
}

-- Register the skin.
local skin, success = API.RegisterSkin(options)
if not success then
  return
end

-- Used by the options frame to reload the skin once the frame was created.
addonTable.isFrameColorSkinRegistered = true

function skin:OnEnable()
  self:Apply(self:GetColor("main"), self:GetColor("background"), self:GetColor("controls"), self:GetColor("tabs"), 1)
end

function skin:OnDisable()
  local color = {1, 1, 1, 1}
  self:Apply(color, color, color, color, 0)
end

function skin:Apply(mainColor, backgroundColor, controlsColor, tabsColor, desaturation)
  if not MouseoverActionSettingsOptions then
    return
  end

  -- Main frame.
  self:SkinNineSliced(MouseoverActionSettingsOptions, mainColor, desaturation)

  -- Background.
  for _, texture in pairs({
    MouseoverActionSettingsOptions.Bg,
  }) do
    texture:SetDesaturation(desaturation)
    texture:SetVertexColor(unpack(backgroundColor))
  end

  -- Controls.
  self:SkinBox(MouseoverActionSettingsOptions.searchBox, controlsColor, desaturation)

  -- Tabs.
  self:SkinTabs(MouseoverActionSettingsOptions, tabsColor, desaturation)
end
