-- Universal Hybrid System Controller for BeamNG.drive
-- Works on ANY vehicle (FWD, RWD, AWD, 4x4), ANY engine (Gas/Diesel), ANY gearbox (Auto/Manual/DCT/Sequential/CVT)!
-- Supports 3 hybrid architectures via modular universal_hybrid_motor slot:
--   "parallel" : Pure EV at low load/speed in Comfort + combined ICE/EV assist in Comfort/Sport/TC Off
--   "mild"     : 48V Mild Hybrid — ICE stays running, smooth electric torque-fill + regen braking
--   "series"   : Range-Extender / Series Hybrid — 100% electric wheel propulsion; ICE runs solely as battery generator!
-- Persistent hook survives gearbox selectUpdates() on every gear shift / mode change!
-- Authentic BeamNG FMOD ElectricMotor_02.sfxBlend2D.json sound initialized in proper initSounds() stage!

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
  label = "Standard",
  hybridType = "parallel", -- "parallel" | "mild" | "series"
  maxMotorTorque = 240,
  maxMotorPowerKW = 115,
  maxMotorRPM = 18500,
  maxRegenTorque = 150,
  maxRegenPowerKW = 90,
  generatorPowerKW = 55,
  electricalEfficiency = 0.92,
  regenEfficiency = 0.85,
  targetWheelRatio = 9.0,
  comfortAssistLimit = 0.50,
  sportAssistLimit = 1.00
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
local seriesGenActive = false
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
local currentOrigTorqueUpdate = nil

-- FMOD Electric Motor Engine Sound state
local engineSoundID = nil
local soundRPMSmoother = nil
local soundLoadSmoother = nil
local soundMinLoadMix = 0.0
local soundMaxLoadMix = 1.0
local fundamentalFreqCoef = 0.05
local soundBaseVolume = 1.0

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
  elseif canStore and targetGenKW > 0.1 and motorSpec.hybridType ~= "series" and absAV > 25 then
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

-- Persistent wrapper that injects electric torque right after the gearbox computes its outputTorque1
local function wrappedTorqueUpdate(dev, dt)
  if currentOrigTorqueUpdate then
    currentOrigTorqueUpdate(dev, dt)
  end
  if hookActive and dev.mode ~= "park" then
    local hybridTorque = computeHybridShaftTorque(dev, dt)
    if motorSpec.hybridType == "series" then
      -- Series / Range-Extender: 100% electric propulsion to the wheels (ICE never drives wheels directly)
      dev.outputTorque1 = hybridTorque
    else
      -- Parallel / Mild: combine ICE gearbox torque + electric motor torque
      dev.outputTorque1 = (dev.outputTorque1 or 0) + hybridTorque
    end
  end
end

-- Re-applies wrapper whenever any gearbox's selectUpdates() replaces gearbox.torqueUpdate
local function ensureGearboxHook()
  if not hookActive or not gearbox then return end
  if gearbox.torqueUpdate and gearbox.torqueUpdate ~= wrappedTorqueUpdate then
    currentOrigTorqueUpdate = gearbox.torqueUpdate
    gearbox.torqueUpdate = wrappedTorqueUpdate
  end
end

local function installPowertrainHook()
  hookActive = false
  currentOrigTorqueUpdate = nil
  -- Avoid double-hooking if vehicle already has a dedicated hybridMotorShaft device (e.g. Pessima GTz Hybrid)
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

  -- Intercept gearbox mode/gear changes so selectUpdates() NEVER unhooks our torque injection
  if not gearbox._uhMethodsWrapped then
    gearbox._uhMethodsWrapped = true
    if type(gearbox.setMode) == "function" then
      local origSetMode = gearbox.setMode
      gearbox.setMode = function(dev, ...)
        local res = origSetMode(dev, ...)
        ensureGearboxHook()
        return res
      end
    end
    if type(gearbox.setGearIndex) == "function" then
      local origSetGearIndex = gearbox.setGearIndex
      gearbox.setGearIndex = function(dev, ...)
        local res = origSetGearIndex(dev, ...)
        ensureGearboxHook()
        return res
      end
    end
    if type(gearbox.setGearRatio) == "function" then
      local origSetGearRatio = gearbox.setGearRatio
      gearbox.setGearRatio = function(dev, ...)
        local res = origSetGearRatio(dev, ...)
        ensureGearboxHook()
        return res
      end
    end
  end

  hookActive = true
  ensureGearboxHook()
