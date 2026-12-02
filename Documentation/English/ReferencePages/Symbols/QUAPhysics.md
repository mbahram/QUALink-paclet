---
Template: Symbol
Name: QUAPhysics
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUAPhysics
Keywords: [QUAPhysics, QUALink, TransmonLab, Lindblad, Bloch, Jaynes-Cummings, Rabi, T1, T2, qubit, physics]
SeeAlso: [QUAControllerSimulate, QUAFetch, QUAConnect]
RelatedTutorials: [QUALinkWorkflow, OneSpecThreeConsumers]
RelatedGuides: [QUALink]
Links: ["[TransmonLab](https://reference.wolfram.com/language/TransmonLab/guide/TransmonLab.html)"]
---

## Usage

<code>[QUAPhysics]()[$sim$]</code> runs quantum dynamics on the sampled waveforms produced by <code>[QUAControllerSimulate]()</code>, returning a QUAPhysics object that carries predicted populations, density matrices, and I/Q. The device parameters not supplied by any source fall back to textbook defaults, and a message names them.

<code>[QUAPhysics]()[$sim$, $sys$]</code> takes the physics parameters from a TransmonLab <code>[TransmonSystem]()</code>, while the pulse timeline still comes from $sim$.

<code>[QUAPhysics]()[$sim$, $params$]</code> takes the physics parameters from an explicit [Association]() of rad/s-keyed values.

<code>[QUAPhysics]()[$sim$, $conn$, $qubit$]</code> derives the physics parameters it can from the calibration carried by a <code>[QUAConnect]()</code> for the named qubit; <code>[QUAPhysics]()[$sim$, $conn$]</code> auto-selects the qubit when the connection exposes exactly one.

<code>[QUAPhysics]()[$seq$, $sys$]</code> runs the dynamics directly on a TransmonLab PulseSequence and TransmonSystem, with no QUAControllerSimulate round-trip.

<code>[QUAPhysics]()[$seq$, $sys$, $sweep$]</code> runs the dynamics on a sequence and system swept by a single TransmonLab Sweep.

<code>[QUAPhysics]()[$seq$, $sys$, $sweep_1$, $sweep_2$]</code> runs the dynamics over a two-dimensional sweep.

## Details & Options

