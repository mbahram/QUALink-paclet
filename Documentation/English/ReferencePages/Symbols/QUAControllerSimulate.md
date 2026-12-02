---
Template: Symbol
Name: QUAControllerSimulate
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUAControllerSimulate
Keywords: [QUAControllerSimulate, QUALink, QUA, simulation, timeline, waveform, OPX, envelope, DAC, qmm.simulate, qm-saas, qm_saas, QMSaaS, Simulator, cloud]
SeeAlso: [QUAProgram, QUAPhysics, QUAExecute, QUAConnect, QUASimulatorCredential]
RelatedTutorials: [QUALinkWorkflow, OneSpecThreeConsumers]
RelatedGuides: [QUALink]
Links: ["[Quantum Machines QUA documentation](https://docs.quantum-machines.co/)"]
---

## Usage

<code>[QUAControllerSimulate]()[$prog$]</code> runs the local IR-driven timeline executor on a compiled <code>[QUAProgram]()</code> *prog*, returning a QUAControllerSimulate object that wraps the sampled analog and digital waveforms per element plus the bridge payload that QUAPhysics consumes, with no QMM connection required.

<code>[QUAControllerSimulate]()[$qm$, $prog$]</code> runs a server-side simulator through a connected <code>[QUAConnect]()</code> handle *qm*, returning the same object shape: a Direct or Cloud handle uses the QMM simulator, while a Simulator-mode handle rents a qm-saas cloud instance. It falls back to the local timeline executor when the handle is not connected or the simulator call fails.

## Details & Options

- `QUAControllerSimulate` simulates the **control electronics**, not the quantum device. It models what the OPX outputs and when, not what the qubit does: there is no Hamiltonian, no Lindblad equation, no qubit state, and no Bloch vector anywhere in this function. For the quantum dynamics, pass the result to <code>[QUAPhysics]()</code>, which feeds the simulated baseband envelopes into the `TransmonLab` Lindblad/Bloch solver.
- The I and Q that `QUAControllerSimulate` returns are the **electrical DAC signals** the OPX emits: the baseband pulse envelope mixed up to the intermediate frequency, $I(t)$ = envelope($t$) cos(2 $\pi$ $f$ $t$ + $\phi$) and $Q(t)$ = envelope($t$) sin(2 $\pi$ $f$ $t$ + $\phi$). They are signal-generation outputs, not measurement results, and they do not depend on any qubit state.
- The function does three jobs. First, it **resolves the symbolic program** into concrete numbers: it expands the `for_` loops and sweeps held in `prog["IR"]`, iterating every sweep point and rendering one per-element baseband envelope array per point (`sim["SweepFrames"]`), which is the form <code>[QUAPhysics]()</code> consumes. Second, it **computes the schedule**, walking per-element clocks through `play` / `wait` / `align` / `measure` so the timing, ordering, and readout windows can be inspected and drawn with <code>[QUAPulsePlot]()</code>. Third, in QMM mode it **validates that the program compiles and runs** on the simulated OPX controller via ``qmm.simulate``.
- A `QUAControllerSimulate` object carries the **electrical** readout signal, not a measurement. Inspect it through the object's own properties (`sim["SweepIQ"]`, `sim["SweepAmplitude"]`, `sim["Plot"]`): these are the simulated DAC quadratures, identical for every qubit state because no qubit is modeled. Measurement I/Q that reflects qubit dynamics (Rabi, Ramsey, T1, dispersive readout) comes from running the program on hardware and reading it back with <code>[QUAFetch]()</code>.
- The result is a `QUAControllerSimulate` object wrapping an [Association](); read a field with `sim["prop"]`, the full key catalog with `sim["Properties"]`, and an annotated catalog with `sim["PropertyGuide"]`.
- `QUAControllerSimulate[prog]` never touches the network. It reads the timeline straight from `prog["IR"]`, walks it opcode by opcode, and renders one continuous sample array per element at 1 ns resolution. Changes to the ``qm-qua`` SDK do not affect this path, making it the drift-immune complement to <code>[QUAExecute]()</code>.
- `QUAControllerSimulate[qm, prog]` dispatches on the handle's mode. A Direct-mode handle calls Python's ``qmm.simulate`` on a QMM server and ingests the simulated samples plus waveform report. A Simulator-mode handle (from `QUAConnect["Mode" -> "Simulator"]`) rents a qm-saas cloud instance for the call, connects a ``QuantumMachinesManager`` to its host/port, simulates, and closes the instance. A Cloud-mode (IQCC) handle has no ``simulate()``, so it triggers `QUAControllerSimulate::localFallback` and routes through the local executor instead.
- The qm-saas transport runs the genuine OPX compiler in the cloud, so it is more hardware-faithful than the local timeline executor: the cloud validates the program against the real controller and rejects, for example, a waveform sample outside the DAC range $[-0.5, 0.5]$, which the local executor does not enforce. The login is supplied by <code>[QUASimulatorCredential]()</code>, and the simulator generation is matched to the program's controller family (`v2_*` for OPX+, `v3_*` for OPX1000) so an OPX+ program is never run on an OPX1000 simulator. A credential failure surfaces as a `Failure`; a transient cloud error degrades to the local executor with `QUAControllerSimulate::localFallback`.
- Both paths consume the same *prog* and produce the same property surface; the downstream consumer <code>[QUAPhysics]()</code> reads `sim[[1]]` directly through a single identity-function bridge, with no reshape and no copy.
- `sim["Source"]` reports `"Local"` for the IR-driven executor, `"QMM"` for the QMM server simulator, and `"QMSaaS"` for the qm-saas cloud simulator, so the provenance of every result is recoverable.
- The returned object exposes roughly 25 properties via key access, grouped into raw outputs, timeline and duration, sweep context, computed analysis, and identity and provenance. Two-argument accessors filter the played-waveform, ADC-acquisition, and event arrays by element or type (`sim["PlayedWaveforms", elem]`, `sim["AdcAcquisitions", elem]`, `sim["Events", type]`), restrict the waveform report to one element (`sim["WaveformReport", elem]`), recover a single sweep frame by index (`sim["SweepFrames", idx]`), and drill the annotated catalog into one property (`sim["PropertyGuide", prop]`). A generic `sim[key1, key2]` descends one level into any [Association]()-valued key.
- The `"DurationCycles"` and `"Duration"` options both take values in OPX clock cycles (1 cycle = 4 ns), despite the name of the latter. The response key `sim["Duration"]` is in nanoseconds: read it to confirm the actual time window.

