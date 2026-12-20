--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Menu, server side
    - Server convars are not replicated, so the settings menu asks this file for them
    - Admins get name, value, default, help text and limits of every convar in Reforger.CreatedConvars
    - Superadmins can change a value. Only names from Reforger.CreatedConvars are accepted
    - A number is checked (finite) and clamped to the limits of the convar, a text is shortened
    - After a change every admin who has asked for the values gets the new one
    - The client is never trusted: everything is checked here, and asking is limited by time
]]

Reforger = Reforger or {}
Reforger.MenuServer = Reforger.MenuServer or {}

local Menu = Reforger.MenuServer

Menu.Subscribers = Menu.Subscribers or {} -- [player] = true, admins who asked for values
Menu.Limits = Menu.Limits or {} -- [kind][player] = time of the last message
Menu.Watched = Menu.Watched or {} -- [name] = convar that has a change callback
Menu.Queued = Menu.Queued or {} -- [name] = true, values waiting to be sent to subscribers
Menu.Token = Menu.Token or 0

local NET_REQUEST = "Reforger.Menu.Request"
local NET_DATA = "Reforger.Menu.Data"
local NET_SET = "Reforger.Menu.Set"
local NET_UPDATE = "Reforger.Menu.Update"

util.AddNetworkString(NET_REQUEST)
util.AddNetworkString(NET_DATA)
util.AddNetworkString(NET_SET)
util.AddNetworkString(NET_UPDATE)

local PREFIX = "reforger."
local MAX_NAME = 128
local MAX_TEXT = 128 -- longest value of a text convar
local MAX_NUMBER_TEXT = 40
local MAX_BATCH = 200 -- values in one change message
local MAX_UPDATE = 100 -- values in one update message
local PART_SIZE = 30000 -- a net message may have 64 KB, the rest of it is the header
local REQUEST_DELAY = 1 -- seconds between two requests of one player
local SET_DELAY = 0.2 -- seconds between two changes of one player
local NOTIFY_DELAY = 0.1