- `QUAPhysics` is the physics bridge: it takes sampled waveforms from <code>[QUAControllerSimulate]()</code>, evolves the quantum system under the chosen model, and returns predicted populations and I/Q. The integrator (NDSolve, parameter scales, Lindblad setup) lives in TransmonLab; QUAPhysics is a thin adapter.
- The result is a `QUAPhysics` object wrapping an [Association](); read a field with `phys["prop"]`, and the full key catalog with `phys["Properties"]`.
- A `QUAControllerSimulate` object is an electrical simulation only: it carries the per-element baseband envelopes and sweep metadata, not the qubit. `QUAPhysics` therefore pairs the simulated timeline (the envelope source) with a separate physics source: an explicit `TransmonSystem`, an [Association]() of rad/s-keyed values, a `QUAConnect` calibration, or, in the bare `QUAPhysics[sim]` form, the model defaults. The result records where each parameter came from in `"ParameterSources"` and `"Provenance"`.
- Each dynamics model has a required set of device parameters. `QUAPhysics` resolves them once per call, in this precedence: a user option wins; otherwise the physics-source value (`"Supplied"`); otherwise a value computed from `QUAConnect` calibration (`"Derived"`); otherwise the textbook default, flagged `"MissingDefaulted"` and named by a `QUAPhysics::defaulted` message so an invented qubit is never silent.
- TransmonLab models a single transmon (optionally coupled to one readout cavity). A simulation that drives more than one qubit element is genuinely multi-qubit: `QUAPhysics` does not silently truncate it to the first qubit but emits `QUAPhysics::multiqubit` and returns `Failure["MultiQubitUnsupported", …]`. A single qubit with several readout lanes is allowed; the first readout is modeled and `QUAPhysics::multireadout` lists the rest.
- The other forms take TransmonLab objects directly: a `PulseSequence` and a `TransmonSystem`, optionally with one or two `Sweep` objects. These run the same single-qubit guard and provenance reporting, then delegate the solve to `TransmonPhysics` so their numerics are unchanged.
- The wrapped data aliases TransmonLab's `"FinalDensityMatrices"` under the historical key `"DensityMatrices"`, and stores a back-reference to the originating simulator under `"Simulator"`.
- `phys["PredictedResult"]` returns a [Tabular]() in the same layout <code>[QUAFetch]()</code> gives for a hardware run, so the simulated prediction plugs into the same analysis pipeline as measured data.
- The accessor surface includes computed keys not stored in the data: `"Plot"` (population plot), `"PredictedResult"` (a [Tabular]()), `"Magnitude"` and `"Phase"` (derived from `"PredictedIQ"`), `"PropertyGuide"` (a [Dataset]()), and `"Properties"` (the key list).
- A two-argument accessor descends one level: `phys[key1, key2]` reads `phys[key1][key2]` for a sub-[Association](), or `phys[key1, n]` reads the n-th element of a list value.
- Models other than `"QubitOnly"` need their own parameters: `"JaynesCummings"` and `"Dispersive"` consume `"g"`, `"Chi"`, `"Kappa"`, and `"NMax"`; `"Duffing"` is the multilevel transmon that catches leakage to higher states.
- In `"QubitOnly"` mode the readout I/Q is synthesized from the state populations through the calibration-point options `"ICalibration"` and `"QCalibration"`, each an [Association]() mapping `"Ground"` and `"Excited"` to the I (default `<|"Ground" -> 1.0, "Excited" -> -1.0|>`) and Q (default `<|"Ground" -> 0.0, "Excited" -> 0.0|>`) values the two basis states report; override them to match a measured readout contrast.
- Inherited TransmonLab options pass through unchanged: `"ChebyshevNodes"` for amplitude-sweep acceleration (a 3-5x speedup), `"AdditionalEquations"` for injecting custom ODEs (spin-echo refocus, conditional jumps), the `"ReturnEquations"` and `"ReturnSolution"` transparency modes, and the full NDSolve option surface.
- `"BlochTrajectories"` and `"Solutions"` carry one entry per sweep point only on the per-point solver path. Under Chebyshev sweep acceleration, which the default `"ChebyshevNodes" -> Automatic` enables once a sweep exceeds 25 points, both come back as an empty list because the accelerated path interpolates the observables instead of retaining every trajectory. Pass `"ChebyshevNodes" -> None` (or keep the sweep to 25 points or fewer) to populate them.

The following options can be given:

| "Model" | "QubitOnly" | dynamics model: "QubitOnly", "JaynesCummings", "Dispersive", or "Duffing" |
| --- | --- | --- |
| "OmegaMax" | 2 Pi * 30*^6 | peak Rabi frequency (rad/s) |
| "T1" | 50*^-6 | relaxation time (s) |
| "T2" | 30*^-6 | dephasing time (s) |
| "DetuningQubit" | 0 | qubit-drive detuning (rad/s) |
| "DetuningResonator" | 0 | resonator-readout detuning (rad/s) |
| "g" | 2 Pi * 100*^6 | qubit-resonator coupling (JaynesCummings, rad/s) |
| "Chi" | 2 Pi * 2*^6 | dispersive shift (JaynesCummings, rad/s) |
| "Kappa" | 2 Pi * 1*^6 | cavity linewidth (JaynesCummings, rad/s) |
| "EpsilonMax" | 2 Pi * 5*^6 | peak readout drive amplitude (JaynesCummings, rad/s) |
| "NMax" | 5 | Fock-space truncation (JaynesCummings) |
| "InitialState" | "Ground" | starting density matrix: "Ground", "Excited", or a numeric matrix |

## Basic Examples

The solve is entirely local: a small Power Rabi sweep compiles, simulates, and evolves in one pass. Compile a six-point amplitude sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline simulator:

```wl
sim = QUAControllerSimulate[prog]
```

Run QubitOnly dynamics, where T1 and T2 set the Lindblad rates and OmegaMax sets the peak Rabi frequency; the bare object renders as a summary box:

```wl
phys = QUAPhysics[sim, "Model" -> "QubitOnly", "OmegaMax" -> 2 Pi*30*^6,
   "T1" -> 50*^-6, "T2" -> 30*^-6]
```

The predicted populations versus the sweep axis show the textbook Rabi shape, modulated by Lindblad damping at the long-amplitude limit:

```wl
phys["Plot"]
```

The prediction rolls up as a [Tabular]() in the same layout <code>[QUAFetch]()</code> gives for a hardware run, so downstream analysis works identically:

```wl
phys["PredictedResult"]
```

## Scope

### Envelope source and physics source

Every form pairs an envelope source (the simulated timeline) with a physics source (where the device parameters come from). Several forms take TransmonLab objects, so load TransmonLab to bring its symbols into scope:

```wl
Needs["WolframQuantumComputation`TransmonLab`"]
```

Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The bare form takes its parameters from options over the model defaults; anything required but not supplied is defaulted with a message:

```wl
QUAPhysics[sim, "OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6]
```

Passing a `TransmonSystem` as the second argument takes the physics from the system, with options still overriding individual parameters:

```wl
QUAPhysics[sim, TransmonSystem["T1" -> 50*^-6, "T2" -> 30*^-6]]
```

Passing an [Association]() supplies the parameters explicitly, in the rad/s keys the solver consumes:

```wl
QUAPhysics[sim, <|"OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6|>]
```

Passing a `QUAConnect` and a qubit name derives the parameters it can from the connection's calibration (peak Rabi from the calibrated x180 area, detunings and anharmonicity from the frequencies), names them through `QUAPhysics::derived`, and defaults the characterization-only parameters that calibration does not hold:

```wl
#| eval: false
conn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
QUAPhysics[sim, conn, "qA1"]
```

```wl
#| file: artifacts/physics_conn.wxf
#| style: Output
```

The TransmonLab passthrough form takes a `PulseSequence` and a `TransmonSystem` directly, with no QUAControllerSimulate round-trip. Build a sequence from a Gaussian drive and a readout window:

```wl
seq = PulseSequence[Drive[Pulse["Gaussian", 100], "Qubit"], Readout["Resonator", 200]]
```

Build the transmon system with its relaxation and dephasing times:

```wl
sys = TransmonSystem["T1" -> 50*^-6, "T2" -> 30*^-6]
```

The same solver runs on the pair and returns the same wrapper:

```wl
QUAPhysics[seq, sys, "OmegaMax" -> 2 Pi*30*^6]
```

The three-argument form sweeps the sequence and system with a single TransmonLab `Sweep`. Reuse the sequence and system, and build a small amplitude sweep:

```wl
seq = PulseSequence[Drive[Pulse["Gaussian", 100], "Qubit"], Readout["Resonator", 200]]
```

Build the system:

```wl
sys = TransmonSystem["T1" -> 50*^-6, "T2" -> 30*^-6]
```

Define a six-point amplitude sweep:

```wl
sweep = Sweep["Amplitude", Range[0, 1, 0.2]]
```

The swept solve returns a QUAPhysics object carrying one prediction per sweep value:

```wl
QUAPhysics[seq, sys, sweep, "OmegaMax" -> 2 Pi*30*^6]["SweepValues"]
```

### Four models

`"QubitOnly"` is the 2-level Bloch/Lindblad path, fast and ideal for Rabi, T1, Ramsey, and Echo. `"JaynesCummings"` is the full qubit-resonator model with dispersive readout and cavity dynamics (needs g, Chi, Kappa, NMax). `"Dispersive"` is the effective qubit-plus-cavity model with the qubit-resonator entanglement eliminated. `"Duffing"` is the multilevel transmon with anharmonicity that catches leakage to higher states. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The chosen model is recorded on the result:

```wl
QUAPhysics[sim, "Model" -> "QubitOnly", "OmegaMax" -> 2 Pi*30*^6,
   "T1" -> 50*^-6, "T2" -> 30*^-6]["Model"]
```

### Parameter resolution and provenance

Each model declares the device parameters it needs: `"QubitOnly"` needs `"OmegaMax"`, `"T1"`, `"T2"`; the resonator models add `"g"` or `"Chi"`, `"Kappa"`, `"EpsilonMax"`, and a resonator detuning; `"Duffing"` adds `"Anharmonicity"`. `QUAPhysics` resolves each one once per call and records the outcome under `"ParameterSources"`, a [Association]() mapping every parameter to one of three tags:

| `"Supplied"` | from a user option, or from the `TransmonSystem` / `Association` physics source |
| --- | --- |
| `"Derived"` | computed from `QUAConnect` calibration |
| `"MissingDefaulted"` | not available from any source; the model default was used and a message was issued |

Compile, simulate, and solve a bare sweep, supplying nothing:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]];
phys = QUAPhysics[QUAControllerSimulate[prog]]
```

With no physics source, `QUAPhysics::defaulted` fires naming `"OmegaMax"`, `"T1"`, `"T2"`, and every required parameter reads back as `"MissingDefaulted"`:

```wl
phys["ParameterSources"]
```

`"Provenance"` summarizes the physics source and the missing-defaulted set for the whole solve:

```wl
phys["Provenance"]
```

When the source is a `QUAConnect`, the derivable parameters become `"Derived"` (with `QUAPhysics::derived` stating the formula and the Hz-to-rad/s conversion), while characterization-only parameters such as `"T1"`, `"T2"`, `"g"`, and `"Kappa"` stay `"MissingDefaulted"` and the message points at [TransmonPhysicsFit](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonPhysicsFit) for recovering them from data. `"OmegaMax"` is derived as `Pi / (XYDriveDuration * XYDriveTimeAverage * 1e-9)` from the calibrated x180 pi-pulse area, exact only at the calibrated amplitude.

## Options

### Model

`"Model"` chooses the dynamics. `"QubitOnly"` (default) is the fast Bloch/Lindblad path; the other models add the resonator. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The Model key reports the resolved choice:

```wl
QUAPhysics[sim, "Model" -> "QubitOnly", "OmegaMax" -> 2 Pi*30*^6,
   "T1" -> 50*^-6, "T2" -> 30*^-6]["Model"]
```

### OmegaMax

`"OmegaMax"` is the peak Rabi frequency in rad/s, defaulting to `2 Pi * 30*^6`. It sets the drive scale relative to T1 and T2; together they determine how much Rabi oscillation fits in the simulation window. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The Parameters table echoes the OmegaMax used in the solve:

```wl
QUAPhysics[sim, "OmegaMax" -> 2 Pi*40*^6, "T1" -> 50*^-6,
   "T2" -> 30*^-6]["Parameters"]["OmegaMax"]
