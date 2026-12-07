---
Template: Symbol
Name: QUAProgram
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUAProgram
Keywords: [QUAProgram, QUALink, QUA, compiler, OPX, OPX1000, IR, preset, sweep, pulse, Python emission]
SeeAlso: [QUAControllerSimulate, QUAExecute, QUAConnect, QUAPhysics]
RelatedTutorials: [QUALinkWorkflow, OneSpecThreeConsumers]
RelatedGuides: [QUALink]
Links: ["[Quantum Machines QUA documentation](https://docs.quantum-machines.co/)"]
---

## Usage

<code>[QUAProgram]()[$rule_1$, $rule_2$, …]</code> compiles a physicist-friendly list of rules into a complete QUA program object, returning a QUAProgram that carries the emitted Python source, the OPX configuration, sampled waveforms, the intermediate representation, and sweep metadata.

<code>[QUAProgram]()["Qubit" -> $drive$, "Resonator" -> $freq$, $sweep$]</code> declares a drive element and a readout element together with the sweep axis $sweep$.

<code>[QUAProgram]()["Qubit" -> $drive$, "Coupler" -> {0, $flux$}, "Resonator" -> $freq$, "Sequence" -> $seq$]</code> adds a played flux (z) element together with the drive and readout, where $seq$ plays the flux trajectory with `"Play" -> "Coupler"` and brackets it with `"Align"`; this is the form that emits a native two-qubit gate such as `cz`.

<code>[QUAProgram]()["Preset" -> $name$, "Qubit" -> $drive$, "Resonator" -> $freq$]</code> expands a built-in preset such as TimeRabi or PowerRabi into its canonical rule set and compiles the result.

## Details & Options

