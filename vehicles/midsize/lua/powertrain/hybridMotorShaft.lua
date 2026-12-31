-- FWD Parallel/Mild/Series Hybrid Transaxle Electric Drive Unit (P3 Coupler)
-- Couples an electric traction motor directly onto the front transaxle shaft
-- between the gearbox and front differential, powering ONLY the front wheels.
-- Supports all modular universal_hybrid_motor variants + BeamNG FMOD ElectricMotor_02 sound!

local M = {}

M.outputPorts = {[1] = true}
M.deviceCategories = {shaft = true}
M.requiredExternalInertiaOutputs = {}

local max = math.max
local min = math.min
local abs = math.abs
local clamp = clamp
local avToRPM = 9.549296596425384

local function sign(x)
  if x > 0 then return 1 elseif x < 0 then return -1 else return 0 end
end

local function updateSounds(device, dt)
  if not device.engineSoundID or not device.soundRPMSmoother or not device.soundLoadSmoother then return end
  local rpm = device.soundRPMSmoother:get(device.motorRPM or 0, dt)
  local load = clamp(device.soundLoadSmoother:get(device.instantElectricLoad or 0, dt), device.soundMinLoadMix, device.soundMaxLoadMix)
  local fundamentalFreq = sounds.hzToFMODHz(rpm * device.fundamentalFrequencyRPMCoef)
  local speedFade = min(1, rpm / 250)
  local activeVol = device.soundBaseVolume * speedFade * (0.35 + load * 0.65)
  obj:setEngineSound(device.engineSoundID, rpm, load, fundamentalFreq, activeVol)
end

local function initSounds(device, jbeamData)
  if sounds and sounds.usesOldCustomSounds then return end

  local soundCfg = (jbeamData and jbeamData.soundConfig and v.data[jbeamData.soundConfig]) or (v.data and v.data.hybridMotorSoundConfig)
  if soundCfg and soundCfg.disabled then
    device.engineSoundID = nil
    device.updateSounds = nop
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

  local ok, sid = pcall(function() return powertrain.getEngineSoundID() end)
  if not ok or not sid then return end

  device.engineSoundID = sid
  device.soundRPMSmoother = newTemporalSmoothingNonLinear(soundCfg.rpmSmootherInRate or 15, soundCfg.rpmSmootherOutRate or 25)
  device.soundLoadSmoother = newTemporalSmoothingNonLinear(soundCfg.loadSmootherInRate or 20, soundCfg.loadSmootherOutRate or 20)
  device.soundMinLoadMix = soundCfg.minLoadMix or 0.0
  device.soundMaxLoadMix = soundCfg.maxLoadMix or 1.0
  device.fundamentalFrequencyRPMCoef = soundCfg.fundamentalFrequencyRPMCoef or 0.05
  device.soundBaseVolume = soundCfg.volumeCoef or 1.0

  local offLoadGain = soundCfg.offLoadGain or 0.75
  local onLoadGain = soundCfg.onLoadGain or 1.0
  obj:queueGameEngineLua(string.format("core_sounds.initEngineSound(%d,%d,%q,%s,%f,%f)", objectId, sid, samplePath, serialize({nodeID}), offLoadGain, onLoadGain))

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
  obj:queueGameEngineLua(string.format("core_sounds.setEngineSoundParameterList(%d,%d,%s)", objectId, sid, serialize(params)))
  device.updateSounds = updateSounds
  log("I", "hybridMotorShaft", string.format("EV FMOD sound initialized (id=%d, sample=%s, gain=%.1f)", sid, samplePath, params.main_gain))
end

local function resetSounds(device)
  if device.soundRPMSmoother then device.soundRPMSmoother:reset() end
  if device.soundLoadSmoother then device.soundLoadSmoother:reset() end
end

local function registerStorage(device, storageName)
  local storage = energyStorage.getStorage(storageName)
  if storage then
    device.battery = storage
  end
end

local function applyModularMotorSpecs(device)
  local mdata = v.data and v.data.universalHybridMotor
  if not mdata then return end
  if mdata.hybridTypeCode ~= nil then
    local code = math.floor(mdata.hybridTypeCode + 0.5)
    if code == 1 then device.hybridType = "mild"
    elseif code == 2 then device.hybridType = "series"
    else device.hybridType = "parallel" end
  else
    device.hybridType = mdata.hybridType or device.hybridType or "parallel"
  end
  device.maxMotorTorque = mdata.maxMotorTorque or device.maxMotorTorque
  device.maxMotorPowerKW = mdata.maxMotorPowerKW or device.maxMotorPowerKW
  device.maxMotorRPM = mdata.maxMotorRPM or device.maxMotorRPM
  device.maxRegenTorque = mdata.maxRegenTorque or device.maxRegenTorque
  device.maxRegenPowerKW = mdata.maxRegenPowerKW or device.maxRegenPowerKW
  device.electricalEfficiency = mdata.electricalEfficiency or device.electricalEfficiency
  device.regenEfficiency = mdata.regenEfficiency or device.regenEfficiency
  if mdata.targetWheelRatio then
    device.electricGearRatio = clamp(mdata.targetWheelRatio / 4.23, 1.5, 3.0)
  end
