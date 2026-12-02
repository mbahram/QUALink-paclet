---
Template: TechNote
Name: QUALinkWorkflow
Title: QUALink Workflow
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/tutorial/QUALinkWorkflow
Keywords: [QUALink, workflow, pipeline, IR, compiler, qm-qua, QUA SDK, QuantumMachinesManager, OPX, OPX1000, IQCC, Arbel, calibration, detuning, measurement mode, Power Rabi, QUAProgram, QUAControllerSimulate, QUAPhysics, QUAConnect, QUAExecute, QUAFetch]
RelatedGuides: [QUALink]
RelatedTutorials: [QUALinkAndTransmonLab, CloudExecutionOnIQCC, OneSpecThreeConsumers, SingleQubitCharacterization]
---

QUALink lets you describe a superconducting-qubit experiment the way a physicist thinks about it (a drive pulse, a readout tone, a parameter to sweep) and then carries that one description, unchanged, all the way to an OPX/OPX1000 controller. This tutorial explains what QUALink is, how it relates to the underlying Quantum Machines `qm-qua` SDK, how its pipeline works, how to design a [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) from the physics you intend to probe, and what each public function does both at the surface and underneath.

Loading the paclet pulls in TransmonLab automatically when it is installed (only [QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics) needs it; the rest of QUALink runs without it):

```wl
#| eval: false
Needs["WolframQuantumComputation`QUALink`"]
```

## What QUALink is, and what it is not

**QUALink is a compiler plus a runtime.** The compiler ([QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram)) parses physicist-friendly rules into an *intermediate representation* (IR), lowers that IR to **QUA Python source** and a **QUA config dictionary**, and packages everything in a `QUAProgram[<data>]` object. The runtime ([QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect), [QUAControllerSimulate](paclet:WolframQuantumComputation/QUALink/ref/QUAControllerSimulate), [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute), [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch)) ships that generated Python to a Quantum Machines manager (QMM) or to the IQCC cloud, blocks for results, and reshapes the returned streams into a `Tabular`.

It helps to be precise about what QUALink is **not**:

- **Not a gate-level circuit simulator.** QUALink works at the pulse and waveform layer: baseband envelopes, mixer LO/IF, demod weights, clock cycles. It maps intended Bloch-sphere rotations and dispersive cavity readout onto the actual analog signals an OPX plays, not onto abstract unitaries.
- **Not a reimplementation of `qm-qua`.** QUALink *generates* `qm-qua` Python and runs it through the official SDK (the next section is entirely about this relationship). It does not re-derive the OPX instruction set or talk to the hardware directly.
- **Not its own physics engine.** [QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics) does not integrate dynamics itself; it resolves device parameters and delegates the Lindblad / Jaynes-Cummings / Duffing solve to TransmonLab's `TransmonPhysics`.
- **Not a system that ever re-parses its own Python.** The IR is the single source of truth. There is exactly one Python emitter and exactly one timeline emitter, so the simulator and the executor can never silently disagree with the code that runs on hardware.

The design payoff: the experiment that ends up on the cryostat is the same experiment the simulator drew and the same one the physics model predicted, because all three read the identical IR.

## QUALink and the qm-qua SDK

This is the relationship to get straight first, because it explains every "Online" mode in the rest of the tutorial.

**QUALink is a source-to-source compiler whose target language is the Quantum Machines `qm-qua` Python SDK.** It does not control instruments. It writes a perfectly ordinary QUA program plus a QUA config dictionary, as text, and then hands that text to the official `qm` Python package (or the `iqcc_cloud_client` package for cloud backends) running inside a Wolfram `ExternalEvaluate["Python", ...]` session. The OPX compiler inside `qm-qua` does the real work of turning the QUA program into instrument instructions; QUALink owns *generation* and *orchestration* on the Wolfram side, and `qm-qua` owns *compilation to the OPX and instrument control* on the Python side.

### What the emitted Python looks like

`QUAProgram`'s IR-to-Python emitter produces exactly the constructs a QUA programmer would write by hand:

```text
with program() as prog:
    a = declare(fixed)
    I = declare(fixed); Q = declare(fixed)
    I_st = declare_stream(); Q_st = declare_stream()
    with for_(...):                 # or for_each_ for non-uniform sweeps
        play("drive" * amp(a), "qubit")
        align("qubit", "resonator")
        measure("readout", "resonator", None, dual_demod.full(...))
        save(I, I_st); save(Q, Q_st)
    with stream_processing():
        I_st.buffer(...).average().save("I")
        Q_st.buffer(...).average().save("Q")
```

The execute path then runs the standard SDK lifecycle: `from qm import QuantumMachinesManager`, `from qm.qua import *`, build the `config` dict, `qmm.open_qm(config)`, `job = qm_instance.execute(prog)`, `job.result_handles.wait_for_all_values(...)`, and collect the saved streams.

### How QUALink rules map onto qm-qua constructs

| QUALink rule / option | Emitted qm-qua construct |
|-----------------------|--------------------------|
| `"Qubit" -> {freq, pulse, {t,...}}` (drive) | a control pulse + waveform in `config`, played with `play("drive"*amp(a), elem)` |
| `"Resonator" -> freq` (readout) | a measurement pulse + integration weights, `measure(..., dual_demod.full(...))` |
| a sweep (`"Amplitude"`, `"Frequency"`, ...) | `with for_(...)` for arithmetic ranges, `with for_each_(...)` otherwise |
| `"Wait"` / `"Duration"` (in ns) | `wait(cycles, elem)` with the duration rescaled to 4 ns clock cycles |
| `"Frequency"` (detuning) | `update_frequency(elem, IF + detuning)` |
| `"Averages"` | the averaging loop plus `.average()` in `stream_processing` |
| `"Measurement" -> mode` | the matching `dual_demod` / sliced / accumulated / `adc_trace=True` form |
| every saved result | a `save(var, stream)` plus a `.save("name")` in `with stream_processing()` |

The fetchable result-handle names are derived from the IR (`iIRStreamSaveNames`), so the names [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) asks the SDK for are exactly the names the emitted `stream_processing` block saves. They cannot drift apart.

### The version-and-validate contract

Because QUALink rides a third-party SDK, it pins the SDK and validates before it ever reaches a cryostat. The generated execute script runs two guards in order:

1. **Version pin.** `qm.__version__` is compared against the tested window `QmQuaVersionMin` ("1.2.0") to `QmQuaVersionMax` ("1.99.0"), read from `PacletInfo.wl`. Out of range returns a `VersionMismatch` status, which the Wolfram caller maps to `Failure["QmQuaVersionMismatch", ...]`. The window is bumped only after a new `qm-qua` release passes `SDKContractTests.wl`.
2. **Config validation.** `qmm.validate_qua_config(config)` runs *before* `open_qm`/`execute`. A rejected config surfaces as `Failure["ConfigInvalid", ...]` at Wolfram error-surfacing time, not as a failure at the instrument.

Both guards return a structured dict that becomes a typed Wolfram `Failure`. This is the whole contract between the two layers: QUALink emits qm-qua that a known-good SDK window accepts, and proves the config is acceptable to that SDK before any pulse plays.

### Direct transport versus cloud transport

The same generated program reaches hardware two ways:

- **Direct** uses `QuantumMachinesManager(host=...)` against your own QMM. [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) Direct mode reads `qmm.version` and `qmm.get_controllers`; [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) Direct mode runs the version-pin + validate + `open_qm`/`execute`/`wait`/`fetch` lifecycle above.
- **Cloud** uses the `iqcc_cloud_client` package (IQCC backends such as `arbel`), authenticated by a JWT that [QUACloudToken](paclet:WolframQuantumComputation/QUALink/ref/QUACloudToken) writes. The execute is synchronous and returns a calibration snapshot.

