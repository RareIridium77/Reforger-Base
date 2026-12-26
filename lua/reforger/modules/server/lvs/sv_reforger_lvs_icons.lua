--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

-- LVS marks missiles, cannons and smoke launchers only with the icon of the weapon. A dedicated server has no .png materials, all of them
-- are ___error there, so the names are remembered when the vehicles ask for them.

local ICON_FOLDER = "lvs/"

local names = setmetatable({}, { __mode = "k" }) -- [material] = name

Reforger.OriginalMaterial = Reforger.OriginalMaterial or Material -- one wrap, also after a reload of this file

function Material(name, ...)
    local material, time = Reforger.OriginalMaterial(name, ...)

    if material and isstring(name) and string.StartWith(name, ICON_FOLDER) and material:IsError() then names[material] = name end

    return material, time
end

-- Returns "" for icons that are not materials, some vehicles have true there.
function Reforger.GetIconName(icon)
    if type(icon) ~= "IMaterial" then return "" end

    return names[icon] or icon:GetName()
end