The following options can be given:

| "DurationCycles" | 1000 | simulation window in OPX clock cycles (1 cycle = 4 ns); the default 1000 cycles covers 4000 ns |
| --- | --- | --- |
| "Duration" | Automatic | user-facing alias for "DurationCycles"; a numeric value (still in cycles) overrides, Automatic falls back to "DurationCycles" |
| "Loopback" | None | loopback port pairs for the server-side simulator only; each pair is {{srcController, srcPort}, {dstController, dstPort}} |
| "Noise" | 0.0 | Gaussian noise power in watts on the simulated ADC inputs (server-side simulator); 0.0 is noise-free |

## Basic Examples

Compile a small power-Rabi sweep; the local simulator needs no hardware:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local IR-driven timeline executor; the bare object renders as a summary box:

```wl
sim = QUAControllerSimulate[prog]
```

The duration in nanoseconds is DurationCycles times 4; the default 1000-cycle window covers 4 microseconds of OPX time:

```wl
{sim["DurationCycles"], sim["Duration"]}
```

Plot renders the baseband envelopes, one line per element, time on the x-axis and amplitude on the y-axis:

```wl
sim["Plot"]
```

## Scope

### Raw simulated outputs

Compile and simulate a small sweep locally:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

AnalogOutputs is the DAC I/Q time-series per element, keyed by element name:

```wl
sim["AnalogOutputs"]
```

Each element's value is an Association of I and Q sample arrays at 1 ns resolution:

```wl
sim["AnalogOutputs", "Qubit"]
```

Envelopes is the raw baseband sample array per element, before IF modulation, the shape the downstream physics consumes directly:

```wl
sim["Envelopes"]
```

DigitalOutputs is the digital marker array per element (0/1 samples, 1 per ns):

```wl
sim["DigitalOutputs"]
```

AdcAcquisitions is the list of measure-window records, one entry per measure call across the sweep, each carrying Element, Start, End, and Process:

```wl
sim["AdcAcquisitions"]
```

### Timeline and duration

Compile and simulate a small sweep locally:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

Timeline is the parsed operation sequence with timestamps in ns, the opcode-level data the local executor walked:

```wl
sim["Timeline"]
```

Duration is the total simulation window in ns, equal to DurationCycles times 4:

```wl
sim["Duration"]
```

DurationCycles is the same window in OPX clock cycles, the native unit for the OPX scheduler:

```wl
sim["DurationCycles"]
```

Elements is the list of element names in the simulation, in declaration order:

```wl
sim["Elements"]
```

ElementTypes is the [Association]() mapping each element name to its role (`"Drive"`, `"Readout"`, or another declared type). <code>[QUAPhysics]()</code> reads it to count the qubit drives and refuse a genuinely multi-qubit program rather than silently modeling one qubit:

```wl
sim["ElementTypes"]
```

### Sweep context

