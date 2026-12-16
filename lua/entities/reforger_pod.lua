--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Fake Player Collision Entity
    - Purpose: Creates a proxy collision hitbox for players 
               seated inside Reforger vehicles, enabling 
               accurate bullet/trace damage handling 
               (including headshots).

    Properties:
    * IsReforgerEntity     → Marks as Reforger entity
    * ReforgerDamageable   → Damage can be redirected to player
    * PhysgunDisabled      → Cannot be physgunned
    * DoNotDuplicate       → Cannot be duplicated
    * DisableDuplicator    → Blocks duplicator
    * CallDamageHook       → Damage processed locally, not hook

    Constants:
    * Convars reforger.pod.*, see reforger_config.lua

    Lifecycle:
    * InitReforgerEntity()
        - Sets trigger, collision, bounding box defaults
    * SetPlayer(ply)
        - Assigns target player for damage redirection
    * SetVehicle(veh)
        - Parents entity to given vehicle
    * Think()
        - Updates collision bounds, the entity moves with the seat by itself between updates
    * UpdateSeat()
        - Updates pseudo collision bounds based on player animation
        - Adjusts head hitbox using bone positions
        - Runs in Think and before every hit, so a fast vehicle does not leave its hitbox behind
        - Debug overlays for developer mode
    * OnTakeDamage(dmginfo)
        - Filters invalid/ignored damage types
        - Performs OBB intersection test for bullet direction
        - Applies damage scaling for armored vehicles
        - Detects headshots and applies bonus damage
        - Calls `Reforger.Damage.ApplyPlayerDamage`
        - Spawns blood effects unless suppressed

    Special Features:
    * Dynamic collision bounds adapt to player pose/animation
    * Bone-based head adjustment ensures accurate headshot detection
    * Trace check prevents "shooting through armor" unless valid
    * Integrates with developer debugging via `Reforger.DevLog` and `debugoverlay`
]]

AddCSLuaFile()

DEFINE_BASECLASS("reforger_base_entity")

ENT.Type = "anim"
ENT.Base = "reforger_base_entity"
ENT.PrintName = "Reforger Fake Player Collision"
ENT.Spawnable = false

ENT.IsReforgerEntity = true
ENT.ReforgerDamageable = true
ENT.PhysgunDisabled = true
ENT.DoNotDuplicate = true
ENT.DisableDuplicator = true
ENT.CallDamageHook = false

if CLIENT then return end

local IsIgnoredDamageType = { -- reforger_pod uses this
    [DMG_GENERIC] = true,
    [DMG_BLAST] = true,
    [DMG_BLAST_SURFACE] = true,
    [DMG_CLUB] = true,
    [DMG_SONIC] = true,
    [DMG_ACID] = true,
    [DMG_BURN] = true,
    [DMG_SLOWBURN] = true,
    [DMG_DROWN] = true,
    [DMG_PARALYZE] = true
}

-- These do not fly like bullets, but armor and the hull stop them too.
local IsCoverDamageType = {
    [DMG_BLAST] = true,
    [DMG_BLAST_SURFACE] = true,
    [DMG_CLUB] = true
}

local seqAdjustments = {
    sit_rollercoaster = { maxZ = 1.9, minZ = 0.1, offset = -2 },
    sit               = { maxZ = 1.9, minZ = 0.1, offset = -5 },
    sit_zen           = { maxZ = 1.9, minZ = 0.1, offset = -5 },
    drive_pd          = { maxZ = 1.9, minZ = 0.1 },
    drive_airboat     = { maxZ = 1.9, minZ = 0.1, offset = 7 },
    drive_jeep        = { maxZ = 2.2, minZ = 0.1, offset = 7 },
    cwalk_revolver    = { maxZ = 2.75, minZ = 0.23 },
}

local EXTENT_TOLERANCE = 0.25 -- squared units, smaller changes of the box are not worth an update

local CFG = Reforger.Config.Pod -- live convars, see reforger_config.lua

