--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Engines Module for Reforger (Simfphys & Glide)
    - Handles engine entity spawning and caching
    - Functions:
        * _internal:CacheEngine(veh) → Removes old engine entity and spawns a new one
    - Internal:
        * SpawnEngine(veh, offset) → Creates and attaches engine entity to vehicle
]]

local Engines = {}
Engines._internal = {}

Reforger.Log("Reforger Engines Loaded (Simfphys, Glide)")

local VehBase = Reforger.VehicleBases

local function SpawnEngine(veh, offset)
    if not IsValid(veh) then return end

    local ent = ents.Create("reforger_engine")
    ent:SetVehicleBase(veh)
    ent:SetEngineData(veh.reforgerEngine)
    ent:Spawn()

    veh.reforgerEngine.entity = ent
end

function Engines._internal:CacheEngine(veh)
    if not Reforger.IsValidReforger(veh) then return end
    local base = veh.reforgerBase
    if base == VehBase.LVS or base == nil then return end

    if veh.reforgerEngine and IsValid(veh.reforgerEngine.entity) then
        veh.reforgerEngine.entity:Remove()
        veh.reforgerEngine.entity = nil
    end

    local engine_offset = Vector(0, 0, 0)

    if base == VehBase.Simfphys and veh.EnginePos then
        engine_offset = veh.EnginePos
    elseif base == VehBase.Glide and istable(veh.EngineFireOffsets) and istable(veh.EngineFireOffsets[1]) then
        engine_offset = veh:LocalToWorld(veh.EngineFireOffsets[1].offset)
    end

    veh.reforgerEngine = {
        offset = engine_offset,
        world_coords = false
    }
    
    SpawnEngine(veh, engine_offset)
    Reforger.DevLog("Engine Cached and Spawned")
end

Reforger.Engines = Engines