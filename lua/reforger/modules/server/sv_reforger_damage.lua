--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Damage Module for Reforger
    - Provides utilities for handling and applying entity/vehicle damage
    - Includes damage types, multipliers, and collision/fire configs
    - Functions:
        * HasDamageType(dmgType, mask) → Checks if damage type matches mask
        * HasAnyType(dmgType, ...) → Checks if damage type matches any mask
        * FixDamageForce(dmginfo, attacker, victim) → Ensures valid damage force
        * IsMeleeDamageType(dmgType) → Detects melee damage
        * IsSmallDamageType(dmgType) → Detects small-arms damage
        * IsBulletDamageType(dmgType) → Detects bullets and shells, explosions are not bullets
        * IsCollisionDamageType(dmgType) → Detects collision damage
        * IsFireDamageType(veh, dmgType) → Detects fire-related damage, for a burning vehicle it is any damage
        * IsCrewFireDamageType(veh, dmgType) → Fire that hurts the whole crew, without bullets and explosions
        * ApplyDamageToEnt(ent, damage, attacker, inflictor, custom, pos, force) → Applies direct damage
        * ApplyPlayerDamage(ply, ...) → Applies damage to a single player
        * ApplyPlayersDamage(veh, dmginfo) → Applies damage to all players in a vehicle
        * DamageParts(veh, damage) → Reduces HP of vehicle parts
        * HandleCollisionDamage(veh, dmginfo) → Handles collision fire/explosion chance
        * HandleRayDamage(veh, dmginfo) → Applies traced damage with falloff
        * IgniteLimited(ent, size, repeatCount) → Temporary ignition with limited repeats
        * StopLimitedFire(ent) → Stops limited ignition loop
    - Hooks:
        * EntityTakeDamage → Routes damage into Reforger system
]]

Reforger = Reforger or {}

local Damage = {}

local VehBase = Reforger.VehicleBases
local VehType = Reforger.VehicleTypes

-- vFire (Dynamic Fire) compatibility. This was previously referenced as an
-- undefined global (vFireInstalled), so the branch never activated. Checked
-- lazily so it stays correct regardless of addon load order.
local function IsVFireInstalled() return istable(vFire) end

Damage.Type = {
    DIRECT = 0,
    TRACED = 1,
}

-- Live convar tables, see core/server/reforger_config.lua
local CFG = Reforger.Config.Damage
local FIRE = Reforger.Config.Fire

Damage.Multipliers = CFG
Damage.CollisionConfig = Reforger.Config.Collision

local hrun = hook.Run

function Damage.HasDamageType(dmgType, mask)
    assert(isnumber(dmgType), "IS NOT NUMBER TO CHECK DAMAGE TYPE: " .. tostring(dmgType))

    return bit.band(dmgType, mask) ~= 0
end

local hasdmgtype = Damage.HasDamageType

function Damage.HasAnyType(dmgType, ...)
    for i = 1, select("#", ...) do
        if hasdmgtype(dmgType, (select(i, ...))) then return true end
    end
    return false
end

local dmganytype = Damage.HasAnyType

function Damage.FixDamageForce(dmginfo, attacker, victim)
    assert(dmginfo and isfunction(dmginfo.GetDamage), "CTakeDamageInfo is not valid!")
    assert(IsValid(victim), "Entity Victim is not valid")

    local attk = Reforger.SafeEntity(attacker)
    local damageForce = dmginfo:GetDamageForce()

    if damageForce:IsZero() then
        local delta = (victim:GetPos() - attk:GetPos())
        local dir = delta:IsZero() and VectorRand() or delta:GetNormalized()

        local pushStrength = CFG.PushForce
        dmginfo:SetDamageForce(dir * pushStrength)
    end
end

-- Precomputed combined masks: avoid building a vararg list on every hit.
local MASK_MELEE     = bit.bor(DMG_CLUB, DMG_SLASH)
local MASK_SMALL     = bit.bor(DMG_BULLET, DMG_BUCKSHOT, DMG_SLASH, DMG_CLUB)
local MASK_BULLET    = bit.bor(DMG_BULLET, DMG_BUCKSHOT, DMG_AIRBOAT, DMG_SNIPER)
local MASK_COLLISION = bit.bor(DMG_VEHICLE, DMG_CRUSH)

function Damage.IsMeleeDamageType(dmgType) return bit.band(dmgType, MASK_MELEE) ~= 0 end
function Damage.IsSmallDamageType(dmgType) return bit.band(dmgType, MASK_SMALL) ~= 0 end
function Damage.IsBulletDamageType(dmgType) return bit.band(dmgType, MASK_BULLET) ~= 0 and bit.band(dmgType, DMG_BLAST) == 0 end
function Damage.IsCollisionDamageType(dmgType) return bit.band(dmgType, MASK_COLLISION) ~= 0 end

