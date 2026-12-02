---
Template: TechNote
Name: ArbelNativeGatesAtPulseLevel
Title: Arbel Native Gates at the Pulse Level
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/tutorial/ArbelNativeGatesAtPulseLevel
Keywords: [native gates, x, sx, rz, cz, universality, Brylinski criterion, transmon, DRAG, virtual Z, frame rotation, flux pulse, avoided crossing, conditional phase, leakage, Duffing oscillator, propagator, DSolve, NDSolve, fundamental matrix, time-dependent Hamiltonian, state tomography, state fidelity, Bloch vector, density matrix, maximum likelihood, Bayesian posterior, TransmonLab, TransmonSystem, TransmonPhysics, DispersiveReadout, IQSyntheticData, IQAnalysis, ReadoutInference, BlochSpherePlot, single-shot readout, measurement efficiency, randomized benchmarking, process tomography, gate fidelity, QUAProgram, QUAConnect, QUAExecute, QUAFetch, QUALink, Arbel, IQCC]
RelatedGuides: [QUALink]
RelatedTutorials: [SingleQubitCharacterization, QUALinkWorkflow, QUALinkAndTransmonLab]
---

Every circuit a quantum computer runs is, on the metal, a list of pulses. Arbel, the IQCC 21-qubit flux-tunable transmon processor, exposes four native gates: `x`, `sx`, `rz`, and `cz`. This tech note is **pulse-first**. There is no circuit at the top. For each native gate we write the pulse as a [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram), set down the time-dependent drive Hamiltonian $\hat H(t)$ it plays, integrate that Hamiltonian with a built-in Wolfram Language ODE solver ([DSolve](paclet:ref/DSolve) or [NDSolve](paclet:ref/NDSolve)), and confirm that the propagator at the end of the timeline is exactly that gate. The source is always a pulse on a line; a direct ODE integration in the Wolfram Language is the oracle that confirms the pulse produced the gate, and QUALink is what emits the pulse to the QPU.

Four questions organize the note: *what are the native gates?* (the set and its physics), *why are they enough to build every circuit?* (universality), *how does each one arise from a pulse?* (a closed-form $\hat H(t)$ whose propagator is the gate), and *do they actually perform on hardware?* (generation, execution, and fidelity on Arbel). The first three are settled in Wolfram Language against the closed forms; the fourth is settled on the QPU for the single-qubit gates `x`, `sx`, and `rz`.

| Native gate | What it is | Pulse mechanism | Duration on Arbel |
|---|---|---|---|
| `rz(λ)` | Z-axis rotation by $\lambda$ | virtual frame rotation, no drive | 0 ns (error 0) |
| `x` | $\pi$ rotation about $\hat x$ ($\equiv X$) | resonant DRAG $\pi$ pulse on the `xy` line | 48-52 ns ($\approx 0.2\%$ error) |
| `sx` | $\pi/2$ rotation about $\hat x$ ($\equiv \sqrt{X}$) | resonant DRAG $\pi/2$ pulse on the `xy` line | 48-52 ns ($\approx 0.2\%$ error) |
| `cz` | conditional phase $\mathrm{diag}(1,1,1,-1)$ | shaped flux pulse on the `z` line | over the connected pairs, read live |

## The facts the note rests on

Two facts about Arbel and the model of its qubits set everything that follows.

The first fact is the gate set, and the QUALink rule is that it is *read from the device, never written here*. A cloud connection exposes the backend's contract surface (the gate set and calibration it publishes), and the native gates, their per-qubit or per-pair durations and errors, and the connectivity all follow from it. Open the connection.

Load QUALink, and TransmonLab for the device physics and readout analysis later in the note:

