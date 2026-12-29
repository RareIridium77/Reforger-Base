--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

-- LVS for Reforger.Vehicle, what every function means is written in sv_reforger_vehicles.lua

local LVSVehicle = {}

local KEYS = {
    "CAR_THROTTLE", "CAR_THROTTLE_MOD", "CAR_BRAKE", "CAR_STEER_LEFT", "CAR_STEER_RIGHT", "CAR_HANDBRAKE", "ENGINE", "ATTACK", "ZOOM",
    "+THRUST_SF", "-THRUST_SF", "+VTOL_Y_SF", "-VTOL_Y_SF", "+VTOL_Z_SF", "-VTOL_Z_SF"
}

local MOVEMENTS = { car = "ground", tank = "ground", bike = "ground", boat = "water", fakehover = "hover", walker = "hover", helicopter = "air", starfighter = "air", repulsorlift = "air" } -- TODO: planes
local ENGINE_PRESS_TIME, ENGINE_PRESS_INTERVAL = 0.2, 0.8 -- bikes have a kick starter and need several attempts
local HOVER_TURN = 30 -- degrees from the front for a full steer, LVS turns hovers to the view
local WALKER_SPEED, WALKER_FAST, WALKER_STEER, WALKER_RATE = 100, 150, 0.2, 3.5 -- same as in lvs_walker_atte and lvs_walker_hsd
local HELI_TILT = 30 -- degrees, the most a helicopter leans to speed up or to brake
local SHIP_PITCH, SHIP_LEVEL_SPEED = 30, 200 -- degrees, the most a starfighter looks up or down, slower ones stay level
local SHIP_VTOL = 150 -- units/s, the missing speed that needs all the power of the small engines
local BOAT_STANDS = 80 -- units/s, slower boats are not braked, they would go backwards
local NOT_GUNS = { "smoke_launcher", "grenade_launcher" } -- icons, LVS has no other mark for them
local USUAL_BULLET_SPEED = 15000
local MISSILES = { "missile", "protontorpedo" } -- icons
local MISSILE_SPEED = 4000 -- units/s, the speed of the vehicle is added
local CANNON_DELAY = 0.5 -- seconds between shots, slower guns are cannons and rockets
local AUTOCANNONS = { "_ap", "flak" } -- icons of fast guns that go through thin armor
local TANK_PARTS, TANK_FORCE = 6, 2000 -- armor parts and DSArmorIgnoreForce of tanks, armored cars have less
local TOP_GUNNER_SECTOR = 35 -- degrees to both sides of the seat
local LIMIT_ANGLE, LIMIT_STILL, LIMIT_TIME, LIMIT_PAUSE = 10, 2, 0.4, 1.5 -- degrees and seconds, see LearnLimits
local LIMIT_FAR, LIMIT_FAR_ANGLE = 2500, 2 -- units and degrees, the gun is beside the eyes, so only at far places a small angle is a limit
local SERVICES = { lvs_vehicle_repair = { hasRepair = true, hasAmmo = true }, lvs_vehicle_air_refil = { isAir = true, hasAmmo = true } }
local SERVICES_TIME = 1 -- seconds
local MIN_HULL_TURN = 10 -- degrees, smaller ones do not help when the target is too high or too low

-- What LVS reads from the user command and not from its keys: the view, buttons of hovers and walkers.
local inputs = setmetatable({}, { __mode = "k" }) -- [player] = { seat, view, viewTime, move }

local function GetInput(ply)
    local seat = ply:GetVehicle()
    if not inputs[ply] or inputs[ply].seat ~= seat then inputs[ply] = { seat = seat } end

    return inputs[ply]
end

-- Seats

function LVSVehicle.GetVehicles()
    return LVS and LVS:GetVehicles() or {}
end

function LVSVehicle.GetDriverSeat(vehicle)
    return vehicle:GetDriverSeat()
end

function LVSVehicle.GetPassengerSeats(vehicle)
    local seats = {}

    for _, seat in pairs(vehicle:GetPassengerSeats()) do
        if IsValid(seat) and seat:GetNWInt("pPodIndex") ~= -1 then table.insert(seats, seat) end
    end

    return seats
end

function LVSVehicle.IsDoorOpen(vehicle, seat)
    for _, door in pairs(vehicle:GetDoorHandlers()) do
        if IsValid(door) and door:GetLinkedSeat() == seat and door:IsOpen() then return true end
    end

    return false
end

-- Same check as ENT:IsUseAllowed, but without its sound. LVS.TeamPassenger is the convar lvs_teampassenger.
function LVSVehicle.CanEnter(vehicle, ply)
    if vehicle:GetlvsLockedStatus() then return false end
    if not LVS.TeamPassenger then return true end

    local vehicleTeam, playerTeam = vehicle:GetAITEAM(), ply:lvsGetAITeam()
    return vehicleTeam == playerTeam or vehicleTeam == 0 or playerTeam == 0
end

-- State

function LVSVehicle.IsReady(vehicle)
    return vehicle:IsInitialized()
end

function LVSVehicle.GetKind(vehicle)
    return vehicle:GetVehicleType()
end

