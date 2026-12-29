--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

-- Simfphys for Reforger.Vehicle, what every function means is written in sv_reforger_vehicles.lua

local SimfphysVehicle = {}

local CLASS = "gmod_sent_vehicle_fphysics_base"
local USUAL_THROTTLE = 0.5 -- the throttle of Simfphys without Shift
local REVERSE_SPEED = 50 -- units/s, the brake of slower vehicles drives them backwards
local ENGINE_INTERVAL = 1 -- seconds between attempts to start the engine
local CANNONS = { [2] = true, [4] = true } -- types of the crosshair, Simfphys has no other mark for guns
local AUTOCANNON = 3
local SHELL_SPEED = 13333 -- units/s, same as in simfphys_tankprojectile
local CANNON_DELAY, GUN_DELAY = 4, 0.1 -- seconds between shots, every vehicle has its own inside of its code
local PRIMARY, SECONDARY = 1, 2 -- weapons, the second one is the machine gun beside the cannon
local FIXED_SECTOR = 25 -- degrees, guns without a crosshair shoot only forward
local YAW_PARAMETERS = { "turret_yaw", "cannon_aim_yaw", "vehicle_weapon_yaw" } -- of the driver
local TRACK_PARAMETERS = { "spin_wheels_left", "suspension_left_1" } -- models of tanks and half-tracks
local GUNNER_YAW_PARAMETERS = { "machinegun_yaw" } -- others stand on the turret and turn with it

local inputs = setmetatable({}, { __mode = "k" }) -- [player] = { seat, vehicle, view, isFiring, weapon, isAutomatic, transmission }

local function GetInput(vehicle, ply)
    local seat = ply:GetVehicle()
    if not inputs[ply] or inputs[ply].seat ~= seat then inputs[ply] = { seat = seat, vehicle = vehicle, weapon = PRIMARY } end

    return inputs[ply]
end

-- Seats

function SimfphysVehicle.GetVehicles()
    return ents.FindByClass(CLASS)
end

function SimfphysVehicle.GetDriverSeat(vehicle)
    return vehicle:GetDriverSeat()
end

function SimfphysVehicle.GetPassengerSeats(vehicle)
    local seats = {}

    for _, seat in pairs(vehicle:GetPassengerSeats()) do
        if IsValid(seat) then table.insert(seats, seat) end
    end

    return seats
end

function SimfphysVehicle.CanEnter(vehicle, ply)
    return not vehicle:GetIsVehicleLocked() and not vehicle:HasPassengerEnemyTeam(ply)
end

-- State

function SimfphysVehicle.IsReady(vehicle)
    return vehicle:IsInitialized()
end

function SimfphysVehicle.GetKind(vehicle)
    return SimfphysVehicle.GetArmor(vehicle) == 2 and "tank" or "car"
end

local function HasParameter(vehicle, names)
    for _, name in ipairs(names) do
        local id = vehicle:LookupPoseParameter(name)
        if id and id >= 0 then return true end
    end

    return false
end

-- Simfphys itself does not know what armor is, authors of vehicles often forget IsArmored.
function SimfphysVehicle.GetArmor(vehicle)
    local seat = vehicle:GetDriverSeat()
    if IsValid(seat) and CANNONS[seat:GetNWInt("CrosshairType", 0)] then return 2 end

    return (vehicle.IsArmored or HasParameter(vehicle, TRACK_PARAMETERS)) and 1 or 0
end

function SimfphysVehicle.IsDestroyed(vehicle)
    return vehicle.destroyed == true or vehicle:GetCurHealth() <= 0
end

function SimfphysVehicle.IsExploded(vehicle)
    return vehicle.destroyed == true
end

function SimfphysVehicle.IsLocked(vehicle)
    return vehicle:GetIsVehicleLocked()
end

-- Models of Simfphys may look to any side.
function SimfphysVehicle.GetForward(vehicle)
    local angles = vehicle.VehicleData and vehicle.VehicleData["LocalAngForward"]
    return vehicle:LocalToWorldAngles(angles or angle_zero):Forward()
end

-- Things that weapons and crosshair of the vehicle go through

local function GetFilter(vehicle)
    return vehicle.VehicleData and vehicle.VehicleData["filter"] or {}