Every online call sets `QM_DISABLE_STREAMOUTPUT` before importing `qm` (to silence the SDK's stdout), runs as a single atomic `ExternalEvaluate` block, and routes every user-controlled string through `Common.iPyString` (`ToString[..., InputForm]`) to close the injection surface. The upshot: QUALink stays current by tracking the SDK it generates for, and inherits the OPX compiler's correctness rather than reproducing it.

## The pipeline: one spec, four stages, three execution modes

A single rule list flows through four stages of increasing realism. Each stage consumes the artifact the previous one produced.

|              |              |                                                              |
| ------------ | ------------ | ------------------------------------------------------------ |
| Compile      | [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram)       | compile a rule list into IR + qm-qua Python + config |
| Simulate     | [QUAControllerSimulate](paclet:WolframQuantumComputation/QUALink/ref/QUAControllerSimulate)     | reconstruct the analog/digital waveform timeline (no quantum response) |
| Physics      | [QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics)       | solve qubit/cavity dynamics on the sampled waveforms (via TransmonLab) |
| Execute      | [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) / [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) / [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) | run on real hardware via qm-qua and retrieve a `Tabular` of I/Q results |

*The four stages of the QUALink pipeline.*

### The IR is the single source of truth

[QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) does the only parsing in the system. From the IR, two emitters run:

- **`iIRToPython`** produces the qm-qua Python string that both the QMM-server simulator and the hardware executor send to the SDK.
- **`iIRToTimeline`** produces a flat action list that the pure-WL local simulator walks.

Because both emitters read one IR, "what the simulator shows" and "what the OPX plays" are the same object viewed two ways. A third reader, `iIRStreamSaveNames`, derives the exact set of fetchable result handles (`{"I","Q"}` for a single readout; `I_<elem>`/`Q_<elem>` for multiplexed readout; `adc_<elem>_I`/`_Q` for raw ADC; time-tag variables for `TimeTagging`) directly from the IR.

### Three execution modes

QUALink is layered so that the *compile* stage is fully offline and deterministic, and only *connect / execute / fetch / server-simulate* reach out to Python and instruments.

| Mode | What runs | External deps |
|------|-----------|---------------|
| **Offline (pure WL)** | Rule parsing, IR lowering, Python/config emission, local timeline simulation, plotting, physics (Lindblad solve), result reshaping | none (TransmonLab for [QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics)) |
| **Online (Python, no QPU)** | Connect handshake, config validation, token / credential I/O, server-side and qm-saas-cloud simulation | Python, `qm-qua` / `iqcc_cloud_client` / `qm-saas` |
| **Online + QPU** | Real pulse playback and acquisition on OPX/OPX1000 | Python + physical OPX / IQCC cloud backend |

Everything except [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) (and the QMM-server path of [QUAControllerSimulate](paclet:WolframQuantumComputation/QUALink/ref/QUAControllerSimulate) and the cloud parts of [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect)) can be developed and tested with no hardware and no Python at all.

## Designing a QUAProgram: the physics mindset

The single most important habit is to **start from the Hamiltonian you want to probe, not from the syntax.** Ask, in order:

1. *Which physical channels do I touch?* A drive line on the qubit, a readout tone on its resonator, maybe a flux line. These become **element** rules.
2. *What knob does the experiment turn?* Drive amplitude (Rabi), wait time (T1, Ramsey), drive frequency (spectroscopy), pulse duration (time Rabi). This becomes the **sweep** rule.
3. *How well do I need to know the signal?* Number of averages, readout amplitude/duration/angle, the demodulation strategy. These become **option** rules.
4. *Is the pulse order nontrivial?* Echo sequences, conditional feedback, interleaved gates. That becomes an explicit `"Sequence"`.

[QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) sorts the rule list into exactly these buckets (`iClassifyRules`): elements, sweeps, options, and an optional sequence.

### The rule vocabulary

- **Element rules** name a channel and give it an RF frequency and (for a drive) a pulse. `"Qubit" -> {freqRF, pulse, {t, t0, t1}}` is a drive: a transition frequency in Hz, a symbolic envelope, and an explicit time iterator in ns. `"Resonator" -> freqRF` is a readout tone. Elements are classified `Drive` / `Readout` / `DC` / `Unknown` by shape.
- **Sweep rules** turn one parameter into an axis. Standard sweep keys (`"Amplitude"`, `"Frequency"`, `"Wait"`, `"Duration"`, `"Phase"`) take a list or range; a 2D sweep pairs two of them. A uniform arithmetic range compiles to `for_`; an irregular list compiles to `for_each_`. Custom sweep keys generate one waveform variant per value.
- **Option rules** set `"Averages"`, `"ReadoutDuration"`, `"ReadoutAmplitude"`, `"ReadoutAngle"`, `"Hardware"`, `"QubitMap"`, `"Thermalization"`, `"FluxBias"`, `"Measurement"`, `"Name"`, and so on.
- **A `"Sequence"` rule** is an ordered list of actions (`Play`, `Wait`, `Phase`, measure-and-bind, `If`/`IfElse`, `While`, `ForEach`, `StrictTiming`, `Chirp`) for experiments whose timing is the point.

### Frequencies are physics; the OPX sees LO + IF

You give QUALink the **RF transition frequency** in Hz. The kernel (`iInferLOIF`) splits it into a local-oscillator frequency (rounded to the nearest 100 MHz) and an intermediate frequency (clamped to ±400 MHz, the OPX baseband band). A frequency of `0` maps both to `0`. This is why a `"Frequency"` **sweep is a detuning** around the element's configured IF: it emits `update_frequency` moving the baseband tone, not a mixer retune. Sweeping across absolute IF = 0 warns (`::ifzero`), because that point is physically degenerate.

### Time is in nanoseconds; the OPX thinks in 4 ns cycles

At the user surface, durations are in ns. Internally the IR converts `Wait`/`Duration` sweeps to OPX clock cycles by dividing by 4, and the local executor multiplies non-sweep waits back by 4 to recover ns. A `Wait`/`Duration` value below 16 ns triggers `iForLoopHeader::subcycle`, because the OPX cannot resolve sub-cycle timing. Design sweep ranges on 4 ns grids (a 200 ns readout is 50 cycles, which divides cleanly into 10 slices).

### Calibrated config versus idealized config

This is the difference between a number you trust and a number you guessed.

- `QUAProgram[..., "Hardware" -> conn]` with a live [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) pulls the **real** LO/IF, time-of-flight, readout-weight angle, DRAG shape, and flux bias from the QPU state blob (`iResolveCalibrations` and the `*FromConnect` extractors). The program records `"HardwareProvenance" -> "Connect"`.
- `QUAProgram[..., "Hardware" -> Automatic]` uses idealized defaults and records provenance `"Manual"` / `"None"`. To prevent an idealized config from silently reaching a cryostat, [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) fires `QUAExecute::uncalibrated` at execute time.

The OPX+ and OPX1000 (MW-FEM / LF-FEM) families are handled at config-build time: `iBuildConfig` dispatches on `hardware["Type"]`, and the OPX1000 path emits the FEM port shapes and the matching demod convention.

### Pulse shapes and drive scaling

A drive pulse is any symbolic envelope you can write, sampled at 1 GS/s and peak-normalized. When calibration is available, the drive amplitude is scaled to match the calibrated pulse: peak-matched, integral-matched, or synthesized as a DRAG-cosine from the calibrated x180 pulse area. A flat envelope is detected and emitted as a constant waveform; an arbitrary envelope is capped to the DAC range (`::dacRange` if it would clip). The shape you write is the shape that plays, scaled to the physics the device was tuned to.

### Choosing the measurement mode from the physics you want

The readout `"Measurement"` option selects which `qm-qua` demodulation the OPX runs on the cavity response. Pick it from what you intend to extract. Six modes are supported (`$validMeasurementModes`):

| Mode | Physical intent |
|------|-----------------|
| `"DualDemodFull"` | one averaged {I, Q} per sweep point (the default); the standard population/IQ readout |
| `"DualDemodSliced"` | demod in time slices within each readout; resolves intra-pulse dynamics |
| `"DualDemodMovingWindow"` | rolling-window demod; tracks slow drift across the integration |
| `"DualDemodAccumulated"` | running-sum quadratures; cumulative signal build-up |
| `"RawADC"` | 1 GS/s ADC samples (emitted with `declare_stream(adc_trace=True)`), the only lossless path; enables offline re-demod with any weights |
| `"TimeTagging"` | photon/edge timestamps; for counting and arrival-time statistics |

Set a mode per readout element, with `"SaveAll" -> True` to keep every shot rather than the average:

```wl
#| eval: false
"Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>
```

`"SaveAll" -> True` makes [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) add a `"Shot"` index column, so the result carries an $N_{\rm avg}\times N_{\rm sweep}$ block instead of a single $N_{\rm sweep}$ average. The canonical fetched result is always the flat I/Q/Magnitude/Phase `Tabular` described under [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) below; the slice/window/accumulated/raw-ADC modes change what the OPX computes and saves, which is what the lossless `"RawADC"` path in particular exists for.

### Presets: canonical experiments as one rule

Six standard characterization experiments are available as macros via `"Preset" -> name` plus a `"Qubit"` rule (`iExpandPreset`): `"TimeRabi"`, `"PowerRabi"`, `"T1"`, `"RamseyT2"`, `"HahnEcho"`, `"Spectroscopy"`. A preset expands to a canonical rule set that you can still override key-by-key. (`AllXY`, `CZCalibration`, `iSWAP`, and `CrossResonance` are declared but deferred; an unknown preset returns a typed `Failure`.)

## Walkthrough: Power Rabi, end to end

Power Rabi sweeps the drive amplitude and traces the textbook $\sin^2(\alpha\,a)$ population curve through a full $\pi$ rotation. We build it against a real calibration so every stage uses the numbers the QPU is actually running.

### Connect and pull calibration

Open the IQCC cloud connection and read the calibrated qubit/resonator frequencies and readout settings for `qA1`. Backend and qubit are named with strings, the form [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) and the calibration accessor expect.

```wl
#| eval: false
qm  = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
cal = qm["Calibration", "qA1"];
{xyRF, rrRF, roLen, roAmp, roAng} = {
  cal["XYFrequency"], cal["ResonatorFrequency"],
  cal["ReadoutDuration"], cal["ReadoutAmplitude"],
  cal["IntegrationWeightsAngle"]};
```

`IntegrationWeightsAngle` is the DSP-level rotation the OPX applies to its integration weights; it feeds the `"ReadoutAngle"` option. See [Cloud Execution on IQCC](paclet:WolframQuantumComputation/QUALink/tutorial/CloudExecutionOnIQCC) for the full token-and-wiring story.

### Compile

The drive is a single Gaussian envelope on `qA1` with an explicit iterator; sweeping its amplitude over `Range[0., 1.99, 0.05]` traces the rotation. Passing `"Hardware" -> qm` makes the compiled config device-calibrated.

```wl
#| eval: false
prog = QUAProgram[
  "Qubit"            -> {xyRF, Exp[-(t - 20)^2/100], {t, 0, 40}},
  "Resonator"        -> rrRF,
  "Amplitude"        -> Range[0., 1.99, 0.05],
  "Averages"         -> 200,
  "Thermalization"   -> 100000,
  "ReadoutDuration"  -> roLen,
  "ReadoutAmplitude" -> roAmp,
  "ReadoutAngle"     -> roAng,
  "Hardware"         -> qm,
  "QubitMap"         -> <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-004.wxf
#| style: Output
```

`prog["Python"]` is the generated qm-qua program if you want to read it; the shot accounting is exact: `prog["TotalShots"] === prog["SweepPoints"] * prog["Averages"]`.

```wl
#| eval: false
prog["TotalShots"]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-005.wxf
#| style: Output
```

### Simulate

[QUAControllerSimulate](paclet:WolframQuantumComputation/QUALink/ref/QUAControllerSimulate) reconstructs the analog/digital output waveforms, either through the pure-WL local timeline executor (no connection) or via `qmm.simulate` on a Direct-mode connection. Both consume the same `prog` and emit one waveform variant per amplitude.

```wl
#| eval: false
sim = QUAControllerSimulate[prog]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-006.wxf
#| style: Output
```

`sim["Plot"]` is the fastest visual check, a `ListLinePlot` of each element's baseband envelope.

```wl
#| eval: false
sim["Plot"]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-007.wxf
#| style: Output
```

### Physics

[QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics) runs quantum dynamics on the sampled envelopes by delegating to TransmonLab's `TransmonPhysics`. Here the `"QubitOnly"` model evolves a Rabi drive with T1/T2 relaxation.

```wl
#| eval: false
phys = QUAPhysics[sim,
  "Model"    -> "QubitOnly",
  "OmegaMax" -> 2 Pi*30.*^6,
  "T1"       -> 50.*^-6,
  "T2"       -> 30.*^-6]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-008.wxf
#| style: Output
```

`phys["PredictedResult"]` is a `Tabular` with the same `ExtendedKey` columns a hardware fetch produces, so downstream analysis code is written once and consumes either source identically.

```wl
#| eval: false
phys["PredictedResult"]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-009.wxf
#| style: Output
```

If you pass the connection instead of explicit constants (`QUAPhysics[sim, qm, "qA1"]`), the coherent parameters are *derived* from calibration: OmegaMax from the calibrated x180 pulse area, detuning from the calibrated frequencies, anharmonicity converted Hz to rad/s. T1/T2/g/kappa/chi remain characterization results and fall through to defaults with a loud `::defaulted` message. Every parameter is stamped `Supplied`, `Derived`, or `MissingDefaulted` in `phys["ParameterSources"]`.

### Execute on hardware, then fetch

The hardware path is symmetric across Direct mode (your own QMM) and Cloud mode (IQCC). [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) is atomic: it pins the SDK version, runs `validate_qua_config`, submits, blocks until the streams are in hand, and packages the finished job.

```wl
#| eval: false
job  = QUAExecute[qm, prog];
meas = QUAFetch[job]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-010.wxf
#| style: Output
```

[QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) materializes the I/Q streams as a `Tabular`. Read a value column with `Normal` and an `ExtendedKey`:

```wl
#| eval: false
Normal[meas[All, ExtendedKey["Resonator", "Magnitude"]]]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-011.wxf
#| style: Output
```

## The nine public functions, and what they do underneath

`PacletInfo.wl` exports exactly these nine symbols. Each persistent object wraps one Association reached by `obj["Key"]`; every persistent head answers `obj["Properties"]` and `obj["PropertyGuide"]`.

### `QUAProgram[rules...]` -> `QUAProgram[<data>]`  (Offline)

The compiler core and the only parser in the system. Under the hood it expands presets, classifies rules, resolves options/hardware/calibration, processes elements (LO/readout/drive calibration, port assignment), samples waveforms, builds the sweep (1D/2D, custom variants), validates measurement modes, builds the qm-qua config and the IR, and assembles the object. Useful stored keys: `"Python"` (the generated qm-qua program), `"IR"`, `"Config"`, `"HardwareProvenance"`, `"StreamNames"` (the fetchable handles), `"SweepPoints"`, `"TotalShots"`, `"Averages"`, `"Summary"`.

### `QUAConnect[addr, opts]` -> `QUAConnect[<data>]`  (Online)

Reads the qubit's calibrated Hamiltonian constants: transition frequency, anharmonicity, pi-pulse amplitude, readout angle, flux sweet-spot. It dispatches on `"Mode"` to a Direct connection (bare `QuantumMachinesManager`, reading `qmm.version` and `qmm.get_controllers`), a Cloud connection (`iqcc_cloud_client` token pre-flight, then fetch rights/wiring/state plus calibration age, with a `::staleCal` warning past `$CalibrationStalenessHours`, and the backend's `transpiler_target` exposing `"CouplingMap"`/`"CZErrors"`/`"CZBellFidelity"`/`"DeviceModel"`), or a Simulator connection (the qm-saas cloud pulse simulator, credentials from [QUASimulatorCredential](paclet:WolframQuantumComputation/QUALink/ref/QUASimulatorCredential)). `conn["Calibration", q]` parses the QPU state blob into a flat per-qubit assoc of ~30 fields. A failed connect returns a typed `Failure` (`DirectConnectFailure` / the cloud failure tags).

