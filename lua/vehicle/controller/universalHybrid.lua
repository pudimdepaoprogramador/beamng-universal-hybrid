-- Universal Parallel Hybrid System Controller for BeamNG.drive
-- Works on ANY vehicle (FWD, RWD, AWD, 4x4), ANY engine (Gas/Diesel), ANY gearbox (Auto/Manual/DCT/CVT)!
-- Injects real electric drive & regenerative braking torque directly onto gearbox.outputTorque1
-- (i.e. right BEFORE the front diff on FWD, rear diff on RWD, or center diff/transfer case on AWD/4x4).
-- Modular motor specs are read from v.data.universalHybridMotor (universal_hybrid_motor slot).

local M = {}
M.type = "auxiliary"

local min = math.min
local max = math.max
local abs = math.abs
local clamp = clamp
local avToRPM = 9.549296596425384

local function sign(x)
  if x > 0 then return 1 elseif x < 0 then return -1 else return 0 end
end

local mainEngine = nil
local gearbox = nil
local hybridBattery = nil
local driveModesCtrl = nil

-- Modular motor specs (overridden by universal_hybrid_motor slot)
local motorSpec = {
  maxMotorTorque = 240,
  maxMotorPowerKW = 115,
  maxMotorRPM = 18500,
  maxRegenTorque = 150,
  maxRegenPowerKW = 90,
  electricalEfficiency = 0.92,
  regenEfficiency = 0.85,
  targetWheelRatio = 9.0,
  comfortAssistLimit = 0.50,
  sportAssistLimit = 1.00,
  evPureOnly = false
}

-- Runtime state
local electricShaftRatio = 2.2
local downstreamRatio = 3.8
local driveMode = "comfort" -- "comfort" | "sport" | "off"
local manualModeOverride = nil
local evMaxSpeedKmh = 58
local evThrottleThresh = 0.38
local iceRequested = false
local lowLoadTimer = 0
local lowSocCharging = false
local targetElecThrottle = 0
local targetRegen = 0
local targetGenKW = 0
local smoothElecThrottle = 0
local smoothRegen = 0
local electricSmoother = nil
local regenSmoother = nil
local currentMotorRPM = 0
local currentPowerKW = 0
local currentMotorLoad = 0
local hookActive = false
local lastSyncedDseMode = nil

-- FMOD Electric Motor Engine Sound state
local engineSoundID = nil
local soundRPMSmoother = nil
local soundLoadSmoother = nil
local soundMinLoadMix = 0.0
local soundMaxLoadMix = 1.0
local fundamentalFreqCoef = 0.0066
local soundBaseVolume = 1.0

