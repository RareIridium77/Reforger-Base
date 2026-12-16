--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

if not Reforger.Menu then return end -- old Reforger Base, no menu

-- Prefixes are exact on purpose: Damage Reworked also has convars that start with "damage"
Reforger.Menu.AddPage("base", {
    title = "Base",
    order = 10,
    prefixes = {
        "damage.small", "damage.force", "damage.parts", "damage.ray", "damage.collision",
        "fire", "collision", "rotor", "engine", "pod", "update",
    },
})
