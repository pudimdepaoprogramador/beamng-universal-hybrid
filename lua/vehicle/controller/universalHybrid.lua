-- Universal Hybrid System Controller for BeamNG.drive
-- Works on ANY vehicle (FWD, RWD, AWD, 4x4), ANY engine (Gas/Diesel), ANY gearbox (Auto/Manual/DCT/Sequential/CVT)!
-- Supports 3 hybrid architectures via modular universal_hybrid_motor slot:
--   "parallel" : Pure EV at low load/speed in Comfort + combined ICE/EV assist in Comfort/Sport/TC Off
--   "mild"     : 48V Mild Hybrid — ICE stays running, smooth electric torque-fill + regen braking
--   "series"   : Range-Extender / Series Hybrid — 100% electric wheel propulsion; ICE runs solely as battery generator!
-- EV Emergency Failsafe: if combustion engine runs out of fuel OR breaks/seizes/hydrolocks/explodes,
-- the dead ICE is automatically decoupled and the electric motor keeps driving the vehicle smoothly on battery!
-- Exports full telemetry streams for the Universal Hybrid Battery & Recovery HUD app.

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
local iceFaultCode = 0 -- 0=OK, 1=OUT_OF_FUEL, 2=BROKEN/DISABLED
local iceOffline = false
local lastNotifiedFault = 0
local targetElecThrottle = 0
local targetRegen = 0
local targetGenKW = 0
local smoothElecThrottle = 0
local smoothRegen = 0
local electricSmoother = nil
local regenSmoother = nil
local currentMotorRPM = 0
local currentPowerKW = 0
local currentRegenKW = 0
local currentMotorTorqueNm = 0
local currentMotorLoad = 0
local totalRecoveredJ = 0
local seriesGenKW = 0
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

-- Detect if combustion engine is out of fuel (1) or mechanically broken/seized/hydrolocked/disabled (2)
local function detectIceFault()
  if not mainEngine then
    return 2
  end

  local broken = (mainEngine.isBroken == true)
    or (mainEngine.outputAVState == 0)
    or ((mainEngine.floodLevel or 0) > 0.9)
    or (damageTracker and (
         damageTracker.getDamage("engine", "engineLockedUp") == true
      or damageTracker.getDamage("engine", "engineHydrolocked") == true
      or damageTracker.getDamage("engine", "catastrophicOverrevDamage") == true
      or damageTracker.getDamage("engine", "catastrophicOverTorqueDamage") == true
      or damageTracker.getDamage("engine", "blockMelted") == true
      or damageTracker.getDamage("engine", "connectingRodBroken") == true
    ))
  if broken then
    return 2
  end

  local hasFuelTank = false
  local fuelEnergyJ = 0
  if mainEngine.registeredEnergyStorages then
    for _, sName in pairs(mainEngine.registeredEnergyStorages) do
      local st = energyStorage.getStorage(sName)
      if st and st.energyType ~= "electricEnergy" then
        hasFuelTank = true
        fuelEnergyJ = fuelEnergyJ + (st.storedEnergy or 0)
      end
    end
  end

  if (mainEngine.hasFuel == false) or (hasFuelTank and fuelEnergyJ <= 1.0) then
    return 1
  end

  if mainEngine.isDisabled == true then
    return 2
  end

  return 0
