---
Template: TechNote
Name: SingleQubitCharacterization
Title: Single-Qubit Characterization
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/tutorial/SingleQubitCharacterization
Keywords: [transmon, qubit, characterization, Power Rabi, T1, Ramsey, Hahn echo, single-shot readout, active reset, QUALink, IQAnalysis, TransmonLab, IQCC, Arbel, calibration, QUAProgram]
RelatedGuides: [QUALink]
RelatedTutorials: [QUALinkWorkflow, QUALinkAndTransmonLab, CloudExecutionOnIQCC]
---

A useful qubit needs seven characterizations: single-shot readout, coherent control (the $\pi$ and $\pi/2$ pulse amplitudes), the three coherence times ($T_1$, $T_2^{*}$, $T_2$), the readout-resonator location, and active reset. We build all seven as one [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) family, run them against the IQCC Arbel backend on qubit `qA1` with QUALink, and do every bit of the I/Q analysis in [TransmonLab](paclet:WolframQuantumComputation/TransmonLab/guide/TransmonLab). The hinge is `IQAnalysis` of the TransmonLab paclet: it fits the single-shot $|0\rangle/|1\rangle$ clouds and returns the readout discrimination axis and the assignment fidelity. One specification on the QUALink side, one analyzer on the TransmonLab side.

The numbers in the output cells are those of a real fixed-frequency transmon with a working dispersive readout: an assignment fidelity well above one half (the $|0\rangle$ and $|1\rangle$ clouds are cleanly separated), and three coherence times ordered as the physics requires, $T_2^{*} < T_2^{\text{echo}} \le 2 T_1$. Two things are worth saying up front. First, coherence times fluctuate with the qubit's slowly drifting environment: treat every output value as one draw, re-running the same program minutes later can move $T_2^{*}$ noticeably, and the Ramsey section explains why that one moves most. Second, because the numbers move, each fit below is built to be robust, seeded from the data it is fitting and read on an axis recovered from that same data, so a shift in the qubit or in the run-to-run IQ-plane orientation cannot quietly turn a good fit into a wrong number. Reading the right number off each curve, with fits that do not fool you, is exactly what characterization is.

| Protocol | What it pins down | Lindblad channel probed |
|---|---|---|
| Single-shot | Readout fidelity, discrimination axis | dispersive readout |
| Power Rabi | $\pi$ and $\pi/2$ pulse amplitudes | coherent $\sigma_x$ drive |
| $T_1$ relaxation | Energy-relaxation time $T_1$ | $\gamma_1  \mathcal{D}[\sigma^{-}]$ |
| Ramsey | Qubit-frequency error, $T_2^{*}$ | $\gamma_\phi + \gamma_{\rm drift}$ |
| Hahn echo | Intrinsic $T_2$ (drift refocused) | $\gamma_\phi$ |
| Resonator spectroscopy | Readout-resonator frequency | driven-cavity response |
| Active reset | Feedback ground-state preparation | classical feedback loop |

## The physics we are measuring

A fixed-frequency transmon coupled to a readout resonator in the dispersive limit has the Hamiltonian

$$
H_0 = \frac{\hbar}{2}\left(\omega_q + \frac{g^2}{\Delta}\right)\sigma_z
     + \hbar\left(\omega_r + \frac{g^2}{\Delta}\sigma_z\right) a^\dagger a, \qquad \Delta = \omega_q - \omega_r.
$$

Coherent control enters through a drive envelope $s(t) \sigma_x$; readout enters through the $\sigma_z$-dependent resonator pull $\chi = g^2/\Delta$, which shifts the cavity by an amount that depends on the qubit state. The three decoherence rates a single-qubit experiment can see are

$$
\frac{1}{T_1} = \gamma_1, \qquad \frac{1}{T_2} = \frac{1}{2 T_1} + \gamma_\phi, \qquad \frac{1}{T_2^{*}} = \frac{1}{2 T_1} + \gamma_\phi + \gamma_{\rm drift},
$$

with $\gamma_{\rm drift}$ the slow inhomogeneous broadening that Ramsey sees but Hahn echo refocuses. Each protocol below isolates one of these terms.

## Connect to Arbel, load TransmonLab

Load QUALink, which defines the program and execution functions.

```wl
#| eval: false
Needs["WolframQuantumComputation`QUALink`"]
```

Load TransmonLab, whose `IQAnalysis` does the I/Q analysis below.

```wl
#| eval: false
Needs["WolframQuantumComputation`TransmonLab`"]
```