- <code>[QUAProgram]()</code> is the QUALink compiler entry point: every downstream symbol, <code>[QUAControllerSimulate]()</code>, <code>[QUAExecute]()</code>, and <code>[QUAPhysics]()</code>, reads the intermediate representation it produces, so one specification serves all consumers with no language ferry.
- The result is a `QUAProgram` object wrapping an [Association](); read a field with `prog["prop"]`, the full key catalog with `prog["Properties"]`, and an annotated catalog with `prog["PropertyGuide"]`. A two-argument accessor drills one level into a nested key, as in `prog["Elements", name]`, `prog["Config", key]`, or `prog["Variables", name]`, and `prog["PropertyGuide", prop]` drills the guide into one property.
- Rules fall into three buckets: element rules (`"Qubit"`, `"Resonator"`, `"Coupler"`, `"FluxLine"`), sweep rules (`"Amplitude"`, `"Duration"`, `"Frequency"`, `"Wait"`, `"Flux"`, or any custom symbol), and option rules (`"Averages"`, `"Hardware"`, `"Name"`, `"Thermalization"`, and the readout and measurement options below).
- The `"Qubit"` rule defines the drive element: the microwave XY control line tuned to the qubit's `|0>` → `|1>` transition, whose envelope drives coherent Rabi rotations on the Bloch sphere. This is the line that realizes single-qubit gates. Its value is the canonical `{freq, pulse, {t, tMin, tMax}}` triple; `{freq, pulse}` and a bare sequence list for Ramsey or Echo are also accepted. The same envelope flows to the OPX DAC, the timeline simulator, and the Lindblad solver.
- The drive envelope can take several forms, each matching a way a physicist specifies a pulse. A symbolic expression in `t` is an analytic shape: a smooth Gaussian or DRAG envelope is the standard choice because a transmon is only weakly anharmonic, so a soft envelope keeps the drive's spectral bandwidth below the anharmonicity and avoids exciting the non-computational `|2>` state that a hard square edge would populate. An [InterpolatingFunction](), [TimeSeries](), [NumericArray](), or pre-sampled list carries a numerically defined envelope, the form an optimal-control (GRAPE-style) or measured-and-shaped pulse takes when it has no closed form. A bare numeric constant or the named `"Square"` shape is the flat, constant-amplitude resonant drive used for spectroscopy and for the simplest Rabi drive; its unit amplitude is then scaled by `"DriveAmplitude"`.
- A multi-pulse sequence list, `{freq, {pulse1, "Wait", pulse2, …}}` (optionally with an explicit iterator as a third element), interleaves pulses with free-evolution gaps (`"Wait"`, `"HalfWait"`) and amplitude-scaled replays (`{pulse, amp}`). This is the form for time-separated protocols: a Ramsey sequence ($\pi/2$, free precession, $\pi/2$) converts the qubit's detuning and its $T_2^{*}$ dephasing into a measurable fringe, while a Hahn echo ($\pi/2$, wait, $\pi$, wait, $\pi/2$) inserts a refocusing $\pi$ pulse that reverses quasi-static dephasing, so its decay reports the longer $T_2$ rather than $T_2^{*}$.
- The `"Sequence"` rule (`"Sequence" -> {…}`) is an escape hatch that supplies an explicit pulse sequence straight to the intermediate representation, bypassing the inferred element-to-sequence lowering; reach for it when the protocol is not one of the patterns QUALink infers from the element and sweep rules.
- Each `"Sequence"` item lowers by its shape to one intermediate-representation action. A bare pulse item plays the drive element; `"Play" -> "name"` plays that named element's own pulse, on any line (drive or flux), which is how a flux trajectory reaches a z element; `"Align"` and `"Align" -> {elem1, elem2, …}` emit an align across all elements or the listed subset; `"Wait" -> ns` is a wait; `"Phase" -> angle` is a frame rotation (`frame_rotation_2pi`); `"Readout"` is a measure, and `"Readout" -> sym` a measure that binds the result to a variable for feed-forward; `If[cond, then]`, `If[cond, then, else]`, and `"While" -> {cond, body}` are the QUA control-flow forms; and `"StrictTiming" -> body`, `"ForEach" -> {var, vals, body}`, and `"Chirp" -> params` carry their namesakes.
- The `"Resonator"` rule defines the readout element from a bare frequency and auto-generates a constant readout pulse (default 200 ns, amplitude 0.4). Physically this is the dispersive-readout cavity: coupled to the qubit, its resonance shifts by $\pm\chi$ (the dispersive shift $\chi = g^2/\Delta$) depending on whether the qubit is in `|0>` or `|1>`, so probing the cavity and demodulating the reflected tone maps the qubit state onto a point in the `(I, Q)` plane.
- The `"FluxLine"` rule (value `{0, "DC"}`) defines a DC-bias element with a single output and no oscillator. It is the flux-bias line of a tunable transmon: a DC current sets the magnetic flux threading the SQUID loop, which tunes the qubit frequency, so this element parks the qubit at a chosen operating point, often the flux sweet spot where $\partial f / \partial \Phi = 0$ and the qubit is first-order insensitive to flux noise, or biases a tunable coupler to a fixed operating point.
- A played flux (z) element is declared `"name" -> {0, flux}`, or `"name" -> {0, flux, {t, tMin, tMax}}` for a symbolic trajectory, and is distinct from the static `{0, "DC"}` bias above: it owns a single output that *plays* a baseband flux pulse, listed in its `operations`, rather than holding a constant offset. The `flux` value takes the same forms as a drive envelope, a sample list, a named `"Square"`, a numeric constant, an [InterpolatingFunction](), a [NumericArray](), or a symbolic expression in `t`, but it is sampled amplitude-preserving (clipped to the DAC range `[-1, 1]`, never peak-normalized), because the flux level is physical: it sets the detuning that brings `|11>` to the `|02>` avoided crossing. A square trajectory held for $T = \pi / (\sqrt{2}\, g)$ at zero detuning realizes the native two-qubit `cz`. The element is played from a `"Sequence"` with `"Play" -> "name"`.
- Each standard sweep key names a different physical axis and a different canonical experiment; the key takes a list or a [Range]() and the sampler emits one variant waveform per point.
- `"Amplitude"` sweeps the drive amplitude at fixed length: a power-Rabi experiment. The rotation angle is proportional to the amplitude, so the oscillation in the readout calibrates the amplitude that delivers a $\pi$ pulse.
- `"Duration"` sweeps the pulse length at fixed amplitude: a time-Rabi experiment, whose oscillation frequency is the Rabi frequency $\Omega$.
- `"Frequency"` sweeps a detuning around the element's configured intermediate frequency: spectroscopy. It locates the qubit transition (qubit spectroscopy) or the cavity resonance (resonator spectroscopy) and measures its linewidth.
- `"Wait"` sweeps a free-evolution delay: the time-domain coherence experiments. After an excitation, a single wait measures the energy-relaxation time $T_1$; inside a Ramsey or echo sequence the same delay measures the dephasing times $T_2^{*}$ and $T_2$.
- `"Flux"` sweeps the DC offset on a `"FluxLine"`: flux spectroscopy. It maps the qubit frequency against applied flux (the SQUID tuning curve), locating the sweet spots and any avoided crossings with neighboring modes.
- Any non-standard key, such as a Greek letter, is a custom parameter substituted into the pulse expression, emitting one variant waveform per value. This drives parametric studies of the pulse itself, for example scanning the DRAG coefficient to minimize leakage.
- A two-axis sweep is given as `"Sweep" -> {{key1, vals1}, {key2, vals2}}` and runs the experiment over the outer product of the two axes. The canonical case is the chevron, a `"Frequency"` by `"Duration"` (or `"Frequency"` by `"Amplitude"`) map whose Rabi oscillations speed up and lose contrast as the drive moves off resonance, tracing the characteristic V-shaped fringe.
- TotalShots is exactly SweepPoints times Averages; inspect `prog["SweepValues"]` after construction to confirm the realised cadence.
- Duration sweep values are clock-quantized. The OPX clocks waveforms in increments of 4 ns, so any non-4-divisible entry in a duration sweep is rounded up by the waveform sampler.
- When `"Hardware"` is a <code>[QUAConnect]()</code> Cloud handle, the hardware profile (controllers, FEMs, upconverters, ports) and per-qubit calibration auto-derive from the handle's wiring, port table, and calibration; `"QubitMap"` then names which qubit each element targets. An element the map leaves out goes on the line its role plays on (a drive on `xy`, a readout on `rr`) of the one qubit the map names; when the map names more than one qubit, the program fails with `QUAProgram::unmappedElement`.
- Six presets expand to the canonical single-qubit characterization experiments, each fusing the user's `"Qubit"` and `"Resonator"` rules with its own sweep axis and sequence: `"PowerRabi"` (amplitude sweep, calibrates the $\pi$-pulse amplitude), `"TimeRabi"` (duration sweep, measures the Rabi frequency $\Omega$), `"T1"` (excite then wait, measures the energy-relaxation time), `"RamseyT2"` (two $\pi/2$ pulses bracketing a swept delay, measures $T_2^{*}$ and the qubit-drive detuning), `"HahnEcho"` (a refocusing $\pi$ between the $\pi/2$ pulses, measures $T_2$), and `"Spectroscopy"` (frequency sweep, locates a transition). Together they are the standard bring-up battery for a new qubit. The names `"AllXY"`, `"CZCalibration"`, `"iSWAP"`, and `"CrossResonance"` are declared but return a `Failure` (see Possible Issues).
- The `"Measurement"` option selects the readout data shape per element, trading off how much of the dispersive-readout signal is retained. `"DualDemodFull"` (the default) integrates the whole readout window into one averaged `{I, Q}` per sweep point, the standard projective measurement. `"DualDemodSliced"`, `"DualDemodMovingWindow"`, and `"DualDemodAccumulated"` instead resolve the demodulation in time within each shot, exposing the cavity ring-up and ring-down transient so the optimal integration window and the measurement dynamics can be studied. `"RawADC"` keeps the raw 1 GS/s ADC trace for fully custom demodulation or pulse diagnostics, and `"TimeTagging"` records edge-arrival timestamps for photon counting and time-correlated detection.

