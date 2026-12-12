local addonName, addonTable = ...
local addon = addonTable.addon
local ACD = LibStub("AceConfigDialog-3.0")
local L = LibStub("AceLocale-3.0"):GetLocale(addonName)

local options = {
    name = "User Modules",
    handler = addon,
    type = "group",
    args = {
        user_module_creation = {
            order = 0,
            name = L["user_module_creation_name"],
            type = "group",
            inline = true,
            args = {
                create_module = {
                    order = 1,
                    name = L["create_module_name"],
                    desc = L["create_module_desc"],
                    type = "execute",
                    func = function(info)
                        local frame = addon:GetPopUpFrame()
                        frame:Show()
                        frame.title:SetText(L["create_module_name"])
                        ACD:Open("MouseOverActionSettings_Options_CreateModule", frame.container)
                    end,
                },
                import_module = {
                    order = 2,
                    name = L["import_module_name"],
                    desc = L["import_module_desc"],
                    type = "execute",
                    func = function(info)
                        local frame = addon:GetPopUpFrame()
                        frame:Show()
                        frame.title:SetText(L["import_module_name"])
                        ACD:Open("MouseOverActionSettings_Options_ImportModule", frame.container)
                    end,
                },
                remove_module = {
                    order = 3,
                    name = L["remove_module_name"],
                    desc = L["remove_module_desc"],
                    type = "execute",
                    func = function(info)
                        local frame = addon:GetPopUpFrame()
                        frame:Show()
                        frame.title:SetText(L["remove_module_name"])
                        ACD:Open("MouseOverActionSettings_Options_RemoveModule", frame.container)
                    end,
                },
                guide = {
                    order = 4,
                    name = L["guide_button_txt"],
                    desc = L["guide_button_desc"],
                    type = "execute",
                    func = function()
                        addon:ToggleTinkerZoneGuide()
                    end,
                },
            },
        },
        modules = {
            order = 0.1,
            name = L["enabled_units"] ,
            type = "group",
            inline = true,
            args = {},
        },
    },
}

function addon:CreateUserModuleEntry(moduleName)
    local mouseover_unit_options = self:GetMouseoverUnitOptions()
    local displayedName = string.gsub(moduleName, "UserModule_", "")
    local module_toggle = {
        name = displayedName,
        desc = "",
        type = "toggle",
        get = "GetModuleStatus",
        set = "SetModuleStatus",
    }
    -- Build per-module args that include shared options + export button
    local module_args = {}
    for k, v in pairs(mouseover_unit_options) do
        module_args[k] = v
    end
    module_args.export = {
        order = 4,
        name = L["export_module_name"],
        desc = L["export_module_desc"],
        type = "execute",
        width = 0.55,
        func = function()
            local exportString = addon:ExportUserModule(displayedName)
            addon:SetExportText(exportString)
            local frame = addon:GetPopUpFrame()
            frame:Show()
            frame.title:SetText(L["export_module_name"] .. ": " .. displayedName)
            ACD:Open("MouseOverActionSettings_Options_ExportModule", frame.container)
        end,
    }
    local module_control = {
        hidden = function()
            return not addon:IsModuleEnabled(moduleName)
        end,
        name = displayedName,
        type = "group",
        inline = true,
        args = module_args,
    }
    options.args.modules.args[moduleName] = module_toggle
    options.args[moduleName] = module_control
end

function addon:RemoveUserModuleEntry(moduleName)
    options.args.modules.args[moduleName] = nil
    options.args[moduleName] = nil
end

function addon:GetUserModuleTabOptions()
    return options
end