-- DSArmorIgnoreForce is the protection of the whole vehicle, some armored cars have no armor parts at all.
function LVSVehicle.GetArmor(vehicle)
    local parts = istable(vehicle._armorParts) and #vehicle._armorParts or 0
    local force = vehicle.DSArmorIgnoreForce or 0

    if parts >= TANK_PARTS or force >= TANK_FORCE then return 2 end

    return (force > 0 or vehicle.reforgerType == "armored") and 1 or 0
end

-- Half-tracks are tanks for LVS too, but they turn like cars.
function LVSVehicle.CanTurnInPlace(vehicle)
    return vehicle.PivotSteerEnable == true
end

function LVSVehicle.IsDestroyed(vehicle)
    return vehicle.ExplodedAlready or vehicle.NotExploded or vehicle:IsDestroyed() or false
end

-- Reforger wrecks (NotExploded) have ExplodedAlready too, but they stay on the map until GonnaExplode.
function LVSVehicle.IsExploded(vehicle)
    if not vehicle.ExplodedAlready then return false end
    return not vehicle.NotExploded or vehicle.GonnaExplode == true
end

function LVSVehicle.IsLocked(vehicle)
    return vehicle:GetlvsLockedStatus()
end

function LVSVehicle.IsAI(vehicle)
    return vehicle:GetAI()
end

-- Models of LVS may look to any side.
function LVSVehicle.GetForward(vehicle)
    return vehicle:LocalToWorldAngles(vehicle.ForwardAngle or angle_zero):Forward()
end

-- LVS weapons and crosshair ignore only this list. It is built once, so a new entity must be added by hand.

function LVSVehicle.GetIgnored(vehicle)
    return vehicle:GetCrosshairFilterEnts()
end

function LVSVehicle.AddIgnored(vehicle, ent)
    table.insert(vehicle:GetCrosshairFilterEnts(), ent)
end

function LVSVehicle.RemoveIgnored(vehicle, ent)
    table.RemoveByValue(vehicle:GetCrosshairFilterEnts(), ent)
end

-- Driving

function LVSVehicle.GetMovement(vehicle)
    return MOVEMENTS[vehicle:GetVehicleType()]
end

-- Hovers of LVS with GroundTraceHitWater stay over water, walkers do not have it.
function LVSVehicle.CanFloat(vehicle)
    local movement = LVSVehicle.GetMovement(vehicle)
    return movement == "water" or movement == "hover" and vehicle.GroundTraceHitWater == true
end

-- Same trace as in lvs_base_powerboat, the engine pushes a boat only in water.
local function IsBoatInWater(vehicle)
    local engine = vehicle:GetEngine()
    if not IsValid(engine) then return true end

    return util.TraceLine({
        start = engine:GetPos(),
        endpos = engine:LocalToWorld(Vector(0, 0, -vehicle.EngineSplashDistance)),
        filter = vehicle:GetCrosshairFilterEnts(),
        mask = MASK_WATER
    }).Hit
end

-- Same checks as ENT:IsEngineStartAllowed, but without its sounds.
function LVSVehicle.CanDrive(vehicle, ply)
    if vehicle.NotExploded or vehicle:IsDestroyed() then return false end

    -- Waves lift a boat and flood it for a moment, so it is checked only before the start.
    local isBoat = vehicle:GetVehicleType() == "boat"
    local isRunningBoat = isBoat and vehicle:GetEngineActive()
    if isBoat and not isRunningBoat and not IsBoatInWater(vehicle) then return false end
    if not isRunningBoat and vehicle:WaterLevel() > vehicle.WaterLevelPreventStart then return false end

    -- Fallen walkers and hovers carried by a dropship.
    if vehicle.GetIsRagdoll and vehicle:GetIsRagdoll() or vehicle.GetDisabled and vehicle:GetDisabled() then return false end

    -- Only vehicles with wheels and boats have them.
    if vehicle._EngineDestroyed then return false end -- helicopters

    local engine = vehicle.GetEngine and vehicle:GetEngine()
    if IsValid(engine) and engine:GetDestroyed() then return false end

    local tank = vehicle.GetFuelTank and vehicle:GetFuelTank()
    if IsValid(tank) and tank:GetFuel() <= 0 then return false end

    return hook.Run("LVS.CanPlayerDrive", ply, vehicle) ~= false
end

function LVSVehicle.IsEngineOn(vehicle)
    return vehicle:GetEngineActive()
end

function LVSVehicle.UseAutomaticGear(vehicle)
    if vehicle.IsManualTransmission and vehicle:IsManualTransmission() then vehicle:DisableManualTransmission() end
end

-- LVS toggles the engine when the key goes down, so it is pressed again and again until the engine works.
local function IsEngineKeyDown(vehicle)
    if vehicle:GetEngineActive() then return false end
    return CurTime() % ENGINE_PRESS_INTERVAL < ENGINE_PRESS_TIME
end

-- Keys know only left and right, so they are released when the wheels are turned enough.
local function PressSteerKeys(ply, steer, wanted)
    ply:lvsSetInput("CAR_STEER_RIGHT", wanted > 0.05 and steer < wanted)
    ply:lvsSetInput("CAR_STEER_LEFT", wanted < -0.05 and steer > wanted)
end

