--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

-- Glide for Reforger.Vehicle, what every function means is written in sv_reforger_vehicles.lua

local GlideVehicle = {}

local TYPES = { -- same numbers as Glide.VEHICLE_TYPE
    [1] = { kind = "car", movement = "ground" },
    [2] = { kind = "bike", movement = "ground" },
    [3] = { kind = "helicopter", movement = "air" },
    [4] = { kind = "plane", movement = "air" },
    [5] = { kind = "tank", movement = "ground" },
    [6] = { kind = "boat", movement = "water" }
}

local DRIVER = 1 -- index of his seat
local USUAL_THROTTLE = 0.7 -- the throttle of Glide without its modifier key
local REVERSE_SPEED = 100 -- units/s, the brake of slower vehicles drives them backwards
local ENGINE_INTERVAL = 1 -- seconds between attempts to start the engine
local HELI_TILT = 25 -- degrees, the most a helicopter leans to speed up or to brake
local HELI_SOFTNESS = 20 -- degrees of error for the full input
local PLANE_BANK, PLANE_BANK_RATE = 65, 2.5 -- degrees, the most a plane leans in a turn and how much for every degree of turn
local PLANE_TURN = 45 -- degrees, a plane turns to a place behind it in parts
local PLANE_DROP, PLANE_DROP_RANGE, PLANE_LEVEL = 6, 20, 0.15 -- degrees the nose may be under the wanted pitch, then it leans less, down to this part
local PLANE_ROLL_SOFTNESS, PLANE_PITCH_SOFTNESS, PLANE_YAW_SOFTNESS = 30, 12, 15 -- degrees of error for the full input
local SHELL_SPEED, SHELL_GRAVITY = 10000, 700 -- same as in glide_projectile
local MISSILE_SPEED = 3000 -- units/s, they start slow and reach 4000
local MISSILES = { missile_launcher = true, homing_launcher = true, barrage_missiles = true } -- classes of weapons
local CANNON_DELAY = 0.5 -- seconds between shots, slower guns are cannons
local TURRET_ID = "turret" -- weapons of the driver have numbers
local SCAN_INTERVAL = 2 -- seconds
local FAR = 10000 -- units, the farthest aim point Glide sends

local inputs = setmetatable({}, { __mode = "k" }) -- [player] = { seat, vehicle, view, distance, isFiring }
local vehicles = setmetatable({}, { __mode = "k" }) -- [vehicle] = true, Glide has no list of them
local turretSeats = {} -- [class of the vehicle] = { [number of the turret] = seat index }, learned from players who use them

local function AddVehicle(ent)
    if IsValid(ent) and ent.IsGlideVehicle then vehicles[ent] = true end
end

hook.Add("Reforger.EntityInitialized", "Reforger.Glide.AddVehicle", AddVehicle)
for _, ent in ipairs(ents.GetAll()) do AddVehicle(ent) end -- after a reload of this file

local function GetType(vehicle)
    return TYPES[vehicle.VehicleType] or {}
end

local function GetInput(vehicle, ply)
    local seat = ply:GetVehicle()
    if not inputs[ply] or inputs[ply].seat ~= seat then inputs[ply] = { seat = seat, vehicle = vehicle } end

    return inputs[ply]
end

-- Seats

local nextScan = 0

function GlideVehicle.GetVehicles()
    local list = {}

    -- The hook misses vehicles when the entity had no fields yet.
    if CurTime() >= nextScan then
        nextScan = CurTime() + SCAN_INTERVAL
        for _, ent in ipairs(ents.GetAll()) do AddVehicle(ent) end
    end

    for vehicle in pairs(vehicles) do
        if IsValid(vehicle) then table.insert(list, vehicle) end
    end

    return list
end

function GlideVehicle.GetDriverSeat(vehicle)
    return vehicle.seats and vehicle.seats[DRIVER] or NULL
end

function GlideVehicle.GetPassengerSeats(vehicle)
    local seats = {}

    for index, seat in ipairs(vehicle.seats or {}) do
        if index ~= DRIVER and IsValid(seat) then table.insert(seats, seat) end
    end

    return seats
end

function GlideVehicle.CanEnter(vehicle, ply)
    return not vehicle:GetIsLocked()
end

-- State

function GlideVehicle.IsReady(vehicle)
    return IsValid(GlideVehicle.GetDriverSeat(vehicle))