local function initSound()
  local soundCfg = v.data and v.data.hybridMotorSoundConfig
  if soundCfg and soundCfg.disabled then
    engineSoundID = nil
    return
  end
  soundCfg = soundCfg or {
    sampleName = "ElectricMotor_02",
    mainGain = -2,
    onLoadGain = 1.0,
    offLoadGain = 0.45,
    lowCutFreq = 40,
    highCutFreq = 12000,
    eqLowFreq = 450,
    eqLowGain = 1,
    eqLowWidth = 0.3,
    eqHighFreq = 2600,
    eqHighGain = 6,
    eqHighWidth = 0.4,
    eqFundamentalGain = 4,
    eqFundamentalWidth = 1.0,
    fundamentalFrequencyRPMCoef = 0.0066,
    minLoadMix = 0.0,
    maxLoadMix = 1.0,
    volumeCoef = 1.0,
    muffled = 0.35
  }

  local sampleName = soundCfg.sampleName or "ElectricMotor_02"
  local sampleFolder = soundCfg.sampleFolder or "art/sound/blends/"
  local samplePath = sampleFolder .. sampleName .. ".sfxBlend2D.json"
  local nodeID = (v.data.refNodes and v.data.refNodes[0] and v.data.refNodes[0].ref) or 0

  if not engineSoundID then
    local ok, sid = pcall(function() return powertrain.getEngineSoundID() end)
    if not ok or not sid then return end
    engineSoundID = sid
  end

  soundRPMSmoother = newTemporalSmoothingNonLinear(soundCfg.rpmSmootherInRate or 18, soundCfg.rpmSmootherOutRate or 28)
  soundLoadSmoother = newTemporalSmoothingNonLinear(soundCfg.loadSmootherInRate or 22, soundCfg.loadSmootherOutRate or 22)
  soundMinLoadMix = soundCfg.minLoadMix or 0.0
  soundMaxLoadMix = soundCfg.maxLoadMix or 1.0
  fundamentalFreqCoef = soundCfg.fundamentalFrequencyRPMCoef or 0.0066
  soundBaseVolume = soundCfg.volumeCoef or 1.0

  local offLoadGain = soundCfg.offLoadGain or 0.45
  local onLoadGain = soundCfg.onLoadGain or 1.0
  obj:queueGameEngineLua(string.format("core_sounds.initEngineSound(%d,%d,%q,%s,%f,%f)", objectId, engineSoundID, samplePath, serialize({nodeID}), offLoadGain, onLoadGain))

  local params = {
    main_gain = soundCfg.mainGain or -2,
    eq_a_freq = sounds.hzToFMODHz(soundCfg.lowCutFreq or 40),
    eq_b_freq = sounds.hzToFMODHz(soundCfg.highCutFreq or 12000),
    eq_c_freq = sounds.hzToFMODHz(soundCfg.eqLowFreq or 450),
    eq_c_gain = soundCfg.eqLowGain or 1,
    eq_c_reso = soundCfg.eqLowWidth or 0.3,
    eq_d_freq = sounds.hzToFMODHz(soundCfg.eqHighFreq or 2600),
    eq_d_gain = soundCfg.eqHighGain or 6,
    eq_d_reso = soundCfg.eqHighWidth or 0.4,
    eq_e_gain = soundCfg.eqFundamentalGain or 4,
    eq_e_reso = soundCfg.eqFundamentalWidth or 1.0,
    onLoadGain = onLoadGain,
    offLoadGain = offLoadGain,
    muffled = soundCfg.muffled or 0.35
  }
  obj:queueGameEngineLua(string.format("core_sounds.setEngineSoundParameterList(%d,%d,%s)", objectId, engineSoundID, serialize(params)))
end

local function wakeICE()
  if not mainEngine or not mainEngine.setIgnition then return end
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
  if not mainEngine or not mainEngine.setIgnition then return end
  if mainEngine.ignitionCoef and mainEngine.ignitionCoef > 0 then
    mainEngine:setIgnition(0)
  end
end

-- Called directly inside gearbox.torqueUpdate (2000 Hz physics loop)
-- Injects electric drive / regen torque right onto gearbox.outputTorque1
-- (before front diff on FWD, rear diff on RWD, or center diff/transfercase on AWD/4x4)
local function computeHybridShaftTorque(gbDev, dt)
  local outputAV = gbDev.outputAV1 or 0
  local motorAV = outputAV * electricShaftRatio
  local absAV = abs(motorAV)
  currentMotorRPM = absAV * avToRPM

  local battery = hybridBattery
  local hasEnergy = battery and (battery.storedEnergy > 100)
  local canStore = battery and (battery.storedEnergy < battery.energyCapacity)

  local maxTorqueAtAV = motorSpec.maxMotorTorque
  if absAV > 1 then
    maxTorqueAtAV = min(motorSpec.maxMotorTorque, (motorSpec.maxMotorPowerKW * 1000) / absAV)
  end
  if currentMotorRPM > motorSpec.maxMotorRPM then
    local fade = max(0, 1 - (currentMotorRPM - motorSpec.maxMotorRPM) / 1000)
    maxTorqueAtAV = maxTorqueAtAV * fade
  end

  local shaftTorque = 0
  local powerW = 0
  local loadNorm = 0

  if hasEnergy and abs(smoothElecThrottle) > 0.001 then
    local motorTorque = maxTorqueAtAV * smoothElecThrottle
    shaftTorque = motorTorque * electricShaftRatio
    local mechPower = abs(motorTorque * motorAV)
    local copperLoss = abs(motorTorque) * 18.0
    local elecPower = (mechPower + copperLoss) / motorSpec.electricalEfficiency
    powerW = elecPower
    loadNorm = min(1, abs(smoothElecThrottle))
    battery.storedEnergy = max(0, battery.storedEnergy - elecPower * dt)
  elseif canStore and smoothRegen > 0.001 and absAV > 15 then
    local fadeLowSpeed = min(1, (absAV - 15) / 60)
    local maxRegenAtAV = min(motorSpec.maxRegenTorque, (motorSpec.maxRegenPowerKW * 1000) / absAV)
    local regenMotorTorque = min(smoothRegen, maxRegenAtAV) * fadeLowSpeed
    shaftTorque = -sign(outputAV) * regenMotorTorque * electricShaftRatio
    local regenPower = regenMotorTorque * absAV * motorSpec.regenEfficiency
    powerW = -regenPower
    loadNorm = min(0.85, regenMotorTorque / max(1, motorSpec.maxRegenTorque) * 0.75)
    battery.storedEnergy = min(battery.energyCapacity, battery.storedEnergy + regenPower * dt)
  elseif canStore and targetGenKW > 0.1 and absAV > 25 then
    local genPowerW = targetGenKW * 1000
    local dragMotorTorque = min(45, genPowerW / absAV)
    shaftTorque = -sign(outputAV) * dragMotorTorque * electricShaftRatio
    local gainedW = dragMotorTorque * absAV * 0.85
    powerW = -gainedW
    loadNorm = 0.25
    battery.storedEnergy = min(battery.energyCapacity, battery.storedEnergy + gainedW * dt)
  end

  currentPowerKW = powerW * 0.001
  currentMotorLoad = loadNorm
  return shaftTorque