end

local function updateVelocity(device, dt)
  device.inputAV = device.outputAV1 * device.gearRatio
  if device.parent then
    device.parent[device.parentOutputAVName] = device.inputAV
  end
  device.motorAV = device.outputAV1 * device.electricGearRatio
  device.motorRPM = abs(device.motorAV) * avToRPM
end

local function updateTorque(device, dt)
  local iceTorque = 0
  if device.parent then
    iceTorque = (device.parent[device.parentOutputTorqueName] or 0) * device.gearRatio
  end

  local battery = device.battery
  local hasEnergy = battery and (battery.storedEnergy > 100)
  local canStore = battery and (battery.storedEnergy < battery.energyCapacity)

  local motorAV = device.motorAV
  local absAV = abs(motorAV)
  local maxTorqueAtAV = device.maxMotorTorque
  if absAV > 1 then
    maxTorqueAtAV = min(device.maxMotorTorque, (device.maxMotorPowerKW * 1000) / absAV)
  end
  if device.motorRPM > device.maxMotorRPM then
    local fade = max(0, 1 - (device.motorRPM - device.maxMotorRPM) / 1000)
    maxTorqueAtAV = maxTorqueAtAV * fade
  end

  local shaftElectricTorque = 0
  local shaftRegenTorque = 0
  local motorTorqueOut = 0
  local powerW = 0
  local regenW = 0
  local motorLoadNorm = 0

  local cmdThrottle = device.electricThrottle or 0
  if hasEnergy and abs(cmdThrottle) > 0.001 then
    local motorTorque = maxTorqueAtAV * cmdThrottle
    motorTorqueOut = motorTorque
    shaftElectricTorque = motorTorque * device.electricGearRatio
    local mechPower = abs(motorTorque * motorAV)
    local copperLoss = abs(motorTorque) * 18.0
    local elecPower = (mechPower + copperLoss) / device.electricalEfficiency
    powerW = elecPower
    motorLoadNorm = min(1, abs(cmdThrottle))
    battery.storedEnergy = max(0, battery.storedEnergy - elecPower * dt)
  elseif canStore and (device.regenTorqueCmd or 0) > 0.001 and absAV > 15 then
    local fadeLowSpeed = min(1, (absAV - 15) / 60)
    local maxRegenAtAV = min(device.maxRegenTorque, (device.maxRegenPowerKW * 1000) / absAV)
    local regenMotorTorque = min(device.regenTorqueCmd, maxRegenAtAV) * fadeLowSpeed
    motorTorqueOut = -regenMotorTorque
    shaftRegenTorque = -sign(device.outputAV1) * regenMotorTorque * device.electricGearRatio
    local regenPower = regenMotorTorque * absAV * device.regenEfficiency
    powerW = -regenPower
    regenW = regenPower
    motorLoadNorm = min(0.85, regenMotorTorque / max(1, device.maxRegenTorque) * 0.75)
    local beforeE = battery.storedEnergy
    battery.storedEnergy = min(battery.energyCapacity, battery.storedEnergy + regenPower * dt)
    device.totalRecoveredJ = (device.totalRecoveredJ or 0) + max(0, battery.storedEnergy - beforeE)
  elseif canStore and (not device.decoupleICE) and (device.generatorChargeKW or 0) > 0.1 and device.hybridType ~= "series" and absAV > 25 then
    local genPowerW = device.generatorChargeKW * 1000
    local dragMotorTorque = min(45, genPowerW / absAV)
    motorTorqueOut = -dragMotorTorque
    shaftRegenTorque = -sign(device.outputAV1) * dragMotorTorque * device.electricGearRatio
    local gainedW = dragMotorTorque * absAV * 0.85
    powerW = -gainedW
    regenW = gainedW
    motorLoadNorm = 0.25
    local beforeE = battery.storedEnergy
    battery.storedEnergy = min(battery.energyCapacity, battery.storedEnergy + gainedW * dt)
    device.totalRecoveredJ = (device.totalRecoveredJ or 0) + max(0, battery.storedEnergy - beforeE)
  end

  device.instantElectricPowerKW = powerW * 0.001
  device.instantRegenKW = regenW * 0.001
  device.instantMotorTorqueNm = motorTorqueOut
  device.instantElectricTorque = shaftElectricTorque
  device.instantElectricLoad = motorLoadNorm
  if device.hybridType == "series" or device.decoupleICE then
    device.outputTorque1 = shaftElectricTorque + shaftRegenTorque
  else
    device.outputTorque1 = iceTorque + shaftElectricTorque + shaftRegenTorque
  end
end