end

SimfphysVehicle.GetIgnored = GetFilter

function SimfphysVehicle.AddIgnored(vehicle, ent)
    table.insert(GetFilter(vehicle), ent)
end

function SimfphysVehicle.RemoveIgnored(vehicle, ent)
    table.RemoveByValue(GetFilter(vehicle), ent)
end

-- Driving

function SimfphysVehicle.GetMovement(vehicle)
    return "ground"
end

function SimfphysVehicle.CanDrive(vehicle, ply)
    if SimfphysVehicle.IsDestroyed(vehicle) or not vehicle:CanStart() then return false end
    return not vehicle.IsInWater or vehicle:GetDoNotStall()
end

function SimfphysVehicle.IsEngineOn(vehicle)
    return vehicle:EngineActive()
end

-- Simfphys asks the client of the driver for the kind of the gearbox, bots have none. It is given back in ReleaseKeys.
function SimfphysVehicle.UseAutomaticGear(vehicle)
    local driver = vehicle:GetDriverSeat():GetDriver()
    if not IsValid(driver) then return end

    local input = GetInput(vehicle, driver)
    if input.isAutomatic then return end

    input.isAutomatic, input.transmission = true, vehicle.ForceTransmission
    vehicle.ForceTransmission = 1
end

local function StartEngine(vehicle, ply)
    local input = GetInput(vehicle, ply)
    if vehicle:EngineActive() or CurTime() < (input.nextStart or 0) then return end

    input.nextStart = CurTime() + ENGINE_INTERVAL
    vehicle:StartEngine()
end

-- Same values as from a joystick, they know more than pressed or not.
function SimfphysVehicle.PressKeys(vehicle, ply, controls)
    local keys = vehicle.PressedKeys
    if not keys or vehicle:GetDriver() ~= ply then return end -- Simfphys clears the keys when it notices the driver

    SimfphysVehicle.UseAutomaticGear(vehicle)
    StartEngine(vehicle, ply)

    local steer = math.Clamp(controls.steer or 0, -1, 1)
    local speed = vehicle:GetVelocity():Dot(SimfphysVehicle.GetForward(vehicle))
    local isBraking = controls.brake and speed > REVERSE_SPEED
    local isHeld = controls.handbrake or controls.brake and not isBraking and not controls.reverse

    keys["joystick_steer_left"] = math.max(-steer, 0)
    keys["joystick_steer_right"] = math.max(steer, 0)
    keys["joystick_throttle"] = controls.throttle and (controls.boost and 1 or USUAL_THROTTLE) or 0
    keys["joystick_brake"] = (controls.reverse or isBraking) and 1 or 0
    keys["joystick_handbrake"] = isHeld and 1 or 0
end

-- Another player may already sit there.
function SimfphysVehicle.ReleaseKeys(ply)
    local input = inputs[ply]
    inputs[ply] = nil

    if not input or not IsValid(input.vehicle) or input.seat ~= input.vehicle:GetDriverSeat() then return end

    if input.isAutomatic then input.vehicle.ForceTransmission = input.transmission end

    local driver = input.seat:GetDriver()
    if input.vehicle.PressedKeys and (not IsValid(driver) or driver == ply) then input.vehicle:ResetJoystick() end
end

-- Weapons read the buttons of the player.
hook.Add("StartCommand", "Reforger.Simfphys.Input", function(ply, cmd)
    local input = inputs[ply]
    if not input then return end

    if ply:GetVehicle() ~= input.seat or not IsValid(input.seat) then return SimfphysVehicle.ReleaseKeys(ply) end
    if not input.view then return end

    local buttons = input.isFiring and (input.weapon == SECONDARY and IN_ATTACK2 or IN_ATTACK) or 0
    if input.isReloading then buttons = IN_RELOAD end

    cmd:SetViewAngles(input.view)
    cmd:SetButtons(buttons)
end)

-- Weapons. Every armed vehicle has its own code for them, only the crosshair of a seat tells about its gun.

local function HasCrosshair(seat)
    return IsValid(seat) and seat:GetNWBool("HasCrosshair", false)
end

local function IsManaged(vehicle)
    for _, data in pairs(istable(simfphys) and simfphys.ManagedVehicles or {}) do
        if data.entity == vehicle then return true end
    end

    return false