-- The same key brakes and drives backwards, LVS turns the reverse gear on below 50 units/s.
local function PressCarKeys(vehicle, ply, controls)
    local maxSteer = math.max(vehicle:GetMaxSteerAngle(), 1)

    PressSteerKeys(ply, vehicle:GetSteer() / maxSteer, controls.steer or 0)
    ply:lvsSetInput("CAR_THROTTLE", controls.throttle == true)
    ply:lvsSetInput("CAR_THROTTLE_MOD", controls.boost == true)
    ply:lvsSetInput("CAR_BRAKE", controls.brake == true or controls.reverse == true)
    ply:lvsSetInput("CAR_HANDBRAKE", controls.handbrake == true)
    ply:lvsSetInput("ENGINE", IsEngineKeyDown(vehicle))
end

-- Boats have no handbrake, their brake is the reverse and it turns the steering around.
local function PressBoatKeys(vehicle, ply, controls)
    local speed = vehicle:GetVelocity():Dot(LVSVehicle.GetForward(vehicle))
    local isStopping = controls.handbrake and speed > BOAT_STANDS
    local isBraking = controls.brake or isStopping
    local wanted = controls.steer or 0

    PressSteerKeys(ply, -vehicle:GetSteer(), isBraking and -wanted or wanted)
    ply:lvsSetInput("CAR_THROTTLE", controls.throttle == true)
    ply:lvsSetInput("CAR_THROTTLE_MOD", controls.boost == true)
    ply:lvsSetInput("CAR_BRAKE", isBraking == true or controls.reverse == true)
    ply:lvsSetInput("ENGINE", IsEngineKeyDown(vehicle))
end

local function SetView(ply, view)
    local input = GetInput(ply)
    input.view, input.viewTime = view, CurTime()
    ply:SetEyeAngles(view)
end

local function GetMoveSide(controls)
    if controls.handbrake or controls.brake then return 0 end
    return controls.throttle and 1 or controls.reverse and -1 or 0
end

-- A standing hover turns to the enemy together with the gun, see LookAt.
local function PressHoverKeys(vehicle, ply, controls)
    local input = GetInput(ply)

    if not controls.handbrake or input.viewTime ~= CurTime() then
        SetView(ply, Angle(0, vehicle:GetAngles().y - (controls.steer or 0) * HOVER_TURN, 0))
    end

    input.move = { side = GetMoveSide(controls), isFast = controls.boost == true }
    ply:lvsSetInput("ENGINE", IsEngineKeyDown(vehicle))
end

-- Walkers turn only while they walk, their engine works by itself.
local function PressWalkerKeys(vehicle, ply, controls)
    GetInput(ply).move = { side = GetMoveSide(controls), isFast = controls.boost == true, steer = controls.steer or 0 }
end

local function MoveHover(vehicle, input)
    vehicle:SetMove(input.move.side, 0, input.move.isFast)
    vehicle:SetSteerTo(input.view.y)
end

local function MoveWalker(vehicle, input)
    local move = input.move
    local rate = FrameTime() * WALKER_RATE
    local speed = move.side * (move.isFast and WALKER_FAST or WALKER_SPEED)

    input.speed = Lerp(rate, input.speed or 0, speed)
    input.steer = Lerp(rate, input.steer or 0, -move.steer * WALKER_STEER * math.abs(input.speed))
    vehicle:SetTargetSpeed(input.speed)
    vehicle:SetTargetSteer(input.steer)
end

-- The LVS hook may be called before or after this one. Before: LVS gets the values at once. After: LVS reads the same from buttons.
hook.Add("StartCommand", "Reforger.LVS.Input", function(ply, cmd)
    local input = inputs[ply]
    if not input then return end

    if ply:GetVehicle() ~= input.seat or not IsValid(input.seat) then
        inputs[ply] = nil
        return
    end

    if input.view then cmd:SetViewAngles(input.view) end
    if not input.move then return end

    local side, steer = input.move.side, input.move.steer or 0
    local buttons = side > 0 and IN_FORWARD or side < 0 and IN_BACK or 0
    if input.move.isFast then buttons = bit.bor(buttons, IN_SPEED) end
    if steer < -0.5 then buttons = bit.bor(buttons, IN_MOVELEFT) elseif steer > 0.5 then buttons = bit.bor(buttons, IN_MOVERIGHT) end
    cmd:SetButtons(buttons)

    local vehicle = input.seat:GetParent()
    if not IsValid(vehicle) then return end

    if vehicle.SetTargetSpeed then MoveWalker(vehicle, input) else MoveHover(vehicle, input) end
end)

local PRESS_KEYS = { boat = PressBoatKeys, fakehover = PressHoverKeys, walker = PressWalkerKeys } -- the others are driven like cars

function LVSVehicle.PressKeys(vehicle, ply, controls)
    if MOVEMENTS[vehicle:GetVehicleType()] == "air" then return end

    local press = PRESS_KEYS[vehicle:GetVehicleType()] or PressCarKeys
    press(vehicle, ply, controls)
end

