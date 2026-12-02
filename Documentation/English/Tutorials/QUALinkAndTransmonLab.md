---
Template: TechNote
Name: QUALinkAndTransmonLab
Title: QUALink and TransmonLab
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/tutorial/QUALinkAndTransmonLab
Keywords: [QUALink, TransmonLab, architecture, paclet boundary, TransmonPhysics, Lindblad, delegation, bridge contract, IQAnalysis, QUAPhysics, QUAControllerSimulate]
RelatedGuides: [QUALink]
RelatedTutorials: [QUALinkWorkflow, OneSpecThreeConsumers, CloudExecutionOnIQCC, SingleQubitCharacterization]
---

Two paclets, one clean boundary: how QUALink and TransmonLab cooperate, what each owns, and where to put new code.

## Why two paclets

QUALink is the front door for the Mathematica-native physicist running experiments on Quantum Machines OPX controllers. [TransmonLab](paclet:WolframQuantumComputation/TransmonLab/guide/TransmonLab) is the pure-Wolfram-Language toolkit for transmon cQED simulation: pulse design, sequence building, parameter sweeps, and the Lindblad/Bloch master-equation solvers.

The two paclets cooperate so the same symbolic pulse expression you author for the OPX is also what the Lindblad solver integrates. No NumPy ferry, no per-stage copy. [QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics) is the QUALink symbol that bridges the gap; it forms QUALink's physics layer.

```wl
(* QUALink loads TransmonLab, when it is installed, for QUAPhysics *)
Needs["WolframQuantumComputation`QUALink`"]
```

```wl
(* TransmonLab is now loaded *)
MemberQ[$Packages, "WolframQuantumComputation`TransmonLab`"]
```

Loaded is not the same as in scope: QUALink loads TransmonLab inside its own package context, so TransmonLab's symbols reach the reader's context path only through their own `Needs`:

```wl
Needs["WolframQuantumComputation`TransmonLab`"]
```

## Ownership: what each paclet owns

The split is by *concern*, not by file. Everything related to the OPX (compilation, hardware I/O, DAC-level details) is QUALink. Everything related to the qubit physics (master-equation models, pulse DSL, noise, fit engine) is TransmonLab.

| Concern | Paclet |
|---|---|
| QUA program compilation (rules to Python + config) | QUALink |
| OPX hardware I/O (Connect / Execute / Fetch) | QUALink |
| DAC-level IF-modulated waveform simulation | QUALink |
| Electrical readout I/Q ([QUAControllerSimulate](paclet:WolframQuantumComputation/QUALink/ref/QUAControllerSimulate) properties) | QUALink |
| QUA-branded MakeBoxes + object summary boxes | QUALink |
| Transmon cQED parameters (TransmonSystem) | TransmonLab |
| Pulse / Sequence / Sweep / Timeline DSL | TransmonLab |
| Lindblad / Bloch / Jaynes-Cummings / Duffing / Dispersive solvers | TransmonLab |
| Dispersive readout / QuantumTrajectory / IQTrajectory | TransmonLab |
| IQAnalysis / ReadoutInference | TransmonLab |
| Noise models / exact transmon spectra | TransmonLab |
| Physics-parameter fit engine (TransmonPhysicsFit) | TransmonLab |

Two things to flag: the electrical readout I/Q (for example `sim["SweepIQ"]`) lives in QUALink because it operates on emitted-waveform samples; the Lindblad solver itself is in TransmonLab because it operates on baseband envelopes and Hamiltonians. The boundary is exactly the I/Q-vs-physics line.

## Dependency direction

**QUALink calls `Needs["WolframQuantumComputation`TransmonLab`"]`. Never the reverse.**

This direction is enforced three ways:

(1) `QUALink.wl` checks at load time whether TransmonLab is installed. If it is not, `QUAPhysics` becomes a stub that warns and returns `$Failed`, and the rest of QUALink loads and runs without it.

(2) `QUAPhysics.wl` calls `Needs["WolframQuantumComputation`TransmonLab`"]` near its own `BeginPackage`, so the physics layer loads TransmonLab under any load order, inside QUALink's package context.

(3) `Tests/Interaction_TransmonLab_Tests.wl` greps the entire TransmonLab source and test tree for `QUA*`, `ExternalEvaluate`, or `qm-qua` references. Zero hits is the merge gate.

## The bridge contract

The cross-paclet handoff is one line (`Kernel/QUAPhysics.wl`):

```wl
#| eval: false
iSimToTimelineData[sim_QUAControllerSimulate] := sim[[1]];
```

A `QUAControllerSimulate[<|...|>]` payload is unwrapped and passed verbatim to [TransmonPhysics](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonPhysics). No copy, no reshape. The Association already has the keys TransmonPhysics consumes: `Elements` (element names: Qubit, Resonator, FluxLine, ...); `Envelopes` (per-element baseband sample arrays, pre-IF); `SweepFrames` (per-sweep-point sample variants); `AdcAcquisitions` (`{Element, Start, End}` records for measure windows); `Duration` (total simulation window in ns); `SweepKey` / `SweepValues` / `SweepPoints` (the sweep axis, or None for no-sweep).

## The Tabular bridge for IQAnalysis

The handoff above covers averaged sweep data: one $(I, Q)$ scalar per sweep point, unwrapped by `iSimToTimelineData` and handed to the Lindblad solver. A second path carries *per-shot* data into TransmonLab's `IQAnalysis` for single-shot readout work, and there the contract is the shape of the [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) result itself.