end

-- Simple weapons of other authors have no crosshair, they belong to the driver.
local function HasFixedGun(vehicle, seat)
    if seat ~= vehicle:GetDriverSeat() or HasCrosshair(seat) then return false end

    for _, other in ipairs(SimfphysVehicle.GetPassengerSeats(vehicle)) do
        if HasCrosshair(other) then return false end
    end

    return IsManaged(vehicle)
end

function SimfphysVehicle.GetWeapons(vehicle, seat)
    local kind = HasCrosshair(seat) and seat:GetNWInt("CrosshairType", 0) or nil
    if not kind and not HasFixedGun(vehicle, seat) then return {} end

    if CANNONS[kind] then
        return {
            { id = PRIMARY, delay = CANNON_DELAY, power = 2, isMissile = false, isHot = false },
            { id = SECONDARY, delay = GUN_DELAY, power = 0, isMissile = false, isHot = false }
        }
    end

    return { { id = PRIMARY, delay = GUN_DELAY, power = kind == AUTOCANNON and 1 or 0, isMissile = false, isHot = false } }
end

function SimfphysVehicle.SelectWeapon(vehicle, seat, id)
    local driver = seat:GetDriver()
    if IsValid(driver) then GetInput(vehicle, driver).weapon = id end
end

-- Position and direction of the barrel.
local function GetMuzzle(vehicle, seat)
    local id = vehicle:LookupAttachment(seat:GetNWString("Attachment", "muzzle"))
    local muzzle = id and id > 0 and vehicle:GetAttachment(id)
    if not muzzle then return end

    local axis = seat:GetNWVector("Direction", Vector(1, 0, 0))
    local direction = muzzle.Ang:Forward() * axis.x + muzzle.Ang:Right() * axis.y + muzzle.Ang:Up() * axis.z

    return muzzle.Pos, direction:GetNormalized()
end

function SimfphysVehicle.GetEyePos(vehicle, ply)
    local seat = ply:GetVehicle()
    return HasCrosshair(seat) and GetMuzzle(vehicle, seat) or ply:GetShootPos()
end

-- Degrees to one side the gun can turn, nil when it turns around.
local function GetYawLimit(vehicle, seat)
    local names = seat == vehicle:GetDriverSeat() and YAW_PARAMETERS or GUNNER_YAW_PARAMETERS

    for _, name in ipairs(names) do
        local id = vehicle:LookupPoseParameter(name)
        if id and id >= 0 then
            local min, max = vehicle:GetPoseParameterRange(id)
            local limit = math.max(math.abs(min or 180), math.abs(max or 180))
            return limit < 170 and limit or nil
        end
    end
end

local function GetHullTurn(vehicle, angles, limit)
    if not limit then return 0, false end

    local yaw = math.AngleDifference(angles.y, SimfphysVehicle.GetForward(vehicle):Angle().y)
    return yaw - math.Clamp(yaw, -limit, limit), true
end

function SimfphysVehicle.GetAim(vehicle, ply, pos, velocity)
    local seat = ply:GetVehicle()
    local isFixed = HasFixedGun(vehicle, seat)
    if not isFixed and not HasCrosshair(seat) then return end

    local start, barrel = GetMuzzle(vehicle, seat)
    start = start or ply:EyePos()

    -- Only shells need time, bullets hit at once.
    local isShell = CANNONS[seat:GetNWInt("CrosshairType", 0)] and GetInput(vehicle, ply).weapon == PRIMARY
    local time = isShell and pos:Distance(start) / SHELL_SPEED or 0
    local direction = (pos + velocity * time - start):GetNormalized()
    local angles = direction:Angle()

    if isFixed and not HasParameter(vehicle, YAW_PARAMETERS) then
        local hullTurn, isLimited = GetHullTurn(vehicle, angles, FIXED_SECTOR)
        return angles, math.abs(hullTurn), hullTurn, isLimited
    end

    local gunLeft = barrel and math.deg(math.acos(math.Clamp(barrel:Dot(direction), -1, 1))) or 0

    return angles, gunLeft, GetHullTurn(vehicle, angles, GetYawLimit(vehicle, seat))
end