end

local function installPowertrainHook()
  hookActive = false
  -- Avoid double-hooking if vehicle already has a dedicated hybridMotorShaft device
  if powertrain.getDevice("hybridMotor") then
    return
  end
  if not gearbox then return end

  -- Auto-calculate downstream final drive ratio (diff / transfer case) so motor RPM fits ANY vehicle
  downstreamRatio = 3.8
  if gearbox.children and gearbox.children[1] and gearbox.children[1].cumulativeGearRatio then
    local cr = abs(gearbox.children[1].cumulativeGearRatio)
    if cr > 0.5 and cr < 20 then
      downstreamRatio = cr
    end
  end
  electricShaftRatio = clamp(motorSpec.targetWheelRatio / downstreamRatio, 1.0, 4.5)

  if not gearbox._uhWrapped then
    local origTorqueUpdate = gearbox.torqueUpdate
    gearbox._uhOrigTorqueUpdate = origTorqueUpdate
    gearbox._uhWrapped = true
    gearbox.torqueUpdate = function(dev, dt)
      origTorqueUpdate(dev, dt)
      if hookActive then
        dev.outputTorque1 = (dev.outputTorque1 or 0) + computeHybridShaftTorque(dev, dt)
      end
    end
  end
  hookActive = true
end

local function syncDriveModeFromVehicle()
  if manualModeOverride then
    driveMode = manualModeOverride
    return
  end
  if driveModesCtrl and driveModesCtrl.getCurrentDriveModeKey then
    local key = tostring(driveModesCtrl.getCurrentDriveModeKey() or ""):lower()
    if key ~= lastSyncedDseMode then
      lastSyncedDseMode = key
      if key:find("off") or key:find("drift") then
        driveMode = "off"
        guihooks.message("Universal Hybrid: TC OFF (100% Combinado)", 3, "vehicle.universalHybrid.mode")
      elseif key:find("sport") or key:find("track") or key:find("race") or key:find("savage") or key:find("corsa") or key:find("tt") or key:find("rally") or key:find("baja") then
        driveMode = "sport"
        guihooks.message("Universal Hybrid: SPORT (100% Eletrico + Combustao)", 3, "vehicle.universalHybrid.mode")
      else
        driveMode = "comfort"
        guihooks.message("Universal Hybrid: COMFORT (EV urbano + 50% assist)", 3, "vehicle.universalHybrid.mode")
      end
    end
  end
end

