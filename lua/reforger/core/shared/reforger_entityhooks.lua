--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Entity Initialization & Networking
    - Provides a compact system for syncing entity parameters
    - Features:
        * Networked parameters with default values and typed read/write
        * Compact transmission using indexed mappings
        * Entity module system with hooks
        * Server-side delayed initialization for vehicles (armor, engines, rotors)
    - Functions:
        * Reforger._internal:WriteEntityNetData(ent) → Sends changed entity params
        * Reforger._internal:ReadEntityNetData(ent) → Reads and applies params
        * Reforger:AddEntityModule(idf, func, force) → Registers entity modules
        * Reforger._internal:InitializeEntity(ent) → Sets up entity, caches systems, runs hooks
        * Reforger:InitializeEntity(ent) → Public wrapper
    - Networking:
        * "Reforger.InitializeEntity" → Syncs entity state from server to clients
        * "Reforger.RequestEntity" → A client saw the entity later than it was made (joined late, was far away) and asks for the state
    - Hooks:
        * Reforger.EntityInitialized → Fired after initialization is complete
    - Safety:
        * Prevents duplicate entity modules unless forced
        * Wraps entity module calls in pcall to avoid crashes
]]

Reforger = Reforger or {}
Reforger._internal = Reforger._internal or {}
Reforger.EntityHooks = Reforger.EntityHooks or {}

-- Define default networked params and their types
Reforger._internal.netParams = {
    reforgerArmorCount = { default = 0, type = "int" },
    reforgerType = { default = "undefined", type = "string" },
    reforgerBase = { default = "undefined", type = "string" },
}

-- Index mappings for compact network transmission
local paramIndexMap = {}
local indexParamMap = {}

do
    -- Build the index map from a deterministically ordered key list. pairs() order is
    -- not guaranteed to match between the server and client Lua states, so indexing by
    -- pairs() iteration could desync params (client decodes the wrong field). Sorting the
    -- keys gives the same order on both realms.
    local orderedKeys = {}
    for k in pairs(Reforger._internal.netParams) do
        orderedKeys[#orderedKeys + 1] = k
    end
    table.sort(orderedKeys)

    for i, k in ipairs(orderedKeys) do
        local idx = i - 1
        paramIndexMap[k] = idx
        indexParamMap[idx] = k
    end
end

-- Net write/read functions by type
local netWriters = {
    int = function(v) net.WriteInt(v, 16) end,
    string = function(v) net.WriteString(v) end,
}

local netReaders = {
    int = function() return net.ReadInt(16) end,
    string = function() return net.ReadString() end,
}

-- Write entity network data (only changed from default)
function Reforger._internal:WriteEntityNetData(ent)
    local changedKeys = {}

    for key, info in pairs(self.netParams) do
        local val = ent[key]
        if val ~= nil and val ~= info.default then
            table.insert(changedKeys, key)
        end
    end

    net.WriteUInt(#changedKeys, 6) -- send how many params we will send

    for _, key in ipairs(changedKeys) do
        local index = paramIndexMap[key]
        net.WriteUInt(index, 6)

        local typ = self.netParams[key].type
        netWriters[typ](ent[key])
    end
end

-- ply: nil sends to everybody
function Reforger._internal:SendEntityNetData(ent, ply)
    net.Start("Reforger.InitializeEntity")
    net.WriteEntity(ent)

    -- Write networked params compactly
    self:WriteEntityNetData(ent)

    if ply then net.Send(ply) else net.Broadcast() end
end

-- Read entity network data
function Reforger._internal:ReadEntityNetData(ent)
    for key, info in pairs(self.netParams) do
        ent[key] = info.default
    end

    local count = net.ReadUInt(6)
    for i = 1, count do
        local index = net.ReadUInt(6)
        local key = indexParamMap[index]
        if key then
            local typ = self.netParams[key].type
            ent[key] = netReaders[typ]()
        end
    end
end

function Reforger:AddEntityModule(idf, func, force)
    if isfunction(self.EntityHooks[idf]) and not force then
        Reforger.WarnLog("Entity module " .. idf.. " is already exist.")
        return
    end

    if not isstring(idf) or not isfunction(func) then return end
    self.EntityHooks[idf] = func
end

function Reforger._internal:InitializeEntity(ent)
    local ref = Reforger
    if not ref.IsValidReforger(ent) then return end
    if not istable(ref.EntityHooks) then return end

    if SERVER then
        timer.Simple(0.2, function() -- // NOTE LVS have delayed initialization for armor parts and other things some reason
            if not IsValid(ent) then return end -- entity may be removed during the delay

            local armorParts = ent._armorParts
            local armorCount = istable(armorParts) and #armorParts or 0

            ent.reforgerArmorCount = armorCount

            ent.reforgerType = ref.GetVehicleType(ent)
            ent.reforgerBase = ref.GetVehicleBase(ent)

            ref.Armored._internal:CacheAmmorack(ent)
            ref.Engines._internal:CacheEngine(ent)
            ref.Rotors._internal:CacheRotors(ent)

            self:SendEntityNetData(ent)
        end)
    end

    for idf, func in pairs(ref.EntityHooks) do
        if isfunction(func) then
            local success, err = pcall(func, ent)
            if not success then
                ref.DevLog("Error in EntityHook ["..idf.."]: "..tostring(err))
            end
        end
    end

    hook.Run("Reforger.EntityInitialized", ent)
end

function Reforger:InitializeEntity(ent)
    Reforger._internal:InitializeEntity(ent)
end

if SERVER then
    util.AddNetworkString("Reforger.RequestEntity")

    local REQUEST_PAUSE = 1 -- seconds, for one player and one entity

    net.Receive("Reforger.RequestEntity", function(_, ply)
        local ent = net.ReadEntity()
        if not IsValid(ent) or not ent.reforgerBase then return end -- not ready yet, everybody gets it soon

        ent.reforgerRequests = ent.reforgerRequests or {}
        if CurTime() < (ent.reforgerRequests[ply] or 0) then return end
        ent.reforgerRequests[ply] = CurTime() + REQUEST_PAUSE

        Reforger._internal:SendEntityNetData(ent, ply)
    end)
end

if CLIENT then
    local REQUEST_DELAY = 1 -- seconds, a new vehicle gets its state without asking

    function Reforger._internal:RequestEntityNetData(ent)
        if ent.IsReforgerEntity or not Reforger.IsValidReforger(ent) then return end

        timer.Simple(REQUEST_DELAY, function()
            if not IsValid(ent) or ent.reforgerBase then return end

            net.Start("Reforger.RequestEntity")
            net.WriteEntity(ent)
            net.SendToServer()
        end)
    end

    net.Receive("Reforger.InitializeEntity", function(len)
        local ent = net.ReadEntity()
        if not IsValid(ent) then return end

        -- Read net data and apply to entity
        Reforger._internal:ReadEntityNetData(ent)

        -- Run hooks after setting data
        Reforger._internal:InitializeEntity(ent)
    end)
end