-- Eye angles are set relative to the seat, but seats with this camera take them as world angles.
function SimfphysVehicle.LookAt(vehicle, ply, angles)
    local seat = ply:GetVehicle()
    local view = seat:GetNWBool("SpecialCam_LocalAngles", false) and angles or seat:WorldToLocalAngles(angles)

    view = Angle(view.p, view.y, 0)
    GetInput(vehicle, ply).view = view

    return view
end

function SimfphysVehicle.PressFire(vehicle, ply, isPressed)
    local input = GetInput(vehicle, ply)
    local seat = input.seat

    input.isFiring = isPressed == true
    input.isReloading = vehicle:GetNWInt("CurWPNAmmo", -1) == 0 and seat == vehicle:GetDriverSeat()

    -- Turrets of tanks do not move until the driver turns this off with the walk key.
    if seat == vehicle:GetDriverSeat() and vehicle:GetNWBool("TurretSafeMode", true) then
        vehicle:SetNWBool("TurretSafeMode", false)
    end
end

-- Supplies, Simfphys weapons reload from an endless reserve, so there is no Rearm

local function FixWheels(vehicle)
    local isRepaired = false

    for _, wheel in pairs(vehicle.Wheels or {}) do
        if IsValid(wheel) and wheel:GetDamaged() then
            wheel:SetDamaged(false)
            isRepaired = true
        end
    end

    return isRepaired
end

-- Same as the repair tool of Simfphys does at full health.
local function FinishRepair(vehicle)
    vehicle:SetOnFire(false)
    vehicle:SetOnSmoke(false)

    net.Start("simfphys_lightsfixall")
        net.WriteEntity(vehicle)
    net.Broadcast()

    vehicle:OnRepaired()
    hook.Run("simfphysOnRepaired", vehicle)
end

function SimfphysVehicle.Repair(vehicle, part)
    if SimfphysVehicle.IsDestroyed(vehicle) then return false end

    local health, max = vehicle:GetCurHealth(), vehicle:GetMaxHealth()
    local isDamaged = health < max
    if isDamaged then
        health = math.min(health + max * part, max)
        vehicle:SetCurHealth(health)
    end

    if health < max then return isDamaged end

    local isBurning = vehicle:OnFire() or vehicle:OnSmoke()
    local isFixed = FixWheels(vehicle) or isBurning
    if not isDamaged and not isFixed then return false end

    FinishRepair(vehicle)

    return true
end

function SimfphysVehicle.GetFuel(vehicle)
    local max = vehicle:GetMaxFuel()
    if max > 0 then return math.Clamp(vehicle:GetFuel() / max, 0, 1) end
end

function SimfphysVehicle.Refuel(vehicle, part)
    local fuel, max = vehicle:GetFuel(), vehicle:GetMaxFuel()
    if fuel >= max then return false end

    vehicle:SetFuel(math.min(fuel + max * part, max))

    return true
end

-- Spawning

local SPAWN_LIFT = Vector(0, 0, 25) -- same as in the spawn menu of Simfphys

-- The spawn menu puts vehicles sideways to the player, here the nose looks along ang.
function SimfphysVehicle.Create(class, pos, ang)
    local data = list.GetForEdit("simfphys_vehicles")[class]
    if not data or not simfphys or not simfphys.SpawnVehicleSimple or not file.Exists(data.Model, "GAME") then return end

    local yaw = ang.y - 90 + (data.SpawnAngleOffset or 0)
    local vehicle = simfphys.SpawnVehicleSimple(class, pos + SPAWN_LIFT + (data.SpawnOffset or vector_origin), Angle(0, yaw, 0))
    if IsValid(vehicle) then return vehicle end
end

-- Guns are known only on a spawned vehicle, so tanks are told apart by their armor here.
function SimfphysVehicle.GetSpawnable()
    local spawnable = {}

    for class, data in pairs(list.GetForEdit("simfphys_vehicles")) do
        local isArmored = data.Members and data.Members.IsArmored
        table.insert(spawnable, { class = class, name = data.Name or class, kind = isArmored and "armored" or "car" })
    end

    return spawnable
end

Reforger.Vehicle.AddAdapter(Reforger.VehicleBases.Simfphys, SimfphysVehicle)