local function updateGFX(device, dt)
  if not device.battery then
    device.battery = energyStorage.getStorage(device.energyStorageName)
  end
  electrics.values.hybridActive = 1
  electrics.values.hybridMotorRPM = device.motorRPM or 0
  electrics.values.hybridMotorPowerKW = device.instantElectricPowerKW or 0
  electrics.values.hybridMaxPowerKW = device.maxMotorPowerKW or 115
  electrics.values.hybridMaxRegenKW = device.maxRegenPowerKW or 90
  electrics.values.hybridMotorTorqueNm = device.instantMotorTorqueNm or 0
  if device.battery and device.battery.energyCapacity > 0 then
    electrics.values.hybridBatterySOC = device.battery.storedEnergy / device.battery.energyCapacity
    electrics.values.hybridBatteryKWh = device.battery.storedEnergy / 3600000
    electrics.values.hybridBatteryCapKWh = device.battery.energyCapacity / 3600000
  else
    electrics.values.hybridBatterySOC = 0
    electrics.values.hybridBatteryKWh = 0
    electrics.values.hybridBatteryCapKWh = 0
  end
end

local function validate(device)
  return true
end

local function calculateInertia(device)
  local outputInertia = 0
  local cumulativeGearRatio = 1
  local maxCumulativeGearRatio = 1
  if device.children and #device.children > 0 then
    local child = device.children[1]
    outputInertia = child.cumulativeInertia
    cumulativeGearRatio = child.cumulativeGearRatio
    maxCumulativeGearRatio = child.maxCumulativeGearRatio
  end

  device.cumulativeInertia = outputInertia / (device.gearRatio * device.gearRatio)
  device.invCumulativeInertia = device.cumulativeInertia > 0 and (1 / device.cumulativeInertia) or 0
  device.cumulativeGearRatio = cumulativeGearRatio * device.gearRatio
  device.maxCumulativeGearRatio = maxCumulativeGearRatio * device.gearRatio
end

local function reset(device, jbeamData)
  device.gearRatio = 1
  device.inputAV = 0
  device.outputAV1 = 0
  device.outputTorque1 = 0
  device.motorAV = 0
  device.motorRPM = 0
  device.electricThrottle = 0
  device.regenTorqueCmd = 0
  device.generatorChargeKW = 0
  device.decoupleICE = false
  device.instantElectricPowerKW = 0
  device.instantRegenKW = 0
  device.instantMotorTorqueNm = 0
  device.instantElectricTorque = 0
  device.instantElectricLoad = 0
  device.totalRecoveredJ = 0
  device.isBroken = false
  applyModularMotorSpecs(device)
  device.battery = energyStorage.getStorage(device.energyStorageName)
  if device.soundRPMSmoother then device.soundRPMSmoother:reset() end
  if device.soundLoadSmoother then device.soundLoadSmoother:reset() end
end

local function new(jbeamData)
  local storageName = jbeamData.energyStorage or "hybridBattery"
  local device = {
    deviceCategories = shallowcopy(M.deviceCategories),
    requiredExternalInertiaOutputs = shallowcopy(M.requiredExternalInertiaOutputs),
    outputPorts = shallowcopy(M.outputPorts),
    name = jbeamData.name,
    type = jbeamData.type,
    uiName = jbeamData.uiName or "Hybrid Electric Drive Unit",
    inputName = jbeamData.inputName,
    inputIndex = jbeamData.inputIndex,
    gearRatio = 1,
    hybridType = "parallel",
    electricGearRatio = jbeamData.electricGearRatio or 2.2,
    maxMotorTorque = jbeamData.maxMotorTorque or 240,
    maxMotorPowerKW = jbeamData.maxMotorPowerKW or 115,
    maxMotorRPM = jbeamData.maxMotorRPM or 18500,
    maxRegenTorque = jbeamData.maxRegenTorque or 150,
    maxRegenPowerKW = jbeamData.maxRegenPowerKW or 90,
    electricalEfficiency = jbeamData.electricalEfficiency or 0.92,
    regenEfficiency = jbeamData.regenEfficiency or 0.85,
    energyStorage = storageName,
    energyStorageName = storageName,
    battery = nil,
    friction = 0,
    cumulativeInertia = 1,
    invCumulativeInertia = 1,
    cumulativeGearRatio = 1,
    maxCumulativeGearRatio = 1,
    isPhysicallyDisconnected = false,
    inputAV = 0,
    outputAV1 = 0,
    outputTorque1 = 0,
    motorAV = 0,
    motorRPM = 0,
    electricThrottle = 0,
    regenTorqueCmd = 0,
    generatorChargeKW = 0,
    decoupleICE = false,
    instantElectricPowerKW = 0,
    instantRegenKW = 0,
    instantMotorTorqueNm = 0,
    instantElectricTorque = 0,
    instantElectricLoad = 0,
    totalRecoveredJ = 0,
    isBroken = false,
    velocityUpdate = updateVelocity,
    torqueUpdate = updateTorque,
    updateGFX = updateGFX,
    updateSounds = nop,
    initSounds = initSounds,
    resetSounds = resetSounds,
    registerStorage = registerStorage,
    reset = reset,
    onBreak = nop,
    validate = validate,
    calculateInertia = calculateInertia
  }

  applyModularMotorSpecs(device)

  return device
end

M.new = new

return M
