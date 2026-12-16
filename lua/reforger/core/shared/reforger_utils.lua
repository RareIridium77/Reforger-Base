--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Core Utilities
    - Provides validation and safe helpers for entities and dev-only execution
    - Functions:
        * SafeEntity(ent) → Returns entity if valid, otherwise world
        * IsValidReforger(ent) → Checks if entity is valid for Reforger systems
        * CompareVersions(a, b) → 1 if a is newer, -1 if older, 0 if equal
        * HasVersion(version) → Is Reforger Base of this version or newer, for addons
        * DoInDev(func) → Executes function only in developer mode, with error handling
    - Validation:
        * Filters out invalid UAVs and ensures entity belongs to supported classes or systems
]]

Reforger = Reforger or {}

function Reforger.SafeEntity(ent)
    return IsValid(ent) and ent or game.GetWorld()
end

-- 1 if a is newer than b, -1 if older, 0 if equal. "0.10.0" is newer than "0.9.0".
function Reforger.CompareVersions(a, b)
    local pa, pb = string.Explode(".", a), string.Explode(".", b)

    for i = 1, math.max(#pa, #pb) do
        local na, nb = tonumber(pa[i]) or 0, tonumber(pb[i]) or 0
        if na ~= nb then return na > nb and 1 or -1 end
    end

    return 0
end

function Reforger.HasVersion(version)
    return Reforger.CompareVersions(Reforger.Version, version) >= 0
end

function Reforger.IsValidReforger(ent)
    if not IsValid(ent) then return false end

    local class = ent:GetClass()

    local uav = ent:GetNWEntity("UAV")

    if (IsValid(uav) and uav.LVSUAV == true) or ent.LVSUAV == true then return false end
    if ent.IsReforgerEntity then return true end
    if ent.IsRocket then return true end
    if ent.LVS or ent.IsGlideVehicle or ent.lvsProjectile then return true end
    if Reforger.ValidClasslist and Reforger.ValidClasslist[class] then return true end
    return false
end

function Reforger.DoInDev(func)
    if not Reforger.IsDeveloper() then return end
    if not isfunction(func) then return end

    local success, err = pcall(func)
    if not success then
        Reforger.ErrorLog("Error in Dev function: " .. tostring(err))
    end
end