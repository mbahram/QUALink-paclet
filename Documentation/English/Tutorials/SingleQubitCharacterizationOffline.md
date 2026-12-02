---
Template: TechNote
Name: SingleQubitCharacterizationOffline
Title: Single-Qubit Characterization, Fully Offline
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/tutorial/SingleQubitCharacterizationOffline
Keywords: [transmon, qubit, characterization, offline, simulator, Power Rabi, T1, Ramsey, Hahn echo, resonator spectroscopy, QUALink, QUAControllerSimulate, QUAPhysics, TransmonLab, Lindblad, cross-validation, QUA SDK]
RelatedGuides: [QUALink]
RelatedTutorials: [SingleQubitCharacterization, QUALinkWorkflow, QUALinkAndTransmonLab]
---

This is the offline twin of [SingleQubitCharacterization](paclet:WolframQuantumComputation/QUALink/tutorial/SingleQubitCharacterization). That tutorial runs six protocols on real hardware (the IQCC Arbel backend, qubit `qA1`). Here we run the same protocols with no hardware: every physics cell below evaluates against QUALink's local simulator and its [QUAPhysics](paclet:WolframQuantumComputation/QUALink/ref/QUAPhysics) Lindblad solver, on nothing but a kernel. The point is twofold: to show the workflow end-to-end offline, and to make the simulators *check each other*: the physics against closed-form theory, and the controller waveforms against the real OPX compiler, now one cloud call away through qm-saas.

## Three tiers, and what each can and cannot do

A QUA program is two artifacts: a Python program plus a config (what the controller emits), and, downstream of that, the quantum response of the device (what the physicist measures). The two simulators in play model different layers, so "compare QUALink against the QUA SDK" means different things at different tiers.

| Tier | What is compared | QUALink side | QUA SDK side | Offline |
|---|---|---|---|---|
| 1. Emission | the QUA program / config structure | `prog["Python"]`, `prog["ConfigPython"]` | `generate_qua_script(prog)` builds + serializes | yes |
| 2. Controller waveforms | DAC I/Q samples, timing, demod windows | `QUAControllerSimulate` (local) | `qmm.simulate()`, via the qm-saas cloud | yes, with a credential |
| 3. Physics curves | Rabi, $T_1$, Ramsey detuning | `QUAControllerSimulate` $\to$ `QUAPhysics` (Lindblad) | none: the SDK has no qubit model | yes |

The QUA SDK's `simulate()` models the OPX's output waveforms, not a qubit, and it runs server-side, so it cannot produce the physics curves of Tier 3 and cannot run with no endpoint. The independent oracle at Tier 3 is therefore the *closed-form physics*, not the SDK: we inject a known parameter, solve the master equation, fit the curve, and require the fit to return the value we injected. That inject-and-recover loop is the heart of this tutorial.

## The device under test

With no hardware to read calibration from, we *define* the device: a fixed-frequency transmon whose parameters are exactly those measured on the real `qA1` run, so the offline curves reproduce the hardware numbers by construction. These are the values the fits below must recover.

```wl
Needs["WolframQuantumComputation`QUALink`"]
```

```wl
Needs["WolframQuantumComputation`TransmonLab`"]
```

The injected truth: peak Rabi rate, the three coherence times, and a deliberate Ramsey detuning. Times are in seconds, rates in rad/s.

```wl
device = <|
   "OmegaMax" -> 2 Pi * 12.5*^6,
   "T1"       -> 35.5*^-6,
   "T2star"   -> 34.0*^-6,
   "T2echo"   -> 41.6*^-6,
   "Detuning" -> 2 Pi * 0.85*^6
|>;
```

A nominal drive envelope and its window. The shape is a placeholder Gaussian; the physics is set by the parameters above, not by this curve.

```wl
x180 = Exp[-(t - 24)^2/200];
```

```wl
pulseT = {t, 0, 48};
```

A flat (square) drive envelope, used only for Power Rabi below. With a constant envelope the rotation angle is exactly $\Omega_{\max}\,a\,\tau$, which makes the Rabi recovery a clean closed-form check; the Gaussian shape matters for leakage on hardware but not for this population-level fit.

```wl
flat = 1;
```

A small helper to assert a recovered value matches the injected one, so each section ends in a check rather than a number to eyeball.

```wl
recovered[label_, got_, want_, relTol_: 0.1] :=
  <|"Quantity" -> label, "Recovered" -> got, "Injected" -> want,
    "RelErr" -> Abs[(got - want)/want], "Pass" -> Abs[(got - want)/want] < relTol|>
```