### `QUACloudToken[...]` -> Association / path / Failure  (Online)

No physics: it authenticates access to the cloud control hardware. `QUACloudToken[]` lists all backends and token status; `QUACloudToken["backend"]` is one status row (`OK`/`ExpiringSoon`/`Expired`/...); `QUACloudToken["backend" -> "jwt"]` validates and writes a fresh JWT into `config.toml` (0o600 perms), preserving other backends. The cached token is what a Cloud-mode [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) and [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) read when they import `iqcc_cloud_client`.

### `QUASimulatorCredential[...]` -> Association / "OK" / path / Failure  (Online)

No physics: it stores and verifies the standing qm-saas login for the cloud pulse simulator, kept separate from the IQCC JWT above. The email/password live in the OS keychain (`SystemCredential`), with `QM_SAAS_EMAIL` / `QM_SAAS_PASSWORD` as an environment fallback. `QUASimulatorCredential[]` reports status (the email and store backend, never the password); `["Set"]` captures the login through a masked `AuthenticationDialog`; `["Verify"]` runs a live qm-saas auth probe; `["Clear"]` removes it. A `"Simulator"`-mode [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) resolves this credential, and [QUAControllerSimulate](paclet:WolframQuantumComputation/QUALink/ref/QUAControllerSimulate) then rents a qm-saas cloud simulator per call (`"Source" -> "QMSaaS"`).

