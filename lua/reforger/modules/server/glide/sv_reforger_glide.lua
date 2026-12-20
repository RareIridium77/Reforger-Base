--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Glide Integration
    - Provides networking and fixes for Glide vehicles
    - Sections:
        * Receive Offsets → Syncs engine fire offsets from client to server
        * Pod Fix → Fixes aim position tracing for players in Glide vehicles
    - Networking:
        * net.Receive("Reforger.SendGlideOffsets")
            - Validates vehicle entity and player input
            - Reads and stores up to 16 engine fire offsets as vectors
    - Functions:
        * Player:GlideGetAimPos()
            - Returns player’s aim position in Glide vehicle
            - Uses trace from camera with proper entity filtering
    - Hooks:
        * Reforger.Init → Delayed activation of Glide pod fix
]]

// SECTION Reforger Glide Recieve Offsets

util.AddNetworkString("Reforger.SendGlideOffsets")

net.Receive("Reforger.SendGlideOffsets", function(_, ply)
    local ent = net.ReadEntity()
    if not IsValid(ent) or not ent.IsGlideVehicle then return end
    if ent.EngineFireOffsets then return end -- the same for every client, the first answer is enough

    local count = net.ReadUInt(8)
    if count <= 0 or count > 16 then
        Reforger.Log("Blocked suspicious offset packet from " .. tostring(ply))
        return
    end

    local offsets = {}

    for i = 1, count do
        local offset = net.ReadVector()

        -- Not "greater than", this way broken numbers are blocked too.
        if not (offset:Length() <= ent:BoundingRadius() * 2) then
            Reforger.Log("Blocked offset outside of the vehicle from " .. tostring(ply))
            return
        end

        offsets[i] = { offset = offset }
    end

    ent.EngineFireOffsets = offsets
end)

// !SECTION


// SECTION Reforger Glide Fix Pod
local function Glide_ActivateFixator()
    local EntityMeta = FindMetaTable( "Entity" )
    local PlayerMeta = FindMetaTable( "Player" )

    local TraceLine = util.TraceLine
    local eyePos = EntityMeta.EyePos

    function PlayerMeta:GlideGetAimPos()
        local origin = eyePos( self )
        
        local glide_vehicle = self:GlideGetVehicle()
        if not IsValid(glide_vehicle) then return origin end

        local filters = { self, glide_vehicle }
        
        if istable(glide_vehicle.traceFilter) then
            for _, ent in ipairs(glide_vehicle.traceFilter) do
                table.insert(filters, ent)
            end
        end

        local trace = TraceLine({
            start = origin,
            endpos = origin + self:GlideGetCameraAngles():Forward() * 50000,
            filter = filters
        })

        return trace.HitPos
    end
end

hook.Add("Reforger.Init", "Glide.InitPodFixer", function()
    if not Glide then return end

    timer.Simple(5, function()
        Glide_ActivateFixator()
        Reforger.Log("Glide AIM Positioning fixed")
    end)
end)

// !SECTION