The following options can be given:

| "Averages" | 100 | number of averaging repetitions per sweep point; single-shot dispersive readout is noisy, so averaging beats down readout and quantum-projection noise with signal-to-noise growing as the square root of the count |
| --- | --- | --- |
| "Name" | Automatic | experiment label; Automatic auto-detects it from the rule shape |
| "Hardware" | Automatic | an explicit hardware [Association](), or a <code>[QUAConnect]()</code> Cloud handle that auto-derives the full profile, or Automatic for the OPX+ default |
| "QubitMap" | <\|\|> | [Association]() naming which qubit and line each element targets, as "qA1.xy" |
| "ReadoutAngle" | Automatic | integration-weights rotation angle; rotates the demodulated `(I, Q)` so the ground/excited separation falls on a single quadrature, maximizing state discrimination. Automatic uses the calibration then a per-element default |
| "ReadoutDuration" | Automatic | readout pulse length in ns; a longer window integrates more signal (higher fidelity) but admits more measurement-induced dephasing and risks the qubit relaxing during the measurement. Automatic uses the calibration then the 200 ns default |
| "ReadoutAmplitude" | Automatic | readout pulse amplitude; more probe photons sharpen state discrimination but raise the measurement backaction (ac-Stark shift) and can push the cavity out of the dispersive regime. Automatic uses the calibration then the 0.4 default |
| "ReadoutShape" | Automatic | "Square" plays a constant readout envelope with constant integration weights; "DRACHMA" plays the calibrated DRACHMA pulse, shaped so the resonator is empty when it ends, with its stored integration weights, when the qubit's calibrated readout is one, and the square readout otherwise; Automatic resolves to "Square" |
| "DriveAmplitude" | Automatic | drive peak factor, which sets the rotation angle per pulse; a numeric value scales by peak, Automatic uses the calibrated integral or amplitude so amplitude 1.0 in a sweep lands on a calibrated $\pi$ pulse |
| "DriveShape" | Automatic | "User" runs the written envelope, "Calibrated" synthesizes the calibrated DRAG envelope (a derivative quadrature term that cancels leakage into the second excited state); Automatic resolves to "User" |
| "FluxBias" | Automatic | flux operating-point offset that parks the tunable qubit on its flux-tuning curve, typically the noise-insensitive sweet spot; Automatic reads the calibration, a number or [Association]() overrides it, Off disables it |
| "Measurement" | <\|\|> | per-readout-element [Association]() of measurement-mode dictionaries; the default reproduces the averaged-scalar I/Q path |
| "IntegrationMode" | "Condensed" | form of the readout integration weights; "Condensed" (constant cosine and sine weights) is the only one built, and any other value warns and falls back to it |
| "Thermalization" | 0 | nanoseconds of passive qubit reset (a wait) inserted between averaging shots; 0 emits no reset, and a value of roughly 3 to 5 times T1 lets the qubit relax between iterations for incoherent experiments such as T1, Ramsey, and Echo |

