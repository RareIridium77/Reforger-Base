--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

if not Reforger.Menu then return end -- old Reforger Base, no menu

-- Prefixes are exact on purpose: Damage Reworked also has convars that start with "damage"
-- Sections of the window, main ones are shown first.
local SECTIONS = {
    { title = "Damage", prefixes = { "damage.small", "damage.force", "damage.parts", "damage.ray", "damage.collision" },
        main = { "damage.small.armored", "damage.force.default", "damage.parts.default", "damage.ray.length" } },
    { title = "Fire", prefixes = { "fire" } },
    { title = "Collisions", prefixes = { "collision" } },
    { title = "Rotors", prefixes = { "rotor" } },
    { title = "Engines", prefixes = { "engine" } },
    { title = "Seats and headshots", prefixes = { "pod" },
        main = { "pod.damage.direct", "pod.damage.traced", "pod.damage.armored", "pod.bounds.scale" } },
    { title = "Memory of scripts", prefixes = { "garbage" } },
    { title = "Updates", prefixes = { "update" } },
}

Reforger.Menu.AddPage("base", {
    title = "Base",
    order = 10,
    icon = "icon16/cog.png",
    sections = SECTIONS,
    prefixes = {
        "damage.small", "damage.force", "damage.parts", "damage.ray", "damage.collision",
        "fire", "collision", "rotor", "engine", "pod", "garbage", "update",
    },
})