end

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
  local motorTorqueOut = 0
  local powerW = 0
  local regenW = 0
  local loadNorm = 0

  if hasEnergy and abs(smoothElecThrottle) > 0.001 then
    local motorTorque = maxTorqueAtAV * smoothElecThrottle
    motorTorqueOut = motorTorque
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
    motorTorqueOut = -regenMotorTorque
    shaftTorque = -sign(outputAV) * regenMotorTorque * electricShaftRatio
    local regenPower = regenMotorTorque * absAV * motorSpec.regenEfficiency
    powerW = -regenPower
    regenW = regenPower
    loadNorm = min(0.85, regenMotorTorque / max(1, motorSpec.maxRegenTorque) * 0.75)
    local beforeE = battery.storedEnergy
    battery.storedEnergy = min(battery.energyCapacity, battery.storedEnergy + regenPower * dt)
    totalRecoveredJ = totalRecoveredJ + max(0, battery.storedEnergy - beforeE)
  elseif canStore and (not iceOffline) and targetGenKW > 0.1 and motorSpec.hybridType ~= "series" and absAV > 25 then
    local genPowerW = targetGenKW * 1000
    local dragMotorTorque = min(45, genPowerW / absAV)
    motorTorqueOut = -dragMotorTorque
    shaftTorque = -sign(outputAV) * dragMotorTorque * electricShaftRatio
    local gainedW = dragMotorTorque * absAV * 0.85
    powerW = -gainedW
    regenW = gainedW
    loadNorm = 0.25
    local beforeE = battery.storedEnergy
    battery.storedEnergy = min(battery.energyCapacity, battery.storedEnergy + gainedW * dt)
    totalRecoveredJ = totalRecoveredJ + max(0, battery.storedEnergy - beforeE)
  end

  currentPowerKW = powerW * 0.001
  currentRegenKW = regenW * 0.001
  currentMotorTorqueNm = motorTorqueOut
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
    if motorSpec.hybridType == "series" or iceOffline then
      -- Series OR EV Emergency Failsafe (out of fuel / broken ICE):
      -- 100% pure electric wheel propulsion, completely decoupling dead/seized ICE drag so wheels never lock up!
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
  if not mainEngine or not mainEngine.setIgnition or iceOffline then return end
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

  local soc = (hybridBattery and hybridBattery.energyCapacity > 0) and (hybridBattery.storedEnergy / hybridBattery.energyCapacity) or 0
  local capKWh = (hybridBattery and hybridBattery.energyCapacity) and (hybridBattery.energyCapacity / 3600000) or 0
  local remKWh = (hybridBattery and hybridBattery.storedEnergy) and (hybridBattery.storedEnergy / 3600000) or 0

  local keyIgnitionOn = (electrics.values.ignitionLevel or 2) >= 2
  if not keyIgnitionOn then
    smoothElecThrottle = 0
    smoothRegen = 0
    targetGenKW = 0
    seriesGenKW = 0
    electrics.values.hybridActive = 1
    electrics.values.hybridBatterySOC = soc
    electrics.values.hybridBatteryKWh = remKWh
    electrics.values.hybridBatteryCapKWh = capKWh
    electrics.values.hybridMotorPowerKW = 0
    electrics.values.hybridRegenKW = 0
    electrics.values.hybridRecoveredWh = totalRecoveredJ / 3600
    electrics.values.hybridStateCode = 0
    return
  end

  -- Check ICE health & fuel -> activate EV Emergency Failsafe seamlessly if ICE ran dry or broke/exploded!
  iceFaultCode = detectIceFault()
  iceOffline = (iceFaultCode > 0)
  if iceFaultCode ~= lastNotifiedFault then
    lastNotifiedFault = iceFaultCode
    if iceFaultCode == 1 then
      guihooks.message("Universal Hybrid: SEM COMBUSTIVEL — Modo EV de Emergencia Ativo!", 5, "vehicle.universalHybrid.failsafe")
    elseif iceFaultCode == 2 then
      guihooks.message("Universal Hybrid: MOTOR A COMBUSTAO AVARIADO — Modo EV de Emergencia Ativo!", 5, "vehicle.universalHybrid.failsafe")
    end
  end

  local throttle = electrics.values.throttle or 0
  local brakeInput = electrics.values.brake_input or 0
  local throttleInput = electrics.values.throttle_input or 0
  local serviceBrake = electrics.values.brake or 0
  local speedMS = abs(electrics.values.wheelspeed or 0)
  local speedKmh = speedMS * 3.6
  local gearIdx = (gearbox and gearbox.gearIndex) or 0
  local gbMode = (gearbox and gearbox.mode) or ""
  local isArcade = (electrics.values.gearboxMode == "arcade")

  -- Robust direction detection across Auto, Manual, DCT, Sequential, and CVT gearboxes
  local dir = 0
  if gbMode == "park" then
    dir = 0
  elseif gbMode == "reverse" or gearIdx < 0 then
    dir = -1
  elseif gbMode == "drive" or gearIdx > 0 then
    dir = 1
  elseif gbMode == "neutral" then
    dir = 0
  end

  -- When ICE is dead/dry, vehicleController zeros electrics.values.throttle (engineThrottle = 0).
  -- Read true driver accelerator/brake pedals while respecting BeamNG's Arcade reverse pedal swap!
  local effThrottle = throttle
  local effBrake = (isArcade and dir == -1) and throttleInput or brakeInput
  if iceOffline then
    if isArcade and dir == -1 then
      effThrottle = brakeInput
      effBrake = throttleInput
    else
      effThrottle = max(throttle, throttleInput)
      effBrake = brakeInput
    end
    -- Fallback if a gearbox remains in Neutral in Arcade mode (only when service brakes are released)
    if isArcade and dir == 0 and gbMode ~= "park" and serviceBrake < 0.05 then
      local outAV = (gearbox and gearbox.outputAV1) or 0
      if throttleInput > 0.03 and brakeInput < 0.02 and outAV >= -2 then
        dir = 1
        effThrottle = throttleInput
        effBrake = 0
      elseif brakeInput > 0.05 and throttleInput < 0.02 and speedKmh < 3.0 and outAV <= 2 then
        dir = -1
        effThrottle = brakeInput
        effBrake = 0
      end
    end
  end

  if soc < 0.14 then
    lowSocCharging = true
  elseif soc > 0.30 then
    lowSocCharging = false
  end

  local hType = motorSpec.hybridType or "parallel"

  -- Determine ICE ON/OFF state based on hybrid architecture & failsafe
  if iceOffline then
    -- ICE is out of fuel or broken/exploded: keep ICE decoupled and never try to charge from it
    iceRequested = false
    lowSocCharging = false
    seriesGenActive = false
    lowLoadTimer = 0
  elseif hType == "mild" then
    -- 48V Mild Hybrid: combustion engine always stays running while healthy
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
      local needsICE = (soc <= 0.12) or lowSocCharging or (effThrottle >= evThrottleThresh) or (speedKmh >= evMaxSpeedKmh)
      local canSleepEV = (soc >= 0.15) and (not lowSocCharging) and (effThrottle < (evThrottleThresh * 0.80)) and (speedKmh < (evMaxSpeedKmh - 2))
      if needsICE then
        iceRequested = true
        lowLoadTimer = 0
      elseif canSleepEV then
        local requiredTime = (effThrottle < 0.06) and 0.45 or 0.85
        lowLoadTimer = lowLoadTimer + dt
        if lowLoadTimer >= requiredTime then
          iceRequested = false
        end
      else
        lowLoadTimer = 0
      end
    end
  end

  if iceRequested and (not iceOffline) then
    wakeICE()
  else
    sleepICE()
  end

  -- In Series / Range-Extender mode, ICE directly charges hybridBattery whenever running & healthy
  seriesGenKW = 0
  if (not iceOffline) and hType == "series" and seriesGenActive and mainEngine and hybridBattery and hybridBattery.storedEnergy < hybridBattery.energyCapacity then
    local engAV = abs(mainEngine.outputAV1 or 0)
    if engAV > 35 then
      local rpmFactor = clamp(engAV / 260, 0.35, 1.25)
      local genWatts = (motorSpec.generatorPowerKW or 55) * 1000 * rpmFactor
      local beforeE = hybridBattery.storedEnergy
      hybridBattery.storedEnergy = min(hybridBattery.energyCapacity, hybridBattery.storedEnergy + genWatts * dt)
      totalRecoveredJ = totalRecoveredJ + max(0, hybridBattery.storedEnergy - beforeE)
      seriesGenKW = genWatts * 0.001
    end
  end

  targetElecThrottle = 0
  targetRegen = 0
  targetGenKW = 0
  local brakeOverride = (effBrake > 0.05 and effThrottle > 0.05)

  if dir ~= 0 and (not brakeOverride) and effThrottle > 0.015 and soc > 0.005 then
    if iceOffline then
      -- EV Emergency Failsafe: unlock 100% electric motor power with no speed cap so the car keeps driving cleanly!
      targetElecThrottle = dir * effThrottle
    elseif hType == "series" then
      local limit = (driveMode == "comfort") and motorSpec.comfortAssistLimit or motorSpec.sportAssistLimit
      targetElecThrottle = dir * effThrottle * limit
    elseif (not iceRequested) and hType == "parallel" then
      local evCmd = min(0.85, effThrottle * 1.70)
      targetElecThrottle = dir * evCmd
    else
      local limit = (driveMode == "comfort") and motorSpec.comfortAssistLimit or motorSpec.sportAssistLimit
      targetElecThrottle = dir * effThrottle * limit
    end
  else
    if speedKmh > 4 and soc < 0.995 and gbMode ~= "park" then
      if effBrake > 0.03 and effThrottle < 0.02 then
        targetRegen = min(motorSpec.maxRegenTorque, 20 + effBrake * (motorSpec.maxRegenTorque - 20))
      elseif effThrottle < 0.02 and dir ~= 0 then
        targetRegen = (hType == "mild") and 10 or 18
      end
    end
  end

  if (not iceOffline) and hType ~= "series" and lowSocCharging and iceRequested and effThrottle < 0.65 and speedKmh > 15 and targetRegen == 0 and gbMode ~= "park" then
    targetGenKW = (hType == "mild") and 8 or 14
  end

  smoothElecThrottle = electricSmoother:getUncapped(targetElecThrottle, dt)
  smoothRegen = regenSmoother:getUncapped(targetRegen, dt)

  -- Compute live HUD state code
  local totalRegenKW = currentRegenKW + seriesGenKW
  local stateCode = 0 -- 0=STANDBY
  if soc <= 0.005 then
    stateCode = 7 -- BATTERY EMPTY
  elseif iceFaultCode == 1 then
    stateCode = (currentRegenKW > 0.4) and 3 or 5 -- EV FAILSAFE: OUT OF FUEL
  elseif iceFaultCode == 2 then
    stateCode = (currentRegenKW > 0.4) and 3 or 6 -- EV FAILSAFE: ICE BROKEN
  elseif currentRegenKW > 0.4 then
    stateCode = 3 -- RECOVERY / REGEN
  elseif seriesGenKW > 0.5 or targetGenKW > 0.5 then
    stateCode = 4 -- ICE CHARGING BATTERY
  elseif currentPowerKW > 0.4 then
    stateCode = (hType == "series" or not iceRequested) and 1 or 2 -- 1=EV DRIVE, 2=HYBRID ASSIST
  end

  local modeCode = (driveMode == "sport") and 1 or ((driveMode == "off") and 2 or 0)
  local archCode = (hType == "mild") and 1 or ((hType == "series") and 2 or 0)

  -- Export comprehensive hybrid telemetry to electrics stream (for Universal Hybrid Battery & Recovery HUD app)
  electrics.values.hybridActive = 1
  electrics.values.hybridEVActive = (iceOffline or hType == "series" or not iceRequested) and 1 or 0
  electrics.values.hybridMotorRPM = currentMotorRPM
  electrics.values.hybridMotorPowerKW = currentPowerKW
  electrics.values.hybridMaxPowerKW = motorSpec.maxMotorPowerKW or 115
  electrics.values.hybridRegenKW = totalRegenKW
  electrics.values.hybridMaxRegenKW = motorSpec.maxRegenPowerKW or 90
  electrics.values.hybridRecoveredWh = totalRecoveredJ / 3600
  electrics.values.hybridMotorTorqueNm = currentMotorTorqueNm
  electrics.values.hybridBatterySOC = soc
  electrics.values.hybridBatteryKWh = remKWh
  electrics.values.hybridBatteryCapKWh = capKWh
  electrics.values.hybridIceFault = iceFaultCode
  electrics.values.hybridIceRunning = ((not iceOffline) and mainEngine and (mainEngine.outputAV1 or 0) > 25) and 1 or 0
  electrics.values.hybridModeCode = modeCode
  electrics.values.hybridArchCode = archCode
  electrics.values.hybridStateCode = stateCode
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
  iceFaultCode = 0
  iceOffline = false
  lastNotifiedFault = 0
  smoothElecThrottle = 0
  smoothRegen = 0
  currentMotorRPM = 0
  currentPowerKW = 0
  currentRegenKW = 0
  currentMotorTorqueNm = 0
  currentMotorLoad = 0
  totalRecoveredJ = 0
  seriesGenKW = 0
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
