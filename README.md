# QUALink

![QUALink](images/hero.png)

The QUALink pipeline at a glance: a physicist-friendly rule list compiled to a program, simulated locally, and drawn as a multi-lane pulse-sequence diagram with one lane per element (a Gaussian drive on the qubit, a readout window on the resonator).

High-level Mathematica interface for quantum experiments on OPX quantum controllers. A Wolfram Language paclet, version 1.0.0.

## Install

Install the latest release directly:

```wolfram
PacletInstall["https://wolfr.am/QUALink", ForceVersionInstall -> True]
Needs["WolframQuantumComputation`QUALink`"]
```

Or download the `.paclet` file from this repository's Releases page, then:

```wolfram
PacletInstall["/path/to/WolframQuantumComputation__QUALink-1.0.0.paclet"]
Needs["WolframQuantumComputation`QUALink`"]
```

Once the paclet is published in the Wolfram Paclet Repository it installs by name:

```wolfram
PacletInstall["WolframQuantumComputation/QUALink"]
```

It needs Wolfram Language 14.2 or later. The paclet includes reference pages for every function, guide pages and tutorials, which appear in the Wolfram documentation center after installation.

## What it does

The package provides the compile-simulate-execute pipeline `QUAProgram`, `QUAControllerSimulate`, `QUAExecute`, and `QUAFetch`; the connection and credential helpers `QUAConnect` and `QUACloudToken`; the physics layer `QUAPhysics`; and the visualization `QUAPulsePlot`.

## Examples

Compile a small power-Rabi sweep from a physicist-friendly rule list; the bare object renders as a summary box:

```wolfram
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]]
```

<img src="images/example-01.png" width="322" alt="output">

Run the local IR-driven timeline executor; no controller and no network are required:

```wolfram
sim = QUAControllerSimulate[prog]
```

<img src="images/example-02.png" width="520" alt="output">

Draw the pulse schedule as a multi-lane diagram, one lane per element, time on the horizontal axis in nanoseconds:

```wolfram
QUAPulsePlot[prog]
```

<img src="images/example-03.png" width="520" alt="output">

Overlay the simulated baseband envelopes on one set of axes, time on the horizontal axis in nanoseconds:

```wolfram
sim["Plot"]
```

<img src="images/example-04.png" width="365" alt="output">

### More examples

Expand a built-in preset (TimeRabi, PowerRabi, T1, RamseyT2, HahnEcho, Spectroscopy) into its canonical rule set and compile it in one step:

```wolfram
QUAProgram["Preset" -> "PowerRabi", "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9]
```

<img src="images/example-05.png" width="322" alt="output">

Read the simulation's property catalog; a `QUAControllerSimulate` object exposes its raw outputs, timeline, sweep context, and computed analysis by key:

```wolfram
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]];
Take[QUAControllerSimulate[prog]["Properties"], UpTo[8]]
```

```
{"AdcAcquisitions", "Amplitude", "AnalogOutputs", "CompilationStatus", "DigitalOutputs", "Duration", "DurationCycles", "Elements"}
```

Inspect the emitted QUA Python source the program would send to the controller:

```wolfram
prog = QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9, "Amplitude" -> Range[0, 1, 0.2]];
prog["Python"]
```

```python
with program() as prog:
    a = declare(fixed)
    I = declare(fixed)
    Q = declare(fixed)
    n = declare(int)
    I_st = declare_stream()
    Q_st = declare_stream()

    with for_(n, 0, n < 100, n + 1):
        with for_(a, 0., a < 1.1, a + 0.2):
            play("qubit_drive" * amp(a), "Qubit")
            align("Qubit", "Resonator")
            measure("resonator_readout", "Resonator", None,
                dual_demod.full("cos", "out1", "sin", "out2", I),
                dual_demod.full("minus_sin", "out1", "cos", "out2", Q))
            save(I, I_st)
            save(Q, Q_st)

    with stream_processing():
        I_st.buffer(6).average().save("I")
        Q_st.buffer(6).average().save("Q")
```

### Applications

Go from a named experiment to an inspected pulse schedule with no hardware: expand a built-in preset into its full rule set and compile it:

```wolfram
prog = QUAProgram["Preset" -> "PowerRabi", "Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}, "Resonator" -> 6.0*^9]
```

<img src="images/example-06.png" width="322" alt="output">

Simulate the timeline locally and inspect the pulse schedule before committing the program to a controller:

```wolfram
QUAPulsePlot[QUAControllerSimulate[prog]]
```

<img src="images/example-07.png" width="520" alt="output">

The physics layer can take this same simulation further: `QUAPhysics` solves the qubit dynamics over the simulated waveforms (delegating to the TransmonLab paclet) to predict the measurement the OPX would return. See the `QUAPhysics` reference page.

## Design

- QUALink turns a physicist-friendly list of rules into a complete QUA program: it emits the Python source, builds the OPX/OPX1000 configuration, samples the baseband waveforms, and carries an intermediate representation, all from one `QUAProgram` call.
- The pipeline has three stages that share one object shape. `QUAProgram` compiles, `QUAControllerSimulate` resolves the timeline (locally with no controller, or server-side through a connected `QUAConnect` handle), and `QUAExecute` runs on hardware with `QUAFetch` returning the measurement as a `Tabular`.
- The local simulator in `QUAControllerSimulate` walks the program's IR opcode by opcode and needs no network, so a full experiment can be designed, plotted with `QUAPulsePlot`, and predicted with `QUAPhysics` before any hardware is touched.
- `QUAPhysics` solves the qubit dynamics over the simulated waveforms (a Lindblad evolution with $`T_1`$ and $`T_2`$) to predict the measurement the OPX would return.
- Hardware runs target both a directly attached Quantum Machines Manager and the IQCC quantum cloud; `QUACloudToken` manages the cached cloud credentials.

## What it touches on your system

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

## References

- Quantum Machines, *QUA Programming Language and qm-qua Python SDK Documentation*

Further reading:

- [Quantum Machines QUA documentation](https://docs.quantum-machines.co/)
- [IQCC quantum cloud](https://cloud.i-qcc.com/)

## Author notes

This paclet was developed with assistance from Claude (Opus 4.8, Anthropic) and reviewed and edited by Mohammad Bahrami. The conceptual design is the author's: a hardware-agnostic program description compiled in Wolfram Language down to QUA for the OPX and to the Arbel QPU through IQCC. Claude was used primarily to write and organize the kernel code, documentation, and worked examples under that design, and every example was checked against the qm-qua behavior, the local simulator, or live runs on Arbel.

The QUA program model and configuration shape follow Quantum Machines' [qm-qua SDK documentation](https://docs.quantum-machines.co/); remote execution follows the [IQCC quantum cloud](https://cloud.i-qcc.com/) interface.

## License

MIT. See [LICENSE](LICENSE).

<sub>This README is generated from the paclet's `ResourceDefinition.md`; the example outputs were computed by version 1.0.0 of the paclet.</sub>