### `QUAControllerSimulate[qm, prog]` / `[prog]` -> `QUAControllerSimulate[<data>]`  (Online / Offline)

Reconstructs the DAC field (envelope modulated onto the IF carrier) launched at the qubit/cavity, *before* any quantum response. The local path reads the IR to a timeline and walks it in pure WL, threading per-element state (clock, phase, IF, DC) and rendering packed I/Q/envelope/digital arrays with vectorized IF modulation; it applies the same 4 ns clock-cycle conventions the QM compiler enforces. The server path runs the generated program on a reachable controller, either a QMM host (`qmm.simulate`, `"Source" -> "QMM"`) or a rented qm-saas cloud simulator (`"Source" -> "QMSaaS"`, for a Simulator-mode handle), and falls back to the local executor on a transient failure (`::localFallback`). Computed properties include `Envelope`, `IQ`, `Amplitude`, their `Sweep*` variants, and `Plot`.

### `QUAPulsePlot[obj]` -> `Graphics`  (Offline)

A multi-lane pulse-sequence diagram, one lane per element. Given a `QUAProgram`, it simulates locally first, then lowers to lanes and crops to the active region (substituting the strongest sweep trace when the first shot is flat). Accepts any `Graphics` option plus `"TimeWindow" -> Automatic | All | {tMin, tMax}`. Returns plain `Graphics`, not a property head.