When the upstream [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) opts into per-shot retention with `"SaveAll" -> True`, `QUAFetch` returns a `Tabular` whose value columns are keyed `ExtendedKey[element, "I" | "Q"]`, one $(I, Q)$ row per shot. To feed `IQAnalysis` you read the per-shot $I$ and $Q$ for each prepared basis straight off that Tabular and pass them in:

```wl
#| eval: false
IQAnalysis[
  <|"i" -> Normal @ res[All, ExtendedKey["Resonator", "I"]],
    "q" -> Normal @ res[All, ExtendedKey["Resonator", "Q"]]|>, "z",
  "CalibrationData" -> <|"ground" -> ground01, "excited" -> excited01|>]
```

There is no QUALink-to-TransmonLab adapter shim: the Tabular's `ExtendedKey` columns *are* the contract, and QUALink emits them natively. The same column schema serves every hardware-data shape the OPX can emit (the per-mode `"Sliced"` / `"MovingWindow"` / `"Accumulated"` / `"RawADC"` / `"TimeTagging"` acquisitions feed the identical `ExtendedKey` form). The [Single-Qubit Characterization](paclet:WolframQuantumComputation/QUALink/tutorial/SingleQubitCharacterization) tutorial runs this end to end: it calibrates the readout from the single-shot clouds with `IQAnalysis` and projects every later sweep onto the discrimination axis the fit returns.

## What QUALink users gain for free

Because `Options[QUAPhysics]` inherits TransmonLab's option surface via `Join[..., Options[TransmonPhysics]]`, every TransmonLab option flows through unchanged. Concretely:

(1) The full model family: `"Model" -> "Dispersive"`, `"Duffing"`, and `"FastDuffing"` (multilevel with leakage), alongside `"QubitOnly"` and `"JaynesCummings"`.

(2) Performance: `"ChebyshevNodes" -> n` gives a 3-5x speedup on amplitude sweeps by collocating at Chebyshev nodes instead of the user's full sweep grid.

(3) Customization: `"AdditionalEquations" -> {WhenEvent[...]}` injects custom ODEs (spin-echo refocusing, conditional jumps, custom decay channels) without forking the solver.

(4) Transparency: `"ReturnEquations" -> True` and `"ReturnSolution" -> True` expose the assembled differential system and the raw NDSolve InterpolatingFunctions, useful for inspection and debugging.

(5) Drive details: I/Q drive envelopes with FrameRotation phase tracking; full NDSolve option passthroughs (Method, AccuracyGoal, MaxStepSize, ...).

All of these arrive at QUAPhysics through the unchanged `QUAPhysics[sim_QUAControllerSimulate, opts]` signature. No QUALink edit is required to expose a new TransmonLab option: it just propagates.

## Decision matrix: where do I put new code?

When extending the system, the test for which paclet owns the new code:

| Adding... | Which paclet? |
|---|---|
| a new quantum model / master-equation term | TransmonLab |
| a new Pulse shape | TransmonLab |
| a new tomography / readout-inference method | TransmonLab |
| a new noise PSD shape | TransmonLab |
| a new QUA Python emitter feature | QUALink |
| a new OPX / OPX1000 config field | QUALink |
| a new hardware backend adapter | QUALink |
| a new DAC-level modulation correction | QUALink |
| an analysis that starts from a QUAFetch result and produces physics | QUALink adapter + TransmonLab engine |

The principle: if the new code knows about OPX hardware, FEMs, ports, IF/LO splits, mixer correction, or Python emission, it belongs in QUALink. If the new code knows about Hamiltonians, master equations, density matrices, transmon parameters, or fit residuals, it belongs in TransmonLab. Code that bridges the two (for example taking a QUAFetch result and producing physics parameters) is a QUALink adapter that calls TransmonLab engines.

## Why TransmonLab and not QuTiP

Three reasons QUALink delegates to TransmonLab rather than calling QuTiP via Python:

(1) **One language end-to-end on the physics side.** No Python-to-Mathematica ferry for the Lindblad solve, the fit, or the diagnostic plots. The pulse expression that goes to the OPX is the same expression TransmonLab integrates. The Python ferry is the source of the artifact-drift problem QUALink exists to solve; rebuilding it on the physics side would undo the win.

(2) **Mathematica NDSolve handles the symbolic ODE without manual discretization.** No timestep choice, no array sizing. Symbolic envelope plus symbolic Hamiltonian gives a numeric trajectory in one call. QuTiP requires hand-discretized inputs and explicit integrator configuration; the resulting Python is fragile to change.

(3) **Multi-qubit tensor algebra is native.** When extensions reach two-qubit gates, `KroneckerProduct` / `ArrayReshape` / `TensorContract` are first-class. In Python you reach for QuTiP and lose half the symbolic story.

The standalone physicist who wants Python physics can still use QuTiP: that is a correct choice. QUALink is the Mathematica-native path, and TransmonLab is what completes it.

## See also

[QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics) is the symbol that delegates `QUAControllerSimulate` to `TransmonPhysics`.

[TransmonPhysics](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonPhysics) is the receiving paclet's surface.

[QUALink Workflow](paclet:WolframQuantumComputation/QUALink/tutorial/QUALinkWorkflow) is the four-stage pipeline end-to-end.

[One Spec, Three Consumers](paclet:WolframQuantumComputation/QUALink/tutorial/OneSpecThreeConsumers) is the IR architecture that makes the bridge possible.