function ENT:InitReforgerEntity()
    if CLIENT then return end
    
    self:SetNoDraw(true)
    self:SetTrigger(true)
    
    self:SetNotSolid(false)
    
    self:SetCollisionGroup(COLLISION_GROUP_WEAPON) -- solid to bullets
    self:SetCollisionBounds(Vector(-32, -32, 0), Vector(32, 32, 72))
    self:SetMoveType(MOVETYPE_NONE)
    
    self:SetPos(self:GetPos())

    self.seqAdjustments = seqAdjustments
    self.pseudoMin, self.pseudoMax = Vector(), Vector()
    self.pseudoAng = Angle()
end

function ENT:SetPlayer(ply)
    self.Player = ply
end

function ENT:SetVehicle(veh)
    if not IsValid(veh) then return end
    self.Vehicle = veh
    self:SetMoveParent(veh)
end

function ENT:UpdateSeat()
    local seqID = self.Player:GetSequence()
    local isNewSeq = self.lastSeqID ~= seqID

    if isNewSeq then
        self.lastSeqID = seqID
        self.seqName = self.Player:GetSequenceName(seqID)
    end

    local adjust = self.seqAdjustments[self.seqName]
    local vehPos, vehAng = self.Vehicle:GetPos(), self.Vehicle:GetAngles()
    local offset = self.Vehicle:GetForward() * (adjust and adjust.offset or 0)

    self.pseudoPos, self.pseudoAng = vehPos + offset, vehAng
    self.headZone = self.pseudoMax.z * CFG.HeadZone

    self.extraZ = 0

    if not self.headBoneID then
        local bone = self.Player:LookupBone("ValveBiped.Bip01_Head1")
        if bone then
            self.headBoneID = bone
            Reforger.DevLog(("[FakeCollision] Found head bone ID: %d for %s"):format(bone, self.Player:Nick()))
        end
    end

    if self.headBoneID then
        local headPos = self.Player:GetBonePosition(self.headBoneID)
        local relativeHeadZ = headPos and self:GetSeatHeight(headPos)
        if relativeHeadZ and relativeHeadZ > self.pseudoMax.z then
            self.pseudoMax.z = relativeHeadZ * CFG.HeadBoneScale
            self.headZone = self.pseudoMax.z * CFG.HeadZone
            self.extraZ = (self.pseudoMax.z - self.pseudoMin.z) * CFG.HeadMargin --margin for extent
            Reforger.DevLog(("[FakeCollision] Adjusted pseudoMax.z to head bone height: %.2f"):format(self.pseudoMax.z))
        end
    end

    if isNewSeq then
        local vmins, vmaxs = self.Vehicle:OBBMins(), self.Vehicle:OBBMaxs()
        local newMin = Vector(vmins.x * 0.5, vmins.y * 0.5, vmins.z)
        local newMax = Vector(vmaxs.x * 0.5, vmaxs.y * 0.5, vmaxs.z)

        if adjust then
            newMax.z = newMax.z * adjust.maxZ
            newMin.z = newMax.z * adjust.minZ
        else
            newMax.z, newMin.z = newMax.z * CFG.MaxZ, newMax.z * CFG.MinZ
        end

        self.pseudoMin, self.pseudoMax = newMin * CFG.BoundsScale, newMax * CFG.BoundsScale
        self.headZone = self.pseudoMax.z * CFG.HeadZone
        Reforger.DevLog(('[FakeCollision] Updated pseudo-bounds for %s (%d)'):format(self.seqName, seqID))
    end
end

