-- Modular FWD Parallel / Mild / Series Hybrid Energy Management Controller for Ibishu Pessima
-- Supports all modular universal_hybrid_motor variants!
-- Modes (switch with Ctrl+Q):
--   comfort : Pure EV at light/calm throttle (<38%) & <58 km/h; returns cleanly to EV when easing off; partial EV assist with ICE
--   sport   : ICE awake + 100% combined electric assist + smooth FWD traction control
--   off     : ICE awake + 100% combined electric assist + traction control OFF

local M = {}
M.type = "auxiliary"

local min = math.min
local max = math.max
local abs = math.abs
local clamp = clamp

local mainEngine = nil
local gearbox = nil
local hybridMotor = nil
local hybridBattery = nil

local driveMode = "comfort"
local electricAssistLimit = 0.50
local tcEnabled = true
local iceRequested = false
local lowLoadTimer = 0
local lowSocCharging = false
local seriesGenActive = false
local electricSmoother = nil
local regenSmoother = nil

local motorMeta = {
  label = "Standard",
  hybridType = "parallel",
  maxRegenTorque = 150,
  generatorPowerKW = 55,
  comfortAssistLimit = 0.50,
  sportAssistLimit = 1.00
}

local function wakeICE()
  if not mainEngine then return end
  if mainEngine.ignitionCoef == 0 then
    mainEngine:setIgnition(1)
  end
  if (mainEngine.outputAV1 or 0) < (mainEngine.idleAV or 80) * 0.88 then
    mainEngine.outputAV1 = max(mainEngine.outputAV1 or 0, (mainEngine.idleAV or 85) * 0.96)
    mainEngine.starterThrottleKillCoef = 1
    mainEngine.starterEngagedCoef = 0
    mainEngine.isStalled = false
  end
end

local function sleepICE()
  if not mainEngine then return end
  if mainEngine.ignitionCoef > 0 then
    mainEngine:setIgnition(0)
  end
end

local function updateFixedStep(dt)
  if not hybridMotor then return end

  local keyIgnitionOn = (electrics.values.ignitionLevel or 2) >= 2
  if not keyIgnitionOn then
    hybridMotor.electricThrottle = 0
    hybridMotor.regenTorqueCmd = 0
    hybridMotor.generatorChargeKW = 0
    return
  end

  local throttle = electrics.values.throttle or 0
  local brakeInput = electrics.values.brake_input or 0
  local throttleInput = electrics.values.throttle_input or 0
  local speedMS = abs(electrics.values.wheelspeed or 0)
  local speedKmh = speedMS * 3.6
  local gearIdx = (gearbox and gearbox.gearIndex) or 0
  local gbMode = (gearbox and gearbox.mode) or ""
  local soc = (hybridBattery and hybridBattery.energyCapacity > 0) and (hybridBattery.storedEnergy / hybridBattery.energyCapacity) or 0

  if soc < 0.14 then
    lowSocCharging = true
  elseif soc > 0.30 then
    lowSocCharging = false
  end

  local hType = motorMeta.hybridType or "parallel"

  if hType == "mild" then
    iceRequested = true
    lowLoadTimer = 0
  elseif hType == "series" then
    local startSoc = (driveMode == "comfort") and 0.40 or 0.72
    local stopSoc = (driveMode == "comfort") and 0.80 or 0.90
    if soc < startSoc then
      seriesGenActive = true
    elseif soc > stopSoc then
      seriesGenActive = false
    end
    iceRequested = seriesGenActive
    lowLoadTimer = 0
  else
    if driveMode == "sport" or driveMode == "off" then
      iceRequested = true
      lowLoadTimer = 0
    else
      local needsICE = (soc <= 0.12) or lowSocCharging or (throttle >= 0.38) or (speedKmh >= 58)
      local canSleepEV = (soc >= 0.15) and (not lowSocCharging) and (throttle < 0.30) and (speedKmh < 56)

      if needsICE then
        iceRequested = true
        lowLoadTimer = 0
      elseif canSleepEV then
        local requiredTime = (throttle < 0.06) and 0.45 or 0.85
        lowLoadTimer = lowLoadTimer + dt
        if lowLoadTimer >= requiredTime then
          iceRequested = false
        end
      else
        lowLoadTimer = 0
      end
    end
  end

  if iceRequested then
    wakeICE()
  else
    sleepICE()
  end

  if hType == "series" and seriesGenActive and mainEngine and hybridBattery and hybridBattery.storedEnergy < hybridBattery.energyCapacity then
    local engAV = abs(mainEngine.outputAV1 or 0)
    if engAV > 35 then
      local rpmFactor = clamp(engAV / 260, 0.35, 1.25)
      local genWatts = (motorMeta.generatorPowerKW or 55) * 1000 * rpmFactor
      hybridBattery.storedEnergy = min(hybridBattery.energyCapacity, hybridBattery.storedEnergy + genWatts * dt)
    end
  end

  local dir = 0
  if gbMode == "park" or gbMode == "neutral" then
    dir = 0
  elseif gbMode == "reverse" or gearIdx < 0 then
    dir = -1
  elseif gbMode == "drive" or gearIdx > 0 then
    dir = 1
  end

  local targetElecThrottle = 0
  local targetRegen = 0
  local targetGenKW = 0
  local brakeOverride = (brakeInput > 0.05 and throttleInput > 0.05)

  if dir ~= 0 and (not brakeOverride) and throttle > 0.015 and soc > 0.02 then
    if hType == "series" then
      local limit = (driveMode == "comfort") and motorMeta.comfortAssistLimit or motorMeta.sportAssistLimit
      targetElecThrottle = dir * throttle * limit
    elseif (not iceRequested) and hType == "parallel" then
      local evCmd = min(0.80, throttle * 1.65)
      targetElecThrottle = dir * evCmd
    else
      local limit = (driveMode == "comfort") and motorMeta.comfortAssistLimit or motorMeta.sportAssistLimit
      targetElecThrottle = dir * throttle * limit
    end

    if tcEnabled and speedMS > 0.5 then
      local wheelSlip = abs((hybridMotor.outputAV1 or 0) / 4.23 * 0.313) - speedMS
      if wheelSlip > 1.8 then
        local trim = max(0.25, 1 - (wheelSlip - 1.8) * 0.22)
        targetElecThrottle = targetElecThrottle * trim
      end
    end
  else
    if speedKmh > 4 and soc < 0.995 and gbMode ~= "park" then
      if brakeInput > 0.03 and throttle < 0.02 then
        targetRegen = min(motorMeta.maxRegenTorque, 20 + brakeInput * (motorMeta.maxRegenTorque - 20))
      elseif throttle < 0.02 and dir ~= 0 then
        targetRegen = (hType == "mild") and 10 or 18
      end
    end
  end

  if hType ~= "series" and lowSocCharging and iceRequested and throttle < 0.65 and speedKmh > 15 and targetRegen == 0 and gbMode ~= "park" then
    targetGenKW = (hType == "mild") and 8 or 14
  end

  hybridMotor.electricThrottle = electricSmoother:getUncapped(targetElecThrottle, dt)
  hybridMotor.regenTorqueCmd = regenSmoother:getUncapped(targetRegen, dt)
  hybridMotor.generatorChargeKW = targetGenKW

  electrics.values.hybridEVActive = (hType == "series" or not iceRequested) and 1 or 0
  electrics.values.hybridAssistRatio = electricAssistLimit
