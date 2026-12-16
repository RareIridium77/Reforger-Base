--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Glide Client Offsets
    - Sends engine fire offsets from client to server for Glide vehicles
    - Functions:
        * OnGlideEntityCreate(glide_entity)
            - Validates entity and sends offset data via net message
    - Hooks:
        * OnEntityCreated → Delays and triggers offset sync for new Glide vehicles
    - Networking:
        * net.Start("Reforger.SendGlideOffsets")
            - Writes vehicle entity and offset vectors
]]

local function OnGlideEntityCreate(glide_entity)
    if not IsValid(glide_entity) then return end
    if not glide_entity.IsGlideVehicle then return end

    local offsets = glide_entity.EngineFireOffsets
    if not istable(offsets) then return end

    net.Start("Reforger.SendGlideOffsets")
        net.WriteEntity(glide_entity)
        net.WriteUInt(#offsets, 8)
        
        for _, data in ipairs(offsets) do
            net.WriteVector(data.offset or Vector(0, 0, 0))
        end

    net.SendToServer()
end

hook.Add("OnEntityCreated", "Reforger.Client_GlideSendOffsets", function(entity)
    if not IsValid(entity) then return end
    timer.Simple(0.25, function()
        if IsValid(entity) and entity.IsGlideVehicle and istable(entity.EngineFireOffsets) then
            OnGlideEntityCreate(entity)
        end
    end)
end)
