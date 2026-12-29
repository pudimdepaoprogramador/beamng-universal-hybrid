# Roadmap — BeamNG Universal Hybrid System

## Concluído
- [x] **Ibishu Pessima 1.8 GTz Hybrid (FWD):** motor elétrico paralelo acoplado ao transeixo dianteiro, bateria independente (6 kWh), tanque de combustível preservado, modos *Comfort / Sport / TC Off* e retorno suave ao modo EV em movimento.
- [x] **Áudio EV via FMOD:** `ElectricMotor_02.sfxBlend2D.json` inicializado no estágio correto `initSounds()` / `updateSounds()` com 4 perfis selecionáveis (*Sport Performance*, *Race / Formula-E*, *Subtle OEM* e *Silent*).
- [x] **Arquitetura Universal (`universalHybrid.lua` + `universal_hybrid_parts.jbeam`):** hook persistente em `gearbox.outputTorque1` compatível com FWD, RWD e AWD/4x4 em câmbios Auto, Manual, DCT, Sequencial e CVT, com stubs gerados para 44 veículos (serão incluídos no pacote final).
- [x] **7 Variantes de Motor Elétrico + 4 Baterias:**
  - *Mild Hybrid 48V Assist* (`35 kW / 48 cv / 110 Nm`)
  - *Eco Compact* (`75 kW / 102 cv / 170 Nm`)
  - *Standard* (`115 kW / 156 cv / 240 Nm`)
  - *Sport Performance* (`185 kW / 252 cv / 380 Nm`)
  - *High-Torque* (`300 kW / 408 cv / 650 Nm`)
  - *Hypercar Twin-Core* (`450 kW / 612 cv / 850 Nm`)
  - *Range-Extender / Series EV Drive* (`220 kW / 300 cv / 480 Nm` — 100% tração elétrica com motor a combustão atuando apenas como gerador)
  - Baterias: `2.5 kWh`, `6.0 kWh`, `12.0 kWh` e `24.0 kWh`.

## Em Fila (Próximas Etapas)
- [ ] **Civetta Scintilla Quad-Motor Hybrid:** 4 motores elétricos independentes (um em cada roda) com vetorização de torque combinados ao V10 a combustão.
- [ ] **Câmbio eCVT:** relação continuamente variável otimizada para manter o motor a combustão na rotação de melhor torque/potência combinada.
- [ ] **Release v1.0:** incluir todos os stubs de veículos compatíveis, validar no jogo e gerar o `.zip` pronto para instalação na aba **Releases** do GitHub.