-- Same formulas as ENT:CalcAIMove of lvs_base_helicopter, keys are too rough for a stable flight.
local function FlyHelicopter(vehicle, ply, velocity, yaw, nosePitch)
    local body = vehicle:GetPhysicsObject()
    if not IsValid(body) then return end

    local angles = vehicle:GetAngles()
    local turning = body:GetAngleVelocity()
    local missing = velocity - vehicle:GetVelocity()
    local flat = Angle(0, angles.y, 0)

    local pitch = nosePitch or math.Clamp(missing:Dot(flat:Forward()) * 0.01, -1, 1) * HELI_TILT
    local roll = math.Clamp(missing:Dot(flat:Right()) * 0.01, -1, 1) * HELI_TILT

    vehicle:SetSteer(Vector(
        math.Clamp(roll - angles.r - turning.x, -1, 1),
        math.Clamp(pitch - angles.p - turning.y, -1, 1),
        math.Clamp(math.AngleDifference(yaw, angles.y) / 10, -1, 1)
    ))
    vehicle:SetThrust(math.Clamp(missing.z / 50, -1, 1))
end

-- Presses one of two opposite keys until the difference is small.
local function PressPair(ply, plus, minus, difference, deadzone)
    ply:lvsSetInput(plus, difference > deadzone)
    ply:lvsSetInput(minus, difference < -deadzone)
end

-- Starfighters and gunships have thrust only along the nose, small engines move them slowly up, down and to the sides.
local function FlyShip(vehicle, ply, velocity, yaw)
    local angles = vehicle:GetAngles()
    local missing = velocity - vehicle:GetVelocity()
    local flat = Angle(0, angles.y, 0)
    local wanted = math.max(velocity:Dot(flat:Forward()), 0)

    local pitch = 0
    if wanted > SHIP_LEVEL_SPEED then
        pitch = math.Clamp(-math.deg(math.atan2(velocity.z, wanted)), -SHIP_PITCH, SHIP_PITCH)
    end

    -- LVS divides by the difference of angles, it must never be zero.
    vehicle:ApproachTargetAngle(Angle(pitch + math.Rand(0.01, 0.05), yaw + math.Rand(0.01, 0.05), 0))

    local throttle = wanted / math.cos(math.rad(pitch)) / vehicle.MaxVelocity
    PressPair(ply, "+THRUST_SF", "-THRUST_SF", math.min(throttle, 1) - vehicle:GetThrottle(), 0.01)

    -- These engines are slow to start and to stop, so they are pressed only until they have the needed power.
    local power = vehicle:GetNWVtolMove()
    PressPair(ply, "+VTOL_Z_SF", "-VTOL_Z_SF", math.Clamp(missing:Dot(vehicle:GetUp()) / SHIP_VTOL, -1, 1) - power.z, 0.1)
    PressPair(ply, "+VTOL_Y_SF", "-VTOL_Y_SF", math.Clamp(-missing:Dot(vehicle:GetRight()) / SHIP_VTOL, -1, 1) - power.y, 0.1)
end

local FLY = { helicopter = FlyHelicopter, starfighter = FlyShip, repulsorlift = FlyShip }

function LVSVehicle.Fly(vehicle, ply, velocity, yaw, pitch)
    ply:lvsSetInput("ENGINE", IsEngineKeyDown(vehicle))
    if not vehicle:GetEngineActive() then return end

    local fly = FLY[vehicle:GetVehicleType()]
    if fly then fly(vehicle, ply, velocity, yaw, pitch) end
end

function LVSVehicle.ReleaseKeys(ply)
    inputs[ply] = nil
    if not ply.lvsSetInput then return end
    for _, key in ipairs(KEYS) do ply:lvsSetInput(key, false) end
end

-- Weapons

-- LVS keeps weapons of the driver in the vehicle and weapons of passengers in an entity on the seat.
local function GetWeaponHandler(vehicle, seat)
    if seat == vehicle:GetDriverSeat() then return vehicle, 1 end

    local handler = seat:lvsGetWeapon()
    if IsValid(handler) then return handler, handler:GetPodIndex() end
end

-- Switches like "turret off", doors and lights are weapons too, they have no own Attack.
local function HasIcon(weapon, names)
    local icon = Reforger.GetIconName(weapon.Icon)

    for _, name in ipairs(names) do
        if string.find(icon, name, 1, true) then return true end
    end

    return false
end

local function IsGun(weapon)
    local isSwitch = weapon.ReforgerIsSwitch or weapon.Attack == LVS.WEAPONS.DEFAULT.Attack
    return weapon.UseableByAI ~= false and not isSwitch and not HasIcon(weapon, NOT_GUNS)
end

local function GetPower(weapon)
    if weapon.Delay >= CANNON_DELAY or HasIcon(weapon, MISSILES) then return 2 end
    return HasIcon(weapon, AUTOCANNONS) and 1 or 0
end

function LVSVehicle.GetWeapons(vehicle, seat)
    local handler, index = GetWeaponHandler(vehicle, seat)
    local guns = {}

    for id, weapon in ipairs(handler and vehicle.WEAPONS[index] or {}) do
        local hasAmmo = weapon.Ammo <= 0 or (weapon._CurAmmo or weapon.Ammo) > 0
        if hasAmmo and IsGun(weapon) then
            table.insert(guns, {
                id = id,
                delay = weapon.Delay,
                power = GetPower(weapon),
                isMissile = HasIcon(weapon, MISSILES),
                isOnRelease = weapon.ReforgerHasFinish == true and HasIcon(weapon, MISSILES),
                isHot = weapon.Overheated == true
            })
        end
    end

    return guns
end