## Basic Examples

Compile a Power Rabi sweep, a Gaussian drive on a 5.105 GHz qubit, a 6.012 GHz readout resonator, and a small Amplitude axis; the bare object renders as a summary box carrying everything downstream stages need:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2], "Averages" -> 100]
```

The arithmetic identity that QUALink users learn first: TotalShots is exactly SweepPoints times Averages:

```wl
{prog["SweepPoints"], prog["Averages"], prog["TotalShots"]}
```

The emitted QUA Python source opens a ``with program()`` block, ready to feed the cloud or local executor:

```wl
StringTake[prog["Python"], UpTo[180]]
```

## Scope

### Symbolic-pulse authoring

The most distinctive feature: pass `Exp[-(t - 20)^2/100]` with an iterator and the same expression flows to the OPX DAC, the local timeline executor, and the Lindblad solver, with no NumPy ferry and no per-stage copy. Compile such a program:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2]]
```

The sampled drive waveform is the same numeric array fed to every stage:

```wl
ListLinePlot[prog["Waveforms"]["qubit_drive_wf"], PlotRange -> All]
```

### Presets expand to canonical rule sets

Six built-in presets cover the textbook single-qubit experiments. Each preset is combined with the user's Qubit and Resonator rules to produce a complete program with the auto-detected experiment Name:

```wl
QUAProgram["Preset" -> "TimeRabi",
   "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9]["Name"]
```

---

The full preset program carries its own canonical sweep axis; TimeRabi sweeps Duration:

```wl
QUAProgram["Preset" -> "TimeRabi",
   "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9]["SweepKey"]
```

### Custom-symbol sweeps generate per-value variant waveforms

Any non-standard sweep key (a Greek letter, a made-up symbol) is treated as a parameter substituted into the pulse expression. The waveform sampler emits one variant per sweep point, giving full parametric control:

```wl
QUAProgram["Qubit" -> {5.1*^9, \[Alpha] Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "\[Alpha]" -> Range[-2., 2., 0.5]]["SweepPoints"]
```

### Auto-wiring from a QUAConnect Cloud handle

Passing a <code>[QUAConnect]()</code> Cloud handle as `"Hardware"` skips the entire hardware [Association](): controllers, FEMs, upconverters, ports, mixer correction, integration weights, and per-qubit calibration auto-derive from the live cloud state. The `"QubitMap"` names which qubit each element targets:

```wl
#| eval: false
conn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.2],
   "Hardware" -> conn, "QubitMap" -> <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>]
```

