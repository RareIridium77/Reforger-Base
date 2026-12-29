--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Chat command !reforger: opens the Reforger menu of the player, in every gamemode
]]

local CHAT_COMMAND = "!reforger"

hook.Add("PlayerSay", "Reforger.Menu.Chat", function(ply, text)
    if string.lower(string.Trim(text)) ~= CHAT_COMMAND then return end

    ply:ConCommand("reforger_menu")

    return ""
end)