### `QUAExecute[qm, prog]` -> `QUAExecute[<data>]` or `Failure`  (Online + QPU)

Drives the qubit for real through the qm-qua SDK: microwaves rotate the Bloch vector, a readout tone dispersively probes the cavity, the returned field is digitized. It dispatches on mode to `iExecuteDirect` (version pin, `validate_qua_config`, `open_qm`/`execute`/`wait`/`fetch`) or `iExecuteCloud` (synchronous IQCC via `iqcc_cloud_client`, with a calibration snapshot). It fetches exactly the handles in `prog["StreamNames"]`, so multiplexed and alternate-mode programs retrieve all their streams. Returns a finished-job carrier (`"ID"`, `"Status"`, `"Streams"`, ...); pre-flight problems return a typed `Failure` (`NotConnected` / `QmQuaVersionMismatch` / `ConfigInvalid`).

### `QUAFetch[job]` -> `Tabular` (or `Failure["JobError"]`)  (Offline)

Demodulates the cavity response into I/Q, whose IQ-plane position encodes the |0⟩/|1⟩ population, and reshapes the streams into a flat `Tabular`. Index columns: `"SweepIndex"`, `"SweepValue"` (plus `"Shot"` when any readout used `"SaveAll"`). Value columns: `ExtendedKey[elem, "I" | "Q" | "Magnitude" | "Phase"]`, one group per readout element, with `Magnitude = Sqrt[I^2 + Q^2]` and `Phase = ArcTan[I, Q]` precomputed. Read a column with `Normal[results[All, ExtendedKey[elem, "I"]]]`. For single-shot Bloch-vector recovery, the kernel can pivot the Tabular into the per-basis `ExtendedKey[basis, "i"|"q"]` shape that TransmonLab's `IQAnalysis` consumes natively.