end

local function setParameters(parameters)
  if not parameters then return end
  if parameters.driveMode then
    driveMode = parameters.driveMode
  end
  if parameters.electricAssistLimit ~= nil then
    electricAssistLimit = parameters.electricAssistLimit
  end
  if parameters.tcEnabled ~= nil then
    tcEnabled = parameters.tcEnabled
  end

  if driveMode == "comfort" then
    guihooks.message(string.format("Hybrid (%s): COMFORT", motorMeta.label), 4, "vehicle.hybrid.mode")
  elseif driveMode == "sport" then
    guihooks.message(string.format("Hybrid (%s): SPORT (100%% Eletrico)", motorMeta.label), 4, "vehicle.hybrid.mode")
  elseif driveMode == "off" then
    guihooks.message(string.format("Hybrid (%s): TC OFF (100%% Combinado)", motorMeta.label), 4, "vehicle.hybrid.mode")
  end
end

local function reset()
  mainEngine = powertrain.getDevice("mainEngine")
  gearbox = powertrain.getDevice("gearbox")
  hybridMotor = powertrain.getDevice("hybridMotor")
  hybridBattery = energyStorage.getStorage("hybridBattery")

  local mdata = v.data and v.data.universalHybridMotor
  if mdata then
    motorMeta.label = mdata.label or "Standard"
    if mdata.hybridTypeCode ~= nil then
      local code = math.floor(mdata.hybridTypeCode + 0.5)
      if code == 1 then motorMeta.hybridType = "mild"
      elseif code == 2 then motorMeta.hybridType = "series"
      else motorMeta.hybridType = "parallel" end
    else
      motorMeta.hybridType = mdata.hybridType or "parallel"
    end
    motorMeta.maxRegenTorque = mdata.maxRegenTorque or 150
    motorMeta.generatorPowerKW = mdata.generatorPowerKW or 55
    if mdata.comfortAssistPct ~= nil then
      motorMeta.comfortAssistLimit = clamp(mdata.comfortAssistPct * 0.01, 0.10, 1.00)
    else
      motorMeta.comfortAssistLimit = mdata.comfortAssistLimit or 0.50
    end
    motorMeta.sportAssistLimit = mdata.sportAssistLimit or 1.00
  end

  if motorMeta.hybridType == "mild" then
    iceRequested = true
  elseif motorMeta.hybridType == "series" then
    iceRequested = false
  else
    iceRequested = (driveMode ~= "comfort")
  end

  lowLoadTimer = 0
  lowSocCharging = false
  seriesGenActive = false
  if electricSmoother then electricSmoother:reset() end
  if regenSmoother then regenSmoother:reset() end
  if not iceRequested and mainEngine then
    sleepICE()
  end
end

local function init(jbeamData)
  electricSmoother = newTemporalSmoothing(6, 10)
  regenSmoother = newTemporalSmoothing(80, 160)
  driveMode = (jbeamData and jbeamData.defaultMode) or "comfort"
  electricAssistLimit = (jbeamData and jbeamData.defaultAssistLimit) or 0.50
  tcEnabled = true
  reset()
end

M.init = init
M.reset = reset
M.updateFixedStep = updateFixedStep
M.setParameters = setParameters

return M