end

function GlideVehicle.GetKind(vehicle)
    return GetType(vehicle).kind or "undefined"
end

function GlideVehicle.GetArmor(vehicle)
    if GetType(vehicle).kind == "tank" then return 2 end
    return vehicle.reforgerType == "armored" and 1 or 0
end

function GlideVehicle.IsDestroyed(vehicle)
    return vehicle.hasExploded == true
end

function GlideVehicle.IsExploded(vehicle)
    return vehicle.hasExploded == true
end

function GlideVehicle.IsLocked(vehicle)
    return vehicle:GetIsLocked()
end

-- Turrets, they are entities on the vehicle and shoot where their user looks

local function GetTurrets(vehicle)
    local turrets = {}
    if (vehicle.turretCount or 0) == 0 then return turrets end

    for _, child in ipairs(vehicle:GetChildren()) do
        if child:GetClass() == "glide_vehicle_turret" then table.insert(turrets, child) end
    end

    table.sort(turrets, function(first, second) return first:EntIndex() < second:EntIndex() end)

    return turrets
end

local function GetNearestSeat(vehicle, pos)
    local nearest, nearestDistance

    for _, seat in ipairs(GlideVehicle.GetPassengerSeats(vehicle)) do
        local distance = seat:GetPos():DistToSqr(pos)
        if not nearest or distance < nearestDistance then nearest, nearestDistance = seat, distance end
    end

    return nearest
end

-- Every vehicle gives its turret to a seat in its own code, so the seat is known only when somebody uses it.
local function GetTurretSeat(vehicle, turret, number)
    local class = vehicle:GetClass()
    local user = turret:GetGunUser()

    if IsValid(user) and user:IsPlayer() and user:GlideGetVehicle() == vehicle then
        turretSeats[class] = turretSeats[class] or {}
        turretSeats[class][number] = user:GlideGetSeatIndex()
    end

    local known = turretSeats[class] and turretSeats[class][number]
    if known then return vehicle.seats[known] end

    local seat = vehicle.GetTurretSeat and vehicle:GetTurretSeat()
    if IsValid(seat) then return seat end

    return GetNearestSeat(vehicle, turret:GetPos())
end

local function GetTurret(vehicle, seat)
    for number, turret in ipairs(GetTurrets(vehicle)) do
        if GetTurretSeat(vehicle, turret, number) == seat then return turret end
    end
end

-- Things that weapons and crosshair of the vehicle go through

function GlideVehicle.GetIgnored(vehicle)
    local ignored = table.Copy(vehicle.selfTraceFilter or {})

    for _, wheel in pairs(vehicle.wheels or {}) do
        if IsValid(wheel) then table.insert(ignored, wheel) end
    end

    for _, turret in ipairs(GetTurrets(vehicle)) do
        table.insert(ignored, turret)
        if IsValid(turret:GetGunBody()) then table.insert(ignored, turret:GetGunBody()) end
    end

    return ignored
end

function GlideVehicle.AddIgnored(vehicle, ent)
    if vehicle.selfTraceFilter then table.insert(vehicle.selfTraceFilter, ent) end
end

function GlideVehicle.RemoveIgnored(vehicle, ent)
    if vehicle.selfTraceFilter then table.RemoveByValue(vehicle.selfTraceFilter, ent) end
end

-- Driving

function GlideVehicle.GetMovement(vehicle)
    return GetType(vehicle).movement
end

function GlideVehicle.CanDrive(vehicle, ply)
    if GlideVehicle.IsDestroyed(vehicle) or vehicle.isEngineEnabled == false or vehicle:GetEngineHealth() <= 0 then return false end

    local movement = GetType(vehicle).movement
    if movement == "water" then return vehicle:GetWaterState() > 0 end
    if vehicle.GetOutOfControl and vehicle:GetOutOfControl() then return false end -- only helicopters have it

    return vehicle.IsAmphibious == true or vehicle:WaterLevel() < 3
end

function GlideVehicle.IsEngineOn(vehicle)
    return vehicle:IsEngineOn()
end

function GlideVehicle.CanTurnInPlace(vehicle)
    return vehicle.CanTurnInPlace == true
end

function GlideVehicle.UseAutomaticGear(vehicle)
    vehicle.inputManualShift = false