function Damage.IsFireDamageType(veh, dmgType)
    if not dmgType then return false end

    local vehValid = isentity(veh) and IsValid(veh)

    if vehValid and veh.reforgerBase == VehBase.Glide then
        return hasdmgtype(dmgType, DMG_DIRECT) or (hasdmgtype(dmgType, DMG_CRUSH) and veh:IsOnFire())
    end

    if vehValid and veh:IsOnFire() then return true end

    if IsVFireInstalled() then
        return dmganytype(dmgType, DMG_BURN, DMG_SLOWBURN, DMG_NEVERGIB, DMG_NERVEGAS)
    end

    return dmganytype(dmgType, DMG_BURN, DMG_SLOWBURN)
end

-- IsFireDamageType counts everything as fire when the vehicle burns, but bullets and explosions still hit only who they hit.
function Damage.IsCrewFireDamageType(veh, dmgType)
    if not dmgType or hasdmgtype(dmgType, DMG_BLAST) or Damage.IsBulletDamageType(dmgType) then return false end

    return Damage.IsFireDamageType(veh, dmgType)
end

function Damage.ApplyDamageToEnt(ent, damage, attacker, inflictor, custom, pos, force)
    if not IsValid(ent) then return false end
    if not isnumber(damage) or damage <= 0 then return false end

    local pre = hrun("Reforger.PreEntityDamage", ent, damage, attacker, inflictor, custom, pos)
    if pre == false then return false end

    attacker = IsValid(attacker) and attacker or game.GetWorld()
    inflictor = IsValid(inflictor) and inflictor or game.GetWorld()

    local dmg = DamageInfo()
    dmg:SetDamage(damage)
    dmg:SetAttacker(attacker)
    dmg:SetInflictor(inflictor)
    dmg:SetDamageType(DMG_DIRECT)
    dmg:SetDamagePosition(pos or ent:GetPos())
    if isvector(force) then dmg:SetDamageForce(force) end -- reforger_pod takes the bullet direction from it

    if isnumber(custom) and custom > 0 and custom < 4096 then
        dmg:SetDamageBonus(custom) -- Upd: changed SetDamageCustom -> SetDamageBonus because it's not work
    end

    ent:TakeDamageInfo(dmg)

    hrun("Reforger.PostEntityDamage", ent, damage, attacker, inflictor, custom, pos)
    return true
end

function Damage.ApplyPlayerDamage(ply, damage, attacker, inflictor, custom)
    if not IsValid(ply) or not ply:IsPlayer() or ply:HasGodMode() then return false end
    return Damage.ApplyDamageToEnt(ply, damage, attacker, inflictor, custom)
end

function Damage.ApplyPlayersDamage(veh, dmginfo)
    if not IsValid(veh) or not IsValid(dmginfo) then return end
    for _, ply in ipairs(Reforger.Scanners.GetEveryone(veh)) do
        if not IsValid(ply) or not ply:InVehicle() then continue end -- Fix: Damage applies to player that not in vehicle lol.
        if ply:HasGodMode() then continue end

        Damage.ApplyPlayerDamage(
            ply,
            dmginfo:GetDamage(),
            dmginfo:GetAttacker(),
            dmginfo:GetInflictor(),
            Damage.Type.DIRECT
        )
    end
end

function Damage.DamageParts(veh, damage)
    if not IsValid(veh) then return end

    if isnumber(damage) and damage <= 0 then return end

    local newDamage = isnumber(damage) and damage or CFG.PartsDefault

    if istable(veh._dmgParts) and #veh._dmgParts > 0 then
        for _, part in ipairs(veh._dmgParts) do
            if not IsValid(part) or not part.GetHP or not part.GetMaxHP then continue end

            local curHP = part:GetHP()
            local maxHP = part:GetMaxHP()
            local newHP = math.Clamp(curHP - newDamage, -maxHP, maxHP)

            if part.SetHP then
                part:SetHP(newHP) end
        end
    end
end

function Damage.HandleCollisionDamage(veh, dmginfo)
    if not IsValid(veh) then return end

    local isCollisionDamage = Damage.IsCollisionDamageType(dmginfo:GetDamageType())

    if not isCollisionDamage then return end

    local vtype = veh.reforgerType or "undefined"
    local cfg = Damage.CollisionConfig[vtype] or Damage.CollisionConfig["undefined"]

    local velocity = veh:GetVelocity():Length()
    if velocity < cfg.minVelocity then return end

    local canExplode = math.random() < cfg.explodeChance
    local canIgnite = math.random() < cfg.fireChance

    if canIgnite then
        if veh.reforgerBase == VehBase.Glide then
            veh:SetIsEngineOnFire(true)
        end
        
        if veh.reforgerBase == VehBase.Simfphys then
            veh:SetOnFire( true )
			veh:SetOnSmoke( false )
        end

        if canExplode then
            Damage.IgniteLimited(veh, veh:BoundingRadius(), CFG.CollisionRepeats)
        else
            timer.Simple(math.Rand(CFG.CollisionFireMin, CFG.CollisionFireMax), function()
                if not IsValid(veh) then return end

                Damage.IgniteLimited(veh, veh:BoundingRadius(), CFG.CollisionRepeats)
            end)
        end
    end

    if canExplode then
        local delay = 0

        if canIgnite then
            delay = math.Rand(cfg.minDelay, cfg.maxDelay)
        end

        timer.Simple(delay, function()
            if not IsValid(veh) then return end
            if veh.Destroy then veh:Destroy() end
            if veh.Explode then veh:Explode() end
            if veh.ExplodeVehicle then veh:ExplodeVehicle() end

            Reforger.Log(string.format("[%s] Explosion by collision | V=%.0f | Delay=%.2fs", vtype, velocity, delay))
        end)
    end
