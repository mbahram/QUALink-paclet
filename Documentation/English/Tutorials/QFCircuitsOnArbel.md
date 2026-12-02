---
Template: TechNote
Name: QFCircuitsOnArbel
Flag: Future
Title: Running QuantumFramework Circuits on the Arbel QPU
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/tutorial/QFCircuitsOnArbel
Keywords: [QUALink, QuantumQASM, gate-level, Arbel, transpilation, coupling map, native gate set, total variation distance, agree mass, single-qubit marginals, QUAProgram, QUAFetch]
RelatedGuides: [QUALink]
RelatedTutorials: [ArbelNativeGatesAtPulseLevel, CloudExecutionOnIQCC, SingleQubitCharacterization, QUALinkWorkflow]
---

A [QuantumCircuitOperator](paclet:Wolfram/QuantumFramework/ref/QuantumCircuitOperator) is a unitary $U \in SU(2^n)$ written in an abstract gate alphabet: `H`, `CNOT`, `Toffoli`. Arbel, the IQCC 21-qubit flux-tunable transmon processor, runs none of those directly. It executes four calibrated operations, the native set `{x, sx, rz, cz}`, on a fixed coupling graph. This note carries one Bell circuit down the full pipeline as six stages, and at each stage elaborates the physics, the device surface, and the code: build the unitary, emit native physical-qubit OpenQASM 3 ([QuantumQASM](paclet:Wolfram/QuantumFramework/ref/QuantumQASM)), compile to calibrated pulses, execute on Arbel, fetch the bitstring counts, and analyze them against the ideal.

| Stage | Tool | In | Out |
|---|---|---|---|
| Build | [QuantumCircuitOperator](paclet:Wolfram/QuantumFramework/ref/QuantumCircuitOperator) | abstract gates | a unitary $U \in SU(2^n)$ |
| Emit | [QuantumQASM](paclet:Wolfram/QuantumFramework/ref/QuantumQASM) | $U$ + native set + coupling map | native, physical-qubit OpenQASM 3 |
| Compile | [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram)$[qasm, qm]$ | OpenQASM 3 | a gate-level QUA program (pulses) |
| Execute | [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) | the program | a job on Arbel |
| Fetch | [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) | the job | a counts [Tabular](paclet:ref/Tabular) |
| Analyze | back in QuantumFramework | counts vs `qc[]["Probabilities"]` | closeness + error diagnosis |

*The six stages of the pipeline. The first two are QuantumFramework, the middle three are QUALink, and the last is ordinary Wolfram Language statistics. The connect, compile, and execute stages reach live IQCC hardware, so the counts below are one non-deterministic run, and the statistics in the last stage change on every run.*

QUALink covers the middle of this path with a gate-level interface that adds no public symbols: it reuses [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect), [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute), and [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch), and gives [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) one extra input form taking a native QASM string and a Cloud-mode connection. Load both paclets to begin.

Load QuantumFramework.

```wl
#| eval: false
Needs["Wolfram`QuantumFramework`"]
```

Load QUALink.

```wl
#| eval: false
Needs["WolframQuantumComputation`QUALink`"]
```

## 1. Build: assemble the unitary

A quantum circuit is, mathematically, a single unitary $U \in SU(2^n)$ on the computational Hilbert space $(\mathbb{C}^2)^{\otimes n}$, and QuantumFramework lets you assemble it from any convenient alphabet without asking whether the hardware can run those gates. The worked example is the two-qubit Bell circuit: a Hadamard on the first wire followed by a controlled-NOT onto the second prepares the maximally entangled state

$$
|\Phi^+\rangle = \tfrac{1}{\sqrt{2}}\bigl(|00\rangle + |11\rangle\bigr) ,
$$

whose Born-rule distribution is $\tfrac12$ on `00`, $\tfrac12$ on `11`, and exactly zero on `01` and `10`. The two trailing single-qubit measurements are not decoration: the cloud compiler downstream needs a classical readout stream, so the circuit must measure.

Build the Bell circuit. The trailing `{1}` and `{2}` are the measurements.

```wl
#| eval: false
qc = QuantumCircuitOperator[{"H" -> 1, "CNOT" -> {1, 2}, {1}, {2}}]
```

The `"Diagram"` property draws the circuit in the abstract alphabet, before any rewrite into native gates: a Hadamard on wire 1, a controlled-NOT onto wire 2, and a measurement on each.

```wl
#| eval: false
qc["Diagram"]
```

## 2. Emit: transpile and route to native OpenQASM 3