local function cycleHybridMode()
  if driveMode == "comfort" then
    manualModeOverride = "sport"
    driveMode = "sport"
    guihooks.message("Universal Hybrid: SPORT (100% Combustao + 100% Eletrico)", 4, "vehicle.universalHybrid.mode")
  elseif driveMode == "sport" then
    manualModeOverride = "off"
    driveMode = "off"
    guihooks.message("Universal Hybrid: TC OFF (100% Combinado sem corte de tracao)", 4, "vehicle.universalHybrid.mode")
  else
    manualModeOverride = "comfort"
    driveMode = "comfort"
    guihooks.message("Universal Hybrid: COMFORT (Modo EV urbano + 50% assist)", 4, "vehicle.universalHybrid.mode")
  end
end

local function updateFixedStep(dt)
  if not hookActive then return end

  syncDriveModeFromVehicle()

  local keyIgnitionOn = (electrics.values.ignitionLevel or 2) >= 2
  if not keyIgnitionOn then
    smoothElecThrottle = 0
    smoothRegen = 0
    targetGenKW = 0
    return
  end

  local throttle = electrics.values.throttle or 0
  local brakeInput = electrics.values.brake_input or 0
  local throttleInput = electrics.values.throttle_input or 0
  local speedMS = abs(electrics.values.wheelspeed or 0)
  local speedKmh = speedMS * 3.6
  local gearIdx = (gearbox and gearbox.gearIndex) or 0
  local soc = (hybridBattery and hybridBattery.energyCapacity > 0) and (hybridBattery.storedEnergy / hybridBattery.energyCapacity) or 0

  if soc < 0.14 then
    lowSocCharging = true
  elseif soc > 0.30 then
    lowSocCharging = false
  end

  -- Determine ICE ON/OFF state
  if driveMode == "sport" or driveMode == "off" then
    iceRequested = true
    lowLoadTimer = 0
  else
    local needsICE = (soc <= 0.12) or lowSocCharging or (throttle >= evThrottleThresh) or (speedKmh >= evMaxSpeedKmh)
    local canSleepEV = (soc >= 0.15) and (not lowSocCharging) and (throttle < (evThrottleThresh * 0.80)) and (speedKmh < (evMaxSpeedKmh - 2))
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

  if iceRequested then
    wakeICE()
  else
    sleepICE()
  end

  local dir = 0
  if gearIdx > 0 then dir = 1
  elseif gearIdx < 0 then dir = -1 end

  targetElecThrottle = 0
  targetRegen = 0
  targetGenKW = 0
  local brakeOverride = (brakeInput > 0.05 and throttleInput > 0.05)

  if dir ~= 0 and (not brakeOverride) and throttle > 0.015 and soc > 0.02 then
    if not iceRequested then
      local evCmd = min(0.80, throttle * 1.65)
      targetElecThrottle = dir * evCmd
    else
      local limit = (driveMode == "comfort") and motorSpec.comfortAssistLimit or motorSpec.sportAssistLimit
      targetElecThrottle = dir * throttle * limit
    end
  else
    if speedKmh > 4 and soc < 0.995 then
      if brakeInput > 0.03 and throttle < 0.02 then
        targetRegen = min(motorSpec.maxRegenTorque, 20 + brakeInput * (motorSpec.maxRegenTorque - 20))
      elseif throttle < 0.02 and dir ~= 0 then
        targetRegen = 18
      end
    end
  end

  if lowSocCharging and iceRequested and throttle < 0.65 and speedKmh > 15 and targetRegen == 0 then
    targetGenKW = 14
  end

  smoothElecThrottle = electricSmoother:getUncapped(targetElecThrottle, dt)
  smoothRegen = regenSmoother:getUncapped(targetRegen, dt)

  electrics.values.hybridEVActive = (not iceRequested) and 1 or 0
  electrics.values.hybridMotorRPM = currentMotorRPM
  electrics.values.hybridMotorPowerKW = currentPowerKW
  electrics.values.hybridBatterySOC = soc
end

local function updateGFX(dt)
  if not hookActive then return end
  if engineSoundID and soundRPMSmoother and soundLoadSmoother then
    local rpm = soundRPMSmoother:get(currentMotorRPM or 0, dt)
    local load = clamp(soundLoadSmoother:get(currentMotorLoad or 0, dt), soundMinLoadMix, soundMaxLoadMix)
    local fundamentalFreq = sounds.hzToFMODHz(rpm * fundamentalFreqCoef)
    local speedFade = min(1, rpm / 450)
    local activeVol = soundBaseVolume * speedFade * (0.25 + load * 0.75)
    obj:setEngineSound(engineSoundID, rpm, load, fundamentalFreq, activeVol)
  end