Compile and simulate a small sweep locally:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

SweepFrames is the Association of per-sweep-point snapshots keyed by integer index; each frame carries the per-element waveforms for that sweep value:

```wl
sim["SweepFrames"]
```

SweepKey is the name of the swept parameter, or None for a no-sweep program:

```wl
sim["SweepKey"]
```

SweepValues is the evaluated sweep list, propagated unchanged from `prog["SweepValues"]`:

```wl
sim["SweepValues"]
```

SweepPoints is the number of sweep points, the leading dimension of the eventual measurement array:

```wl
sim["SweepPoints"]
```

### Per-element and per-sweep drill-downs

Compile and simulate a small sweep locally:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

The two-argument played-waveform accessor filters the play records to one element; reading the first record shows its captured fields:

```wl
First @ sim["PlayedWaveforms", "Qubit"]
```

The two-argument ADC-acquisition accessor filters the measure windows to one readout element:

```wl
sim["AdcAcquisitions", "Resonator"]
```

A sweep frame is recoverable by integer index, returning that point's per-element waveform snapshot:

```wl
Keys @ sim["SweepFrames", 1]
```

An out-of-range sweep index returns `Missing["KeyAbsent", idx]`:

```wl
sim["SweepFrames", 99]
```

## Options

### DurationCycles

`"DurationCycles"` (default 1000) sets the simulation window in OPX clock cycles, where 1 cycle is 4 ns. Compile a small program:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

The response key `sim["Duration"]` reports the window in ns, here 500 cycles times 4:

```wl
QUAControllerSimulate[prog, "DurationCycles" -> 500]["Duration"]
```

### Duration

`"Duration"` is a user-facing alias for `"DurationCycles"`. Compile a small program:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

A numeric value (still in cycles, despite the name) overrides `"DurationCycles"`:

```wl
QUAControllerSimulate[prog, "Duration" -> 500]["DurationCycles"]
```

### Loopback

`"Loopback"` (default None) applies to the server-side simulator only. It connects DAC output ports back to ADC input ports so the simulated readout sees its own emitted signal; each pair is {{srcController, srcPort}, {dstController, dstPort}}:

```wl
#| eval: false
QUAControllerSimulate[qm, prog, "Loopback" -> {{{"con1", 1}, {"con1", 2}}}]
```

<!-- => QUAControllerSimulate[<|"Source" -> "QMM", "Loopback" -> {{{"con1", 1}, {"con1", 2}}}, ...|>] -->

### Noise

`"Noise"` (default 0.0) is the Gaussian noise power in watts applied to the simulated ADC inputs by the server-side simulator. Use it to stress-test analysis pipelines under realistic SNR:

```wl
#| eval: false
QUAControllerSimulate[qm, prog, "Noise" -> 1.0*^-6]
```

<!-- => QUAControllerSimulate[<|"Source" -> "QMM", "Noise" -> 1.*^-6, ...|>] -->

## Applications

## Properties and Relations

### The bridge payload consumed by QUAPhysics

The keys `Envelopes`, `SweepFrames`, `AdcAcquisitions`, `Duration`, and `ElementTypes` form the cross-paclet contract; <code>[QUAPhysics]()</code> reads `sim[[1]]` verbatim through a single identity bridge, using `ElementTypes` to enforce its single-qubit guard. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

The underlying Association is reachable as `sim[[1]]`; its leading keys are the raw-output and bridge fields:

```wl
Take[Keys @ sim[[1]], UpTo[8]]
```

### Computed analysis quantities

Compile and simulate a small sweep locally:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

Envelope is the baseband pulse shape as {time, amplitude} pairs per element, ready for ListLinePlot, computed from Envelopes:

```wl
Keys @ sim["Envelope"]
```

The qubit envelope trace is a list of {time (ns), amplitude} pairs; its peak amplitude is the height of the Gaussian drive pulse:

```wl
Max @ sim["Envelope"]["Qubit"][[All, 2]]
```

IQ is the post-modulation DAC output per element; each carries the envelope mixed with the local oscillator at the IF frequency $f$, $I(t)$ = envelope($t$) cos(2 $\pi$ $f$ $t$) and $Q(t)$ = envelope($t$) sin(2 $\pi$ $f$ $t$):

```wl
Keys @ sim["IQ"]["Qubit"]
```

Amplitude is $\sqrt{I^{2}+Q^{2}}$ per element as {time, amplitude} pairs, recovering the envelope from the modulated signal:

```wl
Keys @ sim["Amplitude"]
```

### Sweep variants of the computed-analysis properties

`sim["SweepEnvelope"]`, `sim["SweepIQ"]`, and `sim["SweepAmplitude"]` return the same envelope, IQ, and amplitude shapes as their single-shot siblings, but indexed by sweep point. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

