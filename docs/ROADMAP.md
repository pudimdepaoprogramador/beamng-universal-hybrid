# Roadmap — BeamNG Universal Hybrid System

## Concluído
- [x] **Ibishu Pessima 1.8 GTz Hybrid (FWD):** motor elétrico paralelo acoplado ao transeixo dianteiro, bateria independente (6 kWh), tanque de combustível preservado, modos *Comfort / Sport / TC Off* e retorno suave ao modo EV em movimento.
- [x] **Áudio EV via FMOD:** `ElectricMotor_02.sfxBlend2D.json` inicializado no estágio correto `initSounds()` / `updateSounds()` com 4 perfis selecionáveis (*Sport Performance*, *Race / Formula-E*, *Subtle OEM* e *Silent*).
- [x] **Arquitetura Universal (`universalHybrid.lua` + `universal_hybrid_parts.jbeam`):** hook persistente em `gearbox.outputTorque1` (incluindo interceptação de `setMode`, `setGearIndex` e `setGearRatio`) compatível com FWD, RWD e AWD/4x4 em câmbios Auto, Manual, DCT, Sequencial e CVT, com stubs gerados para 44 veículos.
- [x] **8 Variantes de Motor Elétrico + 4 Baterias:**
  - *Mild Hybrid 48V Assist* (`35 kW / 48 cv / 110 Nm`)
  - *Eco Compact* (`75 kW / 102 cv / 170 Nm`)
  - *Standard* (`115 kW / 156 cv / 240 Nm`)
  - *Sport Performance* (`185 kW / 252 cv / 380 Nm`)
  - *High-Torque* (`300 kW / 408 cv / 650 Nm`)
  - *Hypercar Twin-Core* (`450 kW / 612 cv / 850 Nm`)
  - *Range-Extender / Series EV Drive* (`220 kW / 300 cv / 480 Nm` — 100% tração elétrica com motor a combustão atuando apenas como gerador)
  - *Custom Tunable Electric Motor* — sliders completos no menu **Tuning** (`50–1200 Nm`, `20–750 kW`, `12k–26k RPM`, regen, % Comfort e arquitetura Paralelo / Mild / Série)
  - Baterias: `2.5 kWh`, `6.0 kWh`, `12.0 kWh` e `24.0 kWh`.
- [x] **Câmbio eCVT (`midsize_ecvt_hybrid.jbeam` + `1.8 GTz Hybrid (eCVT)`):** relação contínua calculada (`0.42` a `3.15`, spread `7.5:1`), lockup a `1800 RPM`, duas opções selecionáveis (*Peak-Power 6000 RPM / Tunable* e *Peak-Torque 4500 RPM Spec*) e sliders completos em **Tuning → eCVT Calibration**.

## Próxima Etapa Final
- [ ] **Release v1.0:** incluir todos os 44+ stubs de veículos compatíveis, fazer validação final no jogo e publicar o `.zip` pronto na aba **Releases** do GitHub.