The hardware is far more restrictive than the abstract alphabet. Arbel offers exactly four operations: a $\pi$ rotation about $\hat x$ (`x` $\equiv X$), a $\pi/2$ rotation about $\hat x$ (`sx` $\equiv \sqrt{X}$), a zero-duration virtual rotation about $\hat z$ (`rz`), and a two-qubit conditional phase (`cz`). The set is universal, so every $U$ is a finite word in this alphabet: `H` decomposes into `rz`-`sx`-`rz`, `CNOT` into a `cz` dressed by single-qubit gates ($\text{CNOT} = (\mathbb{1} \otimes H)\,\text{cz}\,(\mathbb{1} \otimes H)$), and `Toffoli` into about six `cz` plus single-qubit gates, each exact up to global phase. Rewriting $U$ into that word and assigning its logical qubits to physical qubits that can execute the required `cz` gates is *transpilation* and *routing*; [QuantumQASM](paclet:Wolfram/QuantumFramework/ref/QuantumQASM) performs both.

### The cz gate

The `cz` gate works by tuning one transmon of the pair into a near-resonance. That transmon is flux-tunable: a baseband pulse on its `z` line shifts its transition frequency until the two-excitation computational state $|11\rangle$ comes close to the non-computational state $|02\rangle$ (one transmon in $|0\rangle$, its partner doubly excited). The two states are coupled and form an avoided crossing whose gap is set by the $\sqrt{2}$-enhanced exchange interaction, with the bosonic ladder factor $\langle 2 | \hat b^\dagger | 1 \rangle = \sqrt{2}$. Driving $|11\rangle$ through a full $2\pi$ trajectory in that two-level $\{|11\rangle, |02\rangle\}$ manifold returns all of its population to $|11\rangle$, but with the $-1$ that a spin-$\tfrac12$ acquires under a $2\pi$ rotation, while $|00\rangle$, $|01\rangle$, $|10\rangle$ sit far from any crossing and accumulate only single-qubit phases that a virtual $Z$ rotation absorbs. The net operation is the conditional-phase gate

$$
\hat U_{\text{cz}} = \operatorname{diag}(1, 1, 1, -1) ,
$$

a $\pi$ phase applied only when both qubits are excited. That $|02\rangle$ is reachable at all is the transmon's weak anharmonicity: it is not a two-level atom but a Duffing oscillator, a ladder $|0\rangle, |1\rangle, |2\rangle, \ldots$ whose anharmonicity $\alpha < 0$ places the $|1\rangle \to |2\rangle$ transition just below $|0\rangle \to |1\rangle$. With the qubit encoded in $\{|0\rangle, |1\rangle\}$, the state $|2\rangle$ is the nearest non-computational level, borrowed for the duration of the flux pulse, and the $-1$ is the phase $|11\rangle$ collects on its round trip through the crossing.

QuantumFramework carries this gate as a named operator, so the abstract `cz` is a single object. Draw it as a circuit.

```wl
#| eval: false
QuantumOperator["CZ"]["CircuitDiagram"]
```

Its matrix is the conditional-phase diagonal: the identity but for the lone $-1$ in the $|11\rangle$ slot.

```wl
#| eval: false
QuantumOperator["CZ"]["Matrix"] // MatrixForm
```

Its action on the two-qubit computational basis makes the word "conditional" literal: $|00\rangle$, $|01\rangle$, $|10\rangle$ pass through untouched and only $|11\rangle$ flips sign.

```wl
#| eval: false
TraditionalForm @ AssociationMap[QuantumOperator["CZ"], QuantumBasis[2, 2]["BasisStates"]]
```

### Connectivity and the physical-qubit layout

A `cz` fires only between physically coupled qubits. Arbel's coupling graph is sparse and drifts with each recalibration, so QUALink reads it live from the device, never from a baked-in list. Entangling two qubits that are not neighbors forces the router to insert SWAPs (three `cz` apiece) to bring them together, which is how a short logical circuit can become deep in pulses on a sparse lattice. Which logical qubit maps to which physical qubit, the initial layout, matters because transmons are not interchangeable: they differ in $T_1$, $T_2^{*}$, and especially two-qubit gate error, which ranges from under $1\%$ on the best pairs to above $10\%$ on the worst. A reported `cz` error of exactly zero is a sentinel for an uncalibrated or stuck pair, not a perfect gate. The opposite trap also exists: a pair can carry a finite, even middling, randomized-benchmarking error and still be a poor entangler, because the per-gate RB error and the fidelity of an actual entangled state prepared on the pair can diverge sharply. Where the device publishes a per-pair Bell-state fidelity it is the more direct screen for an entangling task, with the `cz` error as the fallback; either way a good layout places the entangling gate on the best calibrated pair.