end

function Damage.HandleRayDamage(veh, dmginfo)
    if not IsValid(veh) or not IsValid(dmginfo) then return end
    local Len = veh:BoundingRadius()
	local dmgPos = dmginfo:GetDamagePosition()
	local force = dmginfo:GetDamageForce()
    local dmgDir = force:IsZero() and Vector(0, 0, -1) or force:GetNormalized()

	local start = dmgPos - dmgDir * (Len * CFG.RayBack)
	local finish = start + dmgDir * Len * CFG.RayLength

    local tr = util.TraceLine({
        start = start,
        endpos = finish,
        filter = function(ent)
            return ent ~= veh and ent.IsReforgerEntity and not ent:IsPlayer() and not ent:IsVehicle()
        end
    })

    Reforger.DoInDev(function()
        debugoverlay.Sphere(start, 2, 0.8, Color(255, 0, 200), true)

        debugoverlay.Line(start, finish, 0.8, Color(255, 0, 0))

        if tr.HitPos then
            debugoverlay.Sphere(tr.HitPos, 2, 0.8, Color(9, 255, 0), true)
        end
    end)

    local hitEnt = tr.Entity
    if not IsValid(hitEnt) or not hitEnt.ReforgerDamageable then return end

    local hitEntParent = hitEnt:GetParent()
    if not IsValid(hitEntParent) and hitEnt == veh then return end

    -- Damage reducing: Warthunder Technology 🤣
    local travelDist = dmgPos:Distance(tr.HitPos)
    local maxDist = Len * CFG.RayLength
    local damageFalloff = 1 - (travelDist / maxDist)
    damageFalloff = math.Clamp(damageFalloff, CFG.RayFalloffMin, 1)

    Reforger.DevLog("Damage Fallof: ", damageFalloff)
    
    local dmgType = dmginfo:GetDamageType()
    local notvaliddmg = Damage.IsCollisionDamageType(dmgType) or Damage.IsCrewFireDamageType(veh, dmgType)

    if notvaliddmg then return end

    local originalDmg = dmginfo:GetDamage()
    local finalDmg = originalDmg * damageFalloff

    local isSmall = Damage.IsSmallDamageType(dmgType)

    if isSmall and veh.reforgerType == VehType.ARMORED then
        finalDmg = finalDmg * CFG.SmallToArmored
    end

    Damage.ApplyDamageToEnt(hitEnt, finalDmg, dmginfo:GetAttacker(), dmginfo:GetInflictor(), Damage.Type.TRACED, tr.HitPos, force)
end

function Damage.IgniteLimited(ent, size, repeatCount)
    if not IsValid(ent) then return end
    if ent._ignitingForever then return end

    if not isfunction(ent.Ignite) or not isfunction(ent.Extinguish) then return end

    local id = ent:EntIndex()
    if id <= 0 then return end

    local radius = size or ent:BoundingRadius()
    local maxRepeats = repeatCount or FIRE.Repeats
    local repeats = 0
    local timerID = "reforger_limited_fire_" .. id

    ent._ignitingForever = true
    ent:Ignite(FIRE.Duration, radius)

    timer.Create(timerID, FIRE.Interval, 0, function()
        if not IsValid(ent) then
            timer.Remove(timerID)
            return
        end

        repeats = repeats + 1

        if repeats >= maxRepeats then
            ent._ignitingForever = nil
            timer.Remove(timerID)
            return
        end

        ent:Extinguish()
        ent:Ignite(FIRE.Duration, radius)
    end)
end

function Damage.StopLimitedFire(ent)
    if not IsValid(ent) then return end
    if ent:EntIndex() <= 0 then return end

    ent:Extinguish() -- Now in base.

    timer.Remove("reforger_limited_fire_" .. ent:EntIndex())
    ent._ignitingForever = nil
end

local function HandleReforgerDamage(target, dmginfo)
    if Reforger.Disabled then return end

    if Reforger.IsValidReforger(target) then
        if target.CallDamageHook == false then return end

        local attacker = dmginfo:GetAttacker()
        local victim = target

        Damage.FixDamageForce(dmginfo, attacker, victim)
        hrun("Reforger.ReforgerTookDamage", dmginfo, attacker, victim)
    end
end
hook.Add("EntityTakeDamage", "Reforger.DamageHook", HandleReforgerDamage)

Reforger.Damage = Damage