## Tier 1: the emitted program is valid QUA

Every protocol below is one [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram). Before simulating anything, note that the emitted Python is the same artifact the hardware tutorial ships to the cloud. Build a Power Rabi program and look at its emission.

```wl
rabiProg = QUAProgram[
   "Qubit"     -> {5.105*^9, flat, pulseT},
   "Resonator" -> 6.012*^9,
   "Amplitude" -> Range[0., 1., 0.05],
   "Averages"  -> 200];
```

```wl
rabiProg["Python"]
```

This string is a complete `qm.qua` program. The emission-tier check (Tier 1) is that it builds and serializes under the SDK via `generate_qua_script(prog)`; that runs offline today and is exercised by `Tests/EmittedPythonExecTests.wl`. The controller-waveform check (Tier 2) overlays `QUAControllerSimulate`'s DAC samples on `qmm.simulate()`'s and asserts they agree; it needs a reachable controller, which the qm-saas cloud now provides (the local-only diff is gated in `Tests/PhysicsContractTests.wl` Section F). Neither tier needs a qubit model, which is why both can lean on the SDK. The next section runs that Tier-2 check against qm-saas; the rest of the tutorial is Tier 3, where the SDK has nothing to say and the physics does.

## Tier 2: the controller waveforms, faithfully

Between the emitted program and the qubit's response sit the DAC waveforms the OPX would actually play. [QUAControllerSimulate](paclet:WolframQuantumComputation/QUALink/ref/QUAControllerSimulate) returns them on a bare kernel, with no network: the same local executor the physics sections lean on, read here for the samples themselves. Take a small program whose drive sits inside the controller's output range.

```wl
waveProg = QUAProgram[
   "Qubit"     -> {5.105*^9, 0.4, {t, 0, 48}},
   "Resonator" -> 6.012*^9,
   "Amplitude" -> Range[0., 0.49, 0.07],
   "Averages"  -> 200];
```

The local executor renders one I/Q time series per element.

```wl
Keys @ QUAControllerSimulate[waveProg]["AnalogOutputs"]
```

<!-- => {"Qubit", "Resonator"} -->

That executor is drift-immune and needs nothing but a kernel, but it is permissive: it renders any envelope QUALink can compile, including ones a real controller would refuse. The genuine OPX compiler is stricter, and qm-saas runs it in the cloud. A `"Simulator"`-mode [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) routes the same program's waveform synthesis through that real compiler; the login is supplied once by [QUASimulatorCredential](paclet:WolframQuantumComputation/QUALink/ref/QUASimulatorCredential), and the result tags its own provenance.

```wl
#| eval: false
QUAControllerSimulate[QUAConnect["Mode" -> "Simulator"], waveProg]["Source"]
```

<!-- => "QMSaaS" -->

What qm-saas buys is one thing, stated plainly: a hardware-faithful waveform oracle with no OPX on the bench. The local path returns what QUALink *thinks* the controller emits; qm-saas returns what the real controller *accepts and emits*: it validates the config against the device, rejecting (for example) a drive sample outside the DAC range $[-0.5, 0.5]$ that the local executor passes straight through, and hands back the compiler's own samples. That is exactly the Tier-2 cross-check the table above marked "needs a reachable endpoint": qm-saas is the endpoint, in the cloud, so the waveform tier now costs a credential, not a local QMM. It stays control-electronics only (still no qubit), so the physics of every section below remains the solver's job.

## Power Rabi: recover the $\pi$ pulse

Sweep the drive amplitude, solve the qubit's response, and the excited-state population traces a cosine in the rotation angle. We simulate the program locally, then hand the waveform timeline to `QUAPhysics` with the device's `OmegaMax`.

```wl
rabiSim = QUAControllerSimulate[rabiProg, "DurationCycles" -> 80];
```

```wl
rabiPhys = QUAPhysics[rabiSim,
   "OmegaMax" -> device["OmegaMax"], "T1" -> device["T1"],
   "T2" -> device["T2star"], "Model" -> "QubitOnly"];
```

The excited-state population versus swept amplitude.

```wl
rabiP1 = rabiPhys["Populations"]["1"];
```

```wl
ListLinePlot[Transpose[{rabiProg["SweepValues"], rabiP1}],
   PlotRange -> All, Frame -> True,
   FrameLabel -> {"drive amplitude (a.u.)", "P(excited)"},
   PlotLabel -> "Power Rabi"]
```

