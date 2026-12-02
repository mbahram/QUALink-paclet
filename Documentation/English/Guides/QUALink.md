---
Template: Guide
Name: QUALink
Title: QUALink
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/guide/QUALink
Keywords: [QUA, OPX, OPX1000, Quantum Machines, quantum control, qubit, pulse sequence, calibration, IQCC, Arbel, cloud, transmon]
Links: ["[Quantum Machines QUA documentation](https://docs.quantum-machines.co/)", "[IQCC quantum cloud](https://cloud.i-qcc.com/)"]
---

## Abstract

High-level Mathematica interface for designing, simulating, and running quantum experiments on Quantum Machines OPX controllers. Authoring is symbolic: a pulse is a Wolfram Language expression, a sweep is a `Range`, a hardware profile is an `Association`, and each stays a mathematical object you can differentiate and substitute. From that single source, QUALink derives three outputs that always agree: a QUA Python program for the OPX, an electrical-waveform timeline, and a Lindblad-ready physics payload.

## Functions

### Compile

- [QUAProgram]() compile element, sweep, and option rules into a complete QUA Python program plus OPX/OPX1000 configuration

### Connection and authentication

- [QUAConnect]() connect to a Quantum Machines Manager (direct), an IQCC cloud backend, or the cloud pulse simulator
- [QUACloudToken]() inspect, install, or refresh the IQCC cloud token
- [QUASimulatorCredential]() store, check, or clear the credential for the cloud pulse simulator

### Simulation

- [QUAControllerSimulate]() simulate a compiled program and recover the analog and digital waveform timeline, locally or on the server
- [QUAPulsePlot]() draw a multi-lane pulse-sequence diagram, one horizontal lane per element

### Hardware execution

- [QUAExecute]() submit a compiled program to the OPX and wait for its measurement streams
- [QUAFetch]() return a completed job's measurement data as a [Tabular]()

### Physics modeling

- [QUAPhysics]() predict the measurement by solving the qubit dynamics over the simulated waveforms (needs the TransmonLab paclet)

<!-- #| style: GuideTutorial -->
[QUALink Workflow]()

<!-- #| style: GuideTutorial -->
[One Spec, Three Consumers]()

<!-- #| style: GuideTutorial -->
[QUALink and TransmonLab]()

<!-- #| style: GuideTutorial -->
[Cloud Execution on IQCC]()

<!-- #| style: GuideTutorial -->
[Single-Qubit Characterization]()

<!-- #| style: GuideTutorial -->
[Single-Qubit Characterization, Fully Offline]()

<!-- #| style: GuideTutorial -->
[Arbel Native Gates at the Pulse Level]()
