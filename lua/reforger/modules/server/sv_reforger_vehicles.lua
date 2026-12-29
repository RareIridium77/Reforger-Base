--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Vehicles Module for Reforger
    - One set of functions for every vehicle base, addons do not need to know LVS, Glide or Simfphys
    - Reforger.Vehicle.GetAdapter(vehicle) returns the functions of its base, nil if there is no adapter yet
    - Functions are called with a dot: adapter.GetDriverSeat(vehicle)
    - Every adapter is one file, see lvs/sv_reforger_lvs_vehicle.lua. Missing functions are taken from DEFAULTS
]]

Reforger = Reforger or {}
Reforger.Vehicle = Reforger.Vehicle or {}

local Vehicle = Reforger.Vehicle
Vehicle.Adapters = Vehicle.Adapters or {} -- [name of the base] = adapter

local DEFAULTS = {
    -- Seats
    GetVehicles = function() return {} end,
    GetDriverSeat = function(vehicle) return NULL end,
    GetPassengerSeats = function(vehicle) return {} end,
    IsDoorOpen = function(vehicle, seat) return false end,
    CanEnter = function(vehicle, ply) return true end, -- locks and teams only, not free seats

    -- State
    IsReady = function(vehicle) return true end, -- false while the base still builds the vehicle
    GetKind = function(vehicle) return "undefined" end, -- car, tank, bike, plane, helicopter...
    IsDestroyed = function(vehicle) return false end, -- can not be used any more, wrecks too
    IsExploded = function(vehicle) return false end, -- asked on removal: was it an explosion or a cleanup
    IsLocked = function(vehicle) return false end,
    IsAI = function(vehicle) return false end, -- driven by the AI of the base
    GetForward = function(vehicle) return vehicle:GetForward() end,
    GetArmor = function(vehicle) return vehicle.reforgerType == "armored" and 2 or 0 end, -- 0 none, 1 against bullets (armored cars, half-tracks), 2 tanks

    -- Things that weapons and crosshair of the vehicle go through
    GetIgnored = function(vehicle) return {} end,
    AddIgnored = function(vehicle, ent) end,
    RemoveIgnored = function(vehicle, ent) end,

    -- Driving. controls: steer from -1 (left) to 1 (right), throttle, boost, brake, reverse, handbrake
    GetMovement = function(vehicle) return nil end, -- "ground", "hover" (over the ground without wheels, walkers too), "water" or "air", nil when the functions below can not drive it
    CanFloat = function(vehicle) return false end, -- moves over water
    CanDrive = function(vehicle, ply) return false end,
    IsEngineOn = function(vehicle) return false end,
    CanTurnInPlace = function(vehicle) return false end,
    UseAutomaticGear = function(vehicle) end,
    PressKeys = function(vehicle, ply, controls) end,
    Fly = function(vehicle, ply, velocity, yaw, pitch) end, -- instead of PressKeys for "air": wanted speed in the world and where the nose looks (pitch may be nil, with it a helicopter aims and does not hold the speed), call it every tick
    GetLiftSpeed = function(vehicle) return nil end, -- speed a plane needs to stay in the air, nil when it is no plane
    -- FlyPlane(vehicle, ply, yaw, pitch, isRolling): instead of Fly for planes, only in adapters that can fly them, so there is no default.
    -- Full throttle, the nose to this world yaw and pitch (plus is down), isRolling: on the runway, wings level and no pitch input at 0. Call it every tick
    ReleaseKeys = function(ply) end,

    -- Weapons of a seat, the player who uses them must sit there
    GetWeapons = function(vehicle, seat) return {} end, -- list of { id, delay between shots, power, isMissile, isOnRelease (the missile flies when the key is let go), isHot (has to cool down) }, only guns that have ammo. power is the armor it can hurt, see GetArmor
    -- Optional, nil when the base does not know: isHoming (a missile that follows its target), isEmpty (no ammo for now, reloads),
    -- lockedOn (vehicle with a full lock of this weapon, nil without one)
    GetEyePos = function(vehicle, ply) return ply:GetShootPos() end, -- from where he sees the world: the sight of his turret, not the seat inside of the hull
    SelectWeapon = function(vehicle, seat, id) end,
    GetAim = function(vehicle, ply, pos, velocity) return nil end, -- where to look to hit a moving point: world angles, degrees the gun still has to turn, degrees the hull has to turn (plus is left), true when the gun shoots only to one side of the hull
    LookAt = function(vehicle, ply, angles) return angles end, -- turns the view to world angles and keeps it until ReleaseKeys, returns the angles of CUserCmd
    PressFire = function(vehicle, ply, isPressed) end,

    -- Stations that repair and rearm a vehicle when it touches them
    GetServices = function(vehicle) return {} end, -- list of { ent, pos, isAir (high in the air, only for aircraft), hasRepair, hasAmmo }
    NeedsAmmo = function(vehicle) return false end, -- the main gun of some seat is empty

    -- Supplies, restored little by little. part is from 0 to 1 of the maximum, true when something was restored or added
    Repair = function(vehicle, part) return false end, -- health and broken parts, the fire goes out at full health, never a destroyed vehicle
    Rearm = function(vehicle, part) return false end, -- every weapon of every seat, true while some ammo is missing
    Refuel = function(vehicle, part) return false end,
    GetFuel = function(vehicle) return nil end, -- 0..1, nil when the vehicle has no fuel system

    -- Teams, nil when the base has none
    GetPlayerTeam = function(ply) return nil end,
    SetPlayerTeam = function(ply, number) end,
    GetVehicleTeam = function(vehicle) return nil end,
    SetVehicleTeam = function(vehicle, number) end,

    -- Spawning
    Create = function(class, pos, ang) return nil end, -- pos on the ground, ang where the nose looks, nil when the base does not know the class
    GetSpawnable = function() return {} end, -- list of { class, name, kind } of all this base can spawn, kind as in GetKind
}