For a constant-envelope drive of fixed duration, the rotation angle is linear in amplitude, so $P_1(a) = \sin^2(\tfrac{1}{2}\,\Omega_{\max}\, a\, \tau)$. Fit that and read off the amplitude that lands a full $\pi$ rotation, $a_\pi$, where the population first returns to a peak. The fit's angular frequency in $a$ is $\Omega_{\max}\tau$.

```wl
rabiFit = NonlinearModelFit[
   Transpose[{rabiProg["SweepValues"], rabiP1}],
   (1 - Cos[w x])/2, {{w, 3}}, x];
```

The simulated pulse window is 48 ns, so the injected angular rate in amplitude is $\Omega_{\max}\tau$. Recover it.

```wl
recovered["Rabi OmegaMax*tau (rad)",
   w /. rabiFit["BestFitParameters"],
   device["OmegaMax"] * 48*^-9]
```

## $T_1$: recover the relaxation time

Prepare the excited state, wait, and watch the population decay. We inject `T1` and require the fit to return it. The wait values are nanoseconds; the solver receives them as nanoseconds, so a unit slip anywhere in the chain would move the recovered $T_1$ by that factor and fail the check.

```wl
t1Prog = QUAProgram[
   "Qubit"     -> {5.105*^9, x180, pulseT},
   "Resonator" -> 6.012*^9,
   "Wait"      -> Range[2000, 150000, 8000],
   "Averages"  -> 200];
```

```wl
t1Sim = QUAControllerSimulate[t1Prog, "DurationCycles" -> 40000];
```

Start in the excited state and let it relax (no drive: `OmegaMax -> 0`).

```wl
t1Phys = QUAPhysics[t1Sim, "OmegaMax" -> 0,
   "T1" -> device["T1"], "T2" -> 2 device["T1"],
   "Model" -> "QubitOnly", "InitialState" -> "Excited"];
```

```wl
t1Wait = t1Phys["SweepValues"]; t1P1 = t1Phys["Populations"]["1"];
```

```wl
ListLinePlot[Transpose[{t1Wait, t1P1}], PlotRange -> All, Frame -> True,
   FrameLabel -> {"wait (ns)", "P(excited)"}, PlotLabel -> "T1 relaxation"]
```

Fit a single exponential in microseconds and recover $T_1$.

```wl
t1Fit = NonlinearModelFit[Transpose[{t1Wait/1000., t1P1}],
   a Exp[-x/tau], {{a, 1}, {tau, 30}}, x];
```

```wl
recovered["T1 (us)", tau /. t1Fit["BestFitParameters"], device["T1"]/1.*^-6]
```

## Ramsey: recover the detuning and $T_2^*$

Two $\pi/2$ pulses with a wait between them. Off resonance by $\Delta$, the population oscillates at $\Delta$ under an envelope that decays at $T_2^*$. We inject both and recover both: the fringe frequency must come back as the detuning, which is the direct check on the "Frequency is a detuning around the IF" semantics.

```wl
ramseyProg = QUAProgram[
   "Qubit"     -> {5.105*^9, {x180, "Wait", x180}},
   "Resonator" -> 6.012*^9,
   "Wait"      -> Range[100, 8000, 100],
   "Averages"  -> 200];
```

```wl
ramseySim = QUAControllerSimulate[ramseyProg, "DurationCycles" -> 2300];
```

```wl
ramseyPhys = QUAPhysics[ramseySim,
   "OmegaMax" -> device["OmegaMax"], "T1" -> device["T1"],
   "T2" -> device["T2star"], "DetuningQubit" -> device["Detuning"],
   "Model" -> "QubitOnly"];
```

```wl
ramWait = ramseyPhys["SweepValues"]; ramP1 = ramseyPhys["Populations"]["1"];
```

```wl
ListLinePlot[Transpose[{ramWait, ramP1}], PlotRange -> All, Frame -> True,
   FrameLabel -> {"wait (ns)", "P(excited)"}, PlotLabel -> "Ramsey fringes"]
```

Fit a cosine and read off the fringe frequency, starting the offset and amplitude from the data's mean and half its peak-to-peak range. Time is in microseconds, so the recovered `fr` is in MHz; it must equal the detuning we injected. This is the end-to-end check that a "Frequency" sweep is a detuning around the element IF, carried all the way through the solver.