function LVSVehicle.SelectWeapon(vehicle, seat, id)
    local handler = GetWeaponHandler(vehicle, seat)
    if handler and handler:GetSelectedWeapon() ~= id then handler:SelectWeapon(id) end
end

local function HasTurret(vehicle, index)
    return vehicle.AimTurret ~= nil and vehicle.TurretPodIndex == index
end

-- Turrets with sh_turret_ballistics.lua: the barrel meets the line of sight while ZOOM is pressed.
local function HasSight(vehicle, index)
    return HasTurret(vehicle, index) and vehicle.GetTurretViewOrigin ~= nil
end

local function GetEyePos(vehicle, seat, handler, index)
    if HasSight(vehicle, index) then return (vehicle:GetTurretViewOrigin()) end
    if handler == vehicle then return seat:LocalToWorld(seat:OBBCenter()) end

    return handler:GetPos()
end

-- LVS has no common place for muzzles, the bullets tell where the gun is.
local MUZZLE_TURN = 10 -- degrees the turret may turn, then the place of the last shot is not the muzzle any more
local MUZZLE_PART = 0.1 -- of a new shot in the known height
local muzzleHeights = {} -- [class .. seat] = units over the origin of the vehicle
local muzzles = setmetatable({}, { __mode = "k" }) -- [seat] = { pos, yaw } of the last shot in the vehicle

local function LearnMuzzle(bullet)
    local ply = bullet.Attacker
    local seat = IsValid(ply) and ply:IsPlayer() and ply:GetVehicle()
    local vehicle = IsValid(seat) and seat:GetParent()
    if not IsValid(vehicle) or not vehicle.LVS or not bullet.Src then return end

    local handler, index = GetWeaponHandler(vehicle, seat)
    if not handler or not HasTurret(vehicle, index) then return end

    local id = vehicle:GetClass() .. " " .. index
    local pos = vehicle:WorldToLocal(bullet.Src)
    local height = pos.z

    if vehicle.GetTurretYaw then muzzles[seat] = { pos = pos, yaw = vehicle:GetTurretYaw() } end

    -- The barrel goes up and down, so the middle of many shots.
    muzzleHeights[id] = Lerp(MUZZLE_PART, muzzleHeights[id] or height, height)
end

hook.Add("Reforger.LVS_BulletFired", "Reforger.LVS_LearnMuzzle", LearnMuzzle)

-- Seats are low in the hull, so turrets look from the muzzle. Until it is known from the sight, or from the roof without one.
-- From there the gunner sees over a wall that his bullets hit.
function LVSVehicle.GetEyePos(vehicle, ply)
    local handler, index = GetWeaponHandler(vehicle, ply:GetVehicle())
    if not handler or not HasTurret(vehicle, index) then return ply:GetShootPos() end

    local muzzle = muzzles[ply:GetVehicle()]
    if muzzle and math.abs(math.AngleDifference(vehicle:GetTurretYaw(), muzzle.yaw)) < MUZZLE_TURN then return vehicle:LocalToWorld(muzzle.pos) end
    if HasSight(vehicle, index) then return (vehicle:GetTurretViewOrigin()) end

    local center = vehicle:OBBCenter()
    local height = muzzleHeights[vehicle:GetClass() .. " " .. index] or vehicle:OBBMaxs().z

    return vehicle:LocalToWorld(Vector(center.x, center.y, height))
end

local function GetAngleBetween(first, second)
    return math.deg(math.acos(math.Clamp(first:Dot(second), -1, 1)))
end

-- Guns of passengers have limits only in the code of their vehicle, LVS has no common place for them. A gun that shoots to another side
-- than the gunner looks and does not turn any more is at its limit, so one burst into nowhere tells it for all vehicles of this class.
local limits = {} -- [class .. seat .. weapon] = { minYaw, maxYaw, minPitch, maxPitch }, degrees in the vehicle, nil = not known
local stuckGuns = setmetatable({}, { __mode = "k" }) -- [handler] = { id, yaw, pitch, since, last }

local function GetLimitId(vehicle, handler, index)
    return vehicle:GetClass() .. " " .. index .. " " .. handler:GetSelectedWeapon()
end

local function GetLimitAngle(vehicle, handler, start)
    local tr = util.TraceLine({ start = start, endpos = start + handler:GetAimVector() * LIMIT_FAR, filter = vehicle:GetCrosshairFilterEnts(), mask = MASK_SHOT })
    return tr.Hit and LIMIT_ANGLE or LIMIT_FAR_ANGLE
end

