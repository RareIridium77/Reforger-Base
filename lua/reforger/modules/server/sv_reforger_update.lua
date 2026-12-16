--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Update Checker
    - Runs once on `Reforger.Init`
    - Downloads reforger_init.lua from GitHub as plain text (it is never executed),
      reads `Reforger.Version` from it and compares it with the local version
    - Prints the result to the server console and tells superadmins when the copy is outdated
    - Does not download or install anything

    Convars:
        * reforger.update.check  → 1/0, enable the check
        * reforger.update.branch → GitHub branch to compare with

    NOTE: only version numbers are compared. A push without raising
    `Reforger.Version` is not seen as an update.
]]

Reforger = Reforger or {}

local rawUrl = "https://raw.githubusercontent.com/RareIridium77/Reforger-Base/%s/lua/autorun/reforger_init.lua"

local checkCvar = Reforger.CreateConvar("update.check", "1", "Check GitHub for a newer Reforger version on start. 1/0", 0, 1)
local branchCvar = Reforger.CreateConvar("update.branch", "main", "GitHub branch used by the update check")

local updateMessage

local function NotifyPlayer(ply)
    if updateMessage and IsValid(ply) and ply:IsSuperAdmin() then
        ply:ChatPrint("[Reforger] " .. updateMessage)
    end
end

local function CheckForUpdates()
    if not checkCvar:GetBool() then return end

    local branch = branchCvar:GetString()
    if not string.match(branch, "^[%w%._%-/]+$") then
        Reforger.WarnLog("Update check: invalid branch name '", branch, "'")
        return
    end

    http.Fetch(string.format(rawUrl, branch), function(body, _, _, code)
        -- onSuccess is also called for 4xx and 5xx
        if code ~= 200 then
            Reforger.WarnLog("Update check failed: HTTP ", code, " (branch ", branch, ")")
            return
        end

        local remote = string.match(body, 'Reforger%.Version%s*=%s*"([%d%.]+)"')
        if not remote then
            Reforger.WarnLog("Update check failed: no version found (branch ", branch, ")")
            return
        end

        local result = Reforger.CompareVersions(remote, Reforger.Version)

        if result > 0 then
            updateMessage = "Update available: " .. Reforger.Version .. " -> " .. remote .. " (branch " .. branch .. ")"
            Reforger.WarnLog(updateMessage)
            for _, ply in ipairs(player.GetAll()) do NotifyPlayer(ply) end
        else
            updateMessage = nil
            Reforger.Log(result == 0 and "Up to date: " or "Local version is newer: ",
                Reforger.Version, ", GitHub ", remote, " (branch ", branch, ")")
        end
    end, function(err)
        Reforger.WarnLog("Update check failed: ", err)
    end)
end

hook.Add("Reforger.Init", "Reforger.UpdateCheck", CheckForUpdates)

hook.Add("PlayerInitialSpawn", "Reforger.UpdateNotify", function(ply)
    if not updateMessage then return end
    timer.Simple(5, function() NotifyPlayer(ply) end) -- chat is not ready right at spawn
end)