SweepEnvelope is keyed by sweep-point index, one envelope set per swept value:

```wl
Keys @ sim["SweepEnvelope"]
```

Each entry has the same per-element shape as the single-shot Envelope:

```wl
Keys @ sim["SweepEnvelope"][1]
```

### Identity and provenance

Compile and simulate a small sweep locally:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local timeline executor:

```wl
sim = QUAControllerSimulate[prog]
```

Name is the auto-detected experiment label, inherited from `prog["Name"]`:

```wl
sim["Name"]
```

Source is `"Local"` for the IR-driven executor, `"QMM"` for the QMM server simulator, and `"QMSaaS"` for the qm-saas cloud simulator:

```wl
sim["Source"]
```

Properties is the sorted catalog of every available property name:

```wl
sim["Properties"]
```

### Server-side dispatch through a connected handle

A connected Direct-mode handle routes to ``qmm.simulate`` on the server and tags the result `sim["Source"] === "QMM"`:

```wl
#| eval: false
QUAControllerSimulate[qm, prog]
```

<!-- => QUAControllerSimulate[<|"Source" -> "QMM", "AnalogOutputs" -> <|...|>, ...|>] -->

---

A Simulator-mode handle rents a qm-saas cloud instance for the call and tags the result `sim["Source"] === "QMSaaS"`; the cloud runs the genuine OPX compiler, so the analog outputs reflect the real controller:

```wl
#| eval: false
conn = QUAConnect["Mode" -> "Simulator"];
QUAControllerSimulate[conn, prog]
```

<!-- => QUAControllerSimulate[<|"Source" -> "QMSaaS", "AnalogOutputs" -> <|...|>, ...|>] -->

## Possible Issues

### Program lacks the IR field

`QUAControllerSimulate::irMissing` fires and a `Failure["IRMissing", …]` is returned when the local simulator is handed a <code>[QUAProgram]()</code> with no `"IR"` field, such as a hand-constructed Association or a program serialized by a pre-IR version of the paclet; regenerate the program via `QUAProgram[…]` to get a fresh IR. Pass a program with no IR:

```wl
QUAControllerSimulate[QUAProgram[<|"Python" -> ""|>]]
```

---

### Server-side simulator falls back to local

`QUAControllerSimulate::localFallback` is a warning; the call still returns a normal simulated result whose `sim["Source"]` is then `"Local"`. It is emitted when `QUAControllerSimulate[qm, prog]` is given a <code>[QUAConnect]()</code> handle that is not connected (an IQCC Cloud handle), whose QMM simulator call fails, or whose qm-saas cloud simulate hits a transient error, in which case the work transparently routes through the local IR-driven executor. Compile a small program:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Hand a disconnected Cloud-mode handle; the warning prints and a local result still comes back:

```wl
QUAControllerSimulate[QUAConnect[<|"Connected" -> False, "Mode" -> "Cloud"|>], prog]
```

---

### Integration window auto-extended for a time sweep

`QUAControllerSimulate::durationAuto` is a warning; the call still returns a normal simulated result, computed with a widened integration window. It is emitted when a time-domain sweep (`"Wait"` or `"Duration"`) spans further than the requested `"DurationCycles"`, so the window is auto-extended for <code>[QUAPhysics]()</code>'s Lindblad solve to cover every sweep point; pass an explicit `"DurationCycles"` larger than the sweep span to silence it. Compile a long time sweep and request too small a window:

```wl
QUAControllerSimulate[QUAProgram["Qubit" -> 5.1*^9, "Wait" -> Range[100, 8000, 100]],
   "DurationCycles" -> 100]
```

---

### qm-saas simulator generation mismatch

`QUAControllerSimulate::saasVersionMismatch` is a warning issued when a Simulator-mode handle pins a `"QOPVersion"` whose controller family disagrees with the program's: an OPX1000 (`v3_*`) simulator for an OPX+ program, or the reverse. The cloud waveforms may then not reflect the intended hardware; pin a matching version on <code>[QUAConnect]()</code> (`v2_*` for OPX+, `v3_*` for OPX1000). The default `"QOPVersion" -> Automatic` picks the matching family and never warns:

```wl
#| eval: false
conn = QUAConnect["Mode" -> "Simulator", "QOPVersion" -> "v3_3_0"];
QUAControllerSimulate[conn, QUAProgram["Qubit" -> {5.1*^9, "Square"}, "Resonator" -> 6.0*^9]]
```

<!-- => QUAControllerSimulate[...] (result still returned; QUAControllerSimulate::saasVersionMismatch printed for the OPX+ program on a v3 simulator) -->

## Neat Examples