local function IsAdmin(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    return ply:IsAdmin() or ply:IsSuperAdmin()
end

local function IsSuper(ply)
    return IsValid(ply) and ply:IsPlayer() and ply:IsSuperAdmin()
end

local function IsFinite(number)
    return isnumber(number) and number == number and number ~= math.huge and number ~= -math.huge
end

-- Real time, not game time: a paused singleplayer game must not block the limit
local function Allow(ply, kind, delay)
    local now = SysTime()
    local limits = Menu.Limits[kind]

    if not limits then
        limits = {}
        Menu.Limits[kind] = limits
    end

    local last = limits[ply]
    if last and now - last < delay then return false end

    limits[ply] = now
    return true
end

-- Only a real convar of Reforger can be read or changed, nothing else
function Menu.GetConvar(name)
    if not isstring(name) or name == "" or #name > MAX_NAME then return nil end
    if string.sub(name, 1, #PREFIX) ~= PREFIX then return nil end

    local convars = Reforger.CreatedConvars
    if not istable(convars) then return nil end

    local convar = convars[name]
    if not convar then return nil end

    local ok = pcall(function() return convar:GetName() end)
    if not ok then return nil end

    return convar
end

-- Returns the value as it is stored, or nil when the new value is not allowed
function Menu.Normalize(convar, raw)
    if not isstring(raw) then return nil end

    if IsFinite(tonumber(convar:GetDefault())) then
        if #raw > MAX_NUMBER_TEXT then return nil end

        local number = tonumber(raw)
        if not IsFinite(number) then return nil end

        local min, max = convar:GetMin(), convar:GetMax()
        if IsFinite(min) and number < min then number = min end
        if IsFinite(max) and number > max then number = max end

        return string.format("%.10g", number + 0) -- + 0 turns -0 into 0
    end

    if #raw > MAX_TEXT then return nil end

    return (string.gsub(raw, "%c", ""))
end

function Menu.Collect()
    local list = {}

    for name in pairs(Reforger.CreatedConvars or {}) do
        local convar = Menu.GetConvar(name)

        if convar then
            local item = {
                n = name,
                v = convar:GetString(),
                d = convar:GetDefault(),
                h = convar:GetHelpText() or "",
                o = Reforger.ConvarOrder and Reforger.ConvarOrder[name],
            }

            local min, max = convar:GetMin(), convar:GetMax()
            if IsFinite(min) then item.a = min end
            if IsFinite(max) then item.b = max end

            list[#list + 1] = item
        end
    end

    table.sort(list, function(a, b) return a.n < b.n end)

    return list
end

function Menu.SendData(ply)
    local json = util.TableToJSON(Menu.Collect())
    if not json then return end

    local data = util.Compress(json)
    local total = math.ceil(#data / PART_SIZE)

    if total < 1 or total > 255 then return end

    Menu.Token = (Menu.Token + 1) % 65536

    for index = 1, total do
        local part = string.sub(data, (index - 1) * PART_SIZE + 1, index * PART_SIZE)

        net.Start(NET_DATA)
        net.WriteUInt(Menu.Token, 16)
        net.WriteUInt(index, 8)
        net.WriteUInt(total, 8)
        net.WriteUInt(#part, 16)
        net.WriteData(part, #part)
        net.Send(ply)
    end
end

-- targets: a player or a list of players, names: list of convar names
function Menu.SendValues(targets, names)
    local items = {}

    for _, name in ipairs(names) do
        local convar = Menu.GetConvar(name)
        if convar then items[#items + 1] = { name, convar:GetString() } end
    end

    for first = 1, #items, MAX_UPDATE do
        local last = math.min(first + MAX_UPDATE - 1, #items)

        net.Start(NET_UPDATE)
        net.WriteUInt(last - first + 1, 8)

        for index = first, last do
            net.WriteString(items[index][1])
            net.WriteString(items[index][2])
        end

        net.Send(targets)
    end
end

function Menu.Flush()
    Menu.FlushPlanned = false

    local names = {}
    for name in pairs(Menu.Queued) do names[#names + 1] = name end
    Menu.Queued = {}

    if #names == 0 then return end
    table.sort(names)

    local targets = {}

    for ply in pairs(Menu.Subscribers) do
        if IsAdmin(ply) then
            targets[#targets + 1] = ply
        else
            Menu.Subscribers[ply] = nil
        end
    end

    if #targets == 0 then return end

    Menu.SendValues(targets, names)
end

function Menu.Queue(name)
    if not Menu.GetConvar(name) then return end

    Menu.Queued[name] = true

    if Menu.FlushPlanned then return end
    Menu.FlushPlanned = true

    timer.Simple(NOTIFY_DELAY, function() Menu.Flush() end)
end

-- Values changed in the console reach the open menus too
function Menu.Watch()
    for name in pairs(Reforger.CreatedConvars or {}) do
        local convar = Menu.GetConvar(name)

        if convar and Menu.Watched[name] ~= convar then
            Menu.Watched[name] = convar
            cvars.AddChangeCallback(name, function(changed) Menu.Queue(changed) end, "Reforger.Menu")
        end
    end
end

net.Receive(NET_REQUEST, function(_, ply)
    if not IsAdmin(ply) then return end
    if not Allow(ply, "request", REQUEST_DELAY) then return end

    Menu.Subscribers[ply] = true
    Menu.Watch()
    Menu.SendData(ply)
end)

net.Receive(NET_SET, function(_, ply)
    -- The message is read to the end first, whatever happens later
    local count = net.ReadUInt(8)
    if count > MAX_BATCH then return end

    local items = {}

    for index = 1, count do
        items[index] = { net.ReadString(), net.ReadString() }
    end

    if not IsSuper(ply) then return end

    local names = {}
    local limited = not Allow(ply, "set", SET_DELAY)

    for _, item in ipairs(items) do
        local name = item[1]
        local convar = Menu.GetConvar(name)

        if convar then
            names[#names + 1] = name

            local new = not limited and Menu.Normalize(convar, item[2])
            local current = convar:GetString()

            local same = new == current or (tonumber(new) ~= nil and tonumber(new) == tonumber(current))

            if new and not same then
                convar:SetString(new)
                MsgN("[Reforger] ", ply:Nick(), " set ", name, " to ", new)
                Menu.Queue(name)
            end
        end
    end

    -- The sender always gets the real values back: a refused or clamped one must be corrected in the menu
    Menu.SendValues(ply, names)
end)

hook.Add("PlayerDisconnected", "Reforger.Menu", function(ply)
    Menu.Subscribers[ply] = nil

    for _, limits in pairs(Menu.Limits) do
        limits[ply] = nil
    end
end)
