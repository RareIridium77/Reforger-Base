--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]


--[[
    Garbage: Lua cleans its memory a little every tick instead of in jerks
    - Bots, bullets and vehicles make several MB of garbage a second. Lua cleans it in bursts, ticks of 50 ms and more, everything jumps
    - Here every tick has a small time for it, between two cleanings it rests
    - More garbage than this time can clean: Lua works as usual for a while
    - The usual cleaning is off only from tick to tick, a timer turns it on when the ticks stop
]]

local CFG = Reforger.ConvarTable("garbage", {
    { "Enabled", "enabled", 1,  "Memory of scripts is cleaned a little every tick, less jerks with many bots. 0 = Lua does it itself. 1/0", 0, 1 },
    { "Budget",  "budget",  2,  "Milliseconds of a tick for cleaning", 0.5, 10 },
    { "Rest",    "rest",    5,  "Megabytes of new garbage before the next cleaning starts. More = rarer but longer jerks", 1, 200 },
})

local MEGABYTE = 1024 -- collectgarbage counts in kilobytes
local MAX_GROWTH = 80 * MEGABYTE -- over the memory after the last cleaning, then Lua does it itself
local FALLBACK_TIME = 10 -- seconds
local SILENCE = 1 -- seconds without a tick

local base = collectgarbage("count") -- memory after the last cleaning
local isResting, isManaged = false, false
local fallbackUntil, lastTick = 0, 0

local function Release()
    if not isManaged then return end

    isManaged, isResting = false, false
    collectgarbage("restart")
end

local function Clean()
    local endTime = SysTime() + CFG.Budget / 1000

    repeat
        if collectgarbage("step", 0) then -- true at the end of a whole cleaning
            isResting, base = true, collectgarbage("count")
            return
        end
    until SysTime() >= endTime
end

local function OnTick()
    local now = SysTime()
    lastTick = now

    if CFG.Enabled <= 0 or now < fallbackUntil then return Release() end

    local memory = collectgarbage("count")
    if not isManaged then base = memory end

    if memory > base + MAX_GROWTH then
        fallbackUntil = now + FALLBACK_TIME
        return Release()
    end

    if isResting and memory > base + CFG.Rest * MEGABYTE then isResting = false end
    if not isResting then Clean() end

    isManaged = true
    collectgarbage("stop") -- a step turns the usual cleaning on again
end

hook.Add("Tick", "Reforger.Garbage", OnTick)

timer.Create("Reforger.Garbage", SILENCE, 0, function()
    if SysTime() - lastTick > SILENCE then Release() end
end)
