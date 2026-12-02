---
Template: Symbol
Name: QUAPulsePlot
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUAPulsePlot
Keywords: [QUAPulsePlot, QUALink, QUA, pulse sequence, waveform, plot, simulation, envelope, lane diagram, OPX]
SeeAlso: [QUAControllerSimulate, QUAProgram]
RelatedTutorials: [QUALinkWorkflow, OneSpecThreeConsumers]
RelatedGuides: [QUALink]
Links: ["[Quantum Machines QUA documentation](https://docs.quantum-machines.co/)"]
---

## Usage

<code>[QUAPulsePlot]()[$sim$]</code> draws a multi-lane pulse-sequence diagram of a <code>[QUAControllerSimulate]()</code> result $sim$, one horizontal lane per element, showing the simulated baseband pulse envelopes against time in nanoseconds.

<code>[QUAPulsePlot]()[$prog$]</code> simulates a <code>[QUAProgram]()</code> $prog$ locally and plots the resulting per-element envelopes, with no QMM connection required.

<code>[QUAPulsePlot]()[$obj$, $opts$]</code> forwards options to the underlying [Graphics]().

## Details & Options

- The result is a [Graphics]() object with one horizontal lane per element and time on the horizontal axis in nanoseconds.
- Drive elements render as a filled envelope in the element color; elements recognized as readout or resonator render in an orange palette.
- Sample amplitudes are baseband values, already normalized to roughly the range -1 to 1, then scaled to the lane height.
- For a <code>[QUAControllerSimulate]()</code> argument the envelopes come from `sim["Envelope"]`, falling back to `sim["Amplitude"]` when the envelope family is empty, such as on the server-side ingest path.
- A <code>[QUAProgram]()</code> argument carries no resolved timing, so `QUAPulsePlot` runs the local <code>[QUAControllerSimulate]()</code> executor to resolve durations and loops before plotting. This path never touches the network.
- Traces longer than 2000 points are decimated for display only; the data inside the source object is untouched.
- With no plottable signal `QUAPulsePlot` returns a labeled placeholder [Graphics]() rather than an empty frame.
- Any [Graphics]() option is accepted. With a <code>[QUAProgram]()</code> argument, <code>[QUAControllerSimulate]()</code> options such as `"Duration"` are also accepted and passed to the simulator.
- The `"TimeWindow"` option selects the horizontal span: `Automatic` (default) crops to the active pulse region plus a small margin, `All` keeps the full simulation window, and an explicit `{tMin, tMax}` pair bounds the span in nanoseconds.

The following options can be given:

| ImageSize | 720 | overall width of the diagram, in printer's points |
| --- | --- | --- |
| AspectRatio | Automatic | height-to-width ratio; the default scales with the number of lanes |
| "TimeWindow" | Automatic | horizontal span shown: Automatic crops to the active region, All keeps the full window, {tMin, tMax} sets an explicit span in nanoseconds |

## Basic Examples

Compile a small power-Rabi sweep with a Gaussian drive and a readout resonator; the local path needs no hardware:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10]
```

Plot the pulses straight from the program; the program is simulated locally first:

```wl
QUAPulsePlot[prog]
```

---

Plot from an explicit simulation object, with one lane per element:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10];
sim = QUAControllerSimulate[prog];
QUAPulsePlot[sim]
```

## Scope

### Plotting from a simulation object

Compile and simulate a small sweep locally:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10];
sim = QUAControllerSimulate[prog];
QUAPulsePlot[sim]
```

---

### Plotting from a program

A program is simulated through the local executor before plotting, so no connection is needed:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10];
QUAPulsePlot[prog]
```

## Options

### ImageSize

`ImageSize` forwards to the underlying [Graphics](); use it to widen the diagram:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10];
sim = QUAControllerSimulate[prog];
QUAPulsePlot[sim, ImageSize -> 900]
```

---

### Duration

On the program path, the <code>[QUAControllerSimulate]()</code> option `"Duration"` (in OPX clock cycles, 1 cycle = 4 ns) bounds the simulation window before plotting:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10];
QUAPulsePlot[prog, "Duration" -> 200]
```

## Applications

## Properties and Relations

`QUAPulsePlot[sim]` is a lane-diagram view of the same per-element envelopes that `sim["Plot"]` overlays on a single set of axes. Compile and simulate a small sweep:

```wl
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10];
sim = QUAControllerSimulate[prog];
Column[{QUAPulsePlot[sim], sim["Plot"]}]
```

## Possible Issues

## Neat Examples
