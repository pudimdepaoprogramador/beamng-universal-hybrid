# BeamNG Universal Hybrid System

> 🚧 **Work in Progress (Base Structure)** — Repositório base com a arquitetura principal do sistema híbrido universal para **BeamNG.drive**. A versão completa empacotada (incluindo os stubs de todos os 44+ veículos suportados) será disponibilizada em **Releases** quando o projeto for concluído.

Sistema híbrido modular para BeamNG.drive compatível com veículos **FWD (tração dianteira)**, **RWD (tração traseira)** e **AWD / 4x4 (tração integral)**, além da configuração de referência **Ibishu Pessima 1.8 GTz Hybrid (FWD)**.

## Principais Recursos

- **Arquitetura Universal (`universalHybrid.lua`)**:
  - Detecta automaticamente qualquer motor a combustão (gasolina/diesel) e qualquer câmbio (Auto, Manual, DCT, Sequencial ou CVT).
  - Mantém hook persistente em `gearbox.outputTorque1` (sobrevivendo a `selectUpdates()` em todas as trocas de marcha/modo), injetando torque elétrico e frenagem regenerativa exatamente antes do diferencial dianteiro (FWD), traseiro (RWD) ou diferencial central/caixa de transferência (AWD/4x4).
  - Calcula automaticamente a relação ideal do eixo elétrico a partir da relação final do veículo.
  - Sincroniza com os **Modos de Condução nativos (`Ctrl + Q`)** em carros modernos (DSE) e adiciona alternância no menu radial (**Hybrid Mode**) + sliders de Tuning em carros clássicos.
- **8 Variantes de Motor Elétrico (`universal_hybrid_motor`)**:
  - **Mild Hybrid 48V Assist** (`35 kW / 48 cv / 110 Nm`) — combustão sempre ativa; elétrico preenche torque e regenera.
  - **Eco Compact Hybrid Motor** (`75 kW / 102 cv / 170 Nm`) — paralelo suave estilo Prius/Corolla.
  - **Standard Hybrid Motor** (`115 kW / 156 cv / 240 Nm`) — paralelo equilibrado estilo Civic e:HEV *(padrão)*.
  - **Sport Performance Hybrid Motor** (`185 kW / 252 cv / 380 Nm`) — paralelo esportivo estilo Porsche/BMW.
  - **High-Torque Hybrid Motor** (`300 kW / 408 cv / 650 Nm`) — torque instantâneo brutal para V8, picapes e pista.
  - **Hypercar Twin-Core Electric Motor** (`450 kW / 612 cv / 850 Nm`) — potência extrema até 23.000 RPM.
  - **Range-Extender / Series EV Drive** (`220 kW / 300 cv / 480 Nm`) — **100% tração elétrica nas rodas**; motor a combustão opera exclusivamente como gerador recarregando a bateria.
  - **Custom Tunable Electric Motor** — sliders completos na aba **Tuning** (`50–1200 Nm`, `20–750 kW`, `12k–26k RPM`, regeneração, % de assistência Comfort e arquitetura Paralelo / Mild / Série).
- **4 Capacidades de Bateria Independente (`universal_hybrid_battery`)**:
  - **2.5 kWh** (Mild-Hybrid compacto), **6.0 kWh** (Padrão), **12.0 kWh** (Plug-In) e **24.0 kWh** (Performance / Range-Extender) — totalmente separadas do tanque de combustível do veículo.
- **Som Elétrico FMOD Nativo (`universal_hybrid_sound`)**:
  - Usa `ElectricMotor_02.sfxBlend2D.json` inicializado no estágio correto `initSounds()` com 4 perfis selecionáveis: *Sport Performance*, *Race / Formula-E*, *Subtle OEM* e *Silent*.
- **Câmbio eCVT Calibrado (`midsize_ecvt_hybrid.jbeam`)**:
  - Relação continuamente variável calculada (`0.42` a `3.15`, spread `7.5:1`), lockup a `1800 RPM` e duas opções selecionáveis: **Peak-Power 6000 RPM (Tunable)** com sliders no menu Tuning e **Peak-Torque 4500 RPM Spec** para comparação direta.
  - Nova configuração pronta: **Ibishu Pessima 1.8 GTz Hybrid (eCVT)** (`LX_18_GTz_hybrid_eCVT.pc`).
- **Veículo de Referência — Ibishu Pessima 1.8 GTz Hybrid (`vehicles/midsize/`)**:
  - Estética do *2.7 LX V6 Sport GTz* com motor `1.8L` + unidade elétrica paralela no diferencial dianteiro (100% FWD), compatível com todas as 8 variantes de motor elétrico e com os câmbios 4A, 5M e eCVT.

## Estrutura do Repositório

```text
beamng-universal-hybrid/
├── docs/
│   └── ROADMAP.md                                       # Plano de desenvolvimento e próximas etapas
├── lua/
│   └── vehicle/
│       └── controller/
│           └── universalHybrid.lua                      # Controlador híbrido universal (Paralelo / Mild / Série)
└── vehicles/
    ├── common/
    │   └── universal_hybrid/
    │       └── universal_hybrid_parts.jbeam             # 7 motores, 4 baterias e 4 perfis de som FMOD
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
- [x] Assinatura sonora elétrica via FMOD (`ElectricMotor_02`) com 4 perfis e ciclo `initSounds()` corrigido
- [x] Controlador universal persistente para FWD / RWD / AWD / 4x4 (Auto, Manual, DCT, Sequencial e CVT)
- [x] 8 variantes de motor elétrico (Mild 48V, Eco, Standard, Sport, High-Torque, Hypercar, Range-Extender/Série e **Custom Tunable**) + 4 baterias (2.5 a 24 kWh)
- [x] **Câmbio eCVT** calibrado (`0.42–3.15`, Peak Power `6000 RPM` + Peak Torque `4500 RPM` + sliders Tuning) e config pronta `1.8 GTz Hybrid (eCVT)`
- [ ] **Empacotamento completo** (todos os 44+ veículos suportados) e publicação da **Release v1.0**
