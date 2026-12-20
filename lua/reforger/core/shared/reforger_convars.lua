--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Convar System
    - Unified API for creating and accessing server/client convars
    - Prefixes:
        * Server convars → "reforger."
        * Client convars → "cl_reforger."
    - Functions:
        * CreateConvar(name, value, helptext, min, max)
            - Creates convar with proper prefix depending on realm
            - Stores and reuses references in Reforger.CreatedConvars
        * ConvarTable(prefix, defs)
            - Creates a group of numeric convars and returns a table that reads them live
        * Convar(name)
            - Returns convar reference if it exists
        * SafeCvar(name, mode, fallback)
            - Safely retrieves convar value in given type ("int", "float", "bool", "string")
            - Returns fallback if missing
        * SafeInt(name, fallback)
        * SafeFloat(name, fallback)
            - Shorthands for numeric access
    - Safety:
        * Prevents duplicate creation
        * Validates input types and provides fallback values
]]

local FCVAR_SERVER = FCVAR_ARCHIVE -- no FCVAR_NOTIFY: a reset of a menu page would fill the chat
local FCVAR_CLIENT = bit.bor(FCVAR_ARCHIVE, FCVAR_SERVER_CAN_EXECUTE)

Reforger = Reforger or {}
Reforger.CreatedConvars = Reforger.CreatedConvars or {}
Reforger.ConvarOrder = Reforger.ConvarOrder or {} -- [full name] = number, the menu shows settings in the order of the code
Reforger.ConvarCount = Reforger.ConvarCount or 0

local cachedConvars = cachedConvars or {}

local server_prefix = "reforger."
local client_prefix = "cl_reforger."

local function _cacheConvar(convar)
    local fullname = convar:GetName()
    cachedConvars[fullname] = convar:GetString() -- cache initial value

    cvars.AddChangeCallback(fullname, function(name, old, new)
        cachedConvars[name] = new
    end, "Reforger_"..fullname)
end

-- A reload keeps the first number, so the order does not change.
local function RememberOrder(fullname)
    if Reforger.ConvarOrder[fullname] then return end

    Reforger.ConvarCount = Reforger.ConvarCount + 1
    Reforger.ConvarOrder[fullname] = Reforger.ConvarCount
end

--// NOTE CLIENT Convars will created with "cl_reforger." prefix
--// NOTE SERVER Convars will created with "reforger." prefix

function Reforger.CreateConvar(name, value, helptext, min, max)
    if not isstring(name) or name == "" then return end
    if not isstring(value) then return end
    if not isstring(helptext) then helptext = SERVER and "is a server convar" or "is a client convar" end -- just to know
    if min ~= nil and not isnumber(min) then min = nil end
    if max ~= nil and not isnumber(max) then max = nil end

    local prefix = SERVER and server_prefix or client_prefix
    local fullname = prefix .. name

    RememberOrder(fullname)

    if Reforger.CreatedConvars[fullname] then
        return Reforger.CreatedConvars[fullname]
    end

    if ConVarExists(fullname) then
        local cvar = GetConVar(fullname)
        Reforger.CreatedConvars[fullname] = cvar
        _cacheConvar(cvar);
        return cvar
    end

    if SERVER then
        Reforger.CreatedConvars[fullname] = CreateConVar(fullname, value, FCVAR_SERVER, helptext, min, max)
    else
        Reforger.CreatedConvars[fullname] = CreateConVar(fullname, value, FCVAR_CLIENT, helptext, min, max)
    end

    _cacheConvar(Reforger.CreatedConvars[fullname])

    return Reforger.CreatedConvars[fullname]
end

-- Table whose fields are read live from convars, so code keeps using plain fields
-- and every value can be changed in the console without a reload.
-- defs: list of { field, convar name after the prefix, default, help, min, max }
function Reforger.ConvarTable(prefix, defs)
    local convars = {}

    for _, def in ipairs(defs) do
        convars[def[1]] = Reforger.CreateConvar(prefix .. "." .. def[2], tostring(def[3]), def[4], def[5], def[6])
    end

    return setmetatable({}, {
        __index = function(_, key)
            local convar = convars[key]
            return convar and convar:GetFloat()
        end
    })
end

function Reforger.Convar(name)
    if not isstring(name) or name == "" then return nil end

    local prefix = SERVER and server_prefix or client_prefix
    local fullname = prefix .. name

    if Reforger.CreatedConvars[fullname] then
        return Reforger.CreatedConvars[fullname]
    end

    if ConVarExists(fullname) then
        local cvar = GetConVar(fullname)
        Reforger.CreatedConvars[fullname] = cvar
        return cvar
    end

    return nil
end

function Reforger.SafeCvar(name, mode, fallback)
    local prefix = SERVER and server_prefix or client_prefix
    local fullname = prefix .. name

    local value = cachedConvars[fullname]

    if not value then return fallback or -1 end

    mode = string.lower(mode)

    local numered = tonumber(value)

    if mode == "int" then
        return numered and math.floor(numered) or fallback
    elseif mode == "float" then
        return numered or fallback
    elseif mode == "bool" then
        -- NOTE: do not use `tobool(numered) or fallback` here:
        -- a valid "0"/false value would wrongly fall through to fallback.
        if numered == nil then return fallback end
        return tobool(numered)
    elseif mode == "string" then
        return value
    end

    return fallback or -1
end

function Reforger.SafeInt(name, fallback)
    return Reforger.SafeCvar(name, "int", fallback or -1)
end

function Reforger.SafeFloat(name, fallback)
    return Reforger.SafeCvar(name, "float", fallback or -1)
end