```

### T1, T2

`"T1"` and `"T2"` are the relaxation and dephasing times in seconds, defaulting to `50*^-6` and `30*^-6`. T1 sets the relaxation rate; T2 is the total dephasing time, related to the pure-dephasing time through ``1/T2 = 1/(2 T1) + 1/Tphi``, with Tphi computed internally. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The Parameters table echoes the relaxation time used:

```wl
QUAPhysics[sim, "T1" -> 80*^-6, "T2" -> 40*^-6]["Parameters"]["T1"]
```

### DetuningQubit, DetuningResonator

`"DetuningQubit"` and `"DetuningResonator"` are the drive-system detunings in rad/s, both defaulting to 0. Use a qubit detuning for Ramsey-style experiments where the drive is offset from the qubit transition. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The qubit detuning is recorded in the Parameters table:

```wl
QUAPhysics[sim, "DetuningQubit" -> 2 Pi*1*^6]["Parameters"]["DetuningQubit"]
```

### g, Chi, Kappa

`"g"`, `"Chi"`, and `"Kappa"` are the qubit-resonator coupling, dispersive shift, and cavity linewidth in rad/s. They are used by the JaynesCummings and Dispersive models. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The dispersive shift is recorded in the Parameters table:

```wl
QUAPhysics[sim, "Chi" -> 2 Pi*3*^6]["Parameters"]["Chi"]
```

### NMax

`"NMax"` is the Fock-space truncation for the resonator (JaynesCummings), defaulting to 5. Increase it if predictions show population saturation at the boundary of the truncated Fock space. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The truncation is recorded in the Parameters table:

```wl
QUAPhysics[sim, "NMax" -> 8]["Parameters"]["NMax"]
```

### InitialState

`"InitialState"` is the starting density matrix. `"Ground"` (default) starts in the ground state; `"Excited"` starts in the excited state, the standard choice for T1 measurements. A numeric density matrix may also be passed. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The starting state is recorded in the Parameters table:

```wl
QUAPhysics[sim, "InitialState" -> "Excited"]["Parameters"]["InitialState"]
```

## Applications

## Properties and Relations

### Quantum-state outputs

Compile and simulate a small sweep, then solve:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

Run the physics:

```wl
phys = QUAPhysics[sim, "OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6]
```

`"Populations"` is the [Association]() of ground- and excited-state populations versus the sweep axis, the most common Lindblad output:

```wl
phys["Populations"]
```

`"DensityMatrices"` is the final density matrix at readout time per sweep point; it is the historical QUALink alias of TransmonLab's `"FinalDensityMatrices"`. The six-point sweep gives six matrices:

```wl
Length @ phys["DensityMatrices"]
```

---

`"BlochTrajectories"` is the list of {x, y, z} Bloch coordinates at each timestep (QubitOnly model), one trajectory per sweep point. It is filled only on the per-point solver path, so a sweep of 25 points or fewer (or `"ChebyshevNodes" -> None`) keeps the trajectories, while a longer sweep under default Chebyshev acceleration returns an empty list. Compile an 11-point sweep, under the 25-point threshold:

```wl
trajProg = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.1]]
```

The trajectory list carries one entry per sweep point:

```wl
Length @ QUAPhysics[QUAControllerSimulate[trajProg], "OmegaMax" -> 2 Pi*30*^6,
   "T1" -> 50*^-6, "T2" -> 30*^-6]["BlochTrajectories"]