-- Whole rounds to add now, the fraction waits in the weapon: a launcher of two rockets does not fill faster than a machine gun.
function Vehicle.TakeAmmoStep(weapon, max, part)
    local debt = (weapon.reforgerRearmDebt or 0) + max * part
    local whole = math.floor(debt)
    weapon.reforgerRearmDebt = debt - whole

    return whole
end

function Vehicle.AddAdapter(name, adapter)
    Vehicle.Adapters[name] = setmetatable(adapter, { __index = DEFAULTS })
end

function Vehicle.GetAdapter(vehicle)
    if Reforger.Disabled or not IsValid(vehicle) then return nil end
    return Vehicle.Adapters[Reforger.GetVehicleBase(vehicle)]
end

-- Spawns a vehicle of any base, nil when no base knows the class.
function Vehicle.Create(class, pos, ang)
    if Reforger.Disabled then return nil end

    for _, adapter in pairs(Vehicle.Adapters) do
        local vehicle = adapter.Create(class, pos, ang)
        if IsValid(vehicle) then return vehicle end
    end
end

-- Everything that every base can spawn.
function Vehicle.GetSpawnable()
    local spawnable = {}

    for _, adapter in pairs(Vehicle.Adapters) do table.Add(spawnable, adapter.GetSpawnable()) end

    return spawnable
end

-- The vehicle itself with its engine for bullets, everything it ignores, stations it drives through, its crew and their hitboxes.
function Vehicle.GetTraceFilter(vehicle)
    local adapter = Vehicle.GetAdapter(vehicle)
    local filter = adapter and table.Copy(adapter.GetIgnored(vehicle)) or {}
    table.insert(filter, vehicle)

    local engine = vehicle.reforgerEngine and vehicle.reforgerEngine.entity
    if IsValid(engine) then table.insert(filter, engine) end

    for _, service in ipairs(adapter and adapter.GetServices(vehicle) or {}) do
        if IsValid(service.ent) then table.insert(filter, service.ent) end
    end

    for _, ply in ipairs(Reforger.Scanners.GetEveryone(vehicle)) do
        table.insert(filter, ply)
        if IsValid(ply.reforgerPod) then table.insert(filter, ply.reforgerPod) end
    end

    return filter
end