function ENT:Think()
    if CLIENT or not IsValid(self.Vehicle) or not IsValid(self.Player) or not self.Player:InVehicle() then
        self:Remove()
        return
    end

    self:UpdateSeat()

    local eyeDir = (self.Player:EyePos() - self.pseudoPos):GetNormalized()
    local eyePos = self.pseudoPos + eyeDir * CFG.EyeOffset
    local center = (eyePos + self.pseudoPos) * 0.5
    local extent = Vector(
        math.abs(eyePos.x - self.pseudoPos.x),
        math.abs(eyePos.y - self.pseudoPos.y),
        math.abs(eyePos.z - self.pseudoPos.z)
    ) * 0.5

    local podPos = self:GetPos()
    
    if podPos:DistToSqr(center) > 1 then self:SetPos(center) end
    
    extent:Add(Vector(CFG.ExtentXY, CFG.ExtentXY, CFG.ExtentZ + self.extraZ))

    if not self.lastExtent or self.lastExtent:DistToSqr(extent) > EXTENT_TOLERANCE then
        self.lastExtent = extent
        self:SetCollisionBounds(-extent, extent)
    end

    if Reforger.IsDeveloper() then
        local duration = CFG.UpdateInterval + 0.05
        debugoverlay.BoxAngles(self.pseudoPos, self.pseudoMin, self.pseudoMax, self.pseudoAng, duration, Color(255, 255, 255, 10))
        debugoverlay.Text(self.pseudoPos, "Seq ID: "..tostring(self.lastSeqID).." Seq Name: "..self.seqName, duration)
        debugoverlay.BoxAngles(self:GetPos(), -extent, extent, self:GetAngles(), duration, Color(255, 255, 255, 10))
    end

    self:NextThink(CurTime() + CFG.UpdateInterval)
    return true
end

function ENT:DoImpactEffect(tr, dmgType)
    return true
end

-- Height over the seat along its own up axis, so a tilted vehicle changes nothing.
function ENT:GetSeatHeight(pos)
    return (pos - self.pseudoPos):Dot(self.pseudoAng:Up())
end

-- Is there a part of the vehicle between the player and this point.
function ENT:IsCovered(pos)
    local eyeDir = (self.Player:EyePos() - self.pseudoPos):GetNormalized()
    local eyePos = self.pseudoPos + eyeDir * CFG.EyeOffset
    local center = (eyePos + self.pseudoPos) * 0.5
    local trace = util.TraceLine({ start = center, endpos = pos, filter = self:GetTraceFilter() })

    return trace.Hit and trace.Entity ~= self.Vehicle, trace
end

-- Where an explosion or a melee hit came from.
local function GetDamageSource(dmginfo, attacker)
    local reported = dmginfo:GetReportedPosition()
    if not reported:IsZero() then return reported end

    local pos = dmginfo:GetDamagePosition()
    return pos:IsZero() and attacker:GetPos() or pos
end

function ENT:GetTraceFilter()
    return function(ent)
        return not (ent == self or ent == self.Player or ent.ReforgerDamageable)
    end
end

-- Direction of the bullet. The view of the attacker is wrong for turrets and ricochets, so it is only a fallback.
local function GetHitDirection(dmginfo, attacker)
    local force = dmginfo:GetDamageForce()
    if not force:IsZero() then return force:GetNormalized() end

    local aim = attacker.GetAimVector and attacker:GetAimVector()
    if isvector(aim) and not aim:IsZero() then return aim end
end