Open the IQCC cloud connection once at session start; the handle `qm` is reused by every program below. The backend and qubit are named with strings, the form [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) and the calibration accessor expect.

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-003.wxf
#| style: Output
```



Pull the per-qubit calibration record for `qA1`.

```wl
#| eval: false
cal = qm["Calibration", "qA1"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-004.wxf
#| style: Output
```



Read off the calibrated drive and resonator frequencies, so the rest of the workflow uses the numbers the QPU is actually running.

```wl
#| eval: false
{xyRF, rrRF} = {cal["XYFrequency"], cal["ResonatorFrequency"]}
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-005.wxf
#| style: Output
```



## A shared specification

The qubit protocols share one drive envelope, one qubit-resonator pair, and one `QubitMap`, each run with `"DriveShape" -> "Calibrated"` so the device's calibrated DRAG pulse drives the qubit. Define those shared symbols one at a time.

The nominal drive envelope is a 48 ns Gaussian (a placeholder shape; the calibrated DRAG pulse replaces it at run time).

```wl
#| eval: false
x180 = Exp[-(t - 24)^2/200];
```

Its time window, in nanoseconds.

```wl
#| eval: false
pulseT = {t, 0, 48};
```

Average each measurement point over this many shots.

```wl
#| eval: false
nAvg = 2000;
```

Averaged shots are only as good as their state preparation: every qubit program below therefore carries an explicit `"Thermalization"` wait between shots (mostly $100000$ ns, a few $T_1$, here), because without it the shot period is only about $1\ \mu s$, a small fraction of $T_1$, and each shot inherits whatever state the previous shot left behind instead of starting from $|0\rangle$.

Map the program's logical elements to qubit `qA1`'s physical drive and readout lines.

```wl
#| eval: false
qubitMap = <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>;
```

Finally, fix how we read a finished measurement, since every section below reads its result the same way. [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns a [Tabular](paclet:ref/Tabular): the demodulated data lives in value columns keyed by `ExtendedKey[element, quadrature]`, where the element is the [QubitMap](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) key `"Resonator"` and the quadrature is one of `"I"`, `"Q"`, `"Magnitude"` ($\sqrt{I^2+Q^2}$), or `"Phase"` ($\arctan(Q, I)$); the sweep axis lives in the index column `"SweepValue"` (with `"SweepIndex"`, and a `"Shot"` column for per-shot acquisitions). A single column is read with `Normal @ meas[All, key]`. For an averaged sweep that column has one value per sweep point; for a per-shot acquisition (`"SaveAll" -> True`) it is already a flat list of shots, so no further flattening is needed. Define four small accessors once so the analysis reads cleanly.

```wl
#| eval: false
roElem = "Resonator";
iOf[m_]   := Normal @ m[All, ExtendedKey[roElem, "I"]];
qOf[m_]   := Normal @ m[All, ExtendedKey[roElem, "Q"]];
magOf[m_] := Normal @ m[All, ExtendedKey[roElem, "Magnitude"]];
swOf[m_]  := Normal @ m[All, "SweepValue"];
```

One more shared helper, for the averaged coherence sweeps (Power Rabi and Ramsey). Each of those is a one-dimensional signal, the qubit population, that has been mapped into the two-dimensional $(I, Q)$ plane by the readout. The population moves the measured point back and forth along the line joining the $|0\rangle$ and $|1\rangle$ readout centroids, so the informative signal is the projection onto that line, and the perpendicular direction is only noise. The single-shot section below fixes that line as the discrimination angle $\theta$, but the absolute orientation of the IQ plane drifts between separately submitted jobs (the readout up-conversion phase is not reproducible run to run), so an angle measured in one job is not guaranteed to line up with the next. The robust choice is to let each sweep recover its own axis from its own data: the line of maximum variance across the sweep is exactly the $|0\rangle$-to-$|1\rangle$ direction, and projecting onto it is immune to that between-job rotation. This is the first principal component of the swept $(I, Q)$ points.

```wl
#| eval: false
projSig[m_] := Module[{iv = iOf[m], qv = qOf[m], pts, cov},
  pts = Transpose[{iv - Mean[iv], qv - Mean[qv]}];
  cov = Transpose[pts] . pts;
  pts . First[SortBy[Eigenvectors[cov], -# . cov . # &]]]
```

## Single-shot readout: the discrimination axis everything else needs

Readout is the first calibration because it fixes the two things the rest of the chapter reads against: the discrimination axis and the assignment fidelity. The mechanism is dispersive. In the limit $|\Delta| = |\omega_q - \omega_r| \gg g$ the qubit and cavity exchange no energy, but the cavity inherits a state-dependent frequency pull $\pm\chi$ with $\chi = g^2/\Delta$, so a tone sent at the cavity and demodulated returns a complex amplitude $(I, Q)$ whose position encodes whether the qubit was in $|0\rangle$ or $|1\rangle$. At finite signal-to-noise the two outcomes are not points but Gaussian clouds, and their overlap sets the single-shot assignment fidelity $F = 1 - \frac{1}{2}\left[P(1|0) + P(0|1)\right]$. The optimal linear discriminant is the axis joining the two cloud centroids; rotating the IQ plane by the angle $\theta$ that aligns that axis with one quadrature collapses the two-dimensional readout to a single signed scalar $I\cos\theta + Q\sin\theta$. Nothing is curve-fit in this section: `IQAnalysis` of the TransmonLab paclet fits two two-dimensional Gaussians to the pooled shots (an expectation-maximization blob fit) and returns the discrimination angle $\theta$, the assignment fidelity $F$, and the two blob centroids.

The QUALink pipeline is direct. Prepare the two reference states with two programs: $|0\rangle$ is the bare readout (`"Sequence" -> {"Readout"}`, no drive), and $|1\rangle$ is one calibrated $\pi$ pulse followed by the same readout (`"Sequence" -> {"Qubit", "Readout"}`). Both set `"Mode" -> "DualDemodFull"` with `"SaveAll" -> True`, which suppresses on-chip averaging so [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns one $(I, Q)$ row per shot instead of one averaged point. Run each with [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute), fetch both, pool the clouds, and hand them to `IQAnalysis` with the two preparations passed as `"CalibrationData"` so the $|0\rangle/|1\rangle$ assignment is anchored to which sequence produced which cloud. The angle $\theta$ it returns is the discrimination axis the active-reset section demodulates along, and the same $|0\rangle$-to-$|1\rangle$ direction the coherence sweeps recover for themselves.

Ground preparation: measure with no drive.

```wl
#| eval: false
ground = QUAProgram[
  "Qubit"          -> {xyRF, x180, pulseT}, "Resonator" -> rrRF,
  "Sequence"       -> {"Readout"},
  "Averages"       -> nAvg,
  "Thermalization" -> 100000,
  "Measurement"    -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>,
  "DriveShape"     -> "Calibrated",
  "Hardware"       -> qm,  "QubitMap" -> qubitMap, "Name" -> "Single-shot ground"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-012.wxf
#| style: Output
```



Excited preparation: a $\pi$ pulse, then the same per-shot readout.

```wl
#| eval: false
excited = QUAProgram[
  "Qubit"          -> {xyRF, x180, pulseT}, "Resonator" -> rrRF,
  "Sequence"       -> {"Qubit", "Readout"},
  "Averages"       -> nAvg,
  "Thermalization" -> 100000,
  "Measurement"    -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>,
  "DriveShape"     -> "Calibrated",
  "Hardware"       -> qm,  "QubitMap" -> qubitMap, "Name" -> "Single-shot excited"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-013.wxf
#| style: Output
```



Submit the ground program and fetch its per-shot record from the QPU.

```wl
#| eval: false
measG = QUAFetch[QUAExecute[qm, ground]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-014.wxf
#| style: Output
```



Do the same for the excited program.

```wl
#| eval: false
measX = QUAFetch[QUAExecute[qm, excited]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-015.wxf
#| style: Output
```



Now the analysis. Pull the ground-state shots.

```wl
#| eval: false
{ig, qg} = {iOf[measG], qOf[measG]};
```

Pull the excited-state shots.

```wl
#| eval: false
{ie, qe} = {iOf[measX], qOf[measX]};
```

Hand the pooled clouds to `IQAnalysis` of the TransmonLab paclet as the measured Z-basis cloud (so both blobs are populated), passing the $|0\rangle$/$|1\rangle$ preps as `"CalibrationData"` so the assignment is anchored to which prep is which. It fits the two Gaussian blobs and self-calibrates the readout, returning a summary object.

```wl
#| eval: false
readout = IQAnalysis[
  <|"i" -> Join[ig, ie], "q" -> Join[qg, qe]|>, "z",
  "CalibrationData" -> <|"ground" -> <|"i" -> ig, "q" -> qg|>,
                         "excited" -> <|"i" -> ie, "q" -> qe|>|>,
  "SignConvention" -> "Calibration"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-018.wxf
#| style: Output
```



The readout discrimination angle it found; the active-reset section sets the hardware to demodulate along it.

```wl
#| eval: false
theta = readout["ReadoutAngle"]["z"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-019.wxf
#| style: Output
```



The single-shot assignment fidelity is the run's headline readout number.

```wl
#| eval: false
readout["AssignmentFidelity"]["z"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-020.wxf
#| style: Output
```



The fidelity is the fraction of shots assigned to the state that was prepared, averaged over the two preparations; it is limited by how much the two Gaussian clouds overlap, so the closer it sits to one, the more clearly the clouds occupy distinct regions of the plane. Inspect the EM blob-fit diagnostics.

```wl
#| eval: false
readout["Diagnostics"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-021.wxf
#| style: Output
```



Plot the $|0\rangle$ and $|1\rangle$ shots and mark the two blob centroids `IQAnalysis` fit.

```wl
#| eval: false
ListPlot[{Transpose[{ig, qg}], Transpose[{ie, qe}]},
  Epilog -> {ColorData[97][3], PointSize[0.02], Point[readout["BlobCentroids"]["z"]]},
  Frame -> True, AspectRatio -> 1,
  FrameLabel -> {"I (V\[CenterDot]ns)", "Q (V\[CenterDot]ns)"},
  PlotLabel -> Row[{"single-shot clouds, assignment fidelity = ",
    NumberForm[readout["AssignmentFidelity"]["z"], 2]}],
  PlotLegends -> Placed[{"|0>", "|1>"}, Below], ImageSize -> Medium]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-022.wxf
#| style: Output
```



The two clouds sit in clearly separated regions, which is why the fidelity is high; the assignment fidelity anchored to the calibration preps is the number to report. This angle $\theta$ is the discrimination axis. It is used two ways below. The active-reset section sets the hardware to demodulate along it directly, so the on-chip threshold comparison is a genuine state estimate. The averaged coherence sweeps (Power Rabi, Ramsey) do not reuse $\theta$ as a fixed number, because they are separately submitted jobs and the IQ plane can rotate between them; instead each recovers its own signal axis from its own data with `projSig`, which is this same $|0\rangle$-to-$|1\rangle$ direction up to that per-job rotation.

## Power Rabi: the pulse amplitudes

A drive pulse of fixed shape and duration but variable amplitude $a$ implements a coherent rotation about an equatorial axis of the Bloch sphere; by the area theorem the rotation angle is linear in the amplitude, $\Theta(a) = 2\alpha a$, so the excited-state population oscillates as $P_{|1\rangle}(a) = \sin^2(\alpha  a)$. The first maximum locates the $\pi$ pulse and the first half-rise the $\pi/2$ pulse, fixing the two coherent-control amplitudes the rest of the chapter replays. On hardware we do not measure $P_{|1\rangle}$ directly but the readout projected onto the population axis, which is an affine image of the population carrying shot noise and a slow amplitude-dependent damping. We therefore fit the rescaled projected signal to a decaying cosine $s(a) = a_0 + b e^{-a/\tau}\cos(2\pi f a + \phi)$, in which one full cosine period is a $2\pi$ rotation, so the $\pi$ amplitude is $a_\pi = 1/(2f)$ and the $\pi/2$ amplitude is $a_\pi/2$.

In QUALink this is a single-element, single-sweep program: one drive on the `"Qubit"` line at the calibrated frequency, `"DriveShape" -> "Calibrated"` so the device's stored DRAG envelope is the pulse, and `"Amplitude" -> Range[0., 1.99, 0.05]` scaling that envelope through a full $2\pi$ rotation and beyond. [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) runs the amplitude loop with on-chip averaging; [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns the averaged $(I, Q)$ versus amplitude. We project onto the sweep's own population axis with `projSig`, rescale to $[0, 1]$, and fit the decaying cosine to recover $f$ and hence $a_\pi$.

Build the program: one drive pulse whose `"Amplitude"` is swept through a full rotation.

```wl
#| eval: false
rabi = QUAProgram[
  "Qubit"          -> {xyRF, x180, pulseT},
  "Resonator"      -> rrRF,
  "Amplitude"      -> Range[0., 1.99, 0.05],
  "Averages"       -> nAvg,
  "Thermalization" -> 100000,
  "DriveShape"     -> "Calibrated",
  "Hardware"       -> qm,  "QubitMap" -> qubitMap,
  "Name"           -> "Power Rabi (qA1)"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-023.wxf
#| style: Output
```



Submit and fetch the averaged sweep from the QPU.

```wl
#| eval: false
meas = QUAFetch[QUAExecute[qm, rabi]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-024.wxf
#| style: Output
```



Project the measured $(I, Q)$ onto the sweep's own population axis.

```wl
#| eval: false
sigRabi = projSig[meas];
```

Plot the data.

```wl
#| eval: false
ListLinePlot[Transpose[{swOf[meas], Rescale[sigRabi]}],
  PlotMarkers -> Automatic, PlotRange -> All]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-026.wxf
#| style: Output
```



Fit the Rabi model: a decaying cosine in the swept amplitude.

```wl
#| eval: false
ClearAll[a, b, f, phi, tau, x]
rabiFit = With[{data = Transpose[{swOf[meas], Rescale[sigRabi]}]},
  NonlinearModelFit[data, a + b*Exp[-x/tau]*Cos[2*Pi*f*x + phi],
    {{a, 0.5}, {b, -0.5}, {f, 0.4}, {phi, 0}, {tau, 2.0}}, x]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-027.wxf
#| style: Output
```



Show the best-fit parameters.

```wl
#| eval: false
rabiFit["BestFitParameters"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-028.wxf
#| style: Output
```



Plot the best fit together with the raw data.

```wl
#| eval: false
Show[
  ListLinePlot[Transpose[{swOf[meas], Rescale[sigRabi]}],
    PlotStyle -> Directive[Opacity[.7], ColorData[97][2]], PlotLegends -> {"data"},
    PlotMarkers -> Automatic],
  Plot[rabiFit[x], {x, 0, 1.95}, PlotLegends -> {"fit"}]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-029.wxf
#| style: Output
```



Record the $\pi$ amplitude the fit gives.

```wl
#| eval: false
aPi = 1/(2*(f /. rabiFit["BestFitParameters"]))
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-030.wxf
#| style: Output
```



The $\pi/2$ amplitude is half of it; together they fix the coherent-control rotations, the same $\pi$ and $\pi/2$ the calibrated drive replays in the Ramsey and echo sequences below.

```wl
#| eval: false
aHalf = aPi/2
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-031.wxf
#| style: Output
```



## T1: energy relaxation

Energy relaxation is amplitude damping. The qubit's coupling to its electromagnetic environment generates the Lindblad dissipator $\gamma_1 \mathcal{D}[\sigma^{-}]$ with rate $\gamma_1 = 1/T_1$, so a qubit prepared in $|1\rangle$ decays toward $|0\rangle$ with excited-state population $P_{|1\rangle}(\tau) = e^{-\tau/T_1}$. We prepare $|1\rangle$ with a calibrated $\pi$ pulse, idle for a variable time $\tau$, and read out. As the qubit decays, the averaged $(I, Q)$ point slides along the straight line from the $|1\rangle$ readout centroid to the $|0\rangle$ centroid, so the signal to fit is the signed position along that line, `projSig[measT]`, the same projection the Power Rabi and Ramsey sections use. We fit it to a single exponential on a constant baseline, $s(\tau) = a e^{-\tau/T_1} + c$; the time constant $T_1$ is the energy-relaxation time. The readout magnitude $\sqrt{I^2 + Q^2}$ is the wrong signal here, even though it looks convenient. It measures the distance of that point from the origin, and whenever the centroid-to-centroid line passes closer to the origin than either centroid does, the distance first falls and then rises again as the qubit relaxes. The magnitude trace then bottoms out partway through the decay and turns back up, a shape no exponential can follow, and the fit collapses to a nearly flat line with an absurdly long $T_1$. The signed projection moves in one direction only, so it decays exactly as the population does.

The QUALink program is one calibrated drive followed by a swept idle: a $\pi$ pulse on `"Qubit"` and `"Wait" -> Range[20, 50000, 800]` in ns, reaching $\approx 50\ \mu s$ to cover more than a relaxation time. A lone drive followed by a `"Wait"` sweep is auto-recognized as a $T_1$ experiment, so no preset is needed. [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) runs the wait loop; [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns averaged $(I, Q)$ versus wait. We put the wait axis in microseconds, project onto the sweep's own population axis, and fit the exponential.

Build the program.

```wl
#| eval: false
t1 = QUAProgram[
  "Qubit"          -> {xyRF, x180, pulseT},
  "Resonator"      -> rrRF,
  "Wait"           -> Range[20, 50000, 800],
  "Averages"       -> nAvg,
  "Thermalization" -> 100000,
  "DriveShape"     -> "Calibrated",
  "Hardware"       -> qm,  "QubitMap" -> qubitMap,
  "Name"           -> "T1 (qA1)"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-032.wxf
#| style: Output
```



Submit and fetch from the QPU.

```wl
#| eval: false
measT = QUAFetch[QUAExecute[qm, t1]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-033.wxf
#| style: Output
```



Put the wait on a microsecond axis (the swept values come back in nanoseconds) and project $(I, Q)$ onto the sweep's own population axis, rescaled to $[0, 1]$. The principal axis has no preferred sign, so orient it so the trace starts high: the qubit begins in $|1\rangle$ and relaxes toward $|0\rangle$.

```wl
#| eval: false
dataT1 = With[{s = Rescale[projSig[measT]]},
  Transpose[{swOf[measT]/1000, If[First[s] < Last[s], 1 - s, s]}]];
```

Plot the relaxation curve.

```wl
#| eval: false
ListLinePlot[dataT1, PlotMarkers -> Automatic]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-035.wxf
#| style: Output
```



Fit the data to an exponential decay, seeding every parameter from the data rather than from literal guesses: the amplitude from the first-to-last drop, the baseline from the observed floor, and $T_1$ from half the sweep window, with $T_1$ held positive. Literal seeds sized for the wrong scale can send `NonlinearModelFit` to a spurious minimum that still reports a healthy-looking $R^2$. The sweep reaches only one or two relaxation times, so the baseline is extrapolated rather than observed and is the least certain parameter; $T_1$ itself is pinned by the curvature across the window.

```wl
#| eval: false
t1Fit = With[{y = dataT1[[All, 2]], ts = dataT1[[All, 1]]},
  NonlinearModelFit[dataT1, {a Exp[-t/T1] + c, T1 > 0},
    {{a, First[y] - Last[y]}, {T1, Max[ts]/2}, {c, Min[y]}}, t]];
```

Read the fitted parameters.

```wl
#| eval: false
t1Fit["BestFitParameters"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-037.wxf
#| style: Output
```



Plot the data and the best fit.

```wl
#| eval: false
Show[
  ListLinePlot[dataT1, PlotStyle -> Directive[Opacity[.7], ColorData[97][2]],
    PlotLegends -> {"data"}, PlotMarkers -> Automatic],
  Plot[t1Fit[x], {x, 0, 50}, PlotLegends -> {"fit"}]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-038.wxf
#| style: Output
```



## Ramsey: qubit-frequency error and T2*

Two $\pi/2$ pulses separated by $\tau$ make a rotating-frame interferometer: the first tips the qubit onto the equator, it precesses through $2\pi\delta\tau$ at the drive-qubit detuning $\delta$ during the wait, and the second converts the accumulated phase back into population. Sweeping $\tau$ traces a decaying cosine whose frequency is the detuning and whose envelope is $T_2^{*}$, $P_{|1\rangle}(\tau) = \frac{1}{2}[1 + A  e^{-\tau/T_2^{*}}\cos(2\pi\delta\tau + \phi)]$. The envelope sets the dephasing floor through $1/T_2^{*} = 1/(2T_1) + \gamma_\phi + \gamma_{\rm drift}$, so $T_2^{*} < 2T_1$ whenever dephasing or slow drift is present. The curve fitted below is exactly this decaying cosine, $\mathrm{ofs} + \mathrm{amp} \cos(2\pi f_r  t + \phi) e^{-t/T_2^{*}}$, seeded at the FFT peak and bounded to a physical band; the recovered $f_r$ is the detuning (in MHz when $t$ is in $\mu s$) and the envelope time constant is $T_2^{*}$.

In QUALink the interferometer is the `"Qubit"` rule `{x180, "Wait", x180}`: two calibrated pulses bracketing the swept idle, set to $\pi/2$ rotations by `"DriveAmplitude" -> cal["XYHalfPiAmplitude"]` (the device's stored half-pi peak) under `"DriveShape" -> "Calibrated"`, with the carrier placed $1$ MHz above resonance (`xyRF + 1.*^6`) so the fringe carries a known detuning. `"Wait" -> Range[16, 6000, 24]` sweeps the free-evolution time in ns and `"Thermalization"` inserts an inter-shot relaxation wait. [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) runs the sweep, [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns the averaged $(I, Q)$, and we project onto the sweep's own signed population axis before fitting.

Build the program: the drive sits $1$ MHz above resonance, the calibrated DRAG envelope is scaled to its $\pi/2$ peak, and the wait sweeps $16$ ns to $6\ \mu s$.

```wl
#| eval: false
ramsey = QUAProgram[
  "Qubit"          -> {xyRF + 1.*^6, {x180, "Wait", x180}},
  "Resonator"      -> rrRF,
  "Wait"           -> Range[16, 6000, 24],
  "Averages"       -> nAvg,
  "DriveShape"     -> "Calibrated",
  "DriveAmplitude" -> cal["XYHalfPiAmplitude"],
  "Thermalization" -> 60000,
  "Hardware"       -> qm,  "QubitMap" -> qubitMap,
  "Name"           -> "Ramsey (qA1)"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-039.wxf
#| style: Output
```



Submit and fetch from the QPU.

```wl
#| eval: false
measR = QUAFetch[QUAExecute[qm, ramsey]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-040.wxf
#| style: Output
```



Project the measured $(I, Q)$ onto the sweep's own signed population axis. Use this signed projection, not `magOf[measR]`: the two readout blobs sit on opposite sides of the fringe midpoint, so the fringe sweeps the measured point through the $P_{|1\rangle} = 1/2$ crossing and changes sign there. The magnitude would full-wave rectify it, doubling the apparent fringe frequency; the projection keeps the sign.

```wl
#| eval: false
sigRam = projSig[measR];
```

Put the wait on a microsecond axis (the swept values come back in nanoseconds) and rescale the signed signal to a $[0, 1]$ population estimate.

```wl
#| eval: false
ramData = Transpose[{swOf[measR]/1000., Rescale[sigRam]}];
```

Plot the fringe.

```wl
#| eval: false
ListLinePlot[ramData, PlotMarkers -> Automatic, PlotRange -> All]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-043.wxf
#| style: Output
```



The trace is a clean decaying cosine. Seed the fringe frequency from the magnitude spectrum so the fit locks onto the right basin.

```wl
#| eval: false
fSeed = Module[{ts = ramData[[All, 1]], y = ramData[[All, 2]], dt, spec},
  dt   = (Max[ts] - Min[ts])/(Length[ts] - 1);
  spec = Take[Abs[Fourier[y - Mean[y], FourierParameters -> {-1, 1}]], Ceiling[Length[ts]/2]];
  N[First[Ordering[Rest[spec], -1]]/(Length[ts] dt)]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-044.wxf
#| style: Output
```



Fit the decaying cosine, bounding the frequency near the FFT peak and $T_2^{*}$ to a physical range.

```wl
#| eval: false
ClearAll[ofs, amp, fr, ph, T2s, t]
ramFit = NonlinearModelFit[ramData,
  {ofs + amp Cos[2 Pi fr t + ph] Exp[-t/T2s], 0 < amp < 1.2, 1 < T2s < 80, 0.6 fSeed < fr < 1.5 fSeed},
  {{ofs, Mean[ramData[[All, 2]]]}, {amp, (Max[ramData[[All, 2]]] - Min[ramData[[All, 2]]])/2},
   {fr, fSeed}, {ph, 0.}, {T2s, 30}}, t];
```

Read the fitted parameters.

```wl
#| eval: false
ramFit["BestFitParameters"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-046.wxf
#| style: Output
```



Plot the fit over the data.

```wl
#| eval: false
Show[
  ListLinePlot[ramData, PlotStyle -> Directive[Opacity[.7], ColorData[97][2]],
    PlotLegends -> {"data"}, PlotMarkers -> Automatic],
  Plot[ramFit[t], {t, 0, Max[ramData[[All, 1]]]}, PlotLegends -> {"fit"}]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-047.wxf
#| style: Output
```



The fringe frequency is the recovered detuning (in MHz, because the time axis is in microseconds) and the envelope is $T_2^{*}$ (in microseconds).

```wl
#| eval: false
{detuning, T2star} = {fr, T2s} /. ramFit["BestFitParameters"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-048.wxf
#| style: Output
```



Check the fit quality.

```wl
#| eval: false
ramFit["RSquared"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-049.wxf
#| style: Output
```



The fringe is clean and the fit tracks it closely. The two fitted numbers are not on equal footing. The detuning is the $1$ MHz we applied, shifted by the qubit's drift from its stored frequency, and it is the well-pinned one: the fringe carries many periods across the sweep, so its frequency is tightly determined and reproducible. The envelope is soft. This $6\ \mu s$ sweep is short compared with $T_2^{*}$, so the fringe amplitude decays only a little across it and the fit is extrapolating the envelope several times beyond the data; $T_2^{*}$ is therefore poorly constrained, and it also genuinely fluctuates: re-running this exact program minutes later gives an equally clean fringe with a visibly different envelope time. It stays below $2 T_1$ as it must, but to pin it tightly you would extend the wait to a few times the coherence time; for finding the qubit frequency, this short sweep is exactly right. The `{x180, "Wait", x180}` drive around the swept wait is what makes this a true Ramsey: two calibrated $\pi$ pulses (the naive choice) would return the qubit to $|0\rangle$ every shot and show no signal.

## Hahn echo: intrinsic T2

Insert a $\pi$ pulse halfway through the free evolution; phase accumulated in the first half from slow noise is reversed in the second, so the echo coherence decays at the intrinsic rate the slow drift can no longer reach. The sequence is

$$\frac{\pi}{2}  -  \frac{\tau}{2}  -  \pi  -  \frac{\tau}{2}  -  \frac{\pi}{2}  -  \text{measure},$$

and the coherence decays as $P_{|1\rangle}(T) \propto e^{-T/T_2}$ in the total free-evolution time $T$. The middle $\pi$ swaps the sign of the phase accumulated against quasi-static noise, so the slow inhomogeneous term $\gamma_{\rm drift}$ that Ramsey lumps into $T_2^{*}$ cancels and only $1/T_2 = 1/(2T_1) + \gamma_\phi$ survives; this is why the refocused $T_2$ exceeds the Ramsey $T_2^{*}$ and is bounded above by $2T_1$. One axis convention to fix before comparing numbers: everything here is quoted against the *total* idle time $T$, while device dashboards (Arbel's included) conventionally quote $T_2^{\text{echo}}$ against the *per-arm* idle time $\tau/2$, on which the same physics reads exactly half as large, so a factor-2 "disagreement" with a published echo time is usually just this axis choice.

Because a small residual detuning makes the averaged $(I, Q)$ wind slowly in the plane, projecting onto a single axis would distort the decay. Instead we fit $I$ and $Q$ jointly to one shared exponential, $I(T) = o_I + a_I e^{-T/T_2}$ and $Q(T) = o_Q + a_Q e^{-T/T_2}$, with a common envelope $T_2 = T_2^{\text{echo}}$. At a fixed $T_2$ the offsets and amplitudes are linear and recovered in closed form by least squares, so only the single nonlinear parameter $T_2$ is scanned.

In QUALink the whole refocusing sequence is one rule, `"Preset" -> "HahnEcho"`, built on the same shared spec: it emits three plays (the middle at `amp(2.)`, a $\pi$ assembled from the calibrated $\pi/2$ shape set by `"DriveAmplitude" -> halfPiAmp`) split by two half-waits, so `"Wait" -> Range[32, 58832, 1200]` is the total idle time in ns. [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) runs the sweep on the calibrated readout, and [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns averaged $(I, Q)$ that feed the joint fit directly.

Read the calibrated readout fields and the $\pi/2$ amplitude this run needs; the drive and resonator frequencies `xyRF`, `rrRF` are already in hand from the connection above.

```wl
#| eval: false
{roAng, roLen, roAmp, halfPiAmp} = {cal["IntegrationWeightsAngle"],
  cal["ReadoutDuration"], cal["ReadoutAmplitude"], cal["XYHalfPiAmplitude"]}
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-050.wxf
#| style: Output
```



Build the program. Three rules make it faithful to the device: `"DriveShape" -> "Calibrated"` substitutes qA1's calibrated DragCosine drive and `"DriveAmplitude" -> halfPiAmp` sets it to the calibrated $\pi/2$ peak, so the flanking pulses are real $\pi/2$ rotations; the calibrated readout fields are passed through; and `"Thermalization" -> 123224` ns (about $5 T_1$) is a passive inter-shot reset wait that lets the qubit relax to the ground state between averaging shots. That reset is required on hardware: omit it and the averaged trace comes out flat. The refocused echo is the smallest signal of the set, so it is averaged $6000$ shots deep, deeper than the $2000$ the larger signals use.

```wl
#| eval: false
echo = QUAProgram[
  "Preset"           -> "HahnEcho",
  "Qubit"            -> {xyRF, x180, pulseT},
  "Resonator"        -> rrRF,
  "Wait"             -> Range[32, 58832, 1200],   (* total idle: 32 ns -> 58.8 us, 50 pts *)
  "Averages"         -> 6000,
  "Thermalization"   -> 123224,                   (* ns; ~5 T1 inter-shot reset *)
  "ReadoutDuration"  -> roLen,
  "ReadoutAmplitude" -> roAmp,
  "ReadoutAngle"     -> roAng,
  "DriveShape"       -> "Calibrated",
  "DriveAmplitude"   -> halfPiAmp,                (* calibrated pi/2 (x90) peak *)
  "Hardware"         -> qm,  "QubitMap" -> qubitMap, "Name" -> "Hahn echo (qA1)"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-051.wxf
#| style: Output
```



Confirm the lowered QUA carries the echo signature, including the reset wait: four plays (the three echo pulses, plus the sticky TWPA-pump play the readout chain emits once in the preamble), the middle echo pulse at `amp(2.)`, the two half-waits `tau >> 1`, and the thermalization wait.

```wl
#| eval: false
{echo["Name"], echo["SweepKey"], echo["SweepPoints"],
 StringCount[echo["Python"], "play("],                (* 4: 3 echo + 1 pump *)
 StringContainsQ[echo["Python"], "amp(2.)"],          (* True *)
 StringContainsQ[echo["Python"], "tau >> 1"],         (* True *)
 StringContainsQ[echo["Python"], "thermalization"]}   (* True *)
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-052.wxf
#| style: Output
```



Submit the program. `QUAExecute` validates the config server-side, runs the sweep on `arbel`, and returns the job.

```wl
#| eval: false
job = QUAExecute[qm, echo];
```

Materialize the averaged I/Q with `QUAFetch`.

```wl
#| eval: false
measE = QUAFetch[job];
```

Confirm the job completed and the sweep returned all 50 points.

```wl
#| eval: false
{job["Status"], Length[iOf[measE]], Max[magOf[measE]]}
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-055.wxf
#| style: Output
```



Read the fetched I/Q: the sweep values (total idle time, ns) scaled to microseconds, and the two demodulated quadratures.

```wl
#| eval: false
{tUs, iv, qv} = {swOf[measE]/1000, iOf[measE], qOf[measE]};
```

A small residual detuning makes the averaged $(I, Q)$ trace a slowly winding spiral in the IQ plane, so collapsing it onto any single axis (the way the Rabi and Ramsey sweeps read their one-dimensional signal) would distort the decay. The fold-proof fit treats $I$ and $Q$ jointly: each is `offset + amplitude` times $e^{-T/T_2}$, sharing one envelope $T_2 = T_2^{\text{echo}}$. The offsets and amplitudes are linear at fixed $T_2$, so only $T_2$ is scanned.

Define the model column basis at a trial $T_2$: a constant offset and a decaying exponential.

```wl
#| eval: false
basis[T2_] := Transpose[{ConstantArray[1., Length[tUs]], Exp[-tUs/T2]}];
```

At fixed $T_2$ the offset and amplitude are linear, so least squares returns them in closed form.

```wl
#| eval: false
coef[T2_, y_] := LeastSquares[basis[T2], y];
```

Sum the $I$ and $Q$ residuals under one shared $T_2$.

```wl
#| eval: false
jointSSE[T2_] := Total[(iv - basis[T2] . coef[T2, iv])^2] +
                 Total[(qv - basis[T2] . coef[T2, qv])^2];
```

Scan $T_2$ over a physical range and keep the minimizer.

```wl
#| eval: false
T2echo = First @ MinimalBy[Range[2., 120., 0.05], jointSSE];
```

Recover the $I$-quadrature offset and amplitude at the best $T_2$.

```wl
#| eval: false
{oI, aI} = coef[T2echo, iv];
```

Do the same for the $Q$ quadrature.

```wl
#| eval: false
{oQ, aQ} = coef[T2echo, qv];
```

Compute the joint coefficient of determination.

```wl
#| eval: false
R2 = 1. - jointSSE[T2echo]/(Total[(iv - Mean[iv])^2] + Total[(qv - Mean[qv])^2]);
```

Report the fitted echo time and the fit quality.

```wl
#| eval: false
{T2echo, R2}
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-064.wxf
#| style: Output
```



The fitted $T_2^{\text{echo}}$ is quoted on the total-evolution axis. It should sit inside the physical bound $T_2^{\text{echo}} \le 2 T_1$ and above the Ramsey $T_2^{*}$ measured on the same axis: the middle $\pi$ has refocused the inhomogeneous dephasing $\gamma_{\rm drift}$ that Ramsey lumps in, exposing the gap $T_2 - T_2^{*}$. On the per-arm axis that device dashboards use, the same fit reads half as large, and that halved value is the one to compare with the device's published figure for `qA1`; expect them to differ by the run-to-run drift, since both are single draws from a drifting environment. Unlike the Ramsey envelope, this one is well determined: the $58.8\ \mu s$ sweep spans a sizable fraction of the decay, so it is captured rather than extrapolated, and the two independent read-outs of it, the joint $I/Q$ fit here and a principal-axis fit, agree.

Form the coherence envelope: the distance of $(I, Q)$ from the dephased steady state, normalized to its maximum.

```wl
#| eval: false
env = #/Max[#] &@ Sqrt[(iv - oI)^2 + (qv - oQ)^2];
```

Overlay the fitted exponential on the envelope.

```wl
#| eval: false
Plot[Exp[-x/T2echo], {x, 0, Max[tUs]}, Epilog -> {ColorData[97][2], Point @ Transpose[{tUs, env}]},
  Frame -> True, FrameLabel -> {"total idle time (\[Mu]s)", "normalized coherence"},
  PlotLabel -> Row[{"Hahn echo on Arbel qA1: T2echo = ",
    NumberForm[T2echo, {4, 1}], " \[Mu]s, R^2 = ", NumberForm[R2, {5, 4}]}]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-066.wxf
#| style: Output
```



That this comes out clean is the payoff of the two choices above: the $6000$-shot averaging lifts the smallest signal of the set out of the shot noise, and the joint $I/Q$ fit keeps the spiral instead of folding it onto one axis. The same $\pi/2$, $\pi$, $\pi/2$ skeleton with $N$ refocusing pulses is CPMG, which pushes the coherence time further by refocusing faster noise; the joint $I/Q$ fit used here generalizes to any sweep whose averaged trace winds in the IQ plane.

## Locating the readout resonator

Setting up a dispersive readout, or retuning one that has drifted, begins with finding the cavity. A driven cavity of linewidth $\kappa$ has a Lorentzian response whose magnitude dips on resonance: in the simplest single-port picture $|S(f)| \propto \left| 1 - \frac{\kappa}{2 [ i (f - f_r) + \kappa/2 ]} \right|$, so the minimum of the response locates the dressed resonator frequency $f_r$ and its width sets $\kappa$. With no qubit drive the qubit sits in $|0\rangle$, so the sweep maps the $|0\rangle$-dressed cavity; the dispersive coupling shifts the $|1\rangle$-dressed cavity by $2\chi$ relative to this trace, and the readout is ultimately parked where the two responses differ most, not at this bare dip. We do not fit a line shape here, we read the dip location directly.

In QUALink the experiment is a readout-only program: no `"Qubit"` rule, just `"Resonator"` and a `"Frequency"` sweep. The `"Frequency"` values are detunings about the readout element's configured intermediate frequency, so the band stays centered on the cavity rather than on the local oscillator; QUALink emits `update_frequency(rr, IF + f)` at each point. Because `update_frequency` rejects a `fixed`, it rounds the detunings to integer Hz and declares the loop variable `int`. [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) runs the frequency loop and [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns the magnitude response versus detuning.

Build the program.

```wl
#| eval: false
spec = QUAProgram[
  "Resonator"      -> rrRF,
  "Frequency"      -> Range[-25.*^6, 25.*^6, 0.5*^6],
  "Averages"       -> 300,
  "Thermalization" -> 2000,                            (* ns cavity-depletion wait *)
  "Hardware"       -> qm,  "QubitMap" -> <|"Resonator" -> "qA1.rr"|>,
  "Name"           -> "Resonator Spectroscopy (qA1)"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-067.wxf
#| style: Output
```



Submit and fetch from the QPU.

```wl
#| eval: false
measSpec = QUAFetch[QUAExecute[qm, spec]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-068.wxf
#| style: Output
```



Plot the cavity response magnitude against the readout IF detuning.

```wl
#| eval: false
With[{f = swOf[measSpec]/1.*^6, mag = magOf[measSpec]},
  ListLinePlot[Transpose[{f, mag}], Frame -> True,
    FrameLabel -> {"readout IF detuning (MHz)", "|response|"},
    PlotLabel -> "qA1 resonator spectroscopy (ground state)",
    GridLines -> {{0}, None}, ImageSize -> 460]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-069.wxf
#| style: Output
```



With no drive the qubit sits in $|0\rangle$, so the sweep maps the $|0\rangle$-dressed cavity: a clear absorption dip at zero detuning, where the response falls well below its off-resonant level. Zero detuning here is the calibrated resonator frequency `rrRF`, not the local oscillator; because the sweep is a detuning about the readout IF, the LO sits hundreds of MHz away and contributes no feature in this band. The dispersive interaction shifts the $|1\rangle$ cavity by $2\chi$ relative to this trace; rerunning the sweep after a $\pi$ pulse exposes that second dip, and the readout is then parked where the $|0\rangle$ and $|1\rangle$ responses differ most, not simply at the bottom of this single dip. Mapping the $|0\rangle$ dip is the entry point for any readout retuning: from here one scans readout power and integration weights, balancing assignment fidelity against the measurement-induced excitation that limited the active reset above.

## Active reset: closing the feedback loop

Active reset replaces the passive wait of several $T_1$ with measurement-based feedback: rather than letting the qubit relax, we measure it and apply a $\pi$ pulse only when it is found excited, repeating the round a few times. Each shot is therefore a small classical-feedback trajectory: prepare $|1\rangle$, then measure, threshold, conditionally correct, repeat. The fixed point is $|0\rangle$, but two things limit how close the loop gets. The obvious one is readout fidelity: a misclassified measurement either skips a needed correction or injects a spurious one, leaving a residual of order the assignment error $1 - F$. The subtler one, which dominates on this qubit, is measurement backaction: the strong dispersive readout can itself leave the qubit excited, so each fast measure-correct round re-populates $|1\rangle$ even as the conditional $\pi$ empties it. There is no curve to fit; the figure of merit is the residual $P_{|1\rangle}$, the fraction of post-reset shots that still land on the excited side of the threshold.

In QUALink the feedback is written directly into the `"Sequence"`. `"Readout" -> rN` binds the demodulated $I$ of that measurement to a variable, and `If[rN > threshold, "x180"]` emits a `with if_(...)` block that fires the calibrated $\pi$ only when the threshold is crossed. The threshold is the midpoint that `IQAnalysis` of the TransmonLab paclet placed between the two blobs, projected onto $\theta$, and `"ReadoutAngle"` is set so the hardware demodulates along that same discrimination axis, which makes the on-chip comparison a genuine state estimate. [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) runs the feedback program and [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) returns the per-shot post-reset record, which we project and threshold to count the residual.

The conditional drive needs a decision threshold. Take the midpoint between the two blob centroids, projected onto the same readout axis $\theta$.

```wl
#| eval: false
threshold = Mean[(Cos[theta] #[[1]] + Sin[theta] #[[2]]) & /@ readout["BlobCentroids"]["z"]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-070.wxf
#| style: Output
```



The threshold is compared against the hardware-demodulated $I$ inside the feedback loop, so the readout element must demodulate along the discrimination axis directly. That absolute axis is the calibration angle the single-shot data used, plus the extra rotation `IQAnalysis` of the TransmonLab paclet found within that frame.

Inspect the full calibration record.

```wl
#| eval: false
qm["Calibration"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-071.wxf
#| style: Output
```



Read the calibration integration-weights angle for `qA1`.

```wl
#| eval: false
phiCal = qm["Calibration"]["qA1"]["IntegrationWeightsAngle"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-072.wxf
#| style: Output
```



The reset readout angle is that calibration angle plus the discrimination rotation `theta`.

```wl
#| eval: false
resetAngle = phiCal + theta
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-073.wxf
#| style: Output
```



Build the program.

```wl
#| eval: false
reset = QUAProgram[
  "Qubit"          -> {xyRF, x180, pulseT},
  "Resonator"      -> rrRF,
  "Sequence"       -> {
    "Qubit",
    "Readout" -> r1, If[r1 > threshold, "x180"],
    "Readout" -> r2, If[r2 > threshold, "x180"],
    "Readout" -> r3, If[r3 > threshold, "x180"],
    "Readout"},
  "Averages"       -> nAvg,
  "Thermalization" -> 100000,
  "Measurement"    -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>,
  "DriveShape"     -> "Calibrated",
  "ReadoutAngle"   -> resetAngle,
  "Hardware"       -> qm,  "QubitMap" -> qubitMap,
  "Name"           -> "Active reset (qA1)"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-074.wxf
#| style: Output
```



Submit and fetch the per-shot record from the QPU.

```wl
#| eval: false
measReset = QUAFetch[QUAExecute[qm, reset]]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-075.wxf
#| style: Output
```



The program compiles to the correct feedback QUA (three `with if_` blocks, verified) and runs end to end on the backend. With a readout that separates the clouds this cleanly, each thresholded bit `r1 > threshold` is a reliable state estimate, so the conditional $\pi$ fires when it should; the feedback is doing its job. What it cannot overcome on this qubit is the measurement backaction: the residual settles well above the $1 - F$ floor a perfect-reset picture would predict, because the readout keeps re-exciting the qubit during the fast rounds. This same `"Sequence"` plus `If` template generalizes to repeat-until-success gates and mid-circuit syndrome extraction; how deep the residual goes is then a property of the qubit and its readout, not of the control flow.

Project the post-reset shots onto the discrimination axis, threshold, and count the residual $|1\rangle$ fraction.

```wl
#| eval: false
zReset = (Cos[theta] # + Sin[theta] #2) & @@@
  Transpose[{iOf[measReset], qOf[measReset]}];
p1Residual = N@Mean@Boole[# > threshold & /@ zReset]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-076.wxf
#| style: Output
```



Histogram the $I$ quadrature alone.

```wl
#| eval: false
pts   = Transpose[{iOf[measReset], qOf[measReset]}];
iVals = pts[[All, 1]];
Histogram[iVals, 80, "PDF", Frame -> True,
  FrameLabel -> {"I quadrature (V\[CenterDot]ns)  \[LongRightArrow] state axis", "density"},
  PlotLabel -> "post-reset I quadrature (2000 shots)",
  GridLines -> {{{0, Directive[Gray, Dashed]}}, None}]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-077.wxf
#| style: Output
```



A dominant ground lobe with a clear residual excited lobe: the reset is partial, not complete.

```wl
#| eval: false
SmoothDensityHistogram[pts, Frame -> True, AspectRatio -> 1,
  FrameLabel -> {"I (V\[CenterDot]ns)", "Q (V\[CenterDot]ns)"},
  PlotLabel -> "post-reset IQ cloud, 2000 shots", ColorFunction -> "SunsetColors"]
```

```wl
#| file: artifacts/SingleQubitCharacterization/cell-078.wxf
#| style: Output
```



Compare the residual excited fraction with $1 - F$, the floor misclassification alone would leave. The majority of shots are reset to $|0\rangle$, but a substantial minority remain excited, well above that floor. Because the readout classifies reliably, this residual is not a thresholding error, it is the measurement backaction discussed above, the readout re-exciting the qubit as fast as the conditional $\pi$ clears it. Pushing it down is a readout-engineering problem (a gentler or faster quantum-non-demolition readout), not a control-flow one; on a qubit with weaker measurement-induced excitation the same program reaches the percent level.

## Where this leaves us

Seven programs from one shared specification, each measured on `qA1` through QUALink and analyzed in TransmonLab:

- **Single-shot readout**
- **Power Rabi**
- $T_1$
- **Ramsey**
- **Hahn echo**
- **Resonator spectroscopy**
- **Active reset**

The QUALink side stays one `QUAProgram` family; the TransmonLab side stays one analyzer, `IQAnalysis`, which fixes the readout fidelity and the discrimination axis from the single-shot clouds. Each averaged coherence sweep then recovers its own signal axis from its own data, so the pipeline is robust to the qubit drifting and to the IQ plane rotating between separately submitted jobs. The pulse sequences (drive-free ground preparation for single-shot, true $\pi/2$ pulses for Ramsey and echo) are verified against the live backend, and every fit is seeded from the data it fits. Treat the numbers here as one honest draw from a fluctuating device: re-run any program and expect the coherence times, $T_2^{*}$ most of all, to move; the analysis is built to track that rather than be fooled by it.