end

-- The engine starts by itself when the driver sits down, this is for the one that has stopped.
local function StartEngine(vehicle, ply)
    local input = GetInput(vehicle, ply)
    if vehicle:GetEngineState() ~= 0 or CurTime() < (input.nextStart or 0) then return end

    input.nextStart = CurTime() + ENGINE_INTERVAL
    if vehicle:GetEngineHealth() > 0 then vehicle:TurnOn() end
end

local function SetAction(vehicle, action, isPressed)
    isPressed = isPressed == true
    if (vehicle:GetInputBool(DRIVER, action) == true) ~= isPressed then vehicle:SetInputBool(DRIVER, action, isPressed) end
end

function GlideVehicle.PressKeys(vehicle, ply, controls)
    if GetType(vehicle).movement == "air" then return end

    StartEngine(vehicle, ply)

    local speed = vehicle:GetVelocity():Dot(vehicle:GetForward())
    local isStopping = controls.brake or controls.handbrake and GetType(vehicle).movement == "water"
    local isBraking = isStopping and speed > REVERSE_SPEED

    vehicle:SetInputFloat(DRIVER, "steer", controls.steer or 0)
    vehicle:SetInputFloat(DRIVER, "accelerate", controls.throttle and (controls.boost and 1 or USUAL_THROTTLE) or 0)
    vehicle:SetInputFloat(DRIVER, "brake", (controls.reverse or isBraking) and 1 or 0)
    SetAction(vehicle, "handbrake", controls.handbrake or isStopping and not isBraking and not controls.reverse)
    vehicle:AwakePhysics()
end

-- Input that holds an angle: Glide turns the helicopter back to level, so a part of the input is always needed.
local function GetTiltInput(params, force, wanted, current, turning)
    local holding = math.sin(math.rad(wanted)) * params.uprightForce / force
    return math.Clamp(holding * 0.6 + (math.AngleDifference(wanted, current) - turning * 0.5) / HELI_SOFTNESS, -1, 1)
end

function GlideVehicle.Fly(vehicle, ply, velocity, yaw, nosePitch)
    StartEngine(vehicle, ply)

    local body, params = vehicle:GetPhysicsObject(), vehicle.HelicopterParams
    if not IsValid(body) or not params then return end

    local angles = vehicle:GetAngles()
    local turning = body:GetAngleVelocity()
    local missing = velocity - vehicle:GetVelocity()
    local flat = Angle(0, angles.y, 0)

    local pitch = nosePitch or math.Clamp(missing:Dot(flat:Forward()) * 0.01, -1, 1) * HELI_TILT
    local roll = math.Clamp(missing:Dot(flat:Right()) * 0.01, -1, 1) * HELI_TILT
    local yawInput = (turning.z * 0.5 - math.AngleDifference(yaw, angles.y)) / HELI_SOFTNESS -- plus is right

    vehicle:SetInputFloat(DRIVER, "pitch", GetTiltInput(params, params.pitchForce, pitch, angles.p, turning.y))
    vehicle:SetInputFloat(DRIVER, "roll", GetTiltInput(params, params.rollForce, roll, angles.r, turning.x))
    vehicle:SetInputFloat(DRIVER, "yaw", math.Clamp(yawInput, -1, 1))
    vehicle:SetInputFloat(DRIVER, "throttle", math.Clamp(missing.z / 50, -1, 1))
    vehicle:AwakePhysics()
end

function GlideVehicle.GetLiftSpeed(vehicle)
    if GetType(vehicle).kind ~= "plane" or not vehicle.PlaneParams then return end

    return vehicle.PlaneParams.liftSpeed
end

-- In a steep bank the nose falls and the plane dives into the ground, so it levels the wings to bring it up.
local function GetBankPart(noseDrop)
    return math.Clamp(1 - (noseDrop - PLANE_DROP) / PLANE_DROP_RANGE, PLANE_LEVEL, 1)
end