function ENT:OnTakeDamage(dmginfo)
    if not isvector(self.pseudoPos) or not isangle(self.pseudoAng) then return end

    local attacker = dmginfo:GetAttacker()
    local attackerPod = attacker.reforgerPod
    if IsValid(attackerPod) and attackerPod.VehicleBase == self.VehicleBase then
        return
    end
    
    if not IsValid(self.Player) or not IsValid(self.VehicleBase) or not IsValid(attacker) or attacker == self.Player then return end

    local RDamage = Reforger.Damage
    local damage = dmginfo:GetDamage()

    if damage < 1 then return end

    if IsValid(self.Vehicle) then self:UpdateSeat() end

    local inflictor = dmginfo:GetInflictor()
    local damagePos = dmginfo:GetDamagePosition()
    local dmgType = dmginfo:GetDamageType()
    local isTraced = dmginfo:GetDamageBonus() == RDamage.Type.TRACED -- Upd: New Reforger Damage Type sending format
    local vehBase = self.VehicleBase.reforgerBase

    local isReforgerType = Reforger.IsValidReforger(inflictor)
    local isFire = not isTraced and RDamage.IsCrewFireDamageType(self.VehicleBase, dmgType) -- traced hits are DMG_DIRECT, for Glide it is fire
    if not isReforgerType and IsIgnoredDamageType[dmgType] or isFire then
        if not isFire and IsCoverDamageType[dmgType] and self.VehicleBase.reforgerType == "armored" then
            local isCovered, trace = self:IsCovered(GetDamageSource(dmginfo, attacker))
            if isCovered and not trace.HitWorld then return end -- the engine has checked the world, the source may lie on it
        end

        RDamage.ApplyPlayerDamage(self.Player, damage, attacker, inflictor, nil)
        return
    end

    if vehBase == Reforger.VehicleBases.Simfphys and GetConVar("sv_simfphys_playerdamage"):GetInt() <= 0 then return end

    local margin = CFG.HitMargin

    local expandedMin = self.pseudoMin - Vector(margin, margin, margin)
    local expandedMax = self.pseudoMax + Vector(margin, margin, margin)

    local direction = GetHitDirection(dmginfo, attacker)
    if not direction then return end

    local start = damagePos - (direction * CFG.TraceBack)
    local hitPos, _, hit = util.IntersectRayWithOBB(
        start,
        direction * CFG.TraceLength,
        self.pseudoPos,
        self.pseudoAng,
        expandedMin,
        expandedMax
    )

    if not hit then
        return
    end

    if not isTraced and self.VehicleBase.reforgerType == "armored" then
        Reforger.DevLog("Damage is trace? ", isTraced, " Damage type: ", dmginfo:GetDamageBonus())
        
        if self:IsCovered(hitPos) then return end
    end

    if isTraced and self.VehicleBase.reforgerType == "armored" then
        damage = CFG.DamageArmored * damage
    end

    if damage <= 0 then return end
    if inflictor == NULL then inflictor = game.GetWorld() end

    local hitHeight = self:GetSeatHeight(hitPos)
    if hitHeight < self:GetSeatHeight(self.Player:GetPos()) + self.Player:OBBMins().z then return end

    local headBottom = self.headZone + CFG.HeadBottom
    local headTop = self.headZone + CFG.HeadTop

    local isHeadshot = hitHeight >= headBottom and hitHeight <= headTop
    local finalDamage = isHeadshot and damage or isTraced and damage * CFG.DamageTraced or damage * CFG.DamageDirect

    if isHeadshot then
        Reforger.DoInDev(function()
            local up = self.pseudoAng:Up()
            local bottom, top = hitPos + up * (headBottom - hitHeight), hitPos + up * (headTop - hitHeight)
            debugoverlay.Sphere(bottom, 1, 1, Color(0, 255, 0), true)
            debugoverlay.Sphere(top, 1, 1, Color(255, 0, 0), true)
            debugoverlay.Line(bottom, top, 1, Color(0, 255, 255), true)
        end)
    end

    self.Player:SetLastHitGroup(isHeadshot and HITGROUP_HEAD or HITGROUP_CHEST)

    RDamage.ApplyPlayerDamage(self.Player, finalDamage, attacker, inflictor, nil)

    local effectName, shouldEffect = hook.Run("Reforger.PodBloodEffect", attacker, hitPos, damage)

    if shouldEffect ~= false then 
        local ed = EffectData()
        ed:SetOrigin(hitPos)
        ed:SetNormal(IsValid(attacker) and (attacker:GetPos() - hitPos):GetNormalized() or Vector(0, 0, -1))
        ed:SetScale(damage * 0.05)
        util.Effect(type(effectName) == "string" and effectName or "BloodImpact", ed, true, true)
    end
end