end

local function initSounds()
  if not hookActive then return end
  if sounds and sounds.usesOldCustomSounds then return end

  local soundCfg = v.data and v.data.hybridMotorSoundConfig
  if soundCfg and soundCfg.disabled then
    engineSoundID = nil
    return
  end
  soundCfg = soundCfg or {
    sampleName = "ElectricMotor_02",
    mainGain = 0.0,
    onLoadGain = 1.0,
    offLoadGain = 0.75,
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
    fundamentalFrequencyRPMCoef = 0.05,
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

  soundRPMSmoother = newTemporalSmoothingNonLinear(soundCfg.rpmSmootherInRate or 15, soundCfg.rpmSmootherOutRate or 25)
  soundLoadSmoother = newTemporalSmoothingNonLinear(soundCfg.loadSmootherInRate or 20, soundCfg.loadSmootherOutRate or 20)
  soundMinLoadMix = soundCfg.minLoadMix or 0.0
  soundMaxLoadMix = soundCfg.maxLoadMix or 1.0
  fundamentalFreqCoef = soundCfg.fundamentalFrequencyRPMCoef or 0.05
  soundBaseVolume = soundCfg.volumeCoef or 1.0

  local offLoadGain = soundCfg.offLoadGain or 0.75
  local onLoadGain = soundCfg.onLoadGain or 1.0
  obj:queueGameEngineLua(string.format("core_sounds.initEngineSound(%d,%d,%q,%s,%f,%f)", objectId, engineSoundID, samplePath, serialize({nodeID}), offLoadGain, onLoadGain))

  local params = {
    main_gain = soundCfg.mainGain or 0.0,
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
  log("I", "universalHybrid", string.format("EV FMOD sound initialized (id=%d, sample=%s, gain=%.1f)", engineSoundID, samplePath, params.main_gain))
end

local function resetSounds()
  if soundRPMSmoother then soundRPMSmoother:reset() end
  if soundLoadSmoother then soundLoadSmoother:reset() end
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
        guihooks.message(string.format("Universal Hybrid (%s): TC OFF (100%% Eletrico)", motorSpec.label), 3, "vehicle.universalHybrid.mode")
      elseif key:find("sport") or key:find("track") or key:find("race") or key:find("savage") or key:find("corsa") or key:find("tt") or key:find("rally") or key:find("baja") then
        driveMode = "sport"
        guihooks.message(string.format("Universal Hybrid (%s): SPORT (100%% Eletrico)", motorSpec.label), 3, "vehicle.universalHybrid.mode")
      else
        driveMode = "comfort"
        guihooks.message(string.format("Universal Hybrid (%s): COMFORT", motorSpec.label), 3, "vehicle.universalHybrid.mode")
      end
    end
  end
end

local function cycleHybridMode()
  if driveMode == "comfort" then
    manualModeOverride = "sport"
    driveMode = "sport"
    guihooks.message(string.format("Universal Hybrid (%s): SPORT (100%% Potencia Eletrica)", motorSpec.label), 4, "vehicle.universalHybrid.mode")
  elseif driveMode == "sport" then
    manualModeOverride = "off"
    driveMode = "off"
    guihooks.message(string.format("Universal Hybrid (%s): TC OFF (100%% Combinado)", motorSpec.label), 4, "vehicle.universalHybrid.mode")
  else
    manualModeOverride = "comfort"
    driveMode = "comfort"
    guihooks.message(string.format("Universal Hybrid (%s): COMFORT", motorSpec.label), 4, "vehicle.universalHybrid.mode")
  end
end

-- Ultra-lightweight 2000Hz guard: ensures gearbox.torqueUpdate stays wrapped on EVERY physics tick
local function update(dt)
  if hookActive and gearbox and gearbox.torqueUpdate ~= wrappedTorqueUpdate then
    ensureGearboxHook()
  end
end

local function updateFixedStep(dt)
  if not hookActive then return end
  ensureGearboxHook()

  if not hybridBattery then
    hybridBattery = energyStorage.getStorage("hybridBattery")
  end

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
  local gbMode = (gearbox and gearbox.mode) or ""
  local soc = (hybridBattery and hybridBattery.energyCapacity > 0) and (hybridBattery.storedEnergy / hybridBattery.energyCapacity) or 0

  if soc < 0.14 then
    lowSocCharging = true
  elseif soc > 0.30 then
    lowSocCharging = false
  end

  local hType = motorSpec.hybridType or "parallel"

  -- Determine ICE ON/OFF state based on hybrid architecture
  if hType == "mild" then
    -- 48V Mild Hybrid: combustion engine always stays running
    iceRequested = true
    lowLoadTimer = 0
  elseif hType == "series" then
    -- Range-Extender / Series Hybrid: ICE runs ONLY as a generator to recharge the battery!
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
    -- Parallel Hybrid (Eco / Standard / Sport / High-Torque / Hyper)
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
  end

  if iceRequested then
    wakeICE()
  else
    sleepICE()
  end

  -- In Series / Range-Extender mode, ICE directly charges hybridBattery whenever running (even while stopped!)
  if hType == "series" and seriesGenActive and mainEngine and hybridBattery and hybridBattery.storedEnergy < hybridBattery.energyCapacity then
    local engAV = abs(mainEngine.outputAV1 or 0)
    if engAV > 35 then
      local rpmFactor = clamp(engAV / 260, 0.35, 1.25)
      local genWatts = (motorSpec.generatorPowerKW or 55) * 1000 * rpmFactor
      hybridBattery.storedEnergy = min(hybridBattery.energyCapacity, hybridBattery.storedEnergy + genWatts * dt)
    end
  end

  -- Robust direction detection across Auto, Manual, DCT, Sequential, and CVT gearboxes
  local dir = 0
  if gbMode == "park" or gbMode == "neutral" then
    dir = 0
  elseif gbMode == "reverse" or gearIdx < 0 then
    dir = -1
  elseif gbMode == "drive" or gearIdx > 0 then
    dir = 1
  end

  targetElecThrottle = 0
  targetRegen = 0
  targetGenKW = 0
  local brakeOverride = (brakeInput > 0.05 and throttleInput > 0.05)

  if dir ~= 0 and (not brakeOverride) and throttle > 0.015 and soc > 0.02 then
    if hType == "series" then
      local limit = (driveMode == "comfort") and motorSpec.comfortAssistLimit or motorSpec.sportAssistLimit
      targetElecThrottle = dir * throttle * limit
    elseif (not iceRequested) and hType == "parallel" then
      local evCmd = min(0.85, throttle * 1.70)
      targetElecThrottle = dir * evCmd
    else
      local limit = (driveMode == "comfort") and motorSpec.comfortAssistLimit or motorSpec.sportAssistLimit
      targetElecThrottle = dir * throttle * limit
    end
  else
    if speedKmh > 4 and soc < 0.995 and gbMode ~= "park" then
      if brakeInput > 0.03 and throttle < 0.02 then
        targetRegen = min(motorSpec.maxRegenTorque, 20 + brakeInput * (motorSpec.maxRegenTorque - 20))
      elseif throttle < 0.02 and dir ~= 0 then
        targetRegen = (hType == "mild") and 10 or 18
      end
    end
  end

  if hType ~= "series" and lowSocCharging and iceRequested and throttle < 0.65 and speedKmh > 15 and targetRegen == 0 and gbMode ~= "park" then
    targetGenKW = (hType == "mild") and 8 or 14
  end

  smoothElecThrottle = electricSmoother:getUncapped(targetElecThrottle, dt)
  smoothRegen = regenSmoother:getUncapped(targetRegen, dt)

  electrics.values.hybridEVActive = (hType == "series" or not iceRequested) and 1 or 0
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
    local speedFade = min(1, rpm / 250)
    local activeVol = soundBaseVolume * speedFade * (0.35 + load * 0.65)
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
    motorSpec.label = mdata.label or "Standard"
    if mdata.hybridTypeCode ~= nil then
      local code = math.floor(mdata.hybridTypeCode + 0.5)
      if code == 1 then motorSpec.hybridType = "mild"
      elseif code == 2 then motorSpec.hybridType = "series"
      else motorSpec.hybridType = "parallel" end
    else
      motorSpec.hybridType = mdata.hybridType or "parallel"
    end
    motorSpec.maxMotorTorque = mdata.maxMotorTorque or 240
    motorSpec.maxMotorPowerKW = mdata.maxMotorPowerKW or 115
    motorSpec.maxMotorRPM = mdata.maxMotorRPM or 18500
    motorSpec.maxRegenTorque = mdata.maxRegenTorque or 150
    motorSpec.maxRegenPowerKW = mdata.maxRegenPowerKW or 90
    motorSpec.generatorPowerKW = mdata.generatorPowerKW or 55
    motorSpec.electricalEfficiency = mdata.electricalEfficiency or 0.92
    motorSpec.regenEfficiency = mdata.regenEfficiency or 0.85
    motorSpec.targetWheelRatio = mdata.targetWheelRatio or 9.0
    if mdata.comfortAssistPct ~= nil then
      motorSpec.comfortAssistLimit = clamp(mdata.comfortAssistPct * 0.01, 0.10, 1.00)
    else
      motorSpec.comfortAssistLimit = mdata.comfortAssistLimit or 0.50
    end
    motorSpec.sportAssistLimit = mdata.sportAssistLimit or 1.00
  end

  lastSyncedDseMode = nil
  lowLoadTimer = 0
  lowSocCharging = false
  seriesGenActive = false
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

  if motorSpec.hybridType == "mild" then
    iceRequested = true
  elseif motorSpec.hybridType == "series" then
    iceRequested = false
  else
    iceRequested = (driveMode ~= "comfort")
  end

  if hookActive and (not iceRequested) and mainEngine then
    sleepICE()
  end
end

local function initLastStage()
  -- Re-verify hook after vehicleController finishes its initial gear selection!
  ensureGearboxHook()
  if hookActive then
    local capKWh = (hybridBattery and hybridBattery.energyCapacity) and (hybridBattery.energyCapacity / 3600000) or 0
    local cv = math.floor(motorSpec.maxMotorPowerKW * 1.35962 + 0.5)
    local msg = string.format("Universal Hybrid [%s - %s] | %d cv / %d Nm | Bateria %.1f kWh", motorSpec.label, tostring(driveMode):upper(), cv, motorSpec.maxMotorTorque, capKWh)
    log("I", "universalHybrid", string.format("%s | type=%s | gearbox=%s | ratio=%.2f (final=%.2f)", msg, motorSpec.hybridType, gearbox and gearbox.name or "nil", electricShaftRatio, downstreamRatio))
    guihooks.message(msg, 5, "vehicle.universalHybrid.init")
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

  reset()

  -- Register radial menu entry so cars WITHOUT native Drive Modes can toggle Comfort/Sport/TC Off easily
  if core_quickAccess then
    pcall(function()
      core_quickAccess.addEntry({
        level = "/root/playerVehicle/general/",
        uniqueID = "universalHybridMode",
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
M.initLastStage = initLastStage
M.initSounds = initSounds
M.reset = reset
M.resetLastStage = ensureGearboxHook
M.resetSounds = resetSounds
M.update = update
M.updateFixedStep = updateFixedStep
M.updateGFX = updateGFX
M.setParameters = setParameters
M.cycleHybridMode = cycleHybridMode

return M
