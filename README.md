# Solar PV MPPT Boost Converter

Standalone PV generation model in MATLAB/Simulink. The model uses a Simscape Electrical PV source, a boost converter, and a closed-loop Perturb & Observe (P&O) controller to operate the panel near its maximum-power point.

## Files

- `pv_mppt_boost.slx` — Simulink model.
- `build_mppt.m` — script that creates and saves the model.
- `assets/op2.jpeg` — PV power scope screenshot.
- `assets/op1.jpeg` — output-voltage scope screenshot.

## Model setup

- **PV source:** Solar Cell block configured for 60 series cells, `Isc = 7.84 A`, `Voc = 0.605 V` per cell, and a constant irradiance of `1000 W/m²`.
- **Temperature:** held constant at `25°C` using the PV block's `TFIXED` setting; it is not varied during this simulation.
- **Measurements:** voltage and current sensors feed physical-signal converters; the resulting `VPV` and `IPV` signals are combined and selected through a Bus Creator/Bus Selector path.
- **Boost stage:** `Rin = 0.1 Ω`, `Cin = 100 µF`, `Lboost = 2 mH`, `Cout = 330 µF`, and `Rload = 16.9 Ω`, with a MOSFET and diode.
- **Simulation:** fixed-step discrete model step `5 µs`; the Simscape Solver Configuration block uses its local backward-Euler solver with a `5 µs` sample time. The PWM carrier period is `100 µs` (10 kHz).

## MPPT and control

The MATLAB Function block implements P&O using delayed PV voltage and current samples. It calculates `P = VPV × IPV`, then compares `dP` and `dV` with their previous samples. When `|dP|` exceeds `1e-3`, it steps `Vref` by `0.2 V`: if power increased, it perturbs in the direction of `dV`; if power decreased, it reverses direction. Otherwise, it holds the reference. The reference starts at `28.5 V` and is limited to `15–32.5 V`. The MPPT inputs are sampled every `10 ms`.

The voltage error is `VPV - Vref`. A discrete PI controller (`Kp = 0.05`, `Ki = 25`, sample time `5 µs`) drives the PWM comparator. Its output is limited to `0.10–0.85`; the comparator compares it with a 0–1 sawtooth carrier to create the MOSFET gate command. The PI gains are initial simulation values, not the result of a formal controller optimization.

## Component sizing notes

Using the module's approximate `Vmpp = 29 V`, and the shown output of about `59.5 V`, the ideal boost duty ratio is approximately `1 - 29/59.5 = 0.51`. At 10 kHz, `Lboost = 2 mH` gives a first-order inductor ripple estimate of about `0.74 A` peak-to-peak:

`ΔIL ≈ Vin × D / (L × fs)`

At `Vout ≈ 59.5 V` and `Rload = 16.9 Ω`, the load current is about `3.5 A`. `Cout = 330 µF` gives an ideal capacitive ripple estimate around `0.55 V`:

`ΔVout ≈ Iout × D / (C × fs)`

These are approximate CCM estimates; switch drops, ESR, startup behavior, and the Simscape network affect the actual waveforms. `Cin = 100 µF` provides input decoupling, while `Rin` adds a small series resistance.

## Scope results

The supplied screenshots show PV power settling near `218 W` and load voltage settling near `59.5 V` for the shown `1000 W/m²`, `25°C` case.

### PV power (`PPV = VPV × IPV`)

![PV power scope](assets/op2.jpeg)

### Load voltage (`Vout`)

![Load voltage scope](assets/op1.jpeg)

## Running

Open the project folder in MATLAB with Simulink and Simscape Electrical available, then run `build_mppt.m`. The script rebuilds and saves `pv_mppt_boost.slx`.

## Why there is no `powergui`

This model is built with Simscape Electrical components (`fl_lib` and `ee_lib`), not the legacy Specialized Power Systems (SPS) blocks. Simscape networks use a **Solver Configuration** block and the Simscape local solver; `powergui` configures SPS networks and does not configure this Simscape electrical network. Starting in MATLAB R2026a, the legacy SPS library is removed, so this project keeps the existing Simscape implementation rather than replacing it with unavailable SPS blocks.

Consequently, the model does **not** contain a `powergui` block and does not literally satisfy a requirement that specifically mandates `powergui`. Adding one alone would not configure this plant; it would require rebuilding the electrical network with SPS blocks.
