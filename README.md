# BeamNG Universal Hybrid System

> 🚧 **Work in Progress (Base Structure)** — Repositório base com a arquitetura principal do sistema híbrido paralelo universal para **BeamNG.drive**. A versão completa empacotada será disponibilizada em **Releases** quando o projeto for concluído.

Sistema híbrido paralelo modular para BeamNG.drive compatível com veículos **FWD (tração dianteira)**, **RWD (tração traseira)** e **AWD / 4x4 (tração integral)**, além da configuração de referência **Ibishu Pessima 1.8 GTz Hybrid (FWD)**.

## Principais Recursos (Base Atual)

- **Arquitetura Universal (`universalHybrid.lua`)**:
  - Detecta automaticamente qualquer motor a combustão e qualquer câmbio do veículo.
  - Injeta torque elétrico, frenagem regenerativa e recarga por baixa bateria direto na saída do câmbio (`gearbox.outputTorque1`) — atuando antes do diferencial dianteiro (FWD), diferencial traseiro (RWD) ou diferencial central/caixa de transferência (AWD/4x4).
  - Calcula automaticamente a relação ideal do eixo elétrico a partir da relação final do veículo.
  - Integra-se aos **Modos de Condução nativos (`Ctrl + Q`)** em carros modernos (DSE) e adiciona alternância no menu radial (**Vehicle Features → Hybrid Mode**) + sliders de Tuning em carros clássicos.
- **Peças Modulares (`universal_hybrid_parts.jbeam`)**:
  - **Motor elétrico** em slot separado (base `115 kW / 156 cv / 240 Nm`, pronto para múltiplas variantes futuras).
  - **Bateria híbrida independente** do tanque de gasolina/diesel (`6 kWh` ou `12 kWh Plug-In`).
  - **Som elétrico nativo FMOD** (`ElectricMotor_02.sfxBlend2D.json`) com 4 perfis selecionáveis: *Sport Performance*, *Race / Formula-E*, *Subtle OEM* e *Silent*.
- **Modos de Operação**:
  - **Comfort**: saída silenciosa puramente elétrica em baixa carga/velocidade, entrada suave do motor a combustão sob demanda com assistência elétrica parcial (~50%) e retorno automático ao modo EV ao aliviar o acelerador.
  - **Sport**: motor a combustão + 100% de assistência do motor elétrico.
  - **TC Off**: potência combinada máxima (100% ICE + 100% EV) sem controle de tração.
- **Veículo de Referência — Ibishu Pessima 1.8 GTz Hybrid (`vehicles/midsize/`)**:
  - Estética do *2.7 LX V6 Sport GTz* com motor `1.8L` acoplado a motor elétrico paralelo no transeixo dianteiro (100% FWD).

## Estrutura do Repositório

```text
beamng-universal-hybrid/
├── docs/
│   └── ROADMAP.md                                       # Plano de desenvolvimento e próximas etapas
├── lua/
│   └── vehicle/
│       └── controller/
│           └── universalHybrid.lua                      # Controlador híbrido universal (FWD/RWD/AWD/4x4)
└── vehicles/
    ├── common/
    │   └── universal_hybrid/
    │       └── universal_hybrid_parts.jbeam             # Slots modulares (motor, bateria e som FMOD)
    └── midsize/                                         # Referência: Ibishu Pessima 1.8 GTz Hybrid
        ├── midsize_hybrid_system.jbeam
        ├── LX_18_GTz_hybrid_A.pc
        ├── info_LX_18_GTz_hybrid_A.json
        └── lua/
            ├── controller/pessimaHybrid.lua
            └── powertrain/hybridMotorShaft.lua
```

## Próximas Etapas

Confira o planejamento completo em [docs/ROADMAP.md](docs/ROADMAP.md):
- [x] Sistema híbrido paralelo FWD no Ibishu Pessima GTz
- [x] Assinatura sonora elétrica via FMOD (`ElectricMotor_02`) com 4 perfis
- [x] Controlador universal para FWD / RWD / AWD / 4x4 e peças modulares
- [ ] **Civetta Scintilla Quad-Motor Hybrid** (4 motores elétricos individuais nas rodas + motor a combustão)
- [ ] **Variantes de motor elétrico** (Híbrido Leve, Eco Assist, Sport, Monster Torque e Extensor de Alcance / Série)
- [ ] **Câmbio eCVT** calibrado para a faixa ideal de rendimento do conjunto híbrido
- [ ] **Empacotamento completo** (todos os 44+ veículos suportados) e publicação da **Release v1.0**
