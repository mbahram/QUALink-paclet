---
Template: Paclet
ResourceType: Paclet
Name: WolframQuantumComputation/QUALink
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
Description: High-level Mathematica interface for quantum experiments on OPX quantum controllers
ContributedBy: Mohammad Bahrami
Keywords: [QUA, OPX, OPX1000, Quantum Machines, quantum control, qubit, pulse sequence, calibration, IQCC, cloud, transmon]
MainGuide: Documentation/English/Guides/QUALink.nb
License: MIT
WolframVersion: 14.2+
Categories: [External Interfaces & Connections]
Disclosures: [ExternalServices, LocalSystemInteractions, LocalFiles, OSConfiguration, WLSystemConfiguration, PacletDependencies]
Sources: ["Quantum Machines, *QUA Programming Language and qm-qua Python SDK Documentation*"]
Links: ["[Quantum Machines QUA documentation](https://docs.quantum-machines.co/)", "[IQCC quantum cloud](https://cloud.i-qcc.com/)"]
---

## Details & Options

- QUALink turns a physicist-friendly list of rules into a complete QUA program: it emits the Python source, builds the OPX/OPX1000 configuration, samples the baseband waveforms, and carries an intermediate representation, all from one [QUAProgram]() call.
- The pipeline has three stages that share one object shape. [QUAProgram]() compiles, [QUAControllerSimulate]() resolves the timeline (locally with no controller, or server-side through a connected [QUAConnect]() handle), and [QUAExecute]() runs on hardware with [QUAFetch]() returning the measurement as a [Tabular]().
- The local simulator in [QUAControllerSimulate]() walks the program's IR opcode by opcode and needs no network, so a full experiment can be designed, plotted with [QUAPulsePlot](), and predicted with [QUAPhysics]() before any hardware is touched.
- [QUAPhysics]() solves the qubit dynamics over the simulated waveforms (a Lindblad evolution with $T_1$ and $T_2$) to predict the measurement the OPX would return.
- Hardware runs target both a directly attached Quantum Machines Manager and the IQCC quantum cloud; [QUACloudToken]() manages the cached cloud credentials.

## Usage

The package provides the compile-simulate-execute pipeline [QUAProgram](), [QUAControllerSimulate](), [QUAExecute](), and [QUAFetch](); the connection and credential helpers [QUAConnect]() and [QUACloudToken](); the physics layer [QUAPhysics](); and the visualization [QUAPulsePlot]().

## Basic Examples

Compile a small power-Rabi sweep from a physicist-friendly rule list; the bare object renders as a summary box:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

Run the local IR-driven timeline executor; no controller and no network are required:

```wl
sim = QUAControllerSimulate[prog]
```

Draw the pulse schedule as a multi-lane diagram, one lane per element, time on the horizontal axis in nanoseconds:

```wl
QUAPulsePlot[prog]
```

Overlay the simulated baseband envelopes on one set of axes, time on the horizontal axis in nanoseconds:

```wl
sim["Plot"]
```

## Scope

Expand a built-in preset (TimeRabi, PowerRabi, T1, RamseyT2, HahnEcho, Spectroscopy) into its canonical rule set and compile it in one step:

```wl
QUAProgram["Preset" -> "PowerRabi", "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9]
```

---

Read the simulation's property catalog; a `QUAControllerSimulate` object exposes its raw outputs, timeline, sweep context, and computed analysis by key:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]];
Take[QUAControllerSimulate[prog]["Properties"], UpTo[8]]
```

---

Inspect the emitted QUA Python source the program would send to the controller:

```wl
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]];
prog["Python"]
```

## Applications

Go from a named experiment to an inspected pulse schedule with no hardware: expand a built-in preset into its full rule set and compile it:

```wl
prog = QUAProgram["Preset" -> "PowerRabi", "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9]
```

Simulate the timeline locally and inspect the pulse schedule before committing the program to a controller:

```wl
QUAPulsePlot[QUAControllerSimulate[prog]]
```

The physics layer can take this same simulation further: [QUAPhysics]() solves the qubit dynamics over the simulated waveforms (delegating to the TransmonLab paclet) to predict the measurement the OPX would return. See the [QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics) reference page.

## Hero Image

The QUALink pipeline at a glance: a physicist-friendly rule list compiled to a
program, simulated locally, and drawn as a multi-lane pulse-sequence diagram with
one lane per element (a Gaussian drive on the qubit, a readout window on the
resonator).

```wl
With[{sim = QUAControllerSimulate[QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.25], "Averages" -> 10]]},
  Rasterize[
    Framed[
      Column[{
        Style["QUALink", 30, Bold, FontFamily -> "Source Sans Pro", GrayLevel[0.15]],
        Style["compile a physicist-friendly rule list, simulate the timeline locally,\nand read off the pulse schedule, no hardware required", 12.5, FontFamily -> "Source Sans Pro", GrayLevel[0.5], TextAlignment -> Center],
        Spacer[14],
        QUAPulsePlot[sim, ImageSize -> 520, AspectRatio -> 0.62]},
        Alignment -> Center, Spacings -> 1.0],
      Background -> GrayLevel[0.985], FrameMargins -> 30, FrameStyle -> GrayLevel[0.9], RoundingRadius -> 16],
    ImageResolution -> 96, Background -> None]]
```

## Disclosures

### External services

QUAConnect, QUAExecute and the server-side mode of QUAControllerSimulate contact a Quantum Machines Manager at a user-given address, the IQCC quantum cloud, or the Quantum Machines simulator service. Compiling, local simulation, plotting and physics prediction make no network calls.

### Local system interactions

The hardware and cloud functions run Python through ExternalEvaluate and need the qm-qua SDK (and iqcc_cloud_client for the cloud) installed in that Python.

### Local files

QUACloudToken reads and writes the IQCC client configuration file that holds the cached cloud token.

### OS configuration

The server-side mode of QUAControllerSimulate passes the simulator email and password to Python through the environment variables QM_SAAS_EMAIL and QM_SAAS_PASSWORD of the running kernel process.

### WL system configuration

QUASimulatorCredential stores the cloud-simulator email and password with SystemCredential, in the operating-system keychain, and can remove them again.

### Paclet dependencies

QUAPhysics needs the WolframQuantumComputation/TransmonLab paclet; the rest of QUALink loads and runs without it.

## Author Notes

This paclet was developed with assistance from Claude (Opus 4.8, Anthropic) and reviewed and edited by Mohammad Bahrami. The conceptual design is the author's: a hardware-agnostic program description compiled in Wolfram Language down to QUA for the OPX and to the Arbel QPU through IQCC. Claude was used primarily to write and organize the kernel code, documentation, and worked examples under that design, and every example was checked against the qm-qua behavior, the local simulator, or live runs on Arbel.

The QUA program model and configuration shape follow Quantum Machines' [qm-qua SDK documentation](https://docs.quantum-machines.co/); remote execution follows the [IQCC quantum cloud](https://cloud.i-qcc.com/) interface.