local function LearnLimits(bullet)
    local ply = bullet.Attacker
    local seat = IsValid(ply) and ply:IsPlayer() and ply:GetVehicle()
    local vehicle = IsValid(seat) and seat:GetParent()
    if not IsValid(vehicle) or not vehicle.LVS or not bullet.Dir then return end

    local handler, index = GetWeaponHandler(vehicle, seat)
    if not handler or index == 1 or HasTurret(vehicle, index) then return end

    local shot = vehicle:WorldToLocalAngles(bullet.Dir:Angle())
    local aim = vehicle:WorldToLocalAngles(handler:GetAimVector():Angle())
    local yawLeft, pitchLeft = math.AngleDifference(aim.y, shot.y), math.AngleDifference(aim.p, shot.p)

    local angle = GetLimitAngle(vehicle, handler, bullet.Src)

    if math.abs(yawLeft) < angle and math.abs(pitchLeft) < angle then
        stuckGuns[handler] = nil
        return
    end

    local id, now, stuck = GetLimitId(vehicle, handler, index), CurTime(), stuckGuns[handler]

    if not stuck or stuck.id ~= id or now - stuck.last > LIMIT_PAUSE
        or math.abs(math.AngleDifference(shot.y, stuck.yaw)) > LIMIT_STILL or math.abs(math.AngleDifference(shot.p, stuck.pitch)) > LIMIT_STILL then
        stuckGuns[handler] = { id = id, yaw = shot.y, pitch = shot.p, since = now, last = now }
        return
    end

    stuck.last = now
    if now - stuck.since < LIMIT_TIME then return end

    local limit = limits[id] or {}
    limits[id] = limit

    if yawLeft >= angle then limit.maxYaw = shot.y elseif yawLeft <= -angle then limit.minYaw = shot.y end
    if pitchLeft >= angle then limit.maxPitch = shot.p elseif pitchLeft <= -angle then limit.minPitch = shot.p end
end

hook.Add("Reforger.LVS_BulletFired", "Reforger.LVS_LearnLimits", LearnLimits)

-- Degrees from the known limits of the gun to the direction it needs, 0 inside of them.
local function GetLimitError(vehicle, handler, index, angles)
    local limit = limits[GetLimitId(vehicle, handler, index)]
    if not limit then return 0 end

    local wanted = vehicle:WorldToLocalAngles(angles)
    local yaw, pitch = math.NormalizeAngle(wanted.y), math.NormalizeAngle(wanted.p)

    return math.max(yaw - (limit.maxYaw or 180), (limit.minYaw or -180) - yaw, pitch - (limit.maxPitch or 180), (limit.minPitch or -180) - pitch, 0)
end

-- Degrees between the barrel and the direction it needs. Other guns shoot where the player looks, so they are always ready.
local function GetGunError(vehicle, handler, index, angles, hitPos)
    -- Pilots aim with the nose.
    if index == 1 and MOVEMENTS[vehicle:GetVehicleType()] == "air" then return GetAngleBetween(vehicle:GetAimVector(), angles:Forward()) end

    if HasSight(vehicle, index) then
        local muzzle = vehicle:GetAttachment(vehicle:LookupAttachment(vehicle.TurretBallisticsMuzzleAttachment))
        return muzzle and GetAngleBetween(muzzle.Ang:Forward(), (hitPos - muzzle.Pos):GetNormalized()) or 0
    end

    if not HasTurret(vehicle, index) then return GetLimitError(vehicle, handler, index, angles) end
    if vehicle.TurretFakeBarrel then return 0 end

    local wanted = vehicle:WorldToLocalAngles(angles)
    local pitch = math.AngleDifference(wanted.p, vehicle:GetTurretPitch())
    local yaw = math.AngleDifference(wanted.y, vehicle:GetTurretYaw())

    return math.max(math.abs(pitch), math.abs(yaw))
end

-- Machine guns of passengers on jeeps, half-tracks and in hulls of tanks shoot only to one side, LVS has no common place for it.
-- Returns degrees to the middle of the sector, 0 inside of it.
local function GetGunnerTurn(vehicle, seat, index, angles)
    local yaw

    if index == 3 and vehicle.TopGunnerInRange then
        if vehicle.GetTurretYaw then return 0, false end -- turns with the turret

        yaw = math.AngleDifference(angles.y, seat:GetAngles().y + 90) -- seats of LVS look to their left
        if math.abs(yaw) <= TOP_GUNNER_SECTOR then yaw = 0 end
    elseif vehicle.GunnerInRange then
        yaw = vehicle:GunnerInRange(angles:Forward()) and 0 or math.NormalizeAngle(vehicle:WorldToLocalAngles(angles).y)
    else
        return 0, false
    end

    return math.abs(yaw) >= MIN_HULL_TURN and yaw or 0, true
end

-- Tank destroyers turn the gun only a bit, the rest is done by the hull.
local function GetHullTurn(vehicle, seat, index, angles)
    if index ~= 1 and not HasTurret(vehicle, index) then return GetGunnerTurn(vehicle, seat, index, angles) end
    if not HasTurret(vehicle, index) or not vehicle.TurretYawMin or not vehicle.TurretYawMax then return 0, false end

    local yaw = math.NormalizeAngle(vehicle:WorldToLocalAngles(angles).y)
    return yaw - math.Clamp(yaw, vehicle.TurretYawMin, vehicle.TurretYawMax), true
end

local function GetBulletSpeed(vehicle, handler, index, hasSight)
    if hasSight then return vehicle.TurretBallisticsProjectileVelocity end

    local weapon = vehicle.WEAPONS[index] and vehicle.WEAPONS[index][handler:GetSelectedWeapon()]
    if weapon and HasIcon(weapon, MISSILES) then return MISSILE_SPEED + vehicle:GetVelocity():Length() end

    return USUAL_BULLET_SPEED
end