```wl
#| file: artifacts/prog_hw.msg1.wxf
#| style: Message
```

```wl
#| file: artifacts/prog_hw.wxf
#| style: Output
```

<!-- => QUAProgram[<|...|>] with hardware auto-derived from the cloud wiring -->

### Two-axis sweeps

A `"Sweep"` rule with two axes builds a nested sweep; SweepPoints is the product of the two axis lengths:

```wl
QUAProgram["Qubit" -> {5.12*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9,
   "Sweep" -> {{"Amplitude", Range[0., 1., 0.2]}, {"Frequency", Range[-4.*^6, 4.*^6, 2.*^6]}}]["SweepPoints"]
```

## Options

### Averages

`"Averages"` sets the number of averaging repetitions per sweep point and feeds directly into TotalShots; its default is 100:

```wl
QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0., 1., 0.2], "Averages" -> 500]["TotalShots"]
```

### Name

`"Name"` overrides the auto-detected experiment label that becomes the title in QUAPhysics and plots:

```wl
QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0., 1., 0.2], "Name" -> "My Power Rabi"]["Name"]
```

### Hardware and QubitMap

`"Hardware"` accepts an explicit [Association](), a <code>[QUAConnect]()</code> Cloud handle, or Automatic; with a Cloud handle, `"QubitMap"` binds each element to a qubit-and-line target. The Scope section's "Auto-wiring from a QUAConnect Cloud handle" demonstrates this against a live handle, deriving the full hardware profile from the cloud wiring.

### Measurement modes

The `"Measurement"` option selects one of six hardware-data shapes per readout element. `"DualDemodFull"` returns one averaged `{I, Q}` per sweep point and accepts `"SaveAll" -> True` to retain every shot; `"DualDemodSliced"` does time-resolved demod with `"Segments" -> n` slices; `"DualDemodMovingWindow"` does rolling demod needing `"Segments"` and `"WindowChunks"`; `"DualDemodAccumulated"` is cumulative; `"RawADC"` retains raw 1 GS/s ADC samples; `"TimeTagging"` records threshold-crossing timestamps. Compile a sliced-demod program:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2], "Averages" -> 100,
   "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodSliced", "Segments" -> 10|>|>]
```

The resolved Measurement table reports the mode plus the derived ChunkSize in 4-ns clock cycles:

```wl
prog["Measurement"]
```

## Applications

## Properties and Relations

### Emitted code

Compile a Power Rabi program; the emitted artifacts read off its compiled Association:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2], "Averages" -> 100]
```

`"Python"` is the emitted QUA source, generated by walking the intermediate representation's body and stream-processing records; it opens a ``with program()`` block:

```wl
StringTake[prog["Python"], UpTo[140]]
```

`"ConfigPython"` is the Python-string version of the OPX config dict, ready to assign in the emitted program; it opens the `controllers` block:

```wl
StringTake[prog["ConfigPython"], UpTo[140]]
```

### OPX configuration

Compile a program; the configuration artifacts read off its compiled Association:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2]]
```

`"Config"` is the OPX configuration as a WL [Association](), the dict the QM session consumes; top-level keys cover controllers, elements, pulses, waveforms, integration weights, and mixers:

```wl
Keys @ prog["Config"]
```

`"Elements"` is the element table, one row per physical channel; each entry carries Frequency, IF, LO, Type, and port assignment:

```wl
prog["Elements"]
```

### Sampled artifacts

Compile a program; the sampled artifacts read off its compiled Association:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2]]
```

`"Waveforms"` holds the sampled numeric arrays per pulse, one entry per element and sweep variant, each name carrying a `_wf` suffix; the same data feeds both the OPX DAC and the local timeline simulator:

```wl
Keys @ prog["Waveforms"]
```

`"Timeline"` is the local timeline data, populated on demand from the intermediate representation by the local simulation path; on a freshly compiled program it is still Null:

```wl
prog["Timeline"] === Null
```

### Sweep metadata

Compile a program; the sweep-metadata keys read off its compiled Association:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2], "Averages" -> 100]
```

`"SweepKey"` is the name of the swept parameter, or None for a no-sweep program:

```wl
prog["SweepKey"]
```

`"SweepValues"` is the evaluated sweep list, in Hz, ns, or dimensionless units per the SweepKey:

```wl
prog["SweepValues"]
```

`"SweepPoints"` is `Length[SweepValues]`, the leading dimension of the eventual measurement array:

```wl
prog["SweepPoints"]
```

`"TotalShots"` is SweepPoints times Averages, the total number of OPX shots a run dispatches:

```wl
prog["TotalShots"]
```

`"Averages"` is the number of averaging repetitions per sweep point, default 100:

```wl
prog["Averages"]
```

### Identity and runtime state

Compile a program; the identity and IR keys read off its compiled Association:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2]]
```