```wl
ramseyFit = NonlinearModelFit[Transpose[{ramWait/1000., ramP1}],
   ofs + amp Cos[2 Pi fr x],
   {{ofs, Mean[ramP1]}, {amp, (Max[ramP1] - Min[ramP1])/2}, {fr, 0.85}}, x];
```

The injected detuning in MHz (a frequency, so $\Delta/2\pi$).

```wl
recovered["Ramsey detuning (MHz)",
   Abs[fr /. ramseyFit["BestFitParameters"]],
   device["Detuning"]/(2 Pi * 1.*^6)]
```

The fringe envelope decays at $T_2^*$, but reading a clean $T_2^*$ off it is not a population-solver job: it needs calibrated $\pi/2$ pulses (so the contrast is set by the device, not by the placeholder envelope) and waits out to a few $T_2^*$ with deep averaging, exactly the regime the hardware tutorial runs in. Offline we pin the detuning, which the fit determines precisely from the fringe spacing alone; the dephasing time is a hardware measurement.

## The boundary of offline: four protocols that need more than the population solver

The hardware tutorial runs six protocols. Three of them, above, are fully offline and self-checking: Power Rabi, $T_1$, and the Ramsey detuning are coherent or dissipative dynamics the Lindblad population solver reproduces exactly, so we can inject a parameter and require the fit to return it. The other three, plus the Ramsey dephasing time, sit outside what an offline population solver can honestly deliver, and it is worth being precise about why rather than shipping a cell that only looks like a measurement.

*Hahn echo* ($\pi/2$, wait, $\pi$, wait, $\pi/2$) only refocuses cleanly when the three pulses are a calibrated $\pi/2$, $\pi$, $\pi/2$. With a single uncalibrated placeholder envelope reused for all three, the sequence does not close to a clean decay envelope, so the recovered $T_2^{\text{echo}}$ is an artifact of the pulse miscalibration, not the device. A faithful offline echo needs a calibration step (the Rabi above gives the $\pi$ amplitude) feeding per-pulse amplitudes into the sequence, which is a tutorial in its own right.

*Resonator spectroscopy* needs the swept readout frequency to detune the cavity drive in the Jaynes-Cummings solve. In the offline path the `"Frequency"` sweep retunes the qubit element, not the readout drive, so the steady cavity field comes out flat across the sweep: there is no dip to find. Producing the dispersive dip offline means driving the cavity-detuning parameter directly, not through the program's element-frequency sweep.

*Single-shot readout* produces a cloud of individual $(I, Q)$ shots whose spread is detector noise; the solver returns the ensemble state, a population and a mean $(I, Q)$, not a stochastic shot record. Decorating the solved blob centers with Gaussian noise can *illustrate* a cloud, but the assignment fidelity that comes out is then a property of the noise you added, not of the device. Single-shot fidelity is a measurement of the real readout chain.

*Active reset* is a classical feedback loop: measure, branch on the outcome, conditionally play a $\pi$ pulse, mid-circuit. The QUA SDK simulator models the controller waveforms but not the qubit collapse the branch depends on, and the physics solver models continuous evolution, not mid-circuit measurement and feedback. Neither simulator closes that loop.

The honest line is this: coherent control and the $T_1$/detuning dynamics are fully simulable and self-checking offline; calibrated multi-pulse sequences, the dispersive cavity dip, stochastic readout, and mid-circuit feedback are not, and they stay on hardware.

## What this bought us

Three curves came out of a kernel with no hardware and no network, and each ended in a recovered-equals-injected check rather than a number to admire: the Power Rabi angle, the relaxation time, and the Ramsey detuning. Because the injected $T_1$ was the real `qA1` value, the offline curve reproduces the hardware tutorial's $35.5\ \mu s$ exactly and the fit reads it back, which is the whole point of an oracle that does not depend on the code under test. The cross-simulator framing is the discipline: Tiers 1 and 2 hold QUALink's *emission and waveforms* to the QUA SDK (offline for emission, through the qm-saas cloud for the waveform diff), and Tier 3 holds its *physics* to closed-form theory, the one oracle the SDK cannot provide because it has no qubit. And the boundary section is the other half of honesty: naming exactly what offline cannot check is what keeps the green cells above meaningful. The same `QUAProgram` family runs on the simulator here and on Arbel in the [hardware tutorial](paclet:WolframQuantumComputation/QUALink/tutorial/SingleQubitCharacterization); the only line that changes is whether a `"Hardware"` connection is attached.
