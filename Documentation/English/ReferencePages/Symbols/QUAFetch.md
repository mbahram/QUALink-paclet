---
Template: Symbol
Name: QUAFetch
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUAFetch
Keywords: [QUAFetch, QUALink, QUAExecute, Tabular, measurement, I/Q, magnitude, phase, multiplexed readout, bitstring counts, OPX]
SeeAlso: [QUAExecute, QUAProgram, QUAPhysics]
RelatedTutorials: [QUALinkWorkflow]
RelatedGuides: [QUALink]
Links: ["[Quantum Machines QUA documentation](https://docs.quantum-machines.co/)"]
---

## Usage

<code>[QUAFetch]()[$job$]</code> returns the measurement data of a completed <code>[QUAExecute]()</code> job as a [Tabular]() of the demodulated I/Q against the sweep axis.

## Details & Options

- The argument must be a <code>[QUAExecute]()</code> job handle; a call with any other argument shape stays unevaluated.
- <code>[QUAExecute]()</code> blocks until the measurement streams are populated, so `QUAFetch` reshapes the streams already stored on the job rather than issuing a fresh device call.
- Each row of the result is one data point. The index columns are `"SweepIndex"` and `"SweepValue"`, plus `"Shot"` when an element saved every shot.
- The value columns are grouped per readout element as `ExtendedKey[elem, "I"]`, `ExtendedKey[elem, "Q"]`, `ExtendedKey[elem, "Magnitude"]` and `ExtendedKey[elem, "Phase"]`. Magnitude is $\sqrt{I^2 + Q^2}$ and Phase is the four-quadrant angle `ArcTan[I, Q]`.
- Read one column with `Normal[result[All, ExtendedKey[elem, "I"]]]`. This table is the form that the TransmonLab [IQAnalysis](paclet:WolframQuantumComputation/TransmonLab/ref/IQAnalysis) function consumes.
- A multiplexed readout (several resonators on one demodulation channel) gives one group of value columns per element in a single table. When elements were measured in different modes with different axes, the result is an [Association]() of one [Tabular]() per element.
- A gate-level job, from a program compiled with `QUAProgram[qasm, conn]`, returns one row per observed bitstring with `"Bitstring"`, `"Counts"` and `"Probability"` columns.
- When the job's status is `"Error"`, `QUAFetch` issues `QUAFetch::jobError` and returns `Failure["JobError", …]`; test the result with <code>[FailureQ]()</code> before reading columns.

## Basic Examples

`QUAFetch` only reads streams already stored on the job, so a job built from an [Association]() exercises it without hardware. Build a completed five-point power-Rabi job:

```wl
job = QUAExecute[<|"Status" -> "Completed",
   "Program" -> QUAProgram[<|"Name" -> "Power Rabi", "Averages" -> 100,
      "Measurement" -> <||>, "SweepKey" -> "Amplitude",
      "SweepValues" -> {0., 0.25, 0.5, 0.75, 1.}, "SweepPoints" -> 5,
      "TotalShots" -> 500|>],
   "StartTime" -> DateObject[{2026, 6, 1, 14, 30, 0}], "Address" -> "192.168.1.10",
   "Streams" -> <|"I" -> {0.12, 0.31, 0.55, 0.78, 0.91},
      "Q" -> {0.08, 0.21, 0.45, 0.66, 0.81}|>|>]
```

Fetch the job as a table with one row per sweep point:

```wl
result = QUAFetch[job]
```

Read the magnitude column of the readout element:

```wl
Normal[result[All, ExtendedKey["Resonator", "Magnitude"]]]
```

## Scope

### Multiplexed readout

A job that read two resonators carries per-element streams `"I_<elem>"` and `"Q_<elem>"`:

```wl
muxJob = QUAExecute[<|"Status" -> "Completed",
   "Program" -> QUAProgram[<|"Name" -> "Mux readout", "Averages" -> 50,
      "Measurement" -> <||>, "SweepKey" -> "Frequency",
      "SweepValues" -> {6.0*^9, 6.1*^9, 6.2*^9}, "SweepPoints" -> 3,
      "TotalShots" -> 150|>],
   "StartTime" -> DateObject[{2026, 6, 1, 14, 30, 0}], "Address" -> "192.168.1.10",
   "Streams" -> <|"I_rA" -> {0.12, 0.31, 0.55}, "Q_rA" -> {0.08, 0.21, 0.45},
      "I_rB" -> {0.05, 0.18, 0.40}, "Q_rB" -> {0.02, 0.10, 0.30}|>|>]
```

Both resonators appear as column groups of one table:

```wl
Normal[ColumnKeys[QUAFetch[muxJob]]]
```

### Per-shot data

When the program saved every shot of an element, its streams are `{N_shots, N_sweep}` matrices; this job has four shots at two sweep points:

```wl
perShotJob = QUAExecute[<|"Status" -> "Completed",
   "Program" -> QUAProgram[<|"Name" -> "Per shot", "Averages" -> 4,
      "Measurement" -> <|"qA1" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>,
      "SweepKey" -> "Amplitude", "SweepValues" -> {0.5, 1.}, "SweepPoints" -> 2,
      "TotalShots" -> 8|>],
   "StartTime" -> DateObject[{2026, 6, 1, 14, 30, 0}], "Address" -> "192.168.1.10",
   "Streams" -> <|"I_qA1" -> {{0.10, 0.30}, {0.12, 0.33}, {0.11, 0.31}, {0.13, 0.34}},
      "Q_qA1" -> {{0.05, 0.20}, {0.06, 0.22}, {0.05, 0.21}, {0.07, 0.23}}|>|>]
```

The table gains a `"Shot"` column and one row per shot and sweep point:

```wl
QUAFetch[perShotJob]
```

### Gate-level counts

A gate-level job carries one classical-bit register, one bit per measured clbit per shot; this one holds five shots of two clbits:

```wl
gateJob = QUAExecute[<|"Status" -> "Completed",
   "Program" -> QUAProgram[<|"Name" -> "Bell", "Kind" -> "GateLevel",
      "StreamNames" -> {"c"}, "ClbitCount" -> 2|>],
   "StartTime" -> DateObject[{2026, 6, 1, 14, 30, 0}], "Address" -> "192.168.1.10",
   "Streams" -> <|"c" -> {False, False, True, True, False, False, True, True, True, True}|>|>]
```

The register is reshaped into bitstring counts and probabilities:

```wl
QUAFetch[gateJob]
```

## Possible Issues

A job whose status is `"Error"` gives a [Failure]() carrying the original error message instead of a table:

```wl
QUAFetch[QUAExecute[<|"Status" -> "Error", "Error" -> "server error",
   "StartTime" -> DateObject[{2026, 6, 1, 14, 30, 0}],
   "Program" -> QUAProgram[<|"Name" -> "Power Rabi", "SweepValues" -> {}|>],
   "Streams" -> <||>|>]]
```