function GlideVehicle.FlyPlane(vehicle, ply, yaw, pitch, isRolling)
    StartEngine(vehicle, ply)

    local body = vehicle:GetPhysicsObject()
    if not IsValid(body) then return end

    local angles = vehicle:GetAngles()
    local turning = body:GetAngleVelocity()
    yaw = angles.y + math.Clamp(math.AngleDifference(yaw, angles.y), -PLANE_TURN, PLANE_TURN)

    local wanted = vehicle:WorldToLocal(vehicle:GetPos() + Angle(pitch, yaw, 0):Forward() * 1000)
    local yawError = math.deg(math.atan2(-wanted.y, wanted.x)) -- plus is right
    local pitchError = math.deg(math.atan2(-wanted.z, math.max(wanted.x, 1))) -- plus is down

    local bank = math.Clamp(-math.AngleDifference(yaw, angles.y) * PLANE_BANK_RATE, -PLANE_BANK, PLANE_BANK)
    local roll = isRolling and 0 or bank * GetBankPart(math.AngleDifference(angles.p, pitch))
    local rollInput = math.Clamp((math.AngleDifference(roll, angles.r) - turning.x * 0.4) / PLANE_ROLL_SOFTNESS, -1, 1)
    local pitchInput = math.Clamp((pitchError - turning.y * 0.3) / PLANE_PITCH_SOFTNESS, -1, 1)
    local yawInput = math.Clamp((yawError + turning.z * 0.3) / PLANE_YAW_SOFTNESS, -1, 1)
    if isRolling and pitch == 0 then pitchInput = 0 end -- the nose stays down until there is speed

    vehicle:SetInputFloat(DRIVER, "pitch", pitchInput)
    vehicle:SetInputFloat(DRIVER, "roll", rollInput)
    vehicle:SetInputFloat(DRIVER, "yaw", yawInput)
    vehicle:SetInputFloat(DRIVER, "throttle", 1)
    vehicle:AwakePhysics()
end

-- Nobody resets the input of bots, the vehicle would drive away. Another player may already sit there.
function GlideVehicle.ReleaseKeys(ply)
    local input = inputs[ply]
    inputs[ply] = nil

    if not input or not IsValid(input.vehicle) or input.seat ~= GlideVehicle.GetDriverSeat(input.vehicle) then return end

    local driver = input.vehicle:GetSeatDriver(DRIVER)
    if not IsValid(driver) or driver == ply then input.vehicle:ResetInputs(DRIVER) end
end

-- Glide takes the view as world angles and the distance to the aim point from the up move.
hook.Add("StartCommand", "Reforger.Glide.Input", function(ply, cmd)
    local input = inputs[ply]
    if not input then return end

    if ply:GetVehicle() ~= input.seat or not IsValid(input.seat) then return GlideVehicle.ReleaseKeys(ply) end
    if not input.view then return end

    cmd:SetViewAngles(input.view)
    cmd:SetUpMove(input.distance or FAR)
    cmd:SetButtons(input.isFiring and IN_ATTACK or 0)
end)

-- Weapons

-- The lock takes the seats of vehicles from other bases, not their bodies.
local function GetLockedVehicle(target)
    local parent = target:IsVehicle() and target:GetParent()

    return IsValid(parent) and Reforger.Vehicle.GetAdapter(parent) and parent or target
end

local function GetDriverWeapons(vehicle)
    local guns = {}

    for id, weapon in ipairs(vehicle.weapons or {}) do
        local isMissile = MISSILES[weapon.ClassName] == true
        local isCannon = isMissile or weapon.FireDelay >= CANNON_DELAY

        local isHoming = weapon.EnableLockOn == true
        local isEmpty = weapon.isReloading == true or weapon.MaxAmmo > 0 and weapon.ammo <= 0
        local lockedOn

        -- Only the selected weapon locks, 2 is a hard lock.
        if isHoming and id == vehicle:GetWeaponIndex() and vehicle:GetLockOnState() == 2 then
            local target = vehicle:GetLockOnTarget()
            if IsValid(target) then lockedOn = GetLockedVehicle(target) end
        end

        -- The weapon reloads by itself, an empty one is as good as a hot one.
        table.insert(guns, {
            id = id,
            delay = weapon.FireDelay,
            power = isCannon and 2 or weapon.ClassName == "explosive_cannon" and 1 or 0,
            isMissile = isMissile,
            isHot = isEmpty,
            isHoming = isHoming,
            isEmpty = isEmpty,
            lockedOn = lockedOn
        })
    end

    return guns
end

