-- LVS for Reforger.Vehicle, what every function means is written in sv_reforger_vehicles.lua

local LVSVehicle = {}

local KEYS = {
    "CAR_THROTTLE", "CAR_THROTTLE_MOD", "CAR_BRAKE", "CAR_STEER_LEFT", "CAR_STEER_RIGHT", "CAR_HANDBRAKE", "ENGINE"
}

local ENGINE_PRESS_TIME, ENGINE_PRESS_INTERVAL = 0.2, 0.8 -- bikes have a kick starter and need several attempts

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

-- Same checks as ENT:IsEngineStartAllowed, but without its sounds.
function LVSVehicle.CanDrive(vehicle, ply)
    if vehicle.NotExploded or vehicle:IsDestroyed() then return false end
    if vehicle:WaterLevel() > vehicle.WaterLevelPreventStart then return false end

    local engine = vehicle:GetEngine()
    if IsValid(engine) and engine:GetDestroyed() then return false end

    local tank = vehicle:GetFuelTank()
    if IsValid(tank) and tank:GetFuel() <= 0 then return false end

    return hook.Run("LVS.CanPlayerDrive", ply, vehicle) ~= false
end

function LVSVehicle.IsEngineOn(vehicle)
    return vehicle:GetEngineActive()
end

function LVSVehicle.UseAutomaticGear(vehicle)
    if vehicle:IsManualTransmission() then vehicle:DisableManualTransmission() end
end

-- LVS toggles the engine when the key goes down, so it is pressed again and again until the engine works.
local function IsEngineKeyDown(vehicle)
    if vehicle:GetEngineActive() then return false end
    return CurTime() % ENGINE_PRESS_INTERVAL < ENGINE_PRESS_TIME
end

-- The same key brakes and drives backwards, LVS turns the reverse gear on below 50 units/s.
function LVSVehicle.PressKeys(vehicle, ply, controls)
    local maxSteer = math.max(vehicle:GetMaxSteerAngle(), 1)
    local steer = vehicle:GetSteer() / maxSteer
    local wanted = controls.steer or 0

    -- Keys know only left and right, so they are released when the wheels are turned enough.
    ply:lvsSetInput("CAR_STEER_RIGHT", wanted > 0.05 and steer < wanted)
    ply:lvsSetInput("CAR_STEER_LEFT", wanted < -0.05 and steer > wanted)
    ply:lvsSetInput("CAR_THROTTLE", controls.throttle == true)
    ply:lvsSetInput("CAR_THROTTLE_MOD", controls.boost == true)
    ply:lvsSetInput("CAR_BRAKE", controls.brake == true or controls.reverse == true)
    ply:lvsSetInput("CAR_HANDBRAKE", controls.handbrake == true)
    ply:lvsSetInput("ENGINE", IsEngineKeyDown(vehicle))
end

function LVSVehicle.ReleaseKeys(ply)
    if not ply.lvsSetInput then return end
    for _, key in ipairs(KEYS) do ply:lvsSetInput(key, false) end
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

Reforger.Vehicle.AddAdapter(Reforger.VehicleBases.LVS, LVSVehicle)