`"Name"` is the experiment label, auto-detected from the rule shape or set via the `"Name"` option; it becomes the label in QUAPhysics and plots:

```wl
prog["Name"]
```

`"IR"` is the intermediate representation, the single source of truth every downstream stage reads; its top-level keys are Header, Declarations, Streams, Body, and StreamProcessing:

```wl
Keys @ prog["IR"]
```

`"Variables"` are the declared QUA variables: the averaging counter, the I and Q accumulators, and the sweep index:

```wl
Keys @ prog["Variables"]
```

`"Streams"` is the stream-processing description, mapping the I and Q accumulators to their saved stream names:

```wl
prog["Streams"]
```

`"Summary"` is a formatted string for quick at-a-glance inspection of the whole program:

```wl
StringTake[prog["Summary"], UpTo[200]]
```

### Measurement resolution

Compile a program; the measurement and catalog keys read off its compiled Association:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2]]
```

`prog["Measurement"]` returns the resolved per-element measurement-mode table; each entry carries `"Mode"` and `"SaveAll"`, with the default reproducing the averaged-scalar I/Q path:

```wl
prog["Measurement"]
```

`prog["Properties"]` lists every property key the object answers to:

```wl
prog["Properties"]
```

## Possible Issues

### Preset rule set has no Qubit

`QUAProgram::missingQubit` fires and a `Failure["MissingQubit", …]` is returned when a preset is expanded but its rule set carries no `"Qubit"` rule:

```wl
QUAProgram["Preset" -> "TimeRabi", "Resonator" -> 6.0*^9]
```

---

### Malformed Qubit value in a preset

`QUAProgram::badQubit` fires and a `Failure["BadQubitSpec", …]` is returned when a preset's `"Qubit"` value is neither the `{freq, pulse}` pair nor the `{freq, pulse, {t, tMin, tMax}}` triple:

```wl
QUAProgram["Preset" -> "PowerRabi", "Qubit" -> "not a triple", "Resonator" -> 6.0*^9]
```

---

### Preset declared but not implemented

`QUAProgram::presetNotImpl` fires and a `Failure["PresetNotYetImplemented", …]` is returned when a declared-but-stubbed preset (AllXY, CZCalibration, iSWAP, CrossResonance) is requested; the follow-up step is recorded in the failure:

```wl
QUAProgram["Preset" -> "AllXY", "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100]}, "Resonator" -> 6.0*^9]
```

---

### Unrecognized preset name

`QUAProgram::unknownPreset` fires and a `Failure["UnknownPreset", …]` is returned when `"Preset" -> name` is not one of the documented preset tags; the failure carries the offending name:

```wl
QUAProgram["Preset" -> "Bogus", "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100]}, "Resonator" -> 6.0*^9]
```

---

### Drive waveform exceeds the DAC range

`QUAProgram::dacRange` is a warning issued when integral-match scaling against the cloud calibration would push the emitted waveform peak past the OPX DAC range of -1 to 1; the sampler caps the peak at 1.0 and still returns the normal program, so amp(1.0) in the sweep will not deliver a full pi pulse. Fix by lengthening the envelope or extending the Amplitude sweep. The calibrated x180 integral comes from the live cloud handle, so this fires only with a real `"Hardware"` connection:

```wl
#| eval: false
conn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 8}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0., 1., 0.2],
   "Hardware" -> conn, "QubitMap" -> <|"Qubit" -> "qA1.xy"|>]