function GlideVehicle.GetWeapons(vehicle, seat)
    local driver = seat:GetDriver()
    if IsValid(driver) and not Glide.CanUseWeaponry(driver) then return {} end

    local guns = seat == GlideVehicle.GetDriverSeat(vehicle) and GetDriverWeapons(vehicle) or {}
    local turret = GetTurret(vehicle, seat)
    if not turret then return guns end

    -- The seat was guessed and the guess was wrong.
    if IsValid(driver) and IsValid(turret:GetGunUser()) and turret:GetGunUser() ~= driver then return guns end

    table.insert(guns, {
        id = TURRET_ID,
        delay = turret:GetFireDelay(),
        power = (turret.BulletExplosionRadius or 0) > 0 and 1 or 0,
        isMissile = false,
        isHot = false
    })

    return guns
end

function GlideVehicle.SelectWeapon(vehicle, seat, id)
    if id ~= TURRET_ID and vehicle:GetWeaponIndex() ~= id then vehicle:SelectWeaponIndex(id) end
end

local function GetAngleBetween(first, second)
    return math.deg(math.acos(math.Clamp(first:Dot(second), -1, 1)))
end

local function GetView(ply, pos)
    local offset = pos - ply:EyePos()

    if inputs[ply] then inputs[ply].distance = math.min(offset:Length(), FAR) end

    return offset:Angle()
end

function GlideVehicle.GetEyePos(vehicle, ply)
    local seat = ply:GetVehicle()
    if seat == GlideVehicle.GetDriverSeat(vehicle) and vehicle.GetTurretOrigin then return (vehicle:GetTurretOrigin()) end

    local turret = GetTurret(vehicle, seat)
    local body = turret and turret:GetGunBody()

    return IsValid(body) and body:GetPos() or ply:GetShootPos()
end

-- Bullets of turrets hit at once.
local function GetTurretAim(vehicle, ply, turret, pos)
    local body = turret:GetGunBody()
    local start = IsValid(body) and body:GetPos() or turret:GetPos()
    local wanted = vehicle:WorldToLocalAngles((pos - start):Angle())
    local pitch, yaw = math.NormalizeAngle(wanted.p), math.NormalizeAngle(wanted.y)
    local minYaw, maxYaw = turret:GetMinYaw(), turret:GetMaxYaw()
    local isLimited = minYaw ~= -1 and maxYaw ~= -1
    local pitchLeft = math.abs(pitch - math.Clamp(pitch, turret:GetMinPitch(), turret:GetMaxPitch()))
    local hullTurn = isLimited and yaw - math.Clamp(yaw, minYaw, maxYaw) or 0

    return GetView(ply, pos), math.max(pitchLeft, math.abs(hullTurn)), hullTurn, isLimited
end

-- Shells fall, so the player has to look higher.
local function GetCannonAim(vehicle, ply, pos, velocity)
    local start = vehicle:GetTurretOrigin()
    local time = pos:Distance(start) / SHELL_SPEED
    local higher = pos + velocity * time + Vector(0, 0, SHELL_GRAVITY * time ^ 2 / 2)
    local gunLeft = 0

    -- Near the aim point Glide shoots right into it and not where the barrel looks.
    if vehicle.isCannonInsideWall then
        gunLeft = 180
    elseif not vehicle:GetIsAimingAtTarget() then
        gunLeft = GetAngleBetween(vehicle:LocalToWorldAngles(vehicle:GetTurretAngle()):Forward(), (higher - start):GetNormalized())
    end

    return GetView(ply, higher), gunLeft, 0, false
end

-- The other weapons of the driver shoot along the nose.
local function GetNoseAim(vehicle, ply, pos, velocity)
    local weapon = vehicle.weapons[vehicle:GetWeaponIndex()]
    local start = vehicle:WorldSpaceCenter()
    local time = weapon and MISSILES[weapon.ClassName] and pos:Distance(start) / MISSILE_SPEED or 0
    local offset = pos + velocity * time - start
    local gunLeft = GetAngleBetween(vehicle:GetForward(), offset:GetNormalized())

    if GetType(vehicle).movement == "air" then return offset:Angle(), gunLeft, 0, false end

    return offset:Angle(), gunLeft, math.NormalizeAngle(vehicle:WorldToLocalAngles(offset:Angle()).y), true
end