### `QUAPhysics[sim, ...]` -> `QUAPhysics[<data>]` (or `$Failed`)  (Offline, needs TransmonLab)

Solves the dynamics behind the simulated waveforms. Call shapes: `[sim]`, `[sim, conn]`, `[sim, conn, "q"]`, `[sim, params_Association]`, `[sim, sys_TransmonSystem]`, plus the native `[seq, sys, sweep...]` forms. It unwraps the simulation timeline, resolves and provenance-stamps each parameter, and calls `TransmonPhysics`. Models: `"QubitOnly"`, `"Dispersive"`, `"JaynesCummings"`, `"Duffing"`, `"FastDuffing"`. Stored keys include `"Populations"`, `"PredictedIQ"`, `"BlochTrajectories"`, `"DensityMatrices"`, `"ParameterSources"`, `"Provenance"`; computed properties include `"PredictedResult"` (a `Tabular`), `"Magnitude"`, `"Phase"`, `"Plot"`. A multi-drive timeline returns `Failure["MultiQubitUnsupported"]` (the bridge is single-qubit). Without TransmonLab the loader stubs the symbol to `$Failed` after one warning.

## Notes and conventions

- **Units.** Frequencies in Hz; durations in ns at the user surface. The IR rescales `Wait`/`Duration` sweeps to 4 ns clock cycles; sub-16 ns values warn (`::subcycle`).
- **Frequency = detuning.** A `"Frequency"` sweep emits `update_frequency` moving the baseband IF tone around the element's configured value; crossing absolute IF = 0 warns (`::ifzero`).
- **Provenance everywhere.** Programs stamp `"HardwareProvenance"`; physics stamps per-parameter `Supplied` / `Derived` / `MissingDefaulted`. An idealized config reaching execute warns (`::uncalibrated`).
- **Result shape.** [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns a flat `Tabular` (I/Q/Magnitude/Phase per element vs sweep, plus an optional `"Shot"` column).
- **SDK-drift defense.** The emitted Python checks the tested `qm-qua` window (`QmQuaVersionMin`/`Max`) server-side, and `qmm.validate_qua_config` runs before `open_qm`/`execute`. The window is widened only after `SDKContractTests.wl` passes against the new release.
- **Python isolation.** Every online call sets `QM_DISABLE_STREAMOUTPUT` before importing `qm`, runs as a single atomic `ExternalEvaluate` block, and routes user strings through `Common.iPyString`.
- **Error surface.** Every persistent head has `::failprop`/`::undefprop`; the compiler emits typed `Failure`s and named messages rather than silent fallbacks.
- **Deferred surfaces.** The full per-sample integration weights and the deferred presets (`AllXY`/`CZCalibration`/`iSWAP`/`CrossResonance`) are declared but not yet wired to a hardware-verified contract. The OPX1000 LF-FEM `z`-line is a real played-flux element (the native `cz` plays its flux trajectory there); what stays deferred is the calibration *preset* that would wrap it into a one-line macro.

## End to end in a dozen lines

The whole pipeline collapses to one connection, one compile, and the four consumers reading the same IR:

```wl
#| eval: false
qm   = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
cal  = qm["Calibration", "qA1"];
prog = QUAProgram[
  "Qubit"     -> {cal["XYFrequency"], Exp[-(t - 20)^2/100], {t, 0, 40}},
  "Resonator" -> cal["ResonatorFrequency"],
  "Amplitude" -> Range[0., 1.99, 0.05],
  "Averages"  -> 200, "Thermalization" -> 100000, "Hardware" -> qm,
  "QubitMap"  -> <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>];
sim  = QUAControllerSimulate[prog];
phys = QUAPhysics[sim, "OmegaMax" -> 2 Pi*30.*^6, "T1" -> 50.*^-6, "T2" -> 30.*^-6];
meas = QUAFetch[QUAExecute[qm, prog]];
GraphicsRow[{
  phys["Plot"],
  ListLinePlot[Transpose[{
    Normal[meas[All, "SweepValue"]],
    Normal[meas[All, ExtendedKey["Resonator", "Magnitude"]]]}]]}]
```

```wl
#| file: artifacts/QUALinkWorkflow/cell-012.wxf
#| style: Output
```

The compile step produces the IR; every downstream stage consumes it. The same symbolic Wolfram Language expression on the first `"Qubit"` line is emitted as qm-qua and reaches the OPX DAC, is sampled and evolved through the Lindblad master equation, and predicts the measured I/Q, all from one specification.
