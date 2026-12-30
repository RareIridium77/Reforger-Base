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
    { title = "#reforger_base.damage", prefixes = { "damage.small", "damage.force", "damage.parts", "damage.ray", "damage.collision" },
        main = { "damage.small.armored", "damage.force.default", "damage.parts.default", "damage.ray.length" } },
    { title = "#reforger_base.fire", prefixes = { "fire" } },
    { title = "#reforger_base.collisions", prefixes = { "collision" } },
    { title = "#reforger_base.rotors", prefixes = { "rotor" } },
    { title = "#reforger_base.engines", prefixes = { "engine" } },
    { title = "#reforger_base.seats_and_headshots", prefixes = { "pod" },
        main = { "pod.damage.direct", "pod.damage.traced", "pod.damage.armored", "pod.bounds.scale" } },
    { title = "#reforger_base.memory_of_scripts", prefixes = { "garbage" } },
    { title = "#reforger_base.updates", prefixes = { "update" } },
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
