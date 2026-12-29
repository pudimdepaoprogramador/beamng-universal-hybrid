# Roadmap — BeamNG Universal Hybrid System

## Concluído (Base v0.1)
- [x] **Ibishu Pessima 1.8 GTz Hybrid (FWD):** motor elétrico paralelo acoplado ao transeixo dianteiro, bateria independente (6 kWh), tanque de combustível preservado, modos *Comfort / Sport / TC Off*.
- [x] **Áudio EV via FMOD:** migração para `ElectricMotor_02.sfxBlend2D.json` com 4 perfis selecionáveis (*Sport Performance*, *Race / Formula-E*, *Subtle OEM* e *Silent*).
- [x] **Retorno suave ao modo EV:** histerese recalibrada para desligar o motor a combustão em movimento leve no modo *Comfort*.
- [x] **Arquitetura Universal (`universalHybrid.lua` + `universal_hybrid_parts.jbeam`):** injeção de torque na saída do câmbio (`gearbox.outputTorque1`) compatível com FWD, RWD e AWD/4x4, com stubs gerados para 44 veículos (serão incluídos no pacote final).

## Em Fila (Próximas Etapas)
- [ ] **Civetta Scintilla Quad-Motor Hybrid:** 4 motores elétricos independentes (um em cada roda) com vetorização de torque combinados ao V10 a combustão.
- [ ] **Variantes de Motor Elétrico (no slot `universal_hybrid_motor`):**
  - *Mild Hybrid* (assistência leve de torque)
  - *Eco Assist* (foco em economia e cruzeiro urbano)
  - *Standard* (`115 kW / 240 Nm` — atual)
  - *Sport Performance* (alta potência)
  - *Extreme Torque* (arrancada brutal)
  - *Range Extender / Híbrido em Série* (tração 100% elétrica com motor a combustão atuando como gerador)
- [ ] **Câmbio eCVT:** relação continuamente variável otimizada para manter o motor a combustão na rotação de melhor torque/potência combinada.
- [ ] **Release v1.0:** incluir todos os stubs de veículos compatíveis, validar no jogo e gerar o `.zip` pronto para instalação na aba **Releases** do GitHub.
