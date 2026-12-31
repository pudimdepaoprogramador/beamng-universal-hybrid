# BeamNG Universal Hybrid System

Sistema híbrido modular universal para **BeamNG.drive** compatível com **44 veículos** (**FWD**, **RWD** e **AWD / 4x4**), qualquer motor a combustão (gasolina ou diesel) e qualquer câmbio (Automático, Manual, DCT, Sequencial ou CVT) — além da configuração pronta **Ibishu Pessima 1.8 GTz Hybrid (FWD)** e do painel HUD **Universal Hybrid - Battery & Recovery**.

## Instalação Rápida (Release v1.1.0)

1. Baixe o arquivo **`beamng-universal-hybrid-v1.1.zip`** na aba **[Releases](https://github.com/pudimdepaoprogramador/beamng-universal-hybrid/releases)**.
2. Coloque o `.zip` diretamente na pasta `mods/` do seu diretório de usuário do BeamNG.drive (sem extrair).
3. No jogo, abra **Peças → Modificação Adicional (`Additional Modification`)** em qualquer veículo compatível e selecione **`Universal Hybrid System (FWD/RWD/4x4)`**.
4. Para ativar o painel de bateria e regeneração, abra **ESC → Apps de IU → Adicionar App** e escolha **`Universal Hybrid - Battery & Recovery`**.

## Principais Recursos

- **Arquitetura Universal (`universalHybrid.lua`)**:
  - Detecta automaticamente qualquer motor a combustão e qualquer câmbio do veículo.
  - Mantém hook persistente em `gearbox.outputTorque1` (interceptando `setMode`, `setGearIndex` e `setGearRatio`), injetando torque elétrico e frenagem regenerativa exatamente antes do diferencial dianteiro (FWD), diferencial traseiro (RWD) ou diferencial central/caixa de transferência (AWD/4x4).
  - Calcula automaticamente a relação ideal do eixo elétrico com base na relação final de cada veículo.
  - Sincroniza com os **Modos de Condução nativos (`Ctrl + Q`)** em carros modernos (DSE) e adiciona alternância no menu radial (**Hybrid Mode**) + sliders de Tuning em carros clássicos.
- **Modo EV de Emergência (Failsafe Contínuo — v1.1.0)**:
  - Se o tanque de combustível secar **ou** o motor a combustão quebrar, travar, fundir, sofrer calço hidráulico ou explodir, o controlador desacopla automaticamente o arrasto do motor térmico morto para as rodas nunca travarem.
  - Libera **100% da potência elétrica** sem limite de velocidade do modo Comfort, com suporte completo a marcha à frente e marcha à ré (modos Arcade e Realista) enquanto houver carga na bateria.
- **Painel HUD de Bateria e Recovery (`Universal Hybrid - Battery & Recovery` — v1.1.0)**:
  - App nativo de IU exibindo carga restante em **%** e **kWh** com barra segmentada, medidor bidirecional ao vivo (**RECOVERY ◀ | ▶ EV POWER** em **kW**), energia acumulada recuperada na viagem (**REC Wh/kWh**), status do motor térmico (`ON`, `OFF`, `SEM GAS`, `AVARIADO`), torque e RPM do motor elétrico.
  - Compatível tanto com os 44 carros do **Universal Hybrid** quanto com o **Ibishu Pessima 1.8 GTz Hybrid**.
- **8 Variantes de Motor Elétrico (`universal_hybrid_motor`)**:
  - **Mild Hybrid 48V Assist** (`35 kW / 48 cv / 110 Nm`) — combustão sempre ativa; elétrico preenche torque e regenera.
  - **Eco Compact Hybrid Motor** (`75 kW / 102 cv / 170 Nm`) — paralelo suave estilo Prius/Corolla.
  - **Standard Hybrid Motor** (`115 kW / 156 cv / 240 Nm`) — paralelo equilibrado estilo Civic e:HEV *(padrão)*.
  - **Sport Performance Hybrid Motor** (`185 kW / 252 cv / 380 Nm`) — paralelo esportivo estilo Porsche/BMW.
  - **High-Torque Hybrid Motor** (`300 kW / 408 cv / 650 Nm`) — torque instantâneo brutal para V8, picapes e pista.
  - **Hypercar Twin-Core Electric Motor** (`450 kW / 612 cv / 850 Nm`) — potência extrema até 23.000 RPM.
  - **Range-Extender / Series EV Drive** (`220 kW / 300 cv / 480 Nm`) — **100% tração elétrica nas rodas**; motor a combustão opera exclusivamente como gerador recarregando a bateria.
  - **Custom Tunable Electric Motor** — sliders completos na aba **Tuning → Hybrid Motor Custom** (`50–1200 Nm`, `20–750 kW`, `12k–26k RPM`, regeneração, % de assistência Comfort e arquitetura Paralelo / Mild / Série).
- **4 Capacidades de Bateria Independente (`universal_hybrid_battery`)**:
  - **2.5 kWh** (Mild-Hybrid compacto), **6.0 kWh** (Padrão), **12.0 kWh** (Plug-In) e **24.0 kWh** (Performance / Range-Extender) — totalmente separadas do tanque de combustível.
- **Som Elétrico FMOD Nativo (`universal_hybrid_sound`)**:
  - Usa `ElectricMotor_02.sfxBlend2D.json` inicializado no estágio `initSounds()` com 4 perfis selecionáveis: *Sport Performance*, *Race / Formula-E*, *Subtle OEM* e *Silent*.
- **Veículo de Referência — Ibishu Pessima 1.8 GTz Hybrid (`vehicles/midsize/`)**:
  - Estética do *2.7 LX V6 Sport GTz* com motor `1.8L` + unidade elétrica paralela no diferencial dianteiro (100% FWD), compatível com todas as 8 variantes de motor elétrico, Modo EV de Emergência e HUD de Bateria & Recovery.

## Estrutura do Repositório

```text
beamng-universal-hybrid/
├── docs/
│   └── ROADMAP.md                                       # Histórico e status do projeto
├── lua/
│   └── vehicle/
│       └── controller/
│           └── universalHybrid.lua                      # Controlador híbrido universal + EV Emergency Failsafe
├── ui/
│   └── modules/
│       └── apps/
│           └── UniversalHybridHUD/
│               ├── app.json                             # Manifesto do app HUD de Bateria & Recovery
│               └── app.js                               # Widget AngularJS (SOC, kWh, Recovery kW/Wh, ICE/EV)
└── vehicles/
    ├── common/
    │   └── universal_hybrid/
    │       └── universal_hybrid_parts.jbeam             # 8 motores, 4 baterias e 4 perfis de som FMOD
    └── midsize/                                         # Referência: Ibishu Pessima 1.8 GTz Hybrid
        ├── midsize_hybrid_system.jbeam
        ├── LX_18_GTz_hybrid_A.pc
        ├── info_LX_18_GTz_hybrid_A.json
        └── lua/
            ├── controller/pessimaHybrid.lua
            └── powertrain/hybridMotorShaft.lua
```