```

### I/Q prediction

Compile, simulate, and solve a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

Run the physics:

```wl
phys = QUAPhysics[sim, "OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6]
```

`"PredictedIQ"` is the predicted measurement I/Q from the demodulation chain, directly comparable to a hardware fetch:

```wl
phys["PredictedIQ"]
```

`"Magnitude"` is computed from `"PredictedIQ"` as the elementwise `Sqrt[I^2 + Q^2]`:

```wl
phys["Magnitude"]
```

`"Phase"` is the two-argument `ArcTan[I, Q]` of the same predicted I/Q:

```wl
phys["Phase"]
```

`"PredictedResult"` is a [Tabular]() in the same layout <code>[QUAFetch]()</code> produces, so it feeds the same analysis:

```wl
phys["PredictedResult"]
```

### Visualization and summary

Compile, simulate, and solve a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

Run the physics:

```wl
phys = QUAPhysics[sim, "OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6]
```

`"Plot"` is the auto-rendered population-versus-sweep visualization (a Legended ListLinePlot), the fastest sanity check:

```wl
phys["Plot"]
```

`"Parameters"` is the [Association]() of all physics parameters used in the solve, useful for checking what the fitter actually fit:

```wl
Take[Keys @ phys["Parameters"], UpTo[8]]
```

`"ParameterSources"` reports the provenance of each resolved parameter, `"Supplied"`, `"Derived"`, or `"MissingDefaulted"`:

```wl
phys["ParameterSources"]
```

`"Provenance"` is the [Association]() summarizing the physics source and the missing-defaulted set for the solve:

```wl
phys["Provenance"]
```

`"Model"` reports which dynamics model was used:

```wl
phys["Model"]
```

### Sweep context

Compile, simulate, and solve a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

Run the physics:

```wl
phys = QUAPhysics[sim, "OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6]
```

`"SweepKey"` is inherited from the simulator, or None when there is no sweep:

```wl
phys["SweepKey"]
```

`"SweepValues"` carries the sweep parameter values, propagated unchanged from the simulator:

```wl
phys["SweepValues"]
```

### Solver internals

`"Solutions"` is the list of raw InterpolatingFunctions per sweep point, used to evaluate the trajectory at arbitrary times. Like `"BlochTrajectories"`, it is filled only on the per-point solver path and comes back empty under default Chebyshev acceleration for sweeps longer than 25 points. Compile an 11-point sweep, under the threshold:

```wl
solProg = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.1]]
```

The solution list carries one InterpolatingFunction per sweep point:

```wl
Length @ QUAPhysics[QUAControllerSimulate[solProg], "OmegaMax" -> 2 Pi*30*^6,
   "T1" -> 50*^-6, "T2" -> 30*^-6]["Solutions"]
```

---

Recompile and solve a small sweep to read its timing:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

Run the physics:

```wl
phys = QUAPhysics[sim, "OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6]
```

`"ExecutionTime"` is the wall-clock duration of the solve in seconds, useful for performance tuning:

```wl
phys["ExecutionTime"]
```

`"PropertyGuide"` is a [Dataset]() describing every property, its type, and its meaning:

```wl
phys["PropertyGuide"]
```

`"Properties"` is the sorted catalog of every available property name:

```wl
phys["Properties"]
```

## Possible Issues

### Unknown property key

`QUAPhysics::undefprop` fires and `Missing["KeyAbsent", …]` is returned when a property accessor is called with a key not in the object's table: not a stored key, not a computed property, and not a recognized multi-argument accessor. Compile, simulate, and solve a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

Run the physics:

```wl
phys = QUAPhysics[sim, "OmegaMax" -> 2 Pi*30*^6, "T1" -> 50*^-6, "T2" -> 30*^-6]
```

Accessing an unknown key returns Missing, and the valid keys live in `phys["Properties"]`:

```wl
phys["Bogus"]
```

---

### Multi-qubit programs are not supported

TransmonLab models a single transmon. When a simulation drives more than one qubit element, `QUAPhysics::multiqubit` fires and the call returns a typed `Failure` instead of silently modeling the first qubit. Compile a two-drive program:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Qubit2" -> {5.0*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.5]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

The solve refuses with `Failure["MultiQubitUnsupported", …]`:

```wl
QUAPhysics[sim]
```

A single qubit read out on several lanes is not multi-qubit: there `QUAPhysics::multireadout` warns, the first readout is modeled, and the solve proceeds.

---

### Required parameters were defaulted

When a required device parameter is supplied by no source, `QUAPhysics::defaulted` fires, the model default is used, and `phys["ParameterSources"]` flags the parameter `"MissingDefaulted"`. Characterization-only parameters such as `"T1"`, `"T2"`, `"g"`, and `"Kappa"` are never in `QUAConnect` calibration; recover them from data with [TransmonPhysicsFit](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonPhysicsFit). Compile, simulate, and solve a bare sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Simulate it locally:

```wl
sim = QUAControllerSimulate[prog]
```

Solving with no physics source defaults the required parameters and names them:

```wl
QUAPhysics[sim]["ParameterSources"]
```

---

### Property computation failed

`QUAPhysics::failprop` fires when a property's value is itself a `Failure`, for example a predicted I/Q stored as a `Failure` because the Lindblad solve produced no usable output. Build a QUAPhysics object whose `"PredictedIQ"` was stored as a Failure:

```wl
phys = QUAPhysics[<|"PredictedIQ" ->
   Failure["SolveFailed", <|"Reason" -> "the Lindblad solve produced no usable output"|>]|>]
```

Reading it re-emits that inner Failure, preserving it for diagnostics:

```wl
phys["PredictedIQ"]
```

## Neat Examples