function GlideVehicle.GetAim(vehicle, ply, pos, velocity)
    local seat = ply:GetVehicle()
    GetInput(vehicle, ply)

    local isArmedDriver = seat == GlideVehicle.GetDriverSeat(vehicle) and #(vehicle.weapons or {}) > 0
    if isArmedDriver then
        local isCannon = vehicle.GetTurretOrigin ~= nil and vehicle:GetWeaponIndex() == 1
        return (isCannon and GetCannonAim or GetNoseAim)(vehicle, ply, pos, velocity)
    end

    local turret = GetTurret(vehicle, seat)
    if turret then return GetTurretAim(vehicle, ply, turret, pos) end
end

function GlideVehicle.LookAt(vehicle, ply, angles)
    local view = Angle(angles.p, angles.y, 0)
    GetInput(vehicle, ply).view = view

    return view
end

-- Turrets read the button of the player, weapons of the driver read the input of the vehicle.
function GlideVehicle.PressFire(vehicle, ply, isPressed)
    GetInput(vehicle, ply).isFiring = isPressed == true

    if ply:GetVehicle() == GlideVehicle.GetDriverSeat(vehicle) then SetAction(vehicle, "attack", isPressed) end
end

-- Supplies, Glide vehicles have no fuel

local function HasBrokenParts(vehicle)
    for _, rotor in ipairs(vehicle.rotors or {}) do
        if not IsValid(rotor) then return true end
    end

    for _, wheel in pairs(vehicle.wheels or {}) do
        if IsValid(wheel) and wheel:IsBlown() then return true end
    end

    return false
end

-- Repair of Glide restores everything at once, so it is called only when the health is full.
function GlideVehicle.Repair(vehicle, part)
    if GlideVehicle.IsDestroyed(vehicle) then return false end

    local chassis, max = vehicle:GetChassisHealth(), vehicle.MaxChassisHealth
    local engine = vehicle:GetEngineHealth()
    local isDamaged = chassis < max or engine < 1

    if not isDamaged and not vehicle:GetIsEngineOnFire() and not HasBrokenParts(vehicle) then return false end

    chassis, engine = math.min(chassis + max * part, max), math.min(engine + part, 1)
    vehicle:SetChassisHealth(chassis)
    vehicle:SetEngineHealth(engine)

    if chassis >= max and engine >= 1 then
        vehicle:Repair()
    elseif vehicle.UpdateHealthOutputs then
        vehicle:UpdateHealthOutputs()
    end

    return true
end

-- Turrets of Glide have endless ammo, only the weapons of the driver run out.
function GlideVehicle.Rearm(vehicle, part)
    local isAdded = false

    for _, weapon in ipairs(vehicle.weapons or {}) do
        local max = weapon.MaxAmmo or 0

        if max > 0 and weapon.ammo < max then
            weapon.ammo = math.min(weapon.ammo + Reforger.Vehicle.TakeAmmoStep(weapon, max, part), max)
            isAdded = true
        end
    end

    if isAdded then vehicle:MarkWeaponDataAsDirty() end

    return isAdded
end

-- Spawning

-- Glide.VehicleFactory wants a player, so the same is done here. It takes only classes with an own category.
local function IsGlideClass(class)
    local stored = scripted_ents.GetStored(class)
    return Glide ~= nil and stored ~= nil and isstring(stored.t.GlideCategory)
end

-- Models of Glide look along X, SpawnAngleOffset of the spawn menu only puts them sideways to the player.
function GlideVehicle.Create(class, pos, ang)
    if not IsGlideClass(class) then return end

    local vehicle = ents.Create(class)
    if not IsValid(vehicle) then return end

    vehicle:SetPos(pos + (vehicle.SpawnPositionOffset or Vector(0, 0, 10)))
    vehicle:SetAngles(Angle(0, ang.y, 0))
    vehicle:Spawn()
    vehicle:Activate()

    return vehicle
end

function GlideVehicle.GetSpawnable()
    local spawnable = {}

    for class in pairs(scripted_ents.GetList()) do
        if IsGlideClass(class) then
            local data = TYPES[scripted_ents.GetMember(class, "VehicleType")] or {}
            local name = scripted_ents.GetMember(class, "PrintName") or class
            table.insert(spawnable, { class = class, name = name, kind = data.kind or "undefined" })
        end
    end

    return spawnable
end

Reforger.Vehicle.AddAdapter(Reforger.VehicleBases.Glide, GlideVehicle)