end

local function setParameters(parameters)
  if not parameters then return end
  if parameters.driveMode then
    manualModeOverride = parameters.driveMode
    driveMode = parameters.driveMode
  end
end

local function reset()
  -- Discover ANY combustion engine and ANY gearbox on this vehicle
  mainEngine = powertrain.getDevice("mainEngine")
  if not mainEngine then
    local engines = powertrain.getDevicesByCategory("engine")
    if engines and engines[1] and engines[1].type == "combustionEngine" then
      mainEngine = engines[1]
    end
  end

  gearbox = powertrain.getDevice("gearbox")
  if not gearbox then
    local gbs = powertrain.getDevicesByCategory("gearbox")
    if gbs and gbs[1] then gearbox = gbs[1] end
  end

  hybridBattery = energyStorage.getStorage("hybridBattery")
  driveModesCtrl = controller.getController("driveModes")

  -- Load modular motor specs from universal_hybrid_motor slot
  local mdata = v.data and v.data.universalHybridMotor
  if mdata then
    motorSpec.maxMotorTorque = mdata.maxMotorTorque or 240
    motorSpec.maxMotorPowerKW = mdata.maxMotorPowerKW or 115
    motorSpec.maxMotorRPM = mdata.maxMotorRPM or 18500
    motorSpec.maxRegenTorque = mdata.maxRegenTorque or 150
    motorSpec.maxRegenPowerKW = mdata.maxRegenPowerKW or 90
    motorSpec.electricalEfficiency = mdata.electricalEfficiency or 0.92
    motorSpec.regenEfficiency = mdata.regenEfficiency or 0.85
    motorSpec.targetWheelRatio = mdata.targetWheelRatio or 9.0
    motorSpec.comfortAssistLimit = mdata.comfortAssistLimit or 0.50
    motorSpec.sportAssistLimit = mdata.sportAssistLimit or 1.00
  end

  lastSyncedDseMode = nil
  lowLoadTimer = 0
  lowSocCharging = false
  smoothElecThrottle = 0
  smoothRegen = 0
  currentMotorRPM = 0
  currentPowerKW = 0
  currentMotorLoad = 0
  if electricSmoother then electricSmoother:reset() end
  if regenSmoother then regenSmoother:reset() end
  if soundRPMSmoother then soundRPMSmoother:reset() end
  if soundLoadSmoother then soundLoadSmoother:reset() end

  installPowertrainHook()

  iceRequested = (driveMode ~= "comfort")
  if hookActive and (not iceRequested) and mainEngine then
    sleepICE()
  end
end

local function init(jbeamData)
  electricSmoother = newTemporalSmoothing(6, 10)
  regenSmoother = newTemporalSmoothing(80, 160)

  local cfg = (v.data and v.data.universalHybridConfig) or jbeamData or {}
  evMaxSpeedKmh = cfg.evMaxSpeedKmh or 58
  evThrottleThresh = (cfg.evThrottlePct or 38) * 0.01
  local defModeIdx = cfg.defaultMode or 0
  if defModeIdx >= 2 then
    driveMode = "off"
    manualModeOverride = "off"
  elseif defModeIdx >= 1 then
    driveMode = "sport"
    manualModeOverride = "sport"
  else
    driveMode = "comfort"
    manualModeOverride = nil
  end

  initSound()
  reset()

  -- Register radial menu entry so cars WITHOUT native Drive Modes can toggle Comfort/Sport/TC Off easily
  if core_quickAccess then
    pcall(function()
      core_quickAccess.addEntry({
        level = "/root/playerVehicle/vehicleFeatures/",
        generator = function(entries)
          table.insert(entries, {
            title = "Hybrid Mode (" .. tostring(driveMode):upper() .. ")",
            priority = 45,
            icon = "charging",
            onSelect = function()
              cycleHybridMode()
              return {"reload"}
            end
          })
        end
      })
    end)
  end
end

M.init = init
M.reset = reset
M.updateFixedStep = updateFixedStep
M.updateGFX = updateGFX
M.setParameters = setParameters
M.cycleHybridMode = cycleHybridMode

return M
