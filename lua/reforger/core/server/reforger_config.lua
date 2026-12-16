--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Config
    - Every tunable number of the base addon in one place
    - All of them are server convars "reforger.<prefix>.<name>", read live
    - dev.reforger.framework.config lists the changed ones
]]

Reforger = Reforger or {}

local convarTable = Reforger.ConvarTable
local Config = {}

Config.Damage = convarTable("damage", {
    { "SmallToArmored",   "small.armored",        0.25, "Small arms damage multiplier against armored vehicles", 0 },
    { "PushForce",        "force.default",        2,    "Force used when the damage has none", 0 },
    { "PartsDefault",     "parts.default",        10,   "Damage to vehicle parts when no number is given", 0 },
    { "RayLength",        "ray.length",           2,    "Traced damage length, in vehicle radiuses", 0.1 },
    { "RayBack",          "ray.back",             0.1,  "How far before the hit the trace starts, in vehicle radiuses", 0 },
    { "RayFalloffMin",    "ray.falloff.min",      0.1,  "Minimal part of damage left at the end of the trace", 0, 1 },
    { "CollisionFireMin", "collision.fire.min",   0.5,  "Minimal delay of a fire after a collision, seconds", 0 },
    { "CollisionFireMax", "collision.fire.max",   2,    "Maximal delay of a fire after a collision, seconds", 0 },
    { "CollisionRepeats", "collision.fire.count", 2,    "How many times a collision fire is renewed", 1 },
})

Config.Fire = convarTable("fire", {
    { "Duration", "duration", 5,    "Duration of one limited fire, seconds", 0.1 },
    { "Interval", "interval", 4.75, "How often a limited fire is renewed, seconds", 0.1 },
    { "Repeats",  "count",    5,    "How many times a limited fire is renewed by default", 1 },
})

local function CollisionTable(vehicleType, minVelocity, fireChance, explodeChance, minDelay, maxDelay)
    return convarTable("collision." .. vehicleType, {
        { "minVelocity",   "velocity",       minVelocity,   "Minimal speed for a fire or explosion, units/s", 0 },
        { "fireChance",    "chance.fire",    fireChance,    "Chance of a fire", 0, 1 },
        { "explodeChance", "chance.explode", explodeChance, "Chance of an explosion", 0, 1 },
        { "minDelay",      "delay.min",      minDelay,      "Minimal delay of the explosion, seconds", 0 },
        { "maxDelay",      "delay.max",      maxDelay,      "Maximal delay of the explosion, seconds", 0 },
    })
end

Config.Collision = {
    light = CollisionTable("light", 550, 0.5, 0.1, 1, 2),
    armored = CollisionTable("armored", 800, 0.1, 0.05, 2, 4),
    plane = CollisionTable("plane", 750, 0.1, 0.75, 0.25, 0.75),
    helicopter = CollisionTable("helicopter", 450, 0.75, 0.25, 2, 7),
    undefined = CollisionTable("undefined", 500, 0.5, 0.5, 1.5, 3),
}

Config.Rotor = convarTable("rotor", {
    { "HealthPart",   "health.part",  0.15, "Rotor health as a part of vehicle health, if it has none of its own (LVS)", 0 },
    { "SpinGlide",    "spin.glide",   0.2,  "Glide spin multiplier above which a rotor can be hit", 0 },
    { "SpinLVS",      "spin.lvs",     0.5,  "LVS throttle above which a rotor can be hit", 0 },
    { "RadiusScale",  "radius.scale", 0.35, "Rotor hitbox radius multiplier", 0 },
})

Config.Engine = convarTable("engine", {
    { "Health",         "health",           350,  "Engine health (Simfphys)", 1 },
    { "DamageSimfphys", "damage.simfphys",  0.35, "Engine damage multiplier (Simfphys)", 0 },
    { "DamageGlideMin", "damage.glide.min", 0.10, "Minimal random engine damage multiplier (Glide)", 0 },
    { "DamageGlideMax", "damage.glide.max", 0.25, "Maximal random engine damage multiplier (Glide)", 0 },
    { "Stall",          "stall",            0.75, "Part of health below which the engine stalls (Simfphys)", 0, 1 },
    { "Fire",           "fire",             0.35, "Part of health below which the engine burns (Simfphys)", 0, 1 },
})

Config.Pod = convarTable("pod", {
    { "DamageArmored",  "damage.armored",   0.35,   "Traced damage multiplier inside armored vehicles", 0 },
    { "DamageTraced",   "damage.traced",    0.40,   "Traced damage multiplier, not a headshot", 0 },
    { "DamageDirect",   "damage.direct",    0.85,   "Direct damage multiplier, not a headshot", 0 },
    { "UpdateInterval", "update",           0.1,    "How often the size of the seat hitbox is updated, seconds. Every hit updates its place", 0 },
    { "HitMargin",      "hit.margin",       1.5,    "Extra size of the hitbox for the hit test, units", 0 },
    { "EyeOffset",      "eye.offset",       35,     "Hitbox reach from the seat to the eyes, units", 0 },
    { "HeadZone",       "head.zone",        0.7225, "Height of the head zone, part of hitbox height", 0, 1 },
    { "HeadBottom",     "head.bottom",      2,      "Lower edge of the headshot zone, units above the head zone" },
    { "HeadTop",        "head.top",         11,     "Upper edge of the headshot zone, units above the head zone" },
    { "HeadBoneScale",  "head.bone",        1.05,   "Head bone height multiplier", 0 },
    { "HeadMargin",     "head.margin",      0.2,    "Extra hitbox height when the head sticks out", 0 },
    { "MaxZ",           "bounds.maxz",      1.9,    "Hitbox top multiplier for unknown seat animations", 0 },
    { "MinZ",           "bounds.minz",      0.1,    "Hitbox bottom multiplier for unknown seat animations", 0 },
    { "BoundsScale",    "bounds.scale",     0.85,   "Hitbox size multiplier", 0 },
    { "ExtentXY",       "extent.xy",        17,     "Extra collision width, units", 0 },
    { "ExtentZ",        "extent.z",         20,     "Extra collision height, units", 0 },
    { "TraceLength",    "trace.length",     256,    "Hit test length, units", 1 },
    { "TraceBack",      "trace.back",       5,      "How far before the hit the test starts, units", 0 },
})

Reforger.Config = Config