```wl
#| eval: false
Needs["WolframQuantumComputation`QUALink`"]
Needs["WolframQuantumComputation`TransmonLab`"]
```

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
```

The native basis set is whatever the contract surface lists, read off the normalized device error model.

```wl
#| eval: false
qm["DeviceModel"]["Meta"]["GateNames"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-003.wxf
#| style: Output
```

Four native gates: the single-qubit `x`, `sx`, `rz`, and the two-qubit `cz`. Each single-qubit gate carries a duration and an error per physical qubit; collect each gate's distinct durations and the full spread of its per-qubit errors as a box-and-whisker summary across the chip. `x` and `sx` are the same calibrated DRAG envelope at full and half area, so the device reports them identically.

```wl
#| eval: false
AssociationMap[<|"Durations(ns)" -> Union[Values[qm["GateDurations", #]]], "Errors" -> BoxWhiskerChart[Values[qm["GateErrors", #]]]|> &, {"x", "sx", "rz"}] // Dataset
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-004.wxf
#| style: Output
```

The `Dataset` shows it at a glance: `x` and `sx` run in 48 ns (52 ns on one slow qubit), and their per-qubit error box sits near $0.2\%$ with the spread running from $\approx 0.07\%$ on the best qubit to a few percent on the worst. `rz` is virtual: a relabelling of the rotating frame, not a pulse, so its duration and error are identically zero, the box collapsed to the origin.

The two-qubit `cz` is calibrated per *directed pair*, so its index is the **coupling map** of pairs the backend actually calibrates, read live and drifting on recalibration. Read the pair count, the spread of per-pair durations, and the per-pair error range.

```wl
#| eval: false
<|"pairs" -> Length[qm["CouplingMap"]], "durations(ns)" -> Union[Values[qm["GateDurations", "cz"]]], "errorRange" -> Round[MinMax[Values[qm["CZErrors"]]], 0.001]|>
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-005.wxf
#| style: Output
```

So `cz` lives on a few dozen connected pairs, each with its own duration and its own error, and the worst pair is an order of magnitude worse than the best. That asymmetry sets the shape of everything below: the single-qubit gates are uniform and cheap, `cz` is pair-dependent and an order of magnitude more expensive, and every number here came off the device, not this page.

Arbel is a 21-qubit flux-tunable transmon processor; each qubit carries an `xy` drive line and a `z` flux line. The single-qubit gates are played on `xy`; the two-qubit `cz` is a flux pulse on `z`.

The single-qubit drive Hamiltonian, in the lab frame, is

$$
\hat H_{\text{drive}} = \hbar\,\Omega(t)\left(\hat\sigma^{+} e^{-i\omega_d t} + \hat\sigma^{-} e^{+i\omega_d t}\right),
$$

and in the rotating frame, after the rotating-wave approximation,

$$
\hat H_{\text{rot}} = \frac{\hbar\,\Delta_Q}{2}\,\hat\sigma_z + \frac{\hbar}{2}\,\Omega(t)\,\hat\sigma_x ,
$$

with $\Delta_Q = \omega_q - \omega_d$ the qubit-drive detuning and $\Omega(t)$ the drive envelope. On resonance ($\Delta_Q = 0$) the Rabi rate equals the envelope, $\Omega_R = \Omega(t)$. This is the one Hamiltonian the single-qubit native gates integrate.

That is one qubit in isolation. A processor is many transmons that interact, so the model needs one more piece: how a qubit couples to its neighbours. A transmon is a weakly anharmonic oscillator (a Duffing oscillator), not a two-level system, and the two-qubit gate **depends** on its third level, so the relevant physics lives in the lowest **three** levels per transmon, $\{|0\rangle, |1\rangle, |2\rangle\}$; we keep exactly those and drop $|3\rangle$ and higher, which the drives and detunings here never populate. Neighbouring transmons exchange single excitations through a shared coupler. Writing $\hat b_j$ for the three-level lowering operator of transmon $j$, with $\hat b_j|1\rangle = |0\rangle$ and $\hat b_j|2\rangle = \sqrt{2}\,|1\rangle$, and $\hat n_j = \hat b_j^{\dagger}\hat b_j = \operatorname{diag}(0, 1, 2)$ its excitation number, the lattice Hamiltonian in the lab frame is

$$
\hat H = \sum_j \left[\omega_j\,\hat n_j + \frac{\alpha_j}{2}\,\hat n_j(\hat n_j - 1)\right] + \sum_{\langle j,k\rangle} g_{jk}\left(\hat b_j^{\dagger}\hat b_k + \hat b_k^{\dagger}\hat b_j\right),
$$

a sum of one Duffing oscillator per transmon plus an exchange coupling, with $g_{jk}$ nonzero only on the connected pairs $\langle j,k\rangle$ the coupling map lists. On these three levels the single-transmon term is diagonal, with energies $\{0,\ \omega_j,\ 2\omega_j + \alpha_j\}$: the $|0\rangle \to |1\rangle$ transition is $\omega_j$, while the $|1\rangle \to |2\rangle$ transition sits *lower*, at $\omega_j + \alpha_j$, by the anharmonicity $\alpha_j < 0$. Written out on the basis $(|0\rangle, |1\rangle, |2\rangle)$, the lowering operator and the single-transmon term $\hat H_0^{(j)} = \omega_j\,\hat n_j + \frac{\alpha_j}{2}\,\hat n_j(\hat n_j - 1)$ are

$$
\hat b_j = \begin{pmatrix} 0 & 1 & 0 \\ 0 & 0 & \sqrt{2} \\ 0 & 0 & 0 \end{pmatrix},
\qquad
\hat H_0^{(j)} = \begin{pmatrix} 0 & 0 & 0 \\ 0 & \omega_j & 0 \\ 0 & 0 & 2\omega_j + \alpha_j \end{pmatrix}.
$$

The second sum is an **exchange** (hopping) interaction that conserves the total excitation number, $\hat b_j^{\dagger}\hat b_k$ moving one quantum from transmon $k$ to transmon $j$ (the rotating-wave form of the capacitive coupling). The $\sqrt{2}$ in $\hat b_j|2\rangle$ makes it couple the $|1\rangle \leftrightarrow |2\rangle$ rung at the enhanced strength $\sqrt{2}\,g_{jk}$ while the single-excitation states couple at the plain $g_{jk}$, and that asymmetry is exactly what the `cz` gate exploits.

This single Hamiltonian carries both gate types. Restricted to $\{|0\rangle, |1\rangle\}$ on one transmon, $\hat b_j \to \hat\sigma^{-}_{j}$ and the per-transmon term becomes the single-qubit $\hat H_{\text{rot}}$ above; the anharmonicity $\alpha_j$ is the very thing that lets a resonant pulse stay in the qubit subspace, since it detunes $|1\rangle \to |2\rangle$ by $\alpha_j$. The exchange term is the whole resource for the two-qubit gate: flux-tuning $\omega_j(\Phi)$ pushes the computational state $|11\rangle$ into resonance with the non-computational $|02\rangle$, and the $\sqrt{2}\,g_{jk}$ coupling on that rung drives the conditional phase. The `cz` section builds these three-level operators explicitly and reduces the two-transmon case to the $2\times 2$ block that *is* the gate.

## Why a small native set builds every circuit

A processor exposes four gates and claims to run *any* circuit. That claim is a statement about groups, and it is worth making precise, because a handful of fixed generators, composed, reach far beyond the generators themselves: the way a 26-letter alphabet spells every word. That analogy is only a *local* intuition, and the place it breaks is the whole subtlety of this section. An alphabet reaches only a **countable** set of finite strings, and it reaches each one *exactly* because each is already a finite string of letters; the gates must reach an **uncountable** continuum of unitaries, and most targets are not finite words in any discrete generating set. Closing that gap is not free. It requires one generator with a continuous knob, which is exactly what `rz(λ)` supplies and a fixed-angle set like $\{H, T\}$ lacks. This section develops the group theory, states the two theorems it rests on, and confirms each ingredient in Wolfram Language for `{x, sx, rz, cz}`, ending with a circuit (`SWAP`) built from nothing but the native set.

### Circuits live in the group SU(2^n)

A gate on $n$ qubits is a unitary $2^n \times 2^n$ matrix. Physically the global phase is unobservable, so the observable content of a gate lives in the projective group $PU(2^n) = U(2^n)/U(1)$. By convention one works instead with the **special unitary group** $SU(2^n)$, the determinant-$1$ representatives, which is the standard and computationally convenient choice; it covers $PU(2^n)$ finitely-many-to-one (the residual ambiguity is just the leftover global phase, the roots of unity in $\det = 1$), so nothing observable is lost. This is not a finite set and not even a countable one: $SU(2^n)$ is a compact, connected **Lie group** of real dimension $4^n - 1$, a smooth continuum of gates. A *circuit* is a finite ordered product (a "word") of native gates acting on chosen qubits, so the set of circuits the device can express is the **subgroup generated** by the native gate set.

"The native set is universal" therefore means precisely: the subgroup it generates is all of $SU(2^n)$, for every $n$. Two regimes are possible. If every native gate is discrete (fixed angles, like $H$ and $T$), the generated subgroup is countable and the best one can hope for is that it is **dense**: every target is approximable to arbitrary precision. If at least one native gate carries a freely tunable continuous parameter, the generated subgroup can be the **entire** connected group, exactly. Arbel sits in the second regime because `rz(λ)` takes any real $\lambda$.

The structural miracle is that a *fixed finite* set generates this continuum at all. It works because a group is closed under composition: one never enumerates $SU(2^n)$, one only needs the generators to reach a neighborhood of the identity in every direction, and composition does the rest. The two theorems below turn "every direction" into two checkable conditions.

### The reduction: single-qubit completeness plus one entangler

The first theorem shrinks the $n$-qubit problem to two ingredients. **Every** $U \in SU(2^n)$ factors into a finite product of single-qubit gates and `CNOT`s (Barenco et al. 1995); a generic $U$ needs $O(4^n)$ such gates, and the count is a theorem, not a heuristic. So an $n$-qubit gate never requires a native $n$-qubit pulse: it is assembled from one-qubit rotations and two-qubit entanglers. Universality on **any** number of qubits reduces to two independent demands:

- **single-qubit completeness:** reach all of $SU(2)$ on each individual qubit, and
- **entangling power:** have one two-qubit gate that actually *creates entanglement*, that is, maps some product input to an entangled output.

This is *why a small set suffices*: there is no need for a gate per circuit, a gate per qubit count, or a three-qubit primitive. Two capabilities, composed, span everything. The Brylinski theorem (2002) makes the second demand sharp, and the precise condition is worth stating carefully because the obvious guess is wrong. The theorem: all single-qubit gates together with **any one** two-qubit gate $V$ generate $SU(2^n)$ if and only if $V$ is **entangling**. The tempting weaker condition, that $V$ merely be **non-local** ($V \neq A \otimes B$), is *necessary but not sufficient*. The counterexample is `SWAP`: it is non-local, yet it sends every product state $|\psi\rangle|\phi\rangle$ to the product state $|\phi\rangle|\psi\rangle$, so it has **zero** entangling power, and single-qubit gates plus `SWAP` only permute and rotate, never generating $SU(4)$. So "non-local" and "entangling" are distinct concepts, and it is the stronger one the theorem needs. The native set delivers exactly the required split: `{rz, sx, x}` supply $SU(2)$, and `cz` supplies a genuinely entangling gate (certified operationally in the entangler subsection below, where `cz` is shown to take a product state to concurrence $1$).

The shared preamble holds four objects used everywhere below: the Pauli matrices, the $\sqrt{X}$ pulse `SX`, the virtual-Z gate `RZ`, and a phase-blind gate fidelity `gf`. Build them one piece at a time.

The three Pauli matrices are the generators of every single-qubit rotation.

```wl
#| eval: false
sx = PauliMatrix[1]; sy = PauliMatrix[2]; sz = PauliMatrix[3];
```

`SX` is the $\sqrt{X}$ pulse, the exponential of $-\tfrac{i\pi}{4}\hat\sigma_x$.

```wl
#| eval: false
SX = MatrixExp[-I (Pi/4) sx];
```

`RZ[λ]` is the virtual-Z gate, a frame rotation by $\lambda$ about $\hat z$.

```wl
#| eval: false
RZ[l_] := MatrixExp[-I (l/2) sz];
```

`gf[U, V]` is the phase-blind gate fidelity that every "pulse equals gate" check is read with.

```wl
#| eval: false
gf[U_, V_] := Chop[Abs[Tr[ConjugateTranspose[U] . V]]/Length[U]];
```

`gf[U, V]` is $\frac{1}{d}\,\big|\operatorname{Tr}(U^\dagger V)\big|$ for $d \times d$ unitaries: the normalized Hilbert-Schmidt overlap $\langle U, V\rangle = \operatorname{Tr}(U^\dagger V)$ divided by the dimension $d$. The modulus makes it ignore a global phase (it is unchanged under $V \to e^{i\phi}V$), so it returns $1$ **exactly when** $U$ and $V$ are the same gate up to that unobservable phase, and less than $1$ otherwise. A note on the name, since "fidelity" is overloaded: this is a *sameness test between two unitaries up to phase*, the right tool for the "pulse equals gate" question of this note. It is **not** the average gate fidelity that randomized benchmarking reports (the SPAM-robust average of $\langle\psi|U^\dagger\mathcal{E}(|\psi\rangle\langle\psi|)U|\psi\rangle$ over input states, which is a property of a noisy *channel* $\mathcal{E}$, not of two ideal unitaries), and it is not the state fidelity the tomography section measures. The two relate by $|\operatorname{Tr}(U^\dagger V)/d|^2 = F_{\text{process}}$, and `gf` is its square root, but the distinction matters: a `gf` of $1$ certifies an *exact gate identity*, whereas the device numbers quoted later are averages over noise.

### Single-qubit completeness, part 1: closing the Lie algebra

Why is reaching *all* of $SU(2)$ a finite check? Because of the link between the group and its Lie algebra. Writing each native single-qubit gate as $e^{-i H_k}$ with $H_k$ Hermitian and traceless, the set of unitaries reachable by composing the $e^{-i t H_k}$ is the connected Lie subgroup whose algebra is the real span of the $H_k$ **closed under commutators** (the Lie closure). A commutator $[H_j, H_k]$ generates an infinitesimal motion in a direction neither generator reaches alone, exactly the way two translations on a curved surface compose into a rotation. So if the closure of the native generators fills $\mathfrak{su}(2)$, the reachable group fills $SU(2)$. This is the controllability statement underneath "universal single-qubit control".

The two native generators are $\sigma_z$ (from `rz`) and $\sigma_x$ (from `sx`). Form their single commutator $[\sigma_x, \sigma_z]$.

```wl
#| eval: false
br = sx . sz - sz . sx;
```

Stack the three generators, flattened to vectors, and read off the dimension of their real span.

```wl
#| eval: false
MatrixRank[{Flatten[sx], Flatten[sz], Flatten[br]}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-011.wxf
#| style: Output
```

The rank is $3$, the dimension of $\mathfrak{su}(2)$: the two native generators and their commutator span the whole algebra. Confirm that the commutator that supplies the missing direction is exactly $[\sigma_x, \sigma_z] = -2i\sigma_y$.

```wl
#| eval: false
Chop[br + 2 I sy] === 0 sx
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-012.wxf
#| style: Output
```

Geometrically: `sx` rotates the Bloch vector about $\hat x$, `rz` about $\hat z$, and their commutator about $\hat y$, so alternating $x$- and $z$-rotations steers to any orientation. The closure holds with no room to spare: rank exactly $3 = \dim \mathfrak{su}(2)$.

### Single-qubit completeness, part 2: why continuity makes it exact

Lie closure alone gives the connected group as a *set reachable in the limit*; it is the continuous parameter that makes the coverage exact and explicit. Contrast the two regimes named above. A discrete set such as $\{H, T\}$ generates only a countable dense subgroup of $SU(2)$, and the Solovay-Kitaev theorem (Dawson and Nielsen 2006) guarantees only that an arbitrary target is **approximable** to precision $\varepsilon$ with $O(\log^{c}(1/\varepsilon))$ gates: efficient, but never exact, and every synthesized gate carries a residual error. Arbel's `rz(λ)` is continuous (virtual, duration $0$, error $0$, any angle $\lambda$), so the one-parameter subgroup $e^{-i\lambda\sigma_z/2}$ is a full circle in the group rather than a discrete orbit. Combined with the closure above, the exponential map is onto: **every** single-qubit gate is hit, with no approximation tax.

Constructively, the surjection is the Euler (KAK) decomposition: every single-qubit gate is one `RZ - SX - RZ - SX - RZ` sandwich. Compute its symbolic propagator.

```wl
#| eval: false
P = FullSimplify[RZ[a] . SX . RZ[b] . SX . RZ[c]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-013.wxf
#| style: Output
```

The closed form is

$$
P = \begin{pmatrix}
\frac{1 - e^{ib}}{2\,e^{i(a+b+c)/2}} & \frac{-i\,(1 + e^{ib})}{2\,e^{i(a+b-c)/2}} \\
-\frac{i}{2}\,e^{i(a-b-c)/2}\,(1 + e^{ib}) & \frac{1}{2}\,e^{i(a-b+c)/2}\,(-1 + e^{ib})
\end{pmatrix}.
$$

The moduli $|P_{11}| = \frac{1}{2}|1 - e^{ib}| = |\sin(b/2)|$ and $|P_{12}| = |\cos(b/2)|$ show that $b$ sets the polar angle and $a, c$ the two phases: three free angles, matching $\dim U(2) = 4$ minus the unobservable global phase. Read it off the symbolic moduli directly: simplified for real angles, the entrywise $|P|$ depends on $b$ alone, with $a$ and $c$ gone.

```wl
#| eval: false
FullSimplify[Abs[P], {a, b, c} \[Element] Reals]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-014.wxf
#| style: Output
```

The hardest single-qubit target is the non-Clifford `T` gate, the gate Solovay-Kitaev would only approximate from a discrete set. Write it down.

```wl
#| eval: false
Tgate = DiagonalMatrix[{1, Exp[I Pi/4]}];
```

Search the three Euler angles (and a free global phase) for the best match of the sandwich to `T`.

```wl
#| eval: false
sol = NMinimize[{Min @ Table[Norm@Flatten[Exp[I ph] (RZ[a] . SX . RZ[b] . SX . RZ[c]) - Tgate], {ph, 0, 2 Pi, 0.02}], -Pi <= a <= Pi && -Pi <= b <= Pi && -Pi <= c <= Pi}, {a, b, c}];
```

Evaluate the phase-blind fidelity of the optimized sandwich to `T`.

```wl
#| eval: false
gf[RZ[a] . SX . RZ[b] . SX . RZ[c] /. sol[[2]], Tgate]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-017.wxf
#| style: Output
```

The fidelity to `T` is $1$ to machine precision: the continuous `RZ` reproduces a non-Clifford gate **exactly**, with no Solovay-Kitaev approximation tax. (`SX` is $\sqrt{X}$ only up to a global phase: $\text{SX}^2 = -i\,\sigma_x$, with `gf[SX . SX, sx]` $= 1$. A global phase is unobservable, so the native set lists `sx`, not a phase-fixed root.)

### The entangler: breaking out of the local subgroup

Single-qubit completeness alone is not enough, and it is worth seeing why in group terms. Gates of the product form $A \otimes B$ map product states to product states: they can never create entanglement. The subgroup they generate is the **local subgroup** $SU(2)^{\otimes n}$, of dimension only $3n$, a vanishingly thin slice of the full $SU(2^n)$ whose dimension is $4^n - 1$. No amount of single-qubit control escapes it. Escaping the *set* is not enough either: as the previous subsection noted, `SWAP` is non-local and so lies outside the local subgroup, yet adding it generates nothing new beyond permutations. What breaks out *and fills the rest of the group* is a single **entangling** gate, one that maps some product state to an entangled one; by the Brylinski theorem that gate, together with the local subgroup, generates everything.

The right thing to certify, then, is not non-locality but entangling power: that `cz` turns a product state into an entangled one. Write `cz` as a diagonal matrix.

```wl
#| eval: false
CZ = DiagonalMatrix[{1, 1, 1, -1}];
```

Build the product state $|{+}\rangle \otimes |{+}\rangle$.

```wl
#| eval: false
prod = Flatten[KroneckerProduct[{1, 1}/Sqrt[2], {1, 1}/Sqrt[2]]];
```

Reshape `cz`$\,|{+}{+}\rangle$ into its $2 \times 2$ coefficient matrix, whose rank and determinant report the entanglement.

```wl
#| eval: false
C2 = ArrayReshape[CZ . prod, {2, 2}];
```

The Schmidt rank is the matrix rank: rank $2$ means the output is entangled.

```wl
#| eval: false
MatrixRank[C2]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-021.wxf
#| style: Output
```

The concurrence is $2|\det C_2|$: a value of $1$ means maximally entangled.

```wl
#| eval: false
Simplify[2 Abs[Det[C2]]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-022.wxf
#| style: Output
```

So `cz` sends a product state to a maximally entangled one: it is **entangling**, not merely non-local, and so it is exactly the kind of gate the Brylinski theorem needs (unlike `SWAP`, which is non-local but entangles nothing). Its local equivalence to `CNOT` is the bridge to the standard decomposition, $(I \otimes H)\,\text{CNOT}\,(I \otimes H) = \text{CZ}$. Build `CNOT` in controlled-X block form.

```wl
#| eval: false
CNOT = ArrayFlatten[{{IdentityMatrix[2], 0 IdentityMatrix[2]}, {0 IdentityMatrix[2], sx}}];
```

Take the Hadamard.

```wl
#| eval: false
H1 = HadamardMatrix[2];
```

Conjugate `CNOT` by a Hadamard on the target and subtract `CZ`: the result is the zero matrix.

```wl
#| eval: false
Chop[KroneckerProduct[IdentityMatrix[2], H1] . CNOT . KroneckerProduct[IdentityMatrix[2], H1] - CZ]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-025.wxf
#| style: Output
```

### Putting it together: a circuit from the native set

The two theorems now compose into a recipe for any circuit on any number of qubits: decompose the target $U \in SU(2^n)$ into single-qubit gates and `CNOT`s (Barenco), realize each `CNOT` as `cz` conjugated by Hadamards (the cell above), and realize every single-qubit gate, Hadamard included, as an `RZ - SX - RZ - SX - RZ` sandwich (the Euler cell). Every step is now a native `sx`, `rz`, or `cz`. To make this concrete rather than asserted, build a genuine two-qubit circuit, `SWAP`, from nothing but the native set.

Pad single-qubit operators into the two-qubit space with the identity.

```wl
#| eval: false
id = IdentityMatrix[2];
```

A native Hadamard is one `RZ - SX - RZ` sandwich (Hadamard up to global phase).

```wl
#| eval: false
Hnat = RZ[Pi/2] . SX . RZ[Pi/2];
```

`CNOT` $1 \to 2$ is `cz` between Hadamards on the target.

```wl
#| eval: false
CNOT12 = KroneckerProduct[id, Hnat] . CZ . KroneckerProduct[id, Hnat];
```

`CNOT` $2 \to 1$ is the mirrored conjugation, Hadamards on the control.

```wl
#| eval: false
CNOT21 = KroneckerProduct[Hnat, id] . CZ . KroneckerProduct[Hnat, id];
```

`SWAP` is three alternating `CNOT`s, $\text{SWAP} = \text{CNOT}_{12}\,\text{CNOT}_{21}\,\text{CNOT}_{12}$.

```wl
#| eval: false
SWAPnat = CNOT12 . CNOT21 . CNOT12;
```

The target `SWAP` is the Pauli sum $\tfrac12(\mathbb{1}\otimes\mathbb{1} + X\otimes X + Y\otimes Y + Z\otimes Z)$.

```wl
#| eval: false
SWAP = (1/2) Sum[KroneckerProduct[PauliMatrix[k], PauliMatrix[k]], {k, 0, 3}];
```

The native Hadamard matches its target up to global phase.

```wl
#| eval: false
gf[Hnat, H1]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-032.wxf
#| style: Output
```

The native `CNOT` matches.

```wl
#| eval: false
gf[CNOT12, CNOT]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-033.wxf
#| style: Output
```

The native `SWAP` matches.

```wl
#| eval: false
gf[SWAPnat, SWAP]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-034.wxf
#| style: Output
```

All three fidelities are $1$. `SWAP` is a sharp example to end on, because it sits right on the distinction this section turned on. The gate itself creates **no** entanglement (it just exchanges the two qubits, $|\psi\rangle|\phi\rangle \to |\phi\rangle|\psi\rangle$, product to product, so its own entangling power is zero), yet it is non-local and cannot be built from single-qubit gates alone. The three intermediate `CNOT`s, each an entangling `cz` in disguise, are where the entanglement is created and then undone. So `SWAP` is a non-trivial two-qubit gate assembled entirely from entanglers, and it is still just a finite word in `{sx, rz, cz}`. The same construction scales: any Barenco decomposition is a longer word in the same three letters.

All conditions hold: the generators span $\mathfrak{su}(2)$ (rank $3$), `rz` is continuous so the single-qubit coverage is exact rather than merely dense, and `cz` entangles $|{+}{+}\rangle$ to concurrence $1$. By the reduction-plus-Brylinski argument, `{x, sx, rz, cz}` therefore generates every gate on every number of qubits. (`x` is redundant for universality, equal to $\text{SX}^2$ up to phase, but kept native because a hardware $\pi$ pulse beats two $\pi/2$ pulses on fidelity.)

The rest of the note drops from this group-theory level down to the pulses: each native gate is one $\hat H(t)$ whose time evolution *is* its factor in the decomposition above.

## The one closed-form backbone

From the on-resonance rotating-frame Hamiltonian, with a drive-frame phase $\varphi$ (rotation axis $\hat n_\varphi = \cos\varphi\,\hat\sigma_x + \sin\varphi\,\hat\sigma_y$), the propagator over a pulse of duration $T$ is

$$
\hat U(T) = \mathcal{T}\exp\left[-\frac{i}{\hbar}\int_0^T \hat H_{\text{rot}}(t)\,dt\right]
\;\xrightarrow[\;\Delta_Q = 0\;]{}\;
\exp\left[-\frac{i}{2}\,\Theta\,\hat n_\varphi\right], \qquad \Theta = \int_0^T \Omega(t)\,dt .
$$

The pulse **area** $\Theta$ is the rotation angle; the frame phase $\varphi$ is the axis. On resonance the integrand commutes with itself at different times, so the time-ordering $\mathcal{T}$ is trivial and the integral is exact. $\Theta = \pi$ gives `x`; $\Theta = \pi/2$ gives `sx`; a frame change with no pulse gives `rz`; a flux pulse on the two-qubit manifold gives `cz`. Each native-gate section below is one instance of this backbone.

To check a pulse against its gate we compute the **propagator** $\hat U(t)$ itself, not the image of one state. With $\hbar = 1$ the propagator obeys the operator Schrödinger equation, a linear matrix ODE with the identity as initial value,

$$
\dot{\hat U}(t) = -\,i\,\hat H(t)\,\hat U(t), \qquad \hat U(0) = \mathbb{1},
$$

whose solution is the *fundamental matrix* of the system: column $k$ is the evolution of basis state $|k\rangle$, so the whole matrix is the gate. This is an ordinary differential equation, so it is solved with the built-in Wolfram Language ODE solvers directly, with no quantum-specific machinery: [DSolve](paclet:ref/DSolve) integrates it in closed form when $\hat H$ is constant, and [NDSolve](paclet:ref/NDSolve) integrates it numerically when $\hat H(t)$ depends on time. Both accept a matrix-valued dependent variable, with the dimension read from the identity initial condition.

`Usym[H]` returns the exact closed-form $\hat U(t)$ from [DSolve](paclet:ref/DSolve) for a constant generator $H$ (equivalently $e^{-i H t}$).

```wl
#| eval: false
Usym[H_] := Module[{u, d = Length[H]}, u[t] /. First @ DSolve[{u'[t] == -I H . u[t], u[0] == IdentityMatrix[d]}, u[t] \[Element] Matrices[{d, d}], t]];
```

`Uprop[H, T]` solves the matrix ODE numerically with [NDSolve](paclet:ref/NDSolve), reads the fundamental-matrix [InterpolatingFunction](paclet:ref/InterpolatingFunction) at $t = T$, and `Chop`s the rounding dust.

```wl
#| eval: false
Uprop[H_, T_] := Module[{u, d = Length[H], fs}, fs = u /. First @ NDSolve[{u'[t] == -I H . u[t], u[0] == IdentityMatrix[d]}, u, {t, 0, T}]; Chop[fs[T]]];
```

Both take a plain Hamiltonian matrix and return a plain matrix. (`gf`, the phase-blind gate fidelity, is the one defined in the preamble above.)

## rz: the virtual Z gate

`rz` is different in kind from the other three: it plays **no pulse and consumes no time**. It is a relabelling of the rotating frame, not an evolution under a Hamiltonian. This is the one case where "integrate an $\hat H(t)$" needs careful framing, and the framing is the point.

In QUALink the `"Phase" -> λ` sequence item advances the rotating frame by $\lambda$, so the following drive pulse lands on an axis rotated by $\lambda$ about $\hat z$: no pulse is played and no time elapses, only the element's phase reference moves.

```wl
#| eval: false
QUAProgram["Qubit" -> {fXY, drivePulse, {t, 0, T}}, "Resonator" -> fRR, "Sequence" -> {"Phase" -> λ, "drive", "Readout"}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-037.wxf
#| style: Output
```

### A phase is a choice of rotation axis

A transmon is driven and read in a frame rotating at the drive carrier $\omega_d$. In that frame a drive pulse with carrier phase $\varphi$ rotates the qubit about the equatorial axis $\hat n_\varphi = \cos\varphi\,\hat\sigma_x + \sin\varphi\,\hat\sigma_y$. The phase is not a detail of the waveform: it *is* the choice of rotation axis. Define a $\pi/2$ pulse at carrier phase $\varphi$.

```wl
#| eval: false
Upulse[phi_] := MatrixExp[-I (Pi/4) (Cos[phi] sx + Sin[phi] sy)];
```

Subtract the conjugated form $\operatorname{RZ}(\varphi)\,\text{SX}\,\operatorname{RZ}(-\varphi)$ at a representative phase: the difference is the zero matrix.

```wl
#| eval: false
Chop[(Upulse[phi] - RZ[phi] . SX . RZ[-phi]) /. phi -> 0.7]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-039.wxf
#| style: Output
```

The fidelity confirms the identity.

```wl
#| eval: false
gf[Upulse[0.7], RZ[0.7] . SX . RZ[-0.7]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-040.wxf
#| style: Output
```

So "advance the carrier phase of all subsequent pulses by $\lambda$" is identical to "conjugate everything that follows by $\operatorname{RZ}(\lambda)$".

### Why the relabelling is an exact, free RZ(λ)

A virtual `rz(λ)` is implemented by adding $\lambda$ to the phase accumulator of that element on the controller, so every later pulse is emitted at carrier phase $\varphi + \lambda$. That this equals inserting an ideal $\operatorname{RZ}(\lambda)$ into the timeline follows from one commutation identity: $\operatorname{RZ}(\lambda)\,U(\varphi) - U(\varphi + \lambda)\,\operatorname{RZ}(\lambda)$ vanishes.

```wl
#| eval: false
Chop[(RZ[l] . Upulse[phi] - Upulse[phi + l] . RZ[l]) /. {l -> 0.9, phi -> 0.3}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-041.wxf
#| style: Output
```

This says $\operatorname{RZ}(\lambda)\,U(\varphi) = U(\varphi + \lambda)\,\operatorname{RZ}(\lambda)$. Read right to left: advancing every subsequent pulse's phase by $\lambda$ is exactly the same operator as performing an ideal $\operatorname{RZ}(\lambda)$ first and then leaving the pulses alone. The $\operatorname{RZ}(\lambda)$ commutes all the way to the end of the timeline, where it meets the readout. Since readout is in the Z basis, a trailing Z rotation only multiplies basis states by phases that the measurement modulus erases: it cannot change any outcome probability. The virtual gate is therefore **not an approximation**. It is exact, takes zero time, and injects no control noise, which is precisely why Arbel reports `rz` as duration 0, error 0.

### What the propagator cell shows

A frame relabelling is a passive change of basis, a gauge choice. No Hamiltonian acts and no clock advances, so there is literally no $\hat H(t)$ to integrate for this gate. To *exhibit the same propagator* by integrating an ODE (which needs some generator to integrate), use the **dynamical** way one would realize a Z rotation if virtual `rz` did not exist: detune the qubit by $\Delta$ for a time $T$ with $\Delta T = \lambda$, evolving under $\hat H = \frac{\hbar}{2}(\lambda/T)\,\hat\sigma_z$. This constant generator integrates to

$$
\hat U_{\text{rz}}(\lambda) = \exp\left[-\frac{i}{2}\,\lambda\,\hat\sigma_z\right] = \operatorname{diag}\!\left(e^{-i\lambda/2},\, e^{+i\lambda/2}\right),
$$

the identical unitary the virtual frame change implements. Pick $\lambda = \pi/2$.

```wl
#| eval: false
lam = Pi/2;
```

The constant detuning generator is $\tfrac{\lambda}{2}\hat\sigma_z$.

```wl
#| eval: false
HZ = (lam/2) sz;
```

Its closed-form propagator at $t = 1$, from [DSolve](paclet:ref/DSolve), is $\operatorname{diag}(e^{-i\pi/4}, e^{+i\pi/4})$.

```wl
#| eval: false
FullSimplify[Usym[HZ] /. t -> 1]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-044.wxf
#| style: Output
```

Its fidelity to the ideal $\operatorname{RZ}(\pi/2)$ is $1$, exact and symbolic.

```wl
#| eval: false
gf[Usym[HZ] /. t -> 1, DiagonalMatrix[{Exp[-I lam/2], Exp[I lam/2]}]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-045.wxf
#| style: Output
```

The distinction is the whole point: the `Usym` cell verifies the **gate**, not the **mechanism**, because the mechanism is frame bookkeeping, not dynamics; hardware reaches the same unitary for free, in zero time. QUALink lowers `"Phase" -> λ` to a zero-duration advance of the element's frame by $\lambda$, no pulse and no clock cycles.

## x: the pi pulse

A resonant drive pulse of area $\Theta = \pi$ on the `xy` line, at phase $\varphi = 0$, is the `x` gate. With `"Hardware" -> conn` the calibrated `x180` envelope satisfies $\int_0^T \Omega\,dt = \pi$, and the program lowers to an IR that plays the pulse, aligns the lines, reads out, and stores the result.

```wl
#| eval: false
QUAProgram["Qubit" -> {fXY, x180Envelope, {t, 0, T}}, "Resonator" -> fRR, "Averages" -> 1, "Sequence" -> {"x180", "Readout"}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-046.wxf
#| style: Output
```

A time-dependent raised-cosine envelope of area $\pi$, $\Omega(t) = \pi\,(1 - \cos 2\pi t)$ on $t \in [0, 1]$, gives $\hat H(t) = \frac{\hbar}{2}\Omega(t)\,\hat\sigma_x$ and the closed form

$$
\hat U_{\text{x}} = \exp\left[-\frac{i}{2}\,\pi\,\hat\sigma_x\right] = -i\,\hat\sigma_x \equiv X .
$$

Define the raised-cosine envelope.

```wl
#| eval: false
omX[t_] := Pi (1 - Cos[2 Pi t]);
```

The drive Hamiltonian is $\tfrac12\Omega(t)\hat\sigma_x$.

```wl
#| eval: false
HX = (1/2) omX[t] sx;
```

Integrate that time-dependent Hamiltonian with `Uprop` and read the propagator at the end of the pulse.

```wl
#| eval: false
UX = Uprop[HX, 1];
```

The pulse area is exactly $\pi$.

```wl
#| eval: false
Integrate[omX[t], {t, 0, 1}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-050.wxf
#| style: Output
```

The propagator is $-i\sigma_x$.

```wl
#| eval: false
UX
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-051.wxf
#| style: Output
```

The fidelity to `X` is essentially $1$: the propagator of the integrated time-dependent Hamiltonian *is* the `x` gate.

```wl
#| eval: false
gf[UX, sx]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-052.wxf
#| style: Output
```

Why the pulse is shaped rather than square: a transmon leaks to $|2\rangle$, and the native `x`/`sx` add a quadrature term $\Omega_Q(t) = -\dot\Omega_I(t)/\alpha$ ($\alpha$ the anharmonicity) that cancels the leading $|1\rangle \to |2\rangle$ excitation. This is DRAG; QUALink synthesizes exactly this shape, and the two-level closed form above is its computational-subspace projection. The verification section below drops the two-level idealization and integrates the *three-level* master equation with TransmonLab's [TransmonPhysics](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonPhysics) (the Duffing model), confirming the pulse lands the gate with the $|2\rangle$ leakage left at the $10^{-3}$ level, and finding the leakage-optimal DRAG coefficient by minimizing it rather than assuming a value.

## sx: the sqrt(X) gate

The same resonant DRAG pulse at half the area, $\Theta = \pi/2$, is `sx`.

```wl
#| eval: false
QUAProgram["Qubit" -> {fXY, x90Envelope, {t, 0, T}}, "Resonator" -> fRR, "Averages" -> 1, "Sequence" -> {"x90", "Readout"}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-053.wxf
#| style: Output
```

With $\Omega(t) = \frac{\pi}{2}(1 - \cos 2\pi t)$, area $\pi/2$, the closed form is

$$
\hat U_{\text{sx}} = \exp\left[-\frac{i}{2}\cdot\frac{\pi}{2}\,\hat\sigma_x\right] = \frac{1}{\sqrt{2}}\begin{pmatrix} 1 & -i \\ -i & 1 \end{pmatrix} = \sqrt{X} .
$$

Define the half-area envelope.

```wl
#| eval: false
omS[t_] := (Pi/2) (1 - Cos[2 Pi t]);
```

Its drive Hamiltonian.

```wl
#| eval: false
HS = (1/2) omS[t] sx;
```

Integrate to the propagator at the end of the pulse.

```wl
#| eval: false
US = Uprop[HS, 1];
```

The area is exactly $\pi/2$.

```wl
#| eval: false
Integrate[omS[t], {t, 0, 1}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-057.wxf
#| style: Output
```

The propagator is $e^{-i\pi\sigma_x/4} = \sqrt{X}$.

```wl
#| eval: false
US
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-058.wxf
#| style: Output
```

The fidelity to $\sqrt{X}$ is essentially $1$.

```wl
#| eval: false
gf[US, SX]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-059.wxf
#| style: Output
```

With virtual `rz` this is the workhorse: every single-qubit gate is the `RZ - SX - RZ - SX - RZ` sandwich of the universality section, built from this one calibrated pulse plus zero-cost frame changes.

## cz: the conditional-phase gate

`cz` is the one native gate whose Hamiltonian is genuinely two-body, so it is worth deriving where its generator comes from rather than asserting a block. A baseband flux pulse on one qubit's `z` line is the native two-qubit gate, calibrated over Arbel's connected pairs, read live from its contract surface (`qm["CouplingMap"]`) and drifting on recalibration. The subsections below specialize the three-level model above to the two-transmon pair, reduce it to the relevant $2 \times 2$ block by stating each approximation, and then integrate that block into the gate, exactly as the single-qubit sections did.

### Two coupled transmons, and what $|02\rangle$ means

Specialize the three-level lattice Hamiltonian established above to the two transmons of a connected pair. Each carries the bare Duffing Hamiltonian $\hat H_0^{(j)} = \operatorname{diag}(0,\, \omega_j,\, 2\omega_j + \alpha_j)$, with the $|1\rangle \to |2\rangle$ transition sitting *lower* than $|0\rangle \to |1\rangle$ by the anharmonicity $\alpha_j < 0$, and the shared coupler adds the excitation-conserving exchange $\hat H_c = g(\hat b_1^\dagger \hat b_2 + \hat b_2^\dagger \hat b_1)$. The pair Hamiltonian on the nine-dimensional joint space (three levels each) is

$$
\hat H = \hat H_0^{(1)} + \hat H_0^{(2)} + \hat H_c .
$$

Write a joint state $|n_1 n_2\rangle$ for $n_1$ excitations on transmon 1 and $n_2$ on transmon 2. The **computational subspace** is the four states with $n_j \in \{0, 1\}$; the state $|02\rangle$ is *non-computational*, transmon 2 promoted to its **second excited state**, and it is this leakage level that does the work.

The whole gate turns on the one matrix element the facts section flagged, the $\sqrt{2}$ on the $|1\rangle \to |2\rangle$ rung. Build the two-transmon operators and read it off. The three-level lowering operator is the $\hat b_j$ of the facts section, $\sqrt{n}$ on its superdiagonal.

```wl
#| eval: false
bb = DiagonalMatrix[Sqrt[Range[2]], 1];
```

The three-level identity pads the single-transmon operators into the joint space.

```wl
#| eval: false
id3 = IdentityMatrix[3];
```

The lowering operator on transmon 1.

```wl
#| eval: false
b1 = KroneckerProduct[bb, id3];
```

The lowering operator on transmon 2.

```wl
#| eval: false
b2 = KroneckerProduct[id3, bb];
```

The exchange coupling $\hat H_c$.

```wl
#| eval: false
Hc = g (ConjugateTranspose[b1] . b2 + ConjugateTranspose[b2] . b1);
```

A helper indexes $|m n\rangle$ in the 9-dimensional space.

```wl
#| eval: false
idx[m_, n_] := 3 m + n + 1;
```

The key matrix element $\langle 02|\hat H_c|11\rangle$: acting with $\hat b_1$ on $|11\rangle$ lowers transmon 1, then $\hat b_2^\dagger$ raises transmon 2 from one to two quanta with a $\sqrt2$, so the element is $\sqrt2\,g$.

```wl
#| eval: false
Hc[[idx[0, 2], idx[1, 1]]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-066.wxf
#| style: Output
```

The other leakage partner $|20\rangle$ couples to $|11\rangle$ at the same enhanced strength.

```wl
#| eval: false
Hc[[idx[2, 0], idx[1, 1]]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-067.wxf
#| style: Output
```

The single-excitation pair $|01\rangle, |10\rangle$ couples only at the plain $g$ (the $\sqrt1$ factor, no enhancement).

```wl
#| eval: false
Hc[[idx[0, 1], idx[1, 0]]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-068.wxf
#| style: Output
```

So $|11\rangle$ couples to **both** leakage partners at strength $\sqrt2\,g$, while the single-excitation pair couples only at $g$, and $|00\rangle$ couples to nothing. Of the four computational states, **only $|11\rangle$ has a partner in the leakage manifold to repel from**, the asymmetry that makes the phase conditional.

### Flux tuning, the avoided crossing, and the 2x2 reduction

The exchange $\hat H_c$ conserves the total excitation number $N = n_1 + n_2$, so it never mixes states of different $N$: $N=0$ holds $\{|00\rangle\}$, $N=1$ holds $\{|01\rangle, |10\rangle\}$, and $N=2$ holds $\{|11\rangle, |02\rangle, |20\rangle\}$. The conditional phase lives entirely in the $N=2$ manifold. One transmon is flux-tunable: a flux pulse shifts $\omega_2(\Phi(t))$, hence the energies of the states containing it.

The identity on the 9-dimensional space.

```wl
#| eval: false
id9 = IdentityMatrix[9];
```

The number operator of transmon 1.

```wl
#| eval: false
nn1 = ConjugateTranspose[b1] . b1;
```

The number operator of transmon 2.

```wl
#| eval: false
nn2 = ConjugateTranspose[b2] . b2;
```

The bare Duffing Hamiltonian $\hat H_0$.

```wl
#| eval: false
H0 = w1 nn1 + w2 nn2 + (a1/2) nn1 . (nn1 - id9) + (a2/2) nn2 . (nn2 - id9);
```

Add the exchange coupling to form the full $\hat H$.

```wl
#| eval: false
H = H0 + Hc;
```

The reference energy $E_{02}$, from which the block is measured.

```wl
#| eval: false
E02 = H[[idx[0, 2], idx[0, 2]]];
```

The $\{|11\rangle, |02\rangle\}$ block, with energies measured from $E_{02}$.

```wl
#| eval: false
block = H[[{idx[1, 1], idx[0, 2]}, {idx[1, 1], idx[0, 2]}]] - E02 IdentityMatrix[2];
```

The detuning is $\delta = E_{11} - E_{02} = \omega_1 - \omega_2 - \alpha_2$.

```wl
#| eval: false
Simplify[H[[idx[1, 1], idx[1, 1]]] - E02]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-076.wxf
#| style: Output
```

The reduced block matches the asserted form, off-diagonal $\sqrt2\,g$.

```wl
#| eval: false
Simplify[block]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-077.wxf
#| style: Output
```

So the block is

$$
\hat H_{\{11,02\}}(t) = \begin{pmatrix} \delta(t) & \sqrt{2}\,g \\ \sqrt{2}\,g & 0 \end{pmatrix},
$$

now derived rather than asserted. The flux makes $\delta = \delta(t)$ time-dependent and sweeps the pair through the avoided crossing at $\delta = 0$. The $2 \times 2$ reduction rests on three stated approximations: (i) keep three levels per transmon and drop $|3\rangle$ and higher; (ii) the RWA on $\hat H_c$ above; and (iii) drop $|20\rangle$, off-resonant during the pulse because the transmons are detuned. The single-excitation states $|01\rangle, |10\rangle$ are kept off-resonant too, so they collect only dynamical phases that single-qubit virtual `rz` frames absorb; $|00\rangle$ is inert.

### The diabatic CZ

At resonance the block is purely off-diagonal, $\hat H_{\{11,02\}}(\delta=0) = \sqrt{2}\,g\,\hat\sigma_x$, an exchange that drives $|11\rangle \leftrightarrow |02\rangle$ at Rabi frequency $\sqrt{2}\,g$. Holding $\delta = 0$ for one **full** period $T = \pi/(\sqrt{2}\,g)$ takes the population out of $|11\rangle$ and all the way back, but with the half-turn sign of a $2\pi$ spinor rotation:

$$
\hat U_{\{11,02\}}(T) = \exp\!\left[-i\,\sqrt{2}\,g\,\hat\sigma_x\,T\right] = \exp[-i\pi\hat\sigma_x] = -\mathbb{1}
\;\Rightarrow\;
\hat U_{\text{cz}} = \operatorname{diag}(1, 1, 1, -1).
$$

Pick a coupling strength. The value is arbitrary: the resonant-block gate is $\exp[-i\pi\hat\sigma_x] = -\mathbb 1$ for *any* $g$, with only the duration $T = \pi/(\sqrt2 g)$ depending on it. No device number is fixed here; `gc` is a model coupling that sets the timescale and divides out of the gate.

```wl
#| eval: false
gc = 0.02;
```

The full-period duration at $\delta = 0$ is $T = \pi/(\sqrt2 g)$.

```wl
#| eval: false
tau = Pi/(Sqrt[2] gc);
```

The resonant block is $\sqrt2 g\,\hat\sigma_x$.

```wl
#| eval: false
Hblk = Sqrt[2] gc sx;
```

Integrate the block over one full period with `Uprop`.

```wl
#| eval: false
Ublk = Uprop[Hblk, tau];
```

The amplitude to remain in $|11\rangle$ is the $(1,1)$ entry of the block propagator.

```wl
#| eval: false
U11 = Ublk[[1, 1]];
```

Lift that surviving amplitude into the two-qubit gate and compare to `CZ`: the fidelity is $1$.

```wl
#| eval: false
gf[DiagonalMatrix[{1, 1, 1, U11}], DiagonalMatrix[{1, 1, 1, -1}]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-083.wxf
#| style: Output
```

The block propagator `Ublk` is $-\mathbb{1}_2$, so the amplitude `U11` to stay in $|11\rangle$ is $-1$ (conditional phase $\pi$), and only $|11\rangle$ acquires the $-1$. `cz` follows the same principle as the single-qubit gates: a Hamiltonian integrated over a timeline yields a target phase at the final instant, but here the generator is two-body and the phase is *conditional*.

A caveat on *which* mechanism this is, because two physically distinct CZ schemes both live at this avoided crossing and they should not be blurred together. The square pulse above is the **diabatic** (resonant) gate: park exactly at $\delta = 0$, drive a *full* population swap $|11\rangle \to |02\rangle \to |11\rangle$, and collect the $-1$ as the $2\pi$ spinor sign on the way back. The population genuinely leaves the computational manifold mid-pulse and returns. Real Arbel instead uses the **adiabatic** scheme: a shaped, net-zero flux ramp that approaches the crossing without reaching it, so $|11\rangle$ *stays* on its own eigenstate (the branch adiabatically connected to bare $|11\rangle$) and accumulates the **extra** phase $\int (E_{|11\rangle} - E_{11}^{(0)})\,dt$ by which the avoided crossing repels it, tuned to $\pi$, with the population ideally never leaving $\{|11\rangle\}$. The two share the energy-level picture and the target phase $\pi$, but they are opposite limits, not the same trajectory at different speeds. This note derives the diabatic gate deliberately, because it is the one with an *exact closed form* and so serves as a clean Wolfram Language oracle; the adiabatic phase-integral condition is the analytic check for the shaped pulse hardware actually plays, and a fully numerical $\delta(t)$ trajectory would be integrated with `NDSolve` exactly as the single-qubit pulses were.

QUALink emits this as a played flux pulse on the `z` line, declared `"Coupler" -> {0, fluxSpec}` (distinct from a static DC bias and from a drive, which needs a nonzero frequency). Its trajectory is sampled amplitude-preserving, a sequence `Play` targets it by name, and an explicit `Align` brackets it.

```wl
#| eval: false
QUAProgram["Q1" -> {f1, x180, {t, 0, 40}}, "Q2" -> {f2, x180, {t, 0, 40}}, "Coupler" -> {0, ConstantArray[fluxAmp, Round[T]]}, "Resonator" -> fRR, "Sequence" -> {"Align", "Play" -> "Coupler", "Align", "Readout"}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-084.wxf
#| style: Output
```

This synchronizes the target, control, coupler, and resonator to a common instant, plays the flux trajectory on the coupler's `z` line, synchronizes again, and reads out, with the two `"Align"` items bracketing the flux pulse so it lands while the qubits idle. The trajectory itself is the flux sample list the `"Coupler"` element plays: the minimal diabatic choice is a flat square held for one coupling period, $T = \pi/(\sqrt{2}\,g)$ at $\delta = 0$, while a shaped pulse uses any $\delta(t)$ for which the $|11\rangle$ branch accumulates the conditional phase $\int (E_{|11\rangle} - E_{11}^{(0)})\,dt = \pi$.

## Verifying the native gates: the realistic device and the readout

The closed-form oracle proved each pulse *is* its gate in the ideal two-level (single-qubit) or two-transmon (`cz`) model. Two device questions remain, and both are physics, not group theory. First: does the *realistic* device, a weakly anharmonic multilevel transmon with finite $T_1$, $T_2$, and a dispersive cavity readout, still land the gate, or does leakage and decoherence pull it off? Second: Arbel returns neither a unitary nor a process matrix, only demodulated $(I, Q)$ from [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch), so how does a cloud of shots become a gate number?

Both are answered with the [TransmonLab](paclet:WolframQuantumComputation/TransmonLab/guide/TransmonLab) paclet, which owns the qubit-physics and readout-tomography side of the [QUALink and TransmonLab](paclet:WolframQuantumComputation/QUALink/tutorial/QUALinkAndTransmonLab) split: QUALink compiles and emits the pulse, TransmonLab models the qubit's response and inverts the readout. We answer both questions first **fully offline**, against a known model with no device in the loop, then run the *identical* `IQAnalysis` pipeline live on Arbel.

> **This single-qubit state-fidelity check is deliberately light, and is not a rigorous gate metric.** It compares the *output state* a gate produces against the theoretical output for a few informative inputs (single-qubit state tomography to state fidelity). That catches gross errors and gives a number, but it is sensitive to state-preparation-and-measurement (SPAM) error and probes only a handful of inputs, so it overstates the gate when SPAM is poor and cannot certify an average error rate. A **full** characterization uses one of the conventional rigorous tools: **interleaved randomized benchmarking** (a SPAM-robust average gate fidelity, the standard for quoting per-gate error and the metric in which the surface-code threshold $F > 0.99$ is stated), **quantum process tomography** (the full process matrix and its fidelity to the ideal gate), or **gate-set tomography** (self-consistent and SPAM-free). The light check below is a first-pass sanity test, a stepping stone to those, not a substitute. For `cz` the check is the conventional conditional-phase (Ramsey) measurement, which reads the $\pi$ phase that *defines* the gate directly, plus a leakage check.

### The device, derived not declared

Define the device from its *circuit energies*, the Josephson energy $E_J$ and charging energy $E_C$, not from a frequency literal. [TransmonSystem](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonSystem) diagonalizes the Cooper-pair-box Hamiltonian in the charge basis, so the qubit frequency, anharmonicity, dispersive shift, and critical photon number are all *derived*.

```wl
#| eval: false
sys = TransmonSystem["EJ" -> 15.0*^9, "EC" -> 0.30*^9, "ResonatorFrequency" -> 7.0*^9, "Coupling" -> 80*^6, "CavityLinewidth" -> 1.2*^6, "T1" -> 40*^-6, "T2" -> 30*^-6, "OmegaMax" -> 2 Pi * 120*^6];
```

The spectrum: the $0 \to 1$ frequency, the anharmonicity $\alpha$, and the dispersive shift $\chi$ are read off the diagonalization, never typed.

```wl
#| eval: false
sys["QubitFrequency", "Anharmonicity", "Chi"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-086.wxf
#| style: Output
```

So $\omega_q/2\pi \approx 5.68$ GHz, $\alpha/2\pi \approx -345$ MHz, $\chi/2\pi \approx -1.01$ MHz, all consequences of $E_J/E_C = 50$. The critical photon number $n_{\text{crit}} = \Delta^2/(4g^2)$ is derived too, and the readout below must stay well under it.

```wl
#| eval: false
sys["CriticalPhotonNumber"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-087.wxf
#| style: Output
```

### Leakage, and the best DRAG for this pulse

The two-level closed form for `x` assumed a qubit; the device is a Duffing oscillator whose third level $|2\rangle$ a $\pi$ pulse can excite. A drive resonant with the $0\to1$ transition also drives $1\to2$ off-resonantly (detuned by the anharmonicity $\alpha$), so the pulse leaks population to $|2\rangle$. DRAG (Motzoi et al. 2009) adds a quadrature component proportional to the time-derivative of the in-phase envelope, scaled by a coefficient $\beta$, to cancel the leading $1\to2$ transition. DRAG is **not** a free leakage reduction: $\beta$ has to be tuned, and an arbitrary value can make leakage worse. The right thing is to find the best $\beta$ for the pulse at hand, by integrating the three-level (Duffing) master equation with [TransmonPhysics](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonPhysics) and minimizing the $|2\rangle$ leakage.

A fast 10 ns Gaussian envelope (the in-phase channel; $\beta = 0$ is "no DRAG").

```wl
#| eval: false
gauss = Pulse["Gaussian", 10, "Sigma" -> 2.5];
```

Calibrate the $\pi$ amplitude the way hardware does, a Power-Rabi sweep, here over the multilevel model rather than a guessed analytic value.

```wl
#| eval: false
rabi = TransmonPhysics[sys, PulseSequence[Drive[gauss, "Qubit"]], Sweep["Amplitude", Range[0.4, 0.8, 0.05], "Pulse" -> "Gaussian"], "Model" -> "Duffing", "NLevels" -> 3, "NMax" -> 2, "WithCavity" -> False];
```

The amplitude that maximizes $P(|1\rangle)$ is the $\pi$ amplitude.

```wl
#| eval: false
aPi = First @ Range[0.4, 0.8, 0.05][[Ordering[rabi["Populations"]["1"], -1]]]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-090.wxf
#| style: Output
```

At that amplitude the fast gate lands the inversion.

```wl
#| eval: false
TransmonPhysics[sys, PulseSequence[Drive[Amplitude[aPi] @ gauss, "Qubit"]], "Model" -> "Duffing", "NLevels" -> 3, "NMax" -> 2, "WithCavity" -> False]["Populations"]["1"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-091.wxf
#| style: Output
```

Define the $|2\rangle$ leakage as a function of the DRAG coefficient $\beta$ at that amplitude: a DRAG pulse is the same Gaussian plus $\beta$ times its derivative on the quadrature channel.

```wl
#| eval: false
leak[b_] := First @ TransmonPhysics[sys, PulseSequence[Drive[Amplitude[aPi] @ Pulse["DRAG", 10, "Sigma" -> 2.5, "DRAGBeta" -> b], "Qubit"]], "Model" -> "Duffing", "NLevels" -> 3, "NMax" -> 2, "WithCavity" -> False]["Leakage"];
```

Scan $\beta$ and read the leakage as a function of the DRAG coefficient.

```wl
#| eval: false
Table[{b, leak[b]}, {b, -2, 2, 0.5}]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-093.wxf
#| style: Output
```

The curve is a parabola whose minimum sits at $\beta \approx 0$: the leakage-optimal DRAG for this pulse is the bare Gaussian. Compare the optimum to the naive choice $\beta = 1$.

```wl
#| eval: false
{leak[0.], leak[1.]}
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-094.wxf
#| style: Output
```

So $\beta = 1$ is a factor $1.4$ **worse** than $\beta = 0$, not better. This is the honest answer to "find the best DRAG for this pulse": the optimal coefficient is $\beta \approx 0$, because the anharmonicity $\alpha/2\pi = -345$ MHz sits far above the 10 ns pulse's bandwidth ($\sim 50$ MHz). The first-order $1\to2$ leakage that DRAG cancels is already adiabatically small (here $\approx 9\times10^{-4}$), so adding any quadrature only perturbs the higher-order residual upward. DRAG earns its keep when the gate is pushed shorter, toward $1/|\alpha| \approx 0.5$ ns, where the coherent $1\to2$ drive dominates the leakage; that is exactly why a device calibration carries a per-device DRAG coefficient, fit in this same minimize-the-leakage loop, rather than a fixed number. The gate lands at $P(|1\rangle) \approx 0.976$ with leakage at the $10^{-3}$ level, well within the two-level oracle's validity. The same `TransmonPhysics` call carries the richer `"Dispersive"` and `"JaynesCummings"` models, the `"AdditionalEquations"` hook, and the `"ChebyshevNodes"` sweep acceleration; see [QUALink and TransmonLab](paclet:WolframQuantumComputation/QUALink/tutorial/QUALinkAndTransmonLab).

### Single-shot dispersive readout, from the cavity

Arbel reads the qubit by the dispersive pull it puts on a cavity: in $|0\rangle$ versus $|1\rangle$ the cavity rings up to two different coherent states, two blobs in the $(I, Q)$ plane. [DispersiveReadout](paclet:WolframQuantumComputation/TransmonLab/ref/DispersiveReadout) solves the cavity ring-up ODEs and returns the pointer-state geometry, so the IQ blob separation and noise are *derived from physics*, not hand-tuned. Use a flat readout pulse.

```wl
#| eval: false
ro = Pulse["Square", 2000];
```

```wl
#| eval: false
dr = DispersiveReadout[sys, ro];
```

The steady-state pointer separation $|\alpha_0 - \alpha_1|$ sets the signal-to-noise of a single shot.

```wl
#| eval: false
dr["SNR"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-097.wxf
#| style: Output
```

### From three IQ clouds to a gate fidelity: state tomography

[IQAnalysis](paclet:WolframQuantumComputation/TransmonLab/ref/IQAnalysis) is TransmonLab's full state-tomography engine. Given single-shot $(I, Q)$ clouds in the $X$, $Y$, $Z$ measurement bases it fits the two blobs per basis, reads the discrimination axis and assignment errors from the blob geometry (no separate calibration run), and returns the Bloch vector, the maximum-likelihood density matrix, the fidelity to a target state, and a Bayesian posterior over the Bloch ball. To exercise it offline against a *known* ground truth, generate physics-grounded synthetic shots with [IQSyntheticData](paclet:WolframQuantumComputation/TransmonLab/ref/IQSyntheticData), whose blob separation, SNR, and $T_1$-decay-during-readout are all taken from `sys` and `dr`. This is the principled version of "decorate the blob centers with noise": the noise comes from the cavity ring-up and the relaxation rate, not from a knob.

The ideal output of `sx` on $|0\rangle$ is $\sqrt{X}|0\rangle = (|0\rangle - i|1\rangle)/\sqrt2$, the $-\hat y$ pole.

```wl
#| eval: false
psiSX = MatrixExp[-I (Pi/4) PauliMatrix[1]] . {1, 0}
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-098.wxf
#| style: Output
```

Draw 4000 single-shot tomography sets for that prepared state, with the readout noise model derived from `sys` and `dr`.

```wl
#| eval: false
synSX = IQSyntheticData[{0, -1, 0}, sys, dr, "NShots" -> 4000, "RandomSeed" -> 7];
```

Run the full tomography against the ideal target. This single call is the *same* one the hardware section makes; only the data source differs.

```wl
#| eval: false
anaSX = IQAnalysis[synSX, "TargetState" -> psiSX];
```

The reconstructed Bloch vector sits at the $-\hat y$ pole, where the ideal $\sqrt{X}|0\rangle$ lives.

```wl
#| eval: false
anaSX["BlochVector"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-101.wxf
#| style: Output
```

The state fidelity to the ideal output, the light gate number.

```wl
#| eval: false
anaSX["FidelityToTarget"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-102.wxf
#| style: Output
```

The Bayesian posterior gives each component as a mean with a credible interval, the shot-noise error bar on the reconstruction (the posterior is rejection-sampled, so the means jitter at the interval scale run to run; the $\pm 0.016$-ish error bars are the stable read).

```wl
#| eval: false
anaSX["BlochVectorAround"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-103.wxf
#| style: Output
```

Render the posterior cloud on the Bloch sphere with [IQBlochSpherePlot](paclet:WolframQuantumComputation/TransmonLab/ref/IQBlochSpherePlot).

```wl
#| eval: false
IQBlochSpherePlot[anaSX]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-104.wxf
#| style: Output
```

The fidelity $F \approx 0.95$ falls short of $1$ not because the gate is bad (the input Bloch vector was the *ideal* $-\hat y$) but because of readout SPAM: the per-basis assignment fidelity is lowest in the basis that lands a blob on the readout axis.

```wl
#| eval: false
anaSX["AssignmentFidelity"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-105.wxf
#| style: Output
```

The $Y$-basis assignment fidelity of $\approx 0.88$ is exactly the SPAM ceiling that caps this light check. That is the whole point of the admonition above: a state-fidelity number reports the readout as much as the gate, which is why interleaved RB or process tomography is the rigorous metric. The `x` gate, whose ideal output is $X|0\rangle = -\hat z$, runs through the identical pipeline.

```wl
#| eval: false
anaX = IQAnalysis[IQSyntheticData[{0, 0, -1}, sys, dr, "NShots" -> 4000, "RandomSeed" -> 11], "TargetState" -> PauliMatrix[1] . {1, 0}];
```

```wl
#| eval: false
anaX["FidelityToTarget"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-107.wxf
#| style: Output
```

### Reading the readout itself

[ReadoutInference](paclet:WolframQuantumComputation/TransmonLab/ref/ReadoutInference) runs the pipeline backward: from the tomography of a known $|0\rangle$ preparation plus the system parameters, it infers the readout chain, the measurement efficiency $\eta$, the photon number $\bar n$, the dispersive optimality $\chi/\kappa$, the single-shot fidelity ceiling, and the residual thermal population. Tomograph a ground-state preparation.

```wl
#| eval: false
anaG = IQAnalysis[IQSyntheticData[{0, 0, 1}, sys, dr, "NShots" -> 4000, "RandomSeed" -> 3]];
```

Infer the readout physics, matching the inference window to the readout pulse.

```wl
#| eval: false
ri = ReadoutInference[anaG, sys, "ReadoutDuration" -> dr["ReadoutDuration"]];
```

The dispersive optimality $\chi/\kappa$, the inferred photon number, and the residual thermal population.

```wl
#| eval: false
{ri["ChiOverKappa"], ri["ReadoutPhotonNumber"], ri["ThermalPopulation"]}
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-110.wxf
#| style: Output
```

So $\chi/\kappa \approx 0.84$ (the readout is slightly over-coupled relative to the optimal $0.5$), the cavity holds $\bar n \approx 4.5$ photons, comfortably under the $n_{\text{crit}} \approx 68$ at which the dispersive approximation fails, and the thermal population is a cold $\approx 1.7\%$. The single-shot fidelity ceiling and the inferred efficiency complete the picture.

```wl
#| eval: false
{ri["FidelityCeiling"], ri["MeasurementEfficiency"]}
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-111.wxf
#| style: Output
```

The fidelity ceiling near $1$ says the blobs are well separated; the inferred $\eta \approx 0.68$ is the measurement efficiency of the synthetic chain. The whole offline block is a closed loop with no device in it: device model, gate, readout, and tomography, every number a self-consistent check against the model that generated it.

## On Arbel: the same pipeline, live

Now the device. These steps drive live Arbel hardware, so the single-shot numbers vary from run to run; the protocol and its comparison to theory are the deliverable, not any single printout. The crucial change from the offline twin is the *data source*: the `IQAnalysis` call is identical, but the clouds now come from `QUAFetch` instead of `IQSyntheticData`, and every device parameter is **read from the connection**, never typed.

### Connect and read the calibration

Reuse the `qm` cloud connection from the facts section, reopened here so this section runs on its own.

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
```

Pull `qA1`'s calibration so every program runs the device's real frequencies and calibrated DRAG envelope.

```wl
#| eval: false
cal = qm["Calibration", "qA1"];
```

Read the drive frequency, resonator frequency, and calibrated half-pi amplitude from the calibration. These are the `fXY`, `fRR` placeholders of the pulse-derivation cells above, now bound to live values.

```wl
#| eval: false
{xyRF, rrRF, halfPi} = {cal["XYFrequency"], cal["ResonatorFrequency"], cal["XYHalfPiAmplitude"]};
```

Map the logical roles to the physical elements of `qA1`.

```wl
#| eval: false
qubitMap = <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>;
```

Set the number of single-shot repetitions.

```wl
#| eval: false
nAvg = 2000;
```

A placeholder drive window; `"DriveShape" -> "Calibrated"` makes the live build substitute the device's real DRAG shape, so the literal envelope here is never played.

```wl
#| eval: false
x180 = Exp[-(t - 24)^2/200];
```

```wl
#| eval: false
pulseT = {t, 0, 48};
```

### Calibrate the readout from $|0\rangle$ and $|1\rangle$ reference clouds

Every hardware program below waits $100\ \mu s$, a few $T_1$, between shots (`"Thermalization"`), so each shot starts from a relaxed qubit rather than from whatever the previous shot left behind.

Take a single-shot $|0\rangle$ reference cloud (no drive before readout).

```wl
#| eval: false
ground = QUAProgram["Qubit" -> {xyRF, x180, pulseT}, "Resonator" -> rrRF, "Sequence" -> {"Readout"}, "Averages" -> nAvg, "Thermalization" -> 100000, "DriveShape" -> "Calibrated", "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>, "Hardware" -> qm, "QubitMap" -> qubitMap, "Name" -> "readout cal |0>"];
```

Take a single-shot $|1\rangle$ reference cloud (one $\pi$ pulse before readout).

```wl
#| eval: false
excited = QUAProgram["Qubit" -> {xyRF, x180, pulseT}, "Resonator" -> rrRF, "Sequence" -> {"Qubit", "Readout"}, "Averages" -> nAvg, "Thermalization" -> 100000, "DriveShape" -> "Calibrated", "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>, "Hardware" -> qm, "QubitMap" -> qubitMap, "Name" -> "readout cal |1>"];
```

Run both reference programs and fetch their $(I, Q)$ clouds.

```wl
#| eval: false
{mG, mX} = QUAFetch /@ {QUAExecute[qm, ground], QUAExecute[qm, excited]};
```

Pull the $I$ quadrature out of a fetched result.

```wl
#| eval: false
iOf[m_] := Normal@m[All, ExtendedKey["Resonator", "I"]];
```

Pull the $Q$ quadrature out of a fetched result.

```wl
#| eval: false
qOf[m_] := Normal@m[All, ExtendedKey["Resonator", "Q"]];
```

Assemble the known-state reference into the `"CalibrationData"` shape `IQAnalysis` consumes. This replaces the empirical assignment errors with the device's own confusion matrix, capturing $T_1$ decay and gate error during readout that the blob-Gaussian model alone cannot see.

```wl
#| eval: false
cal01 = <|"ground" -> <|"i" -> iOf[mG], "q" -> qOf[mG]|>, "excited" -> <|"i" -> iOf[mX], "q" -> qOf[mX]|>|>;
```

### Three bases into one IQAnalysis call

A gate is applied to a prepared input, then the qubit is measured in the $X$, $Y$, or $Z$ basis. The basis is selected by a tomographic $\pi/2$ rotation that maps that axis onto $Z$ before readout (`-y90` reads $\langle\sigma_x\rangle$, `x90` reads $\langle\sigma_y\rangle$, no pulse reads $\langle\sigma_z\rangle$). In QUALink the rotation axis is the carrier phase, set by `"Phase" -> φ`. Build one program per (gate, basis): play the gate, append the basis-selecting $\pi/2$ for the $x$/$y$ bases, and read out single-shot. The whole program runs at one amplitude, the calibrated half-pi, and the $\pi$ gate is built from two $\pi/2$ plays (state tomography is phase-blind, so `x` $= \sqrt{X}^2$ up to global phase costs nothing here).

```wl
#| eval: false
tomoProg[gateSeq_, basis_] := QUAProgram["Qubit" -> {xyRF, x180, pulseT}, "Resonator" -> rrRF, "Sequence" -> Join[gateSeq, basis /. {"x" -> {"Phase" -> -Pi/2, "Qubit"}, "y" -> {"Phase" -> 0., "Qubit"}, "z" -> {}}, {"Readout"}], "Averages" -> nAvg, "Thermalization" -> 100000, "DriveShape" -> "Calibrated", "DriveAmplitude" -> halfPi, "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>, "Hardware" -> qm, "QubitMap" -> qubitMap, "Name" -> "tomography " <> basis];
```

Collect the three single-shot clouds for one gate sequence into the multi-basis Association `IQAnalysis` reads, keyed by the Pauli that was measured.

```wl
#| eval: false
clouds[gateSeq_] := AssociationMap[Function[b, With[{m = QUAFetch[QUAExecute[qm, tomoProg[gateSeq, b]]]}, <|"i" -> iOf[m], "q" -> qOf[m]|>]], {"x", "y", "z"}];
```

The full tomography of a gate's output against its ideal target is then one `IQAnalysis` call: linear inversion, maximum-likelihood density matrix, fidelity, and posterior, with the readout corrected by the $|0\rangle$/$|1\rangle$ reference. No hand-rolled discrimination axis, threshold, or fidelity formula; the engine owns all of it.

```wl
#| eval: false
tomographyOf[gateSeq_, psiIdeal_] := IQAnalysis[clouds[gateSeq], "CalibrationData" -> cal01, "SignConvention" -> "Calibration", "TargetState" -> psiIdeal];
```

### x and sx on hardware

Apply `x` as two $\pi/2$ plays and tomograph the output against $X|0\rangle = |1\rangle$.

```wl
#| eval: false
anaX = tomographyOf[{"Qubit", "Qubit"}, PauliMatrix[1] . {1, 0}];
```

The state fidelity, the measured Bloch vector with its posterior error bar, and the Bloch-sphere picture all come off the one object.

```wl
#| eval: false
anaX["FidelityToTarget"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-129.wxf
#| style: Output
```

```wl
#| eval: false
anaX["BlochVectorAround"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-130.wxf
#| style: Output
```

```wl
#| eval: false
IQBlochSpherePlot[anaX]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-131.wxf
#| style: Output
```

A well-calibrated Arbel `x` returns a fidelity in the high-$0.9$s on this single-input check; the residual is dominated by the readout assignment fidelity (the same SPAM ceiling the offline `anaSX["AssignmentFidelity"]` showed and that [SingleQubitCharacterization](paclet:WolframQuantumComputation/QUALink/tutorial/SingleQubitCharacterization) reports), which is why this number is a sanity check, not the device's gate error. The `sx` gate is the single $\pi/2$ play, against $\sqrt{X}|0\rangle = -\hat y$.

```wl
#| eval: false
anaSX = tomographyOf[{"Qubit"}, MatrixExp[-I (Pi/4) PauliMatrix[1]] . {1, 0}];
```

```wl
#| eval: false
anaSX["FidelityToTarget"]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-133.wxf
#| style: Output
```

`sx` shares the DRAG envelope and the leakage/dephasing budget of `x` (it *is* the same $\pi/2$ play `x` uses twice), so on this light check it lands in the same band.

### rz on hardware (virtual-Z Ramsey)

`rz(λ)` plays no pulse, so it has no state-preparation error of its own; the meaningful check is that the frame advance produces the *expected equatorial rotation*. A Bloch-vector reconstruction without a target gives the measured equatorial angle directly.

```wl
#| eval: false
tomoBloch[gateSeq_] := IQAnalysis[clouds[gateSeq], "CalibrationData" -> cal01, "SignConvention" -> "Calibration"]["BlochVector"];
```

Prepare $|+\rangle$ (a half-pi about $-y$), apply `rz(λ)` as a `"Phase" -> λ` item, and read the equatorial angle.

```wl
#| eval: false
rzAngle[lam_] := With[{r = tomoBloch[{"Phase" -> -Pi/2, "Qubit", "Phase" -> lam}]}, Mod[ArcTan[r[[1]], r[[2]]], 2 Pi]];
```

Sweep four commanded angles; the measured equatorial angle must track $\lambda$.

```wl
#| eval: false
measuredRz = rzAngle /@ {0., Pi/4, Pi/2, Pi}
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-136.wxf
#| style: Output
```

The measured azimuth falls by exactly the commanded $\lambda$: advancing the drive frame by $\lambda$ rotates the qubit by $-\lambda$ relative to that frame, the sign of a virtual $Z$. Because the frame advance is exact and noiseless, any deviation from the commanded $\lambda$ is the calibration of the drive axis and the readout, not the gate.

<!-- #| flag: future -->
### cz on hardware (conditional phase and leakage)

`cz` is two-qubit, so single-qubit state tomography does not apply; the gate is verified by the measurement that *defines* it. Put the target on the equator with a $\pi/2$ pulse, apply `cz`, sweep a virtual analysis phase on the target, and close with a second $\pi/2$: the target traces a Ramsey fringe whose phase depends on the control. With the control in $|0\rangle$ the fringe sits at $\varphi_0$; with the control in $|1\rangle$ it shifts to $\varphi_1$, and the **conditional phase** $\varphi_1 - \varphi_0$ equals $\pi$ for an ideal `cz`. Choose the pair from the device's published per-pair Bell-state fidelity, `qm["CZBellFidelity"]` (higher is better), not from `qm["CouplingMap"]` membership alone: the connected set spans Bell fidelities from near $1$ to near $0$, so an active pair is not guaranteed to be a working entangler, and the target and control below are a calibrated, high-fidelity pair. Pull the control qubit's calibration.

```wl
#| eval: false
calT = qm["Calibration", "qA2"];
```

Map the four roles to physical elements of the pair. The analysis frame must land on the target, so the target is declared first, and the flux pulse plays on the **control's** `z` line, the qubit tuned through the $\{|11\rangle, |02\rangle\}$ crossing, matching the line the device's calibrated `cz` drives for this pair: the device's own circuit compiler names `qA2.z` as the flux line for this pair, so the direction is read off the device, not assumed.

```wl
#| eval: false
czMap = <|"Target" -> "qA1.xy", "Control" -> "qA2.xy", "Coupler" -> "qA2.z", "Resonator" -> "qA1.rr"|>;
```

The CZ operating point is two numbers: the full-period **duration** of one loop through the $\{|11\rangle, |02\rangle\}$ crossing, and the flux **amplitude** that reaches it. They come from different places. The duration is on the device's contract surface, so read it from the connection rather than typing it. It is keyed by the directed physical pair $\{1, 0\}$, the control `qA2` onto the target `qA1`, the same directed `cz` the gate-level pipeline emits for that pair. On Arbel this reads back as an integer number of nanoseconds ($48$ ns for this pair; some pairs read $40$), which is directly the sample count of the played square at 1 GS/s. The diabatic estimate $T = \pi/(\sqrt2\,g)$ from the model block above is the cross-check, not the source.

```wl
#| eval: false
czDur = qm["GateDurations", "cz"][{1, 0}];
```

A single-basis $\langle\sigma_z\rangle$ estimate of the target, readout-corrected by the same reference, gives each fringe point.

```wl
#| eval: false
zMean[m_] := IQAnalysis[<|"z" -> <|"i" -> iOf[m], "q" -> qOf[m]|>|>, "CalibrationData" -> cal01, "SignConvention" -> "Calibration"]["SigmaZ"];
```

Build the Ramsey-with-CZ program: a control prep (optional), a target $\pi/2$, the flux pulse, a swept analysis frame, a second target $\pi/2$, and readout.

```wl
#| eval: false
czPhase[fluxAmp_, controlExcited_, frame_] := QUAProgram["Target" -> {xyRF, x180, pulseT}, "Control" -> {calT["XYFrequency"], x180, pulseT}, "Coupler" -> {0, ConstantArray[fluxAmp, czDur]}, "Resonator" -> rrRF, "Sequence" -> Join[If[controlExcited, {"Play" -> "Control"}, {}], {"Play" -> "Target", "Align", "Play" -> "Coupler", "Align", "Phase" -> frame, "Play" -> "Target", "Readout"}], "Averages" -> 4000, "Thermalization" -> 100000, "DriveShape" -> "Calibrated", "DriveAmplitude" -> halfPi, "Measurement" -> <|"Resonator" -> <|"Mode" -> "DualDemodFull", "SaveAll" -> True|>|>, "Hardware" -> qm, "QubitMap" -> czMap, "Name" -> "cz conditional phase"];
```

Sweep the analysis frame over a full turn. After the second $\pi/2$ pulse the target's $\langle\sigma_z\rangle$ is a single sinusoid in the frame angle $\varphi$, $A\cos(\varphi - \theta) + c$, with three unknowns, so four equally spaced frames fix its phase $\theta$ exactly.

```wl
#| eval: false
frames = Range[0, 3 Pi/2, Pi/2];
```

The target fringe for a given flux amplitude and control state is the swept, readout-corrected $\langle\sigma_z\rangle$.

```wl
#| eval: false
fringe[fluxAmp_, ctrl_] := zMean[QUAFetch[QUAExecute[qm, czPhase[fluxAmp, ctrl, #]]]] & /@ frames;
```

A robust fringe-phase estimate is the argument of the fringe's first Fourier component.

```wl
#| eval: false
fringePhase[s_] := Mod[-Arg[Total[s Exp[-I frames]]], 2 Pi];
```

The conditional phase at a given flux amplitude is the difference between the control-on and control-off fringe phases. Each amplitude costs eight hardware jobs (two control states, four frames), so its phase is measured once and remembered.

```wl
#| eval: false
condPhaseAt[fluxAmp_] := condPhaseAt[fluxAmp] =
  Mod[fringePhase[fringe[fluxAmp, True]] - fringePhase[fringe[fluxAmp, False]], 2 Pi];
```

The flux amplitude has no contract-surface source: the contract surface carries the `cz` duration, error, and Bell-state fidelity but not the amplitude, so unlike `czDur` it cannot be read from `qm`. It is a per-device calibration, the operating point of a chevron scan: at the device duration `czDur`, scan the Coupler flux amplitude and read the conditional phase at each value, then take the amplitude whose phase is closest to $\pi$. In a full calibration the residual $|2\rangle$ population, read from the control's three-level acquisition discussed below, breaks ties among the near-$\pi$ amplitudes in favor of the lower-leakage excursion. The backend does keep this operating point calibrated (it is retuned routinely and lives in the device's internal state), so the scan here is the illustrative way to find it; the robust automated alternative is to read the amplitude back from the `cz` program the device's own circuit compiler emits, never from the internal calibration store by literal path.

The search runs in two passes: a coarse grid over the flux range, then a fine grid around the best coarse point (amplitudes in DAC units; the operating point is selected, not typed).

```wl
#| eval: false
czChevron = Module[{best},
  best = First @ MinimalBy[Subdivide[0., 0.4, 8], Abs[condPhaseAt[#] - Pi] &];
  <|"FluxAmplitude" -> First @ MinimalBy[
      Select[best + {-0.025, -0.0125, 0, 0.0125, 0.025}, 0 <= # <= 0.4 &],
      Abs[condPhaseAt[#] - Pi] &],
    "Duration" -> czDur|>];
```

```wl
#| eval: false
czAmp = czChevron["FluxAmplitude"];
```

At the calibrated operating point the conditional phase is the verification number.

```wl
#| eval: false
conditionalPhase = condPhaseAt[czAmp]
```

```wl
#| file: artifacts/ArbelNativeGatesAtPulseLevel/cell-148.wxf
#| style: Output
```

A value at $\pi$ confirms the flux pulse realized $\operatorname{diag}(1, 1, 1, -1)$ on the connected pair. Leakage out of the computational space is the companion number: because Arbel reads every qubit simultaneously in one multiplexed acquisition, the **control** can be read in the three-level basis in the *same* shots as the target fringe, reporting the residual $|2\rangle$ population alongside the conditional phase. A SPAM-robust averaged `cz` fidelity uses two-qubit interleaved RB or two-qubit process tomography; the multiplexed simultaneous readout those metrics require is available here, so they are the concrete next step rather than a deferred one.

## Status summary

For every native gate the verification is a chain, not a single number. The closed-form oracle (built-in [DSolve](paclet:ref/DSolve)/[NDSolve](paclet:ref/NDSolve)) proves the *ideal* pulse is the gate; the realistic multilevel master equation (TransmonLab [TransmonPhysics](paclet:WolframQuantumComputation/TransmonLab/ref/TransmonPhysics)) confirms the device still lands it, with leakage and decoherence left in; the readout model ([DispersiveReadout](paclet:WolframQuantumComputation/TransmonLab/ref/DispersiveReadout), [IQSyntheticData](paclet:WolframQuantumComputation/TransmonLab/ref/IQSyntheticData)) and the tomography engine ([IQAnalysis](paclet:WolframQuantumComputation/TransmonLab/ref/IQAnalysis), [ReadoutInference](paclet:WolframQuantumComputation/TransmonLab/ref/ReadoutInference)) turn $(I, Q)$ into a Bloch vector, a density matrix, and a fidelity, offline against a known truth and then live on Arbel with the *same* call.

| Native gate | Pulse mechanism | Closed-form $\hat U(T)$ | Oracle fidelity | Realistic device (offline) | Hardware check (light) | Emittable |
|---|---|---|---|---|---|---|
| `rz(λ)` | frame rotation, no drive | $\operatorname{diag}(e^{-i\lambda/2}, e^{+i\lambda/2})$ | 1 (exact, symbolic) | exact, no dynamics | virtual-$Z$ Ramsey: angle tracks $\lambda$ | Yes |
| `x` | resonant DRAG $\pi$ pulse | $-i\sigma_x \equiv X$ | 0.99999993 | Duffing $P_1 = 0.97$, leakage $\sim 10^{-3}$, best $\beta \approx 0$ | state fidelity to $X \lvert \psi \rangle$ | Yes |
| `sx` | resonant DRAG $\pi/2$ pulse | $\sqrt{X}$ | 0.99999991 | tomography $F = 0.95$ (SPAM-limited) | state fidelity to $\sqrt{X} \lvert \psi \rangle$ | Yes |
| `cz` | flux pulse, $\{11, 02\}$ crossing | $\operatorname{diag}(1, 1, 1, -1)$ | 1.00000000 | diabatic block exact | not yet verified on hardware | Yes |

Arbel's native set `{x, sx, rz, cz}` is universal: $[\sigma_x, \sigma_z] = -2i\sigma_y$ shows `{sx, rz}` close onto $\mathfrak{su}(2)$, the symbolic `RZ . SX . RZ . SX . RZ` propagator is a general $U(2)$ element with three Euler angles, and `cz`$|{+}{+}\rangle$ has concurrence $1$, certifying that `cz` is *entangling* (exactly the property Brylinski requires, a strictly stronger one than the non-locality `SWAP` also has), so by Brylinski the set reaches all of $SU(2^n)$. Each gate is one pulse whose $\hat H(t)$, fed to the ODE solver, lands on the gate; the realistic device, integrated by `TransmonPhysics`, still lands it with leakage at the $10^{-3}$ level (its leakage-optimal DRAG coefficient found by minimizing it, $\beta \approx 0$ for this comfortably anharmonic pulse); and the readout, inverted by `IQAnalysis`, turns the shots back into the gate. Nothing spectral was ever typed: the qubit frequency, anharmonicity, dispersive shift, and readout geometry are derived from circuit energies offline and read from `qm["Calibration", …]` on hardware. The light state-fidelity and conditional-phase checks confirm the realized gates; interleaved RB and process tomography are the rigorous next step, now reachable on Arbel through its multiplexed simultaneous readout.

## References

- Barenco, A., Bennett, C. H., Cleve, R., DiVincenzo, D. P., Margolus, N., Shor, P. W., Sleator, T., Smolin, J. A., and Weinfurter, H. (1995). Elementary gates for quantum computation. *Physical Review A* **52**, 3457-3467. [arXiv:quant-ph/9503016](https://arxiv.org/abs/quant-ph/9503016).
- Brylinski, J.-L. and Brylinski, R. (2002). Universal quantum gates. In *Mathematics of Quantum Computation*, Chapman & Hall/CRC, pp. 117-134. [arXiv:quant-ph/0108062](https://arxiv.org/abs/quant-ph/0108062).
- Dawson, C. M. and Nielsen, M. A. (2006). The Solovay-Kitaev algorithm. *Quantum Information and Computation* **6**, 81-95. [arXiv:quant-ph/0505030](https://arxiv.org/abs/quant-ph/0505030).
- Motzoi, F., Gambetta, J. M., Rebentrost, P., and Wilhelm, F. K. (2009). Simple pulses for elimination of leakage in weakly nonlinear qubits. *Physical Review Letters* **103**, 110501. [arXiv:0901.0534](https://arxiv.org/abs/0901.0534).