function LVSVehicle.GetAim(vehicle, ply, pos, velocity)
    local seat = ply:GetVehicle()
    local handler, index = GetWeaponHandler(vehicle, seat)
    if not handler then return end

    local eyePos = GetEyePos(vehicle, seat, handler, index)
    local hasSight = HasSight(vehicle, index)
    local time = pos:Distance(eyePos) / GetBulletSpeed(vehicle, handler, index, hasSight)
    local target = pos + velocity * time

    -- Some sights do not know that shells fall, then the player has to look higher.
    local higher = hasSight and target - physenv.GetGravity() * time ^ 2 or target
    local angles = ((vehicle.TurretBallisticsPredicted and target or higher) - eyePos):Angle()

    return angles, GetGunError(vehicle, handler, index, angles, higher), GetHullTurn(vehicle, seat, index, angles)
end

-- Eye angles are set relative to the seat. But with mouse aim and in some vehicles LVS takes them as world angles.
local function IsWorldView(vehicle, ply, seat)
    local handler = GetWeaponHandler(vehicle, seat)
    if not handler then return false end

    local aim, eyes = handler:GetAimVector(), ply:EyeAngles()
    return seat:WorldToLocalAngles(eyes):Forward():Dot(aim) > eyes:Forward():Dot(aim) + 0.0001
end

function LVSVehicle.LookAt(vehicle, ply, angles)
    local seat = ply:GetVehicle()
    local view = IsWorldView(vehicle, ply, seat) and angles or seat:WorldToLocalAngles(angles)

    view = Angle(view.p, view.y, 0)
    SetView(ply, view)

    return view
end

-- ZOOM only for turrets with a sight, some machine guns shoot in another direction with it.
function LVSVehicle.PressFire(vehicle, ply, isPressed)
    local _, index = GetWeaponHandler(vehicle, ply:GetVehicle())

    ply:lvsSetInput("ZOOM", index ~= nil and HasSight(vehicle, index))
    ply:lvsSetInput("ATTACK", isPressed)
end

-- Stations

local services, nextServices = {}, 0

function LVSVehicle.GetServices(vehicle)
    if CurTime() >= nextServices then
        services, nextServices = {}, CurTime() + SERVICES_TIME

        for class, kind in pairs(SERVICES) do
            for _, ent in ipairs(ents.FindByClass(class)) do
                table.insert(services, {
                    ent = ent, pos = kind.isAir and ent:WorldSpaceCenter() or ent:GetPos(),
                    isAir = kind.isAir or false, hasRepair = kind.hasRepair or false, hasAmmo = kind.hasAmmo or false
                })
            end
        end
    end

    return services
end

-- The strongest guns of a seat are its main ones.
local function IsMainEmpty(weapons)
    local best, isEmpty = -1, false

    for _, weapon in ipairs(weapons) do
        if weapon.Ammo and weapon.Ammo > 0 and IsGun(weapon) then
            local power, hasAmmo = GetPower(weapon), (weapon._CurAmmo or weapon.Ammo) > 0

            if power > best then
                best, isEmpty = power, not hasAmmo
            elseif power == best and hasAmmo then
                isEmpty = false
            end
        end
    end

    return isEmpty
end

function LVSVehicle.NeedsAmmo(vehicle)
    for _, weapons in pairs(vehicle.WEAPONS or {}) do
        if IsMainEmpty(weapons) then return true end
    end

    return false
end

-- Supplies

-- Engines, armor, wheels and the vehicle itself have the same health functions.
local function RestoreHealth(ent, part)
    if not IsValid(ent) or not ent.GetHP or not ent.GetMaxHP or not ent.SetHP then return false end

    local health, max = ent:GetHP(), ent:GetMaxHP()
    if health >= max then return false end

    ent:SetHP(math.min(health + max * part, max))

    return true
end

local function IsBroken(ent)
    return ent.GetDestroyed ~= nil and ent:GetDestroyed()
end

local function RestorePart(ent, part)
    if not IsValid(ent) then return false end

    local isRepaired = RestoreHealth(ent, part)
    if not IsBroken(ent) or not ent.SetDestroyed then return isRepaired end

    ent:SetDestroyed(false)

    return true
end

-- Armor covers tracks and turrets too, they work again when OnRepaired is called.
local function RestoreArmor(vehicle, part)
    local isRepaired = false

    for _, armor in pairs(vehicle.GetCrosshairFilterEnts and vehicle:GetCrosshairFilterEnts() or {}) do
        if IsValid(armor) and armor:GetClass() == "lvs_armor" and RestorePart(armor, part) then
            isRepaired = true
            if armor:GetHP() >= armor:GetMaxHP() and armor.OnRepaired then armor:OnRepaired() end
        end
    end

    return isRepaired
end

local function RestoreEngines(vehicle, part)
    local isRepaired = vehicle.GetEngine ~= nil and RestorePart(vehicle:GetEngine(), part)

    for _, engine in pairs(vehicle.GetEngines and vehicle:GetEngines() or {}) do
        if RestorePart(engine, part) then isRepaired = true end
    end

    return isRepaired
end

local function IsWheelBroken(wheel)
    return IsBroken(wheel) or wheel.IsTireDestroyed ~= nil and wheel:IsTireDestroyed()
end

local function FixWheel(wheel)
    if not IsValid(wheel) then return false end

    local isRepaired = RestoreHealth(wheel, 1)
    if not IsWheelBroken(wheel) then return isRepaired end

    if wheel.Repair then wheel:Repair() end
    if wheel.RepairTire then wheel:RepairTire() end

    return true