Open the Cloud connection. At connect time the backend hands back its machine-readable description of itself, the native gate set, the coupling graph, and the per-gate errors and durations: exactly what a transpiler needs to target this particular chip. [QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) fetches that description (the device's *transpiler target*) and keeps it on the handle, so the native basis and coupling map are available here, and the same handle drives the compile and execute stages below.

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud"]
```

Read the live directed coupling pairs from the connection. Each pair comes straight off the transpiler target, so the circuit routes onto exactly the pairs the backend calibrates.

```wl
#| eval: false
qm["CouplingMap"]
```

Read the per-pair `cz` error and, where the backend publishes it on the same `transpiler_target` contract surface, the per-pair Bell-state fidelity. Both are live device properties, not constants.

```wl
#| eval: false
qm["CZErrors"]
```

```wl
#| eval: false
qm["CZBellFidelity"]
```

Screen for a good entangling pair. The Bell-state fidelity is a direct measure of entangling quality, so when the device exposes it, rank pairs by highest fidelity; otherwise fall back to the `cz` error, dropping the `error == 0` sentinels (uncalibrated or stuck) and taking the smallest positive value.

```wl
#| eval: false
bell = Select[qm["CZBellFidelity"], NumericQ];
best = If[bell =!= <||>,
   First @ Keys @ ReverseSortBy[bell, Identity],
   First @ Keys @ SortBy[Select[qm["CZErrors"], NumericQ[#] && # > 0 &], Identity]]
```

With the live coupling map and a screened entangling pair in hand, emit native, physical-qubit OpenQASM 3. Passing the coupling map (not just the basis) lets [QuantumQASM](paclet:Wolfram/QuantumFramework/ref/QuantumQASM) choose a physical layout and emit each `cz` in the direction the backend calibrates; `"InitialLayout" -> best` pins the entangling pair onto the screened qubits, and `"OptimizationLevel" -> 3` runs the full transpiler.

```wl
#| eval: false
qasm = QuantumQASM[qc, {"x", "sx", "rz", "cz"}, "CouplingMap" -> qm["CouplingMap"], "InitialLayout" -> best, "OptimizationLevel" -> 3]
```

The output is an OpenQASM 3 string in the native basis, with the physical-wire assignment written directly into the program. OpenQASM marks a physical (hardware) qubit with a `$` prefix, so each instruction names the wires it runs on by physical index: a single-qubit gate reads `sx $1;` or `rz(pi/2) $1;`, and the entangler reads `cz $1, $0;`, where the operand order is the direction the backend calibrates. The classical side is declared with `bit[2] c;`, and each measurement records which physical qubit feeds which classical bit: `c[0] = measure $1;`. The physical layout therefore lives in two places, the `$`-indexed operands of every gate and the `measure` statements, and the qubit-to-bit pairing in those `measure` lines is what later aligns the counts with the circuit's qubit order.

## 3. Compile: lower native QASM to a pulse program

Compilation turns the gate-level description into the actual control waveforms. Each native gate has a calibrated pulse on the device: `x` and `sx` are shaped microwave envelopes resonant with the qubit, `rz` is a rotating-frame phase shift that plays no pulse at all, and `cz` is the flux trajectory of the previous stage. A step on the IQCC cloud reads the native QASM together with the device's live calibration and replaces each gate with its pulse, returning a program in QUA (the pulse-level language the control hardware runs) and the matching hardware configuration. That cloud step is the workflow named `openqasm2qua` (OpenQASM to QUA).

This is also where the emit stage's one timing constraint comes from. A rotating-frame phase is fixed when the pulse program is built, not while it runs, so every `rz` angle must be a definite number at compile time: literals, `pi` expressions, and unrolled-loop values qualify, a free runtime parameter does not. Sweeping an angle therefore means compiling one program per value, not turning a dial on a single program.

Compile to pulses. [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram)$[qasm, qm]$ runs that cloud step once and wraps the result as a gate-level program object. It needs a Cloud-mode connection (the backend that exposes the compilation step); the object holds the returned QUA source and hardware configuration without reinterpreting them, plus the classical-register layout the analysis needs, so it runs through the same cloud path as an ordinary pulse program.

```wl
#| eval: false
prog = QUAProgram[qasm, qm, "Shots" -> 2000]
```

Confirm the program is gate-level.

```wl
#| eval: false
prog["Kind"]
```

The transpiler was free to place the circuit's qubits on any physical qubits and to read each one into a classical bit, so the order of the bits the hardware returns is not, in general, the circuit's qubit order. `prog["ClbitMap"]` records which physical qubit each classical bit reads, the correspondence needed to line the measured bitstrings back up with QuantumFramework's qubit order in the comparison at the end.

```wl
#| eval: false
prog["ClbitMap"]
```

## 4. Execute: run the program on Arbel

Execution is where the program meets the metal. On Arbel the compiled pulses play in real time: microwave envelopes rotate each qubit's Bloch vector, the flux pulse drives the `cz` through its avoided crossing, and at the end a dispersive readout tone probes each measured qubit's cavity, returning one classical bit per measured qubit per shot. [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) runs to completion before it returns: it ships the program, waits while the QPU repeats the sequence over all shots, and hands back a finished job carrying the classical-bit stream `c`. The gate-level program runs through the same cloud path as an ordinary pulse program, unchanged.

```wl
#| eval: false
job = QUAExecute[qm, prog]
```

## 5. Fetch: reshape the bit register into counts

The job returns a single classical bit-register stream: a flat list of one bit per classical bit per shot, interleaved across shots, of length $N_{\text{shots}} \times n_{\text{clbits}}$. [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) reshapes it by partitioning into one row per shot, joining each row's bits into a bitstring, and counting, producing a [Tabular](paclet:ref/Tabular) with columns `"Bitstring"`, `"Counts"`, and `"Probability"`. The clbit-to-qubit map carried on the program aligns the bit order to QuantumFramework's qubit order. The deliverable is neither a state vector nor a unitary but a *distribution over bitstrings*, a finite-shot sample of $|\langle x | U | 0 \rangle|^2$.

Fetch the result.

```wl
#| eval: false
res = QUAFetch[job]
```

Pull the observed counts out of the Tabular into an Association, the form the analysis consumes.

```wl
#| eval: false
counts = AssociationThread[Normal @ res[All, "Bitstring"] -> Normal @ res[All, "Counts"]]
```

With the measured distribution in hand, bring in the distribution the ideal circuit predicts, the reference the run is judged against. Apply `qc` to the input state, read its outcome probabilities, and map the basis-state labels to bitstrings so the measured and ideal distributions share an index.

```wl
#| eval: false
ideal = KeyMap[StringJoin[ToString /@ First[#]] &, qc[]["Probabilities"]]
```

Put the two side by side, bitstring by bitstring, over every outcome either of them touches.

```wl
#| eval: false
With[{bits = Union[Keys[ideal], Keys[counts]]},
 BarChart[Transpose @ {Lookup[ideal, bits, 0.], N[Lookup[counts, bits, 0]/Total[counts]]},
   ChartLabels -> bits, ChartLegends -> {"ideal", "QPU"}, Frame -> True, AspectRatio -> 1/2]]
```

## 6. Analyze: how close, and how it fails

The bar chart tells the story qualitatively; this stage makes it quantitative and physical. Asking whether the hardware distribution is *identical* to the noiseless ideal has a foregone answer, since no real device is, so a hypothesis test is the wrong tool. The useful questions are two: how close the measured distribution sits to the ideal, and where it leaks. For the Bell circuit the ideal is two equal peaks on `00` and `11` and nothing elsewhere, the fingerprint of the entangled pair, and a real run blurs it in ways that each have a physical cause: probability draining toward `00` (energy relaxation), probability appearing on the forbidden `01` and `10` (readout error or leakage), and a loss of the `00`/`11` balance (dephasing). The three quantities below, all derived from `counts` and `ideal` with even the outcome alphabet read from the data, separate these.

Lay both distributions over the full $2^n$-outcome alphabet, taken from the bitstring length in the data, so they share a support and the forbidden outcomes are explicit.

```wl
#| eval: false
labels = StringJoin /@ Tuples[{"0", "1"}, StringLength @ First @ Keys @ counts];
pIdeal = AssociationThread[labels -> Lookup[ideal, labels, 0.]];
pMeas  = AssociationThread[labels -> N[Lookup[counts, labels, 0]/Total[counts]]]
```

How close are the two distributions? The total variation distance is half the summed absolute difference between them, equivalently the largest gap in the probability they assign to any single outcome; it is zero for a perfect match and approaches one as they separate.

```wl
#| eval: false
tvd = Total[Abs[Values[pMeas] - Values[pIdeal]]]/2
```

How much of the run landed where the ideal allows it? The agree mass sums the measured probability on the permitted outcomes; whatever is missing leaked onto the forbidden `01` and `10`, the population that left the ideal two-state support through readout error or through leakage out of the qubit subspace.

```wl
#| eval: false
agree = Total @ KeySelect[pMeas, pIdeal[#] > 0 &]
```

Which way did the run fail? The single-qubit marginal, the probability that each qubit reads `1`, is $\tfrac12$ for the ideal Bell state. A marginal pulled below $\tfrac12$ is energy relaxation draining the excited state; one pushed above $\tfrac12$ cannot come from relaxation and points to readout misassignment. Only differences larger than the shot-noise scale $1/\sqrt{N}$, with $N$ the total shot count, are meaningful.

```wl
#| eval: false
marginals = Table[Total @ KeySelect[pMeas, StringTake[#, {k}] === "1" &], {k, StringLength @ First @ labels}]
```

Read together, the three numbers grade the run and name its limit: a small total variation distance with the agree mass near one is a clean Bell state, an agree mass sliding toward the fully-mixed value (the allowed fraction of the alphabet) is a lossy one, and the marginals say whether relaxation or readout is the culprit. One caveat ties back to the screening in the emit stage. `qm["CZErrors"]` is the StandardRB per-gate error, and randomized benchmarking averages over random Cliffords, so it can substantially under-report a coherent conditional-phase error: a systematic over- or under-rotation that collapses the Bell state can leave the RB number looking clean. A pair with low RB error can therefore still be a poor or even dead entangler, which makes an RB-clean pair necessary but not sufficient; the conditional-phase or Bell-state fidelity check is the step that actually confirms the pair entangles. The agree mass itself folds in the whole prepare-entangle-measure chain and is dominated by single-shot readout, so a low agree mass on the lowest-`cz`-error pair points at readout, not the gate. The backend now publishes the per-pair Bell-state fidelity on the same `transpiler_target` contract surface the device model already reads for the `cz` error and duration, so `qm["CZBellFidelity"]` ranks pairs directly by entangled-state fidelity. The emit stage above screens on it, keeping the RB `cz` error only as the fallback for pairs the backend has not yet characterized.

## Summary

A quantum circuit is, on paper, a single coherent rotation of a state vector in a $2^n$-dimensional Hilbert space, exact and reversible. A transmon processor cannot perform an arbitrary rotation directly: it has only a fixed vocabulary of physical motions, a resonant microwave pulse that tips a qubit's Bloch vector about a transverse axis, a change of rotating-frame phase that costs no time, and a flux excursion that drives a pair of qubits through an avoided crossing with a non-computational level to imprint a conditional sign. The pipeline is the work of rewriting the intended rotation in that vocabulary and placing it on specific atoms whose coherence times and mutual coupling are fixed by fabrication and drift between calibrations.

What returns from the machine is not the state vector but a finite sample of its Born-rule distribution $|\langle x | U | 0 \rangle|^2$, one collapsed bitstring per shot. Reading that sample against the distribution the ideal circuit predicts measures how much of the coherent quantum state survived the trip. For the Bell circuit the ideal is a two-peak distribution, equal weight on $00$ and $11$ and nothing on $01$ or $10$, the signature of a maximally entangled pair. Each way the hardware falls short of that shape has a physical cause and a recognizable fingerprint in the counts: energy relaxation drains the excited state and pulls weight toward $00$; dephasing scrambles the relative phase and weakens the $00$/$11$ correlation; leakage strands population in the third transmon level when the flux pulse fails to close its loop through the avoided crossing; and an imperfect dispersive readout, whose two pointer states overlap, scatters counts onto the forbidden $01$ and $10$. The gap between the measured and the ideal distribution, and the imbalance between the two forbidden outcomes, are therefore not bookkeeping but a direct readout of which mechanism dominated the run.

| Physical effect | Mechanism | Fingerprint in the counts |
|---|---|---|
| Energy relaxation ($T_1$) | the excited state decays, $\lvert 1\rangle \to \lvert 0\rangle$ | weight pulled toward $00$ |
| Dephasing ($T_2$) | random relative phase between $\lvert 0\rangle$ and $\lvert 1\rangle$ | weakened $00$/$11$ correlation |
| Leakage | population stranded in $\lvert 2\rangle$ at the `cz` avoided crossing | agreement lost outside the qubit subspace |
| Readout misassignment | overlap of the dispersive pointer states | spurious counts on $01$, $10$ |

*Each shortfall from the ideal Bell distribution traces to a definite physical mechanism, with its own fingerprint in the measured counts.*