```

```wl
#| file: artifacts/prog_dacrange.msg1.wxf
#| style: Message
```

```wl
#| file: artifacts/prog_dacrange.msg2.wxf
#| style: Message
```

```wl
#| file: artifacts/prog_dacrange.wxf
#| style: Output
```

<!-- => QUAProgram[<|...|>] (program still returned; QUAProgram::dacRange printed) -->

---

### Frequency sweep crosses zero IF

`QUAProgram::ifzero` is a warning issued at construction when a `"Frequency"` sweep spans absolute IF = 0 on the retuned element. At IF = 0 the IQ upconverter emits only local-oscillator leakage with no single-sideband probe tone, so the response there is a deep artifact, not a resonance; the program is still returned. Shift the sweep so the configured IF plus detuning clears 0. A resonator at 6.012 GHz takes a +12 MHz intermediate frequency, so a symmetric ±25 MHz detuning sweep reaches zero:

```wl
QUAProgram["Resonator" -> 6.012*^9, "Frequency" -> Range[-25.*^6, 25.*^6, 5.*^6]]
```

<!-- => QUAProgram[<|...|>] (program still returned; QUAProgram::ifzero printed) -->

---

### Unknown property key

`QUAProgram::undefprop` fires and `Missing["KeyAbsent", …]` is returned when a property accessor is called with a key not in the object's table. Compile a program:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0., 1., 0.2]]
```

Accessing an unknown key returns Missing, and the catalog of valid keys lives in `prog["Properties"]`:

```wl
prog["Bogus"]
```

---

### Property computation failed

`QUAProgram::failprop` fires when a stored property's value is itself a `Failure`, for example an intermediate representation whose lowering aborted and was stored as a `Failure`. Build a program object whose IR was stored as a Failure:

```wl
prog = QUAProgram[<|"IR" -> Failure["BadIR", <|"Reason" -> "lowering aborted"|>],
   "Name" -> "broken", "Properties" -> {}|>]
```

Reading it re-emits that inner Failure, preserving it for diagnostics:

```wl
prog["IR"]
```

---

### Unrecognized measurement mode

`QUAProgram::badMode` fires and a `Failure` is returned from the constructor when a `"Mode"` other than the six supported tags is requested; there is no silent fallback:

```wl
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Measurement" -> <|"Resonator" -> <|"Mode" -> "Bogus"|>|>]
```

---

### Malformed Measurement value

`QUAProgram::badMeasurementShape` fires and a `Failure` is returned when the `"Measurement"` value is not an [Association]() keyed by readout-element name whose values are themselves Associations with at least `"Mode"`:

```wl
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Measurement" -> "DualDemodFull"]
```

---

### Sliced mode without Segments

`QUAProgram::missingSegments` fires and a `Failure` is returned when `"DualDemodSliced"` (or another segmented mode) is requested without an integer `"Segments"` key dividing the readout duration in 4-ns clock cycles:

```wl
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodSliced"|>|>]
```

---

### Segments incompatible with the readout duration

`QUAProgram::badSegments` fires and a `Failure` is returned when `"Segments" -> n` does not divide the readout duration in clock cycles, so the derived chunk size would not be a positive integer:

```wl
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodSliced", "Segments" -> 7|>|>]
```

---

### SaveAll on an unsupported mode

`QUAProgram::saveAllNotSupported` fires and a `Failure` is returned when `"SaveAll" -> True` is given on any mode other than `"DualDemodFull"`, the only mode with per-shot retention in the current implementation:

```wl
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Measurement" -> <|"Resonator" -> <|"Mode" -> "RawADC", "SaveAll" -> True|>|>]
```

---

### Moving-window mode without WindowChunks

`QUAProgram::missingWindowChunks` fires and a `Failure` is returned when `"DualDemodMovingWindow"` is requested without an integer `"WindowChunks"` key giving the rolling-window width:

```wl
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodMovingWindow", "Segments" -> 10|>|>]
```

---

### TimeTagging without MaxTags and MaxTime

`QUAProgram::missingTimeTaggingKeys` fires and a `Failure` is returned when `"TimeTagging"` is requested without both an integer `"MaxTags"` (timestamp-array capacity) and an integer `"MaxTime"` (detection window in nanoseconds):

```wl
QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Measurement" -> <|"Resonator" -> <|"Mode" -> "TimeTagging", "MaxTags" -> 8|>|>]
```

---

### Full integration mode not yet supported

`QUAProgram::integrationMode` is a warning issued when a readout element's `"IntegrationMode"` is anything other than `"Condensed"`; the builder falls back to `"Condensed"` and still returns the normal program, since the full per-sample weights are deferred pending a hardware-verified contract:

```wl
QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0., 1., 0.2],
   "IntegrationMode" -> "Full"]
```

<!-- => QUAProgram[<|...|>] (program still returned; QUAProgram::integrationMode printed) -->

## Neat Examples