end

-- What waits for full health: wheels, the burning fuel tank and rotors.
local function FinishRepair(vehicle)
    local isRepaired = false

    for _, wheel in pairs(vehicle.GetWheels and vehicle:GetWheels() or {}) do
        if FixWheel(wheel) then isRepaired = true end
    end

    local tank = vehicle.GetFuelTank and vehicle:GetFuelTank()
    if IsValid(tank) and tank.ExtinguishAndRepair and (IsBroken(tank) or tank:GetHP() < tank:GetMaxHP()) then
        tank:ExtinguishAndRepair()
        isRepaired = true
    end

    Reforger.Rotors.RepairRotors(vehicle)

    return isRepaired
end

function LVSVehicle.Repair(vehicle, part)
    if LVSVehicle.IsDestroyed(vehicle) then return false end

    local isHull = RestoreHealth(vehicle, part)
    local isArmor = RestoreArmor(vehicle, part)
    local isEngine = RestoreEngines(vehicle, part)
    local isRepaired = isHull or isArmor or isEngine

    if vehicle:GetHP() < vehicle:GetMaxHP() then return isRepaired end

    return FinishRepair(vehicle) or isRepaired
end

local function SyncAmmo(vehicle)
    if vehicle.SetNWAmmo then vehicle:SetNWAmmo(vehicle:GetAmmo()) end

    for _, pod in pairs(vehicle:GetPassengerSeats()) do
        local handler = IsValid(pod) and pod.lvsGetWeapon and pod:lvsGetWeapon()
        if IsValid(handler) then handler:SetNWAmmo(handler:GetAmmo()) end
    end
end

function LVSVehicle.Rearm(vehicle, part)
    local isAdded = false

    for _, weapons in pairs(vehicle.WEAPONS or {}) do
        for _, weapon in pairs(weapons) do
            local max = weapon.Ammo or -1
            local ammo = weapon._CurAmmo or max

            if max > 0 and ammo < max then
                weapon._CurAmmo = math.min(ammo + Reforger.Vehicle.TakeAmmoStep(weapon, max, part), max)
                isAdded = true
            end
        end
    end

    if isAdded then SyncAmmo(vehicle) end

    return isAdded
end

local function GetTank(vehicle)
    local tank = vehicle.GetFuelTank and vehicle:GetFuelTank()
    if IsValid(tank) and tank.GetFuel and tank.SetFuel then return tank end
end

-- The tank of LVS holds from 0 to 1.
function LVSVehicle.GetFuel(vehicle)
    local tank = GetTank(vehicle)
    if tank then return math.Clamp(tank:GetFuel(), 0, 1) end
end

function LVSVehicle.Refuel(vehicle, part)
    local tank = GetTank(vehicle)
    if not tank or tank:GetFuel() >= 1 then return false end

    tank:SetFuel(math.min(tank:GetFuel() + part, 1))
    if tank:GetFuel() >= 1 and vehicle.OnRefueled then vehicle:OnRefueled() end

    return true
end

-- Teams

function LVSVehicle.GetPlayerTeam(ply)
    return ply.lvsGetAITeam and ply:lvsGetAITeam() or nil
end

function LVSVehicle.SetPlayerTeam(ply, number)
    if ply.lvsSetAITeam then ply:lvsSetAITeam(number) end
end

function LVSVehicle.GetVehicleTeam(vehicle)
    return vehicle:GetAITEAM()
end

-- AI of LVS looks at the team of the vehicle, not at the team of the driver.
function LVSVehicle.SetVehicleTeam(vehicle, number)
    if vehicle:GetAITEAM() ~= number then vehicle:SetAITEAM(number) end
end

-- Spawning

local function IsLVSClass(class)
    return LVS ~= nil and scripted_ents.IsBasedOn(class, "lvs_base")
end

-- Same offsets as in ENT:SpawnFunction. ForwardAngle: models of LVS may look to any side.
function LVSVehicle.Create(class, pos, ang)
    if not IsLVSClass(class) then return end

    local vehicle = ents.Create(class)
    if not IsValid(vehicle) then return end

    local forward = vehicle.ForwardAngle or angle_zero
    vehicle:SetPos(pos + vector_up * (vehicle.SpawnNormalOffset or 0))
    vehicle:SetAngles(Angle(0, ang.y - forward.y, 0))
    vehicle:Spawn()
    vehicle:Activate()

    return vehicle
end

-- GetVehicleType of LVS returns a constant, so it is asked without an entity.
local function GetClassKind(class)
    local getKind = scripted_ents.GetMember(class, "GetVehicleType")
    if not getKind then return "undefined" end

    local isFine, kind = pcall(getKind, scripted_ents.GetStored(class).t)
    return isFine and kind or "undefined"
end

function LVSVehicle.GetSpawnable()
    local spawnable = {}

    for class in pairs(scripted_ents.GetList()) do
        if IsLVSClass(class) and scripted_ents.GetMember(class, "Spawnable") then
            local name = scripted_ents.GetMember(class, "PrintName") or class
            table.insert(spawnable, { class = class, name = name, kind = GetClassKind(class) })
        end
    end

    return spawnable
end

Reforger.Vehicle.AddAdapter(Reforger.VehicleBases.LVS, LVSVehicle)
