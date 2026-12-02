---
Template: Symbol
Name: QUAConnect
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUAConnect
Keywords: [QUAConnect, QUALink, QMM, IQCC, Arbel, cloud, OPX1000, OPX, JWT, iqcc_cloud_client, connection, calibration, Simulator, qm-saas, qm_saas, pulse simulator]
SeeAlso: [QUAProgram, QUACloudToken, QUASimulatorCredential, QUAExecute, QUAControllerSimulate]
RelatedTutorials: [CloudExecutionOnIQCC]
RelatedGuides: [QUALink]
Links: ["[IQCC cloud dashboard](https://cloud.i-qcc.com)"]
---

## Usage

<code>[QUAConnect]()[$address$]</code> opens a connection to a Quantum Machines Manager (QMM) server at the given IP address in Direct mode, returning a connection object carrying the server's version, controllers, and a Connected flag.

<code>[QUAConnect]()[$backend$, "Mode" -> "Cloud", "Backend" -> $backend$]</code> connects through the IQCC cloud client to a backend such as "arbel", returning a Cloud-mode handle that additionally carries the device wiring, per-qubit calibration, and published error model.

<code>[QUAConnect]()["Mode" -> "Simulator"]</code> authenticates to the Quantum Machines qm-saas cloud pulse simulator and returns a Simulator-mode handle; it takes no positional target, since qm-saas supplies the host and there is no backend to name.

## Details & Options

- The result is a `QUAConnect` object wrapping an [Association](); read a field with `conn["prop"]`, and the full key catalog with `conn["Properties"]`.
- `conn["Connected"]` is the preflight gate every downstream symbol checks before submitting work; when it is `False`, `conn["Error"]` carries the diagnostic.
- Direct mode (`"Mode" -> "Direct"`, the default) calls Python's ``qm.QuantumMachinesManager(host=address)`` and requires Python with the ``qm-qua`` package; it populates `"Version"` and `"Controllers"` from the server.
- Cloud mode (`"Mode" -> "Cloud"`) routes through ``iqcc_cloud_client`` and requires a cached JWT, managed by <code>[QUACloudToken]()</code>. It additionally populates `"Rights"`, `"Summary"`, `"Wiring"`, and `"State"`, and exposes per-qubit `"Calibration"`.
- In Cloud mode the positional argument is used as the backend when `"Backend"` is omitted; supplying both, as in `QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]`, is the common idiom.
- A Cloud handle can be handed straight to <code>[QUAProgram]()</code> via `"Hardware" -> conn`, auto-deriving every controller, FEM, upconverter, and port (each output port's calibrated full-scale power resolved from `"Ports"`) plus the per-qubit calibration, with no hand-written hardware [Association]().
- On a Cloud connect, calibration older than `$CalibrationStalenessHours` (default `12`) emits `QUAConnect::staleCal`, and a cached JWT within 3 days of expiry emits `QUAConnect::tokenExpiringSoon`. Both are warnings; the connection still opens.
- A Cloud connect also fetches the backend's `transpiler_target`, the device's published error model. `conn["DeviceModel"]` parses it into a normalized [Association]() with `"Gates"` (per-gate, per-qubit/pair properties), `"Readout"`, `"Coherence"` (T1 / T2\* in ns), `"Reset"`, an `"Unknown"` bucket, and `"Meta"`. The parser classifies each entry by arity **and preserves every field the device publishes** (`"Error"`, `"Duration"`, and any further metric such as a per-pair `"BellStateFidelity"`), so a renamed or newly added gate *or metric* is ingested with no code change; anything it cannot read is preserved under `"Unknown"` and flagged with `QUAConnect::deviceModelUnknown` rather than dropped.
- The focused accessors are projections of that model: `conn["GateErrors"]` and `conn["GateDurations"]` (optionally with a gate name, e.g. `conn["GateErrors", "cz"]`), `conn["CZBellFidelity"]` (per-pair Bell-state fidelity), `conn["ReadoutErrors"]`, `conn["Coherence"]`, plus the directed `conn["CouplingMap"]` and `conn["CZErrors"]`; the generic `conn["GateMetric", gate, metric]` reaches any published field. All are keyed by **physical qubit index** (the indexing a transpiler uses), distinct from the qubit *names* of `"Qubits"` / `"Calibration"`.
- `conn["TargetSpec", basis]` projects the model into a plain [QiskitTarget]() spec: `"BasisGates"`, `"NumQubits"`, `"CouplingMap"`, and the `"InstructionProperties"` rows that carry the per-instruction error. A `cz` pair reporting `error == 0` (an uncalibrated sentinel) stays in the coupling map but carries no error, and readout error is emitted so the layout also avoids high-readout-error qubits. `conn["QiskitTarget", basis]` is the convenience that wraps it as a live [QiskitTarget]() (and so needs the QuantumFramework paclet loaded).
- `conn["ErrorMap"]` renders that model as one diagnostic figure: the directed `cz` coupling map drawn on the device grid with four channels at once. By default edge color is the log per-gate `cz` RB error (`"CZErrors"`), edge thickness is the Bell fidelity (`"CZBellFidelity"`, thicker = stronger entangling link), vertex size is the readout error, and vertex color is `T1` on an avocado ramp (bright = short-lived, dark green = long-lived). It is drawn on a dark background; each bond and qubit carries its exact numbers on a tooltip (RB error / Bell fidelity / duration for a bond; readout error / single-qubit gate error / T1 / T2\* for a qubit), and a physically present but uncalibrated qubit is drawn as a dashed defect site so the lattice shows complete. The layout comes from `"QubitGrid"`, bridged to the physical-index space and verified against the coupling map; it degrades to a spring layout (with `QUAConnect::errorMapSpring`) if that bridge cannot be confirmed. It needs the Cloud-mode device model, and an empty model yields `QUAConnect::noErrorMap`.
- Every `ErrorMap` channel is an option. `"EdgeColor"` and `"EdgeThickness"` take an edge metric from `{"RBError", "BellInfidelity", "BellFidelity", "Duration"}`; `"VertexSize"` and `"VertexColor"` take a per-qubit metric from `{"ReadoutError", "T1", "T2star", "GateError"}`; `"EdgeThickness"`, `"VertexSize"`, and `"VertexColor"` also accept `None` to drop that channel. `"VertexColorStyle" -> "Ring"` draws the vertex color as a ring around a neutral disk instead of a fill; `"EdgeColorScheme"` and `"VertexColorScheme"` choose the gradients; `"VertexColorReversed"` flips the vertex ramp; and `Background` sets the theme (`Automatic` gives a light version). An unrecognized metric warns with `QUAConnect::errorMapMetric` and falls back to that channel's default.
- Simulator mode (`"Mode" -> "Simulator"`) authenticates to the Quantum Machines qm-saas cloud pulse simulator and is the source for <code>[QUAControllerSimulate]()</code>'s cloud transport. It is called **options-only**, with no positional target: qm-saas provides the host and port, and there is no IQCC backend to name. The login is a standing email and password, distinct from the IQCC JWT, and is managed by <code>[QUASimulatorCredential]()</code>.
- The `"Authentication"` option resolves that credential: `Automatic` (the default) reads the keychain, then the `QM_SAAS_EMAIL` / `QM_SAAS_PASSWORD` environment variables; an explicit `<|"Email" -> …, "Password" -> …|>` overrides. With no credential found it returns `Failure["NoSimulatorCredential", …]`.
- The `"QOPVersion"` option picks the simulator generation: `Automatic` (the default) resolves the server's latest version of the program's controller family at simulate time (`v2_*` for OPX+, `v3_*` for OPX1000), so an OPX+ program is never handed an OPX1000 simulator; a string such as `"v3_3_0"` pins an exact version.
- A Simulator-mode handle only authenticates; it spawns no instance. The qm-saas instance (which auto-closes after 15 minutes) is rented per call by <code>[QUAControllerSimulate]()</code>, so the handle never races that lifetime.
- Calling `QUAConnect` with no target and a non-Simulator mode returns `Failure["MissingTarget", …]`, since Direct needs a host and Cloud needs a backend.
- Every example on this page is marked non-evaluatable: opening a connection reaches a live QMM server, the IQCC cloud, or the qm-saas service, so the cells show the real calling forms with their results recorded in comments rather than run at build time. (The `Failure["MissingTarget", …]` cell is the exception: it is pure and runs at build time.)

The following options can be given:

| "Mode" | "Direct" | selects the connection back end: "Direct" (default) uses qm-qua to reach a local QMM server, "Cloud" routes through iqcc_cloud_client to an IQCC cloud backend, and "Simulator" authenticates to the qm-saas cloud pulse simulator |
| --- | --- | --- |
| "Backend" | None | name of the IQCC cloud backend (required when "Mode" -> "Cloud") |
| "Authentication" | Automatic | Simulator mode only: the qm-saas credential, resolved as Automatic (keychain then environment), an explicit <\|"Email" -> …, "Password" -> …\|>, or SystemCredential["key"] |
| "QOPVersion" | Automatic | Simulator mode only: the simulator generation, Automatic (latest of the program's controller family at simulate time) or a pinned version string such as "v3_3_0" |

## Basic Examples

Open a Direct-mode connection to an on-premise QMM server; the bare handle renders as a summary box carrying the server version, controllers, and the Connected flag (the IP here is a placeholder, not a reachable server):

```wl
#| eval: false
qmConnection = QUAConnect["192.168.1.1"]
```

```wl
#| file: artifacts/basic_direct_handle.wxf
#| style: Output
```

<!-- => QUAConnect[<|"Address" -> "192.168.1.1", "Connected" -> True, ...|>] -->

Connect to an IQCC cloud backend; the handle's Mode is "Cloud" and the auto-derived Wiring and per-qubit Calibration become available:

```wl
#| eval: false
cloudConn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/basic_cloud_handle.wxf
#| style: Output
```

<!-- => QUAConnect[<|"Mode" -> "Cloud", "Backend" -> "arbel", ...|>] -->

Property access confirms which mode the handle is in and whether the session opened, the universal preflight check before submitting any program:

```wl
#| eval: false
{cloudConn["Connected"], cloudConn["Mode"]}
```

```wl
#| file: artifacts/basic_cloud_connected_mode.wxf
#| style: Output
```

<!-- => {True, "Cloud"} -->

## Scope

### Direct vs Cloud dispatch

The two modes use different underlying clients but expose a uniform property surface. `"Direct"` talks to a local QMM server via bare ``qm.QuantumMachinesManager`` and populates `"Version"` and `"Controllers"` from the server. `"Cloud"` uses the IQCC adapter and additionally populates `"Rights"`, `"Summary"`, `"Wiring"`, and `"State"` from the cloud state. Open a Direct handle:

```wl
#| eval: false
qmConnection = QUAConnect["192.168.1.1"]
```

```wl
#| file: artifacts/scope_direct_handle.wxf
#| style: Output
```

<!-- => QUAConnect[<|"Mode" -> "Direct", ...|>] -->

The Mode property reports which client backs the handle:

```wl
#| eval: false
qmConnection["Mode"]
```

```wl
#| file: artifacts/scope_direct_mode.wxf
#| style: Output
```

<!-- => "Direct" -->

### Workflow context: auto-wiring QUAProgram

A Cloud-mode handle's `"Wiring"` is the keystone feature. Open the cloud connection:

```wl
#| eval: false
cloudConn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/scope_cloud_handle.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

Passed as the `"Hardware"` option to <code>[QUAProgram]()</code>, every controller, FEM, upconverter, and port plus the per-qubit calibration auto-derives, with no hand-written hardware [Association]():

```wl
#| eval: false
prog = QUAProgram[
   "Qubit"     -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9,
   "Amplitude" -> Range[0, 1, 0.02],
   "Hardware"  -> cloudConn,
   "QubitMap"  -> <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>]
```

```wl
#| file: artifacts/scope_autowire_prog.wxf
#| style: Output
```

<!-- => QUAProgram[<|...|>] with hardware auto-derived from the cloud wiring -->

### Simulator mode: the qm-saas cloud pulse simulator

`"Mode" -> "Simulator"` authenticates to the qm-saas cloud and returns a handle with no positional target. The login is resolved from <code>[QUASimulatorCredential]()</code> (keychain or environment), so no password is passed here:

```wl
#| eval: false
conn = QUAConnect["Mode" -> "Simulator"]
```

```wl
#| file: artifacts/sim_handle.wxf
#| style: Output
```

<!-- => QUAConnect[<|"Mode" -> "Simulator", "Connected" -> True, ...|>] -->

The handle's Mode is `"Simulator"`, and it is ready to drive the cloud transport of <code>[QUAControllerSimulate]()</code>:

```wl
#| eval: false
conn["Mode"]
```

```wl
#| file: artifacts/sim_mode.wxf
#| style: Output
```

<!-- => "Simulator" -->

### Device error model

A Cloud handle exposes the backend's calibrated error model, parsed from the cloud `transpiler_target`. (Outputs below are recorded from a live `arbel` connection.) Open the handle:

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud"]
```

```wl
#| file: artifacts/devmodel_qm_handle.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"CouplingMap"` is the directed list of calibrated two-qubit (`cz`) pairs, physical-index keyed:

```wl
#| eval: false
qm["CouplingMap"]
```

```wl
#| file: artifacts/devmodel_couplingmap.wxf
#| style: Output
```

<!-- => {{1, 0}, {1, 3}, {2, 0}, {2, 3}, ...}  (28 pairs) -->

`"GateErrors"` is the per-gate error map; pass a gate name for one gate. `cz` is keyed by pair, single-qubit gates by qubit:

```wl
#| eval: false
qm["GateErrors", "cz"]
```

```wl
#| file: artifacts/devmodel_gateerrors_cz.wxf
#| style: Output
```

<!-- => <|{1, 0} -> 0.0115, {1, 3} -> 0.0128, {2, 0} -> 0.0257, ...|> -->

```wl
#| eval: false
qm["GateErrors", "x"]
```

```wl
#| file: artifacts/devmodel_gateerrors_x.wxf
#| style: Output
```

<!-- => <|0 -> 0.00224, 1 -> 0.00190, 2 -> 0.00182, ...|> -->

`"CZBellFidelity"` is the per-pair Bell-state fidelity (higher is better) the backend publishes on `transpiler_target` alongside the `cz` error and duration; it is the direct entangling-quality screen (see Applications). Pairs the backend has not characterized report `Missing`:

```wl
#| eval: false
qm["CZBellFidelity"]
```

```wl
#| file: artifacts/devmodel_czbellfidelity.wxf
#| style: Output
```

<!-- => <|{1, 0} -> 0.973, {1, 3} -> 0.961, {2, 0} -> 0.965, ...|> -->

The generic `conn["GateMetric", gate, metric]` projects **any** field the device publishes for a gate (the parsed, CamelCased keys `"Error"`, `"Duration"`, `"BellStateFidelity"`, and whatever the contract surface adds next), so `conn["GateErrors", g]` is `conn["GateMetric", g, "Error"]` and a future per-gate metric is reachable with no new accessor.

`"ReadoutErrors"` is the per-qubit measurement error, and `"Coherence"` the per-qubit T1 / T2\* (in ns):

```wl
#| eval: false
qm["ReadoutErrors"]
```

```wl
#| file: artifacts/devmodel_readouterrors.wxf
#| style: Output
```

<!-- => <|0 -> 0.0345, 1 -> 0.0335, 2 -> 0.0337, 3 -> 0.0172, ...|> -->

```wl
#| eval: false
qm["Coherence"]
```

```wl
#| file: artifacts/devmodel_coherence.wxf
#| style: Output
```

<!-- => <|0 -> <|"T1" -> 27293.9, "T2star" -> 25788.5|>, 1 -> <|"T1" -> 30591.6, "T2star" -> 39110.5|>, ...|> -->

`"DeviceModel"` is the full normalized model the focused views are drawn from:

```wl
#| eval: false
Keys @ qm["DeviceModel"]
```

```wl
#| file: artifacts/devmodel_keys.wxf
#| style: Output
```

<!-- => {"Gates", "Readout", "Reset", "Coherence", "Unknown", "Meta"} -->

<!-- #| flag: future -->
### Error-aware transpiler target

Open the handle, and load QuantumFramework for the live [QiskitTarget]() wrapper below:

```wl
#| eval: false
Needs["Wolfram`QuantumFramework`"];
qm = QUAConnect["arbel", "Mode" -> "Cloud"]
```

```wl
#| file: artifacts/errtgt_qm_handle.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"TargetSpec"` projects the error model into a plain [QiskitTarget]() spec for the given native basis: connectivity plus the per-instruction error rows that make transpilation error-aware:

```wl
#| eval: false
spec = qm["TargetSpec", {"x", "sx", "rz", "cz"}];
{Keys @ spec, spec["NumQubits"], Length @ spec["InstructionProperties"]}
```

```wl
#| file: artifacts/errtgt_spec_summary.wxf
#| style: Output
```

<!-- => {{"BasisGates", "NumQubits", "CouplingMap", "InstructionProperties"}, 21, 88} -->

`"QiskitTarget"` wraps that as a live [QiskitTarget]() (needs the QuantumFramework paclet loaded), ready for [QuantumQASM]():

```wl
#| eval: false
tgt = qm["QiskitTarget", {"x", "sx", "rz", "cz"}]
```

```wl
#| file: artifacts/errtgt_qiskittarget.wxf
#| style: Output
```

<!-- => QiskitTarget[...]  (21 qubits, 88 error-aware instruction properties) -->

## Options

### Mode

`"Mode"` switches between two underlying clients. `"Direct"` (default) calls bare ``qm.QuantumMachinesManager(host=address)``, used for an on-premise QMM. `"Cloud"` uses ``iqcc_cloud_client.CloudQuantumMachinesManager``. Any other value returns `Failure["BadMode", …]` (see Possible Issues). The default Direct handle reports its Mode:

```wl
#| eval: false
QUAConnect["192.168.1.1"]["Mode"]
```

```wl
#| file: artifacts/opt_mode_direct.wxf
#| style: Output
```

<!-- => "Direct" -->

### Backend

`"Backend"` names the IQCC backend and is required when `"Mode" -> "Cloud"`. When omitted in Cloud mode the positional argument is used; supplying both is the common idiom. Its default is `None` in Direct mode:

```wl
#| eval: false
QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]["Backend"]
```

```wl
#| file: artifacts/opt_backend.wxf
#| style: Output
```

<!-- => "arbel" -->

### Authentication

`"Authentication"` (Simulator mode only, default `Automatic`) resolves the qm-saas login. `Automatic` reads the keychain, then the `QM_SAAS_EMAIL` / `QM_SAAS_PASSWORD` environment variables; an explicit association overrides both, the path for a test or one-off:

```wl
#| eval: false
QUAConnect["Mode" -> "Simulator",
   "Authentication" -> <|"Email" -> "you@example.com", "Password" -> "secret"|>]
```

```wl
#| file: artifacts/opt_auth_handle.wxf
#| style: Output
```

<!-- => QUAConnect[<|"Mode" -> "Simulator", "Connected" -> True, ...|>] -->

### QOPVersion

`"QOPVersion"` (Simulator mode only, default `Automatic`) picks the simulator generation. `Automatic` resolves the latest version of the program's controller family at simulate time; a string pins an exact version from the server's list (`v2_*` for OPX+, `v3_*` for OPX1000):

```wl
#| eval: false
QUAConnect["Mode" -> "Simulator", "QOPVersion" -> "v2_6_0"]
```

```wl
#| file: artifacts/opt_qopversion_handle.wxf
#| style: Output
```

<!-- => QUAConnect[<|"Mode" -> "Simulator", "QOPVersion" -> "v2_6_0", ...|>] -->

## Applications

<!-- #| flag: future -->
### Routing a circuit onto the lowest-error qubits

On a real device every qubit and every two-qubit pair has a different error rate, so *where* a circuit is placed sets its fidelity. `conn["QiskitTarget"]` turns the backend's live error model into a target that lets [QuantumQASM]() choose that placement automatically, weighing the per-pair `cz` error and the per-qubit readout error *together* rather than connectivity alone. (All outputs below are recorded from a live `arbel` connection.)

Connect, and load QuantumFramework for the transpiler and circuit symbols:

```wl
#| eval: false
Needs["Wolfram`QuantumFramework`"];
qm = QUAConnect["arbel", "Mode" -> "Cloud"]
```

```wl
#| file: artifacts/app_qm_handle.wxf
#| style: Output
```

<!-- => QUAConnect[Address: cloud://arbel, Status: Connected] -->

The spread in the error model is what makes placement matter. The chip exposes 28 calibrated `cz` pairs:

```wl
#| eval: false
Length @ qm["CouplingMap"]
```

```wl
#| file: artifacts/app_couplingmap_len.wxf
#| style: Output
```

<!-- => 28 -->

Across those pairs the `cz` error spans roughly a factor of 20:

```wl
#| eval: false
MinMax @ Values @ qm["GateErrors", "cz"]
```

```wl
#| file: artifacts/app_cz_minmax.wxf
#| style: Output
```

<!-- => {0.0060693, 0.1244264} -->

and the per-qubit readout error roughly a factor of 16:

```wl
#| eval: false
MinMax @ Values @ qm["ReadoutErrors"]
```

```wl
#| file: artifacts/app_ro_minmax.wxf
#| style: Output
```

<!-- => {0.0095, 0.14975} -->

Build the error-aware target first: it is the object that does the work. `tgt` carries the full per-instruction error model (21 physical qubits; gate set `{cz, measure, reset, rz, sx, x}`), so the transpiler can score a physical layout by total expected error rather than by connectivity alone:

```wl
#| eval: false
tgt = qm["QiskitTarget", {"x", "sx", "rz", "cz"}]
```

```wl
#| file: artifacts/app_qiskittarget.wxf
#| style: Output
```

<!-- => QiskitTarget[Qubits: 21, Gates: {cz, measure, reset, rz, sx, x}] -->

Now the circuit to route: a two-qubit Bell preparation, `H` then `CNOT`, with both qubits measured:

```wl
#| eval: false
qc = QuantumCircuitOperator[{"H" -> 1, "CNOT" -> {1, 2}, {1}, {2}}];
qc["Diagram"]
```

```wl
#| file: artifacts/app_qc_diagram.wxf
#| style: Output
```

<!-- => Bell-preparation diagram: H on line 1, CNOT 1->2, a measurement on each line -->

Emit native QASM against the target. [QuantumQASM]() transpiles `qc` onto the physical qubits `tgt` scores as cheapest, and the emitted text names them directly:

```wl
#| eval: false
qasm = QuantumQASM[qc, "Target" -> tgt, "OptimizationLevel" -> 3]
```

```wl
#| file: artifacts/app_qasm.wxf
#| style: Output
```

<!--
=> OPENQASM 3.0;
   include "stdgates.inc";
   bit[2] c;
   rz(pi/2) $7; sx $7; rz(pi/2) $7;
   rz(pi/2) $9; sx $9; rz(pi) $9;
   cz $9, $7;
   sx $9; rz(pi/2) $9;
   c[0] = measure $7;
   c[1] = measure $9;
-->

The entangling line `cz $9, $7;` already shows the placement: the error-aware target routed the gate onto physical qubits `{9, 7}`.

To see the benefit, transpile the *same* circuit against a connectivity-only target: the identical coupling map with the per-instruction error rows dropped (`KeyDrop` of `"instruction_properties"`):

```wl
#| eval: false
naive = QiskitTarget[KeyDrop[tgt["Spec"], "instruction_properties"]]
```

```wl
#| file: artifacts/app_naive_target.wxf
#| style: Output
```

Emit its native QASM; with no error rows to weigh, the transpiler routes onto a different physical pair:

```wl
#| eval: false
qasmNaive = QuantumQASM[qc, "Target" -> naive, "OptimizationLevel" -> 3]
```

```wl
#| file: artifacts/app_qasm_naive.wxf
#| style: Output
```

<!-- => OPENQASM 3.0; ... cz $10, $11; ... c[0] = measure $10; c[1] = measure $11;  (connectivity-only target routes onto {10, 11}) -->

Comparing the two placements needs one number each. For a Bell circuit the error is dominated by the lone `cz` and the two measurements, so a faithful first-order proxy is the **error budget**: the pair's `cz` error plus the two qubits' readout errors. Score the two pairs the emitted text already named, `{9, 7}` and `{10, 11}`. One lookup subtlety is decisive: `qm["CZErrors"]` is keyed by the **directed** pair exactly as the device publishes it, so `{9, 7}` may be a key while `{7, 9}` is absent, and the emitted order need not match it either. `czError` therefore tries both orientations; normalizing to a single fixed order (for example `Sort`) silently misses the reversed entries and the budget comes back as `Missing`:

```wl
#| eval: false
czError[{a_, b_}] := Lookup[qm["CZErrors"], Key[{a, b}], qm["CZErrors"][Key[{b, a}]]];
budget[{a_, b_}]  := czError[{a, b}] + qm["ReadoutErrors"][a] + qm["ReadoutErrors"][b];

{budget[{9, 7}], budget[{10, 11}]}
```

```wl
#| file: artifacts/app_budget.wxf
#| style: Output
```

<!-- => {0.0415, 0.0551} -->

The error-aware placement `{9, 7}` comes in at a total budget of about 0.041 against 0.055 for the connectivity-only `{10, 11}`, roughly 25% lower. The connectivity-only target ignores the error model and optimizes for the wiring graph alone, so it lands on a higher-total-error pair. Weighing the per-pair `cz` error and the per-qubit readout error together, as `tgt` does, is what buys the lower total, and it costs nothing extra at run time since the device already publishes these numbers.

The emitted QASM is ordinary native, physical-qubit OpenQASM 3, so the rest of the workflow is unchanged. Compile both targets through the same gate-level pipeline at the same shot count, starting with the error-aware one:

```wl
#| eval: false
prog = QUAProgram[qasm, qm, "Shots" -> 2000]
```

```wl
#| file: artifacts/app_prog.wxf
#| style: Output
```

<!-- => QUAProgram[Name: GateLevelQASM] -->

and the connectivity-only one the same way:

```wl
#| eval: false
progNaive = QUAProgram[qasmNaive, qm, "Shots" -> 2000]
```

```wl
#| file: artifacts/app_prog_naive.wxf
#| style: Output
```

<!-- => QUAProgram[Name: GateLevelQASM] -->

Both compile steps take `qm`, and the division of labor is worth seeing. The QASM carries the **placement**: which physical qubits the gates act on, frozen into the string (`$9, $7` versus `$10, $11`), so the cloud `openqasm2qua` compile never re-routes it. `qm`, the backend, carries the **calibration**: what those gates physically are on the chosen qubits, the live numbers that turn each native gate into concrete pulses, plus the cloud-mode requirement the gate-level path enforces.

[QUAFetch]() returns a tabular of bitstrings, counts, and probabilities; `toMap` keeps just the bitstring -> probability column:

```wl
#| eval: false
toMap[r_] := AssociationThread[r[[All, "Bitstring"]], r[[All, "Probability"]]];
```

Execute the error-aware program (placement `{9, 7}`) and read its distribution:

```wl
#| eval: false
qpuRes = QUAFetch @ QUAExecute[qm, prog]
```

```wl
#| file: artifacts/app_qpures.wxf
#| style: Output
```

<!-- => Tabular[{Bitstring, Counts, Probability}, 4 rows] -->

Reduce it to a bitstring -> probability map:

```wl
#| eval: false
qpu = toMap @ qpuRes
```

```wl
#| file: artifacts/app_qpu.wxf
#| style: Output
```

<!-- => <|"00" -> 0.482, "11" -> 0.2965, "10" -> 0.18, "01" -> 0.0415|>  (2000 shots) -->

Same for the connectivity-only program (placement `{10, 11}`):

```wl
#| eval: false
qpuNaiveRes = QUAFetch @ QUAExecute[qm, progNaive]
```

```wl
#| file: artifacts/app_qpunaiveres.wxf
#| style: Output
```

<!-- => Tabular[{Bitstring, Counts, Probability}, 4 rows] -->

and reduce it:

```wl
#| eval: false
qpuNaive = toMap @ qpuNaiveRes
```

```wl
#| file: artifacts/app_qpunaive.wxf
#| style: Output
```

<!-- => <|"11" -> 0.3105, "01" -> 0.301, "00" -> 0.2795, "10" -> 0.109|>  (2000 shots) -->

**Reading the two results.** The ideal Bell state lands all probability on `00` and `11`, so the simplest figure of merit is the *agreement mass* $a = P(00) + P(11)$; the leakage $P(01) + P(10) = 1 - a$ is the error. The error-aware placement keeps far more weight on the correct outcomes:

```wl
#| eval: false
agree[p_] := p["00"] + p["11"];
TableForm[{{agree[qpu]}, {agree[qpuNaive]}},
   TableHeadings -> {{"QPU", "Naive QPU"}, {Subscript["P", "00"] + Subscript["P", "11"]}}]
```

<!-- => row QPU: 0.7785;  row Naive QPU: 0.5900  (column P_00 + P_11) -->

This is the blunt comparison. From the same two maps one can go further: score each by a distribution distance to the ideal (total-variation distance or classical fidelity) for *which* run is closer, or apply Pearson's $\chi^2$ test to ask whether the two differ beyond 2000-shot noise.

Set both runs against the noiseless QuantumFramework ideal. The error-aware bars track `00` and `11` much more tightly; the naive run bleeds heavily into the disagreeing outcomes, especially `01`:

```wl
#| eval: false
wl = KeyMap[StringJoin[ToString /@ First[#]] &, qc[]["Probabilities"]]
```

```wl
#| file: artifacts/app_wl_probs.wxf
#| style: Output
```

<!-- => <|"00" -> 1/2, "01" -> 0, "10" -> 0, "11" -> 1/2|> -->

Plot the three distributions side by side:

```wl
#| eval: false
BarChart[Transpose[Values @* KeySort /@ {wl, qpu, qpuNaive}],
   AspectRatio -> 1/2, Frame -> True,
   ChartLegends -> {"Exact WL", "QPU", "QPU naive"}, PlotLabels -> Keys[wl]]
```

```wl
#| file: artifacts/app_barchart.wxf
#| style: Output
```

<!-- => grouped bars over {"00","01","10","11"}: Exact WL {0.5, 0, 0, 0.5}; QPU {0.482, 0.042, 0.18, 0.297}; QPU naive {0.28, 0.301, 0.109, 0.311} -->

## Properties and Relations

### Connection identity

A Cloud handle identifies the session it opened. Open one:

```wl
#| eval: false
cloudConn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/pr_cloud_handle1.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"Address"` is the literal argument passed to `QUAConnect`, prefixed with `cloud://` for Cloud-mode handles:

```wl
#| eval: false
cloudConn["Address"]
```

```wl
#| file: artifacts/pr_address.wxf
#| style: Output
```

<!-- => "cloud://arbel" -->

`"Mode"` is `"Direct"` or `"Cloud"`:

```wl
#| eval: false
cloudConn["Mode"]
```

```wl
#| file: artifacts/pr_mode.wxf
#| style: Output
```

<!-- => "Cloud" -->

`"Backend"` is the IQCC backend name, present in Cloud mode only and absent in Direct mode:

```wl
#| eval: false
cloudConn["Backend"]
```

```wl
#| file: artifacts/pr_backend.wxf
#| style: Output
```

<!-- => "arbel" -->

### Status and runtime

Open a Cloud handle:

```wl
#| eval: false
cloudConn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/pr_cloud_handle2.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"Connected"` is the boolean every consumer checks before submitting work; `False` means the handshake failed and `"Error"` carries the diagnostic:

```wl
#| eval: false
cloudConn["Connected"]
```

```wl
#| file: artifacts/pr_connected.wxf
#| style: Output
```

<!-- => True -->

`"Version"` is the QMM server version (Direct mode) or the adapter identifier (Cloud mode):

```wl
#| eval: false
cloudConn["Version"]
```

```wl
#| file: artifacts/pr_version.wxf
#| style: Output
```

<!-- => "IQCC cloud adapter" -->

`"Error"` is `None` when `"Connected"` is `True`, and otherwise a diagnostic string:

```wl
#| eval: false
cloudConn["Error"]
```

```wl
#| file: artifacts/pr_error.wxf
#| style: Output
```

<!-- => None -->

`"StateAgeHours"` is the calibration snapshot's age in hours; `"StateTimestamp"` and `"WiringTimestamp"` are the ISO timestamps of the state and wiring documents, and `"StateProducer"` the node that wrote the state. `"CalibrationWarning"` is the `QUAConnect::staleCal` message string when the snapshot is older than `$CalibrationStalenessHours`, otherwise `None`:

```wl
#| eval: false
cloudConn /@ {"StateAgeHours", "CalibrationWarning"}
```

```wl
#| file: artifacts/pr_stateage.wxf
#| style: Output
```

<!-- => {6.3, None}  (snapshot below the staleness threshold, so no warning) -->

### Topology and wiring

Open a Cloud handle:

```wl
#| eval: false
cloudConn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/pr_cloud_handle3.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"Controllers"` is the list of QMM controller IDs in Direct mode; it is empty in Cloud mode, where the adapter does not expose it:

```wl
#| eval: false
cloudConn["Controllers"]
```

```wl
#| file: artifacts/pr_controllers.wxf
#| style: Output
```

<!-- => {} (Cloud mode); a Direct handle returns e.g. {"con1"} -->

`"Wiring"` is the raw cloud `wiring` document (the ``get_latest("wiring")`` blob): a `"wiring"` section whose per-qubit entries hold each line's channel map and `"opx_output"` port pointers, plus a `"network"` section. It carries no port power itself; <code>[QUAProgram]()</code> consumes it via `"Hardware" -> conn`, following those pointers into `"Ports"` to resolve each port's full-scale power:

```wl
#| eval: false
Keys @ cloudConn["Wiring"]
```

```wl
#| file: artifacts/pr_wiring_keys.wxf
#| style: Output
```

<!-- => {"wiring", "network"} -->

`"Ports"` is the cloud `state` document's port table (`state["ports"]`), grouped by port class (`"mw_outputs"`, `"mw_inputs"`, `"analog_outputs"`) and then keyed by controller, FEM, and port. Each output port carries its calibrated `"full_scale_power_dbm"`, which the <code>[QUAProgram]()</code> auto-wiring resolves through each element's `"opx_output"` pointer:

```wl
#| eval: false
Keys @ cloudConn["Ports"]
```

```wl
#| file: artifacts/pr_ports_keys.wxf
#| style: Output
```

<!-- => {"mw_outputs", "mw_inputs", "analog_outputs", ...} -->

### Cloud state

Open a Cloud handle:

```wl
#| eval: false
cloudConn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/pr_cloud_handle4.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"Rights"` is the access-rights [Association]() from the IQCC API (Cloud mode only):

```wl
#| eval: false
cloudConn["Rights"]
```

```wl
#| file: artifacts/pr_rights.wxf
#| style: Output
```

<!-- => <|"can_run_jobs" -> True, "can_calibrate" -> True|> -->

`"Summary"` is the backend-summary [Association]() from the cloud (queue length, backend metadata):

```wl
#| eval: false
cloudConn["Summary"]
```

```wl
#| file: artifacts/pr_summary.wxf
#| style: Output
```

<!-- => <|"backend" -> "arbel", "queue_length" -> 0|> -->

`"State"` is the raw cloud `state` document (the ``get_latest("state")`` blob), a separate document from `"Wiring"`. It holds the per-qubit calibration store under `"qubits"` and the port table under `"ports"`; everyday code goes through `"Qubits"`, `"Calibration"`, `"Ports"`, and `"Wiring"` rather than walking it directly:

```wl
#| eval: false
Keys @ cloudConn["State"]
```

```wl
#| file: artifacts/pr_state_keys.wxf
#| style: Output
```

<!-- => {"qubits", "ports", ...} -->

### Calibration auto-derive

Open a Cloud handle:

```wl
#| eval: false
cloudConn = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/pr_cloud_handle5.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"Qubits"` is the sorted list of qubit names exposed by the cloud state:

```wl
#| eval: false
cloudConn["Qubits"]
```

```wl
#| file: artifacts/pr_qubits.wxf
#| style: Output
```

<!-- => {"qA1"} -->

`conn["Calibration", qubit]` is the flattened per-qubit calibration snapshot. It hides the cloud's nested state schema and surfaces just the fields <code>[QUAProgram]()</code> reads: readout angle, duration, and amplitude; x180 amplitude; DRAG envelope; and the flux operating-point bias:

```wl
#| eval: false
Keys @ cloudConn["Calibration", "qA1"]
```

```wl
#| file: artifacts/pr_calibration_keys.wxf
#| style: Output
```

<!-- => {"Qubit", "XYFrequency", "XYDriveAmplitude", "ReadoutAmplitude", "FluxBiasValue", ...} -->

`conn["Properties"]` is the sorted catalog of every readable key: the stored fields joined with the computed names `"Calibration"`, `"Qubits"`, `"Ports"`, and the device-error-model views (`"DeviceModel"`, `"GateErrors"`, `"GateDurations"`, `"ReadoutErrors"`, `"Coherence"`, `"CouplingMap"`, `"CZErrors"`, `"CZBellFidelity"`, `"TargetSpec"`, `"QiskitTarget"`, and the `"ErrorMap"` diagnostic plot). It also lists internal plumbing keys such as `"PythonSession"` (and `"CredentialKey"` in Simulator mode) that hold no user-facing value:

```wl
#| eval: false
cloudConn["Properties"]
```

```wl
#| file: artifacts/pr_properties.wxf
#| style: Output
```

<!-- => {"Address", "Backend", "Calibration", "Coherence", "Connected", "Controllers", "CouplingMap", "CZBellFidelity", "CZErrors", "DeviceModel", "Error", "ErrorMap", "GateDurations", "GateErrors", "Mode", "Ports", "Properties", "QiskitTarget", "Qubits", "ReadoutErrors", "Rights", "State", "Summary", "TargetSpec", "TranspilerTarget", "Version", "Wiring", ...} -->

### Device error model

The error-model accessors are projections of one parsed model and are all physical-index keyed. Open a Cloud handle:

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud"]
```

```wl
#| file: artifacts/pr_devmodel_qm.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

`"DeviceModel"` is the normalized model parsed from the raw `"TranspilerTarget"` blob: `"Gates"` (gate name -> locus -> the published per-locus properties, e.g. `<|"Error", "Duration", "BellStateFidelity"|>` for a `cz` pair, where a locus is a qubit index or a directed `{i, j}` pair; every field the device publishes is kept), `"Readout"`, `"Coherence"`, `"Reset"`, an `"Unknown"` bucket for any unrecognized entry, and `"Meta"` (the physical qubit list and gate names):

```wl
#| eval: false
qm["DeviceModel"]["Meta"]
```

```wl
#| file: artifacts/pr_devmodel_meta.wxf
#| style: Output
```

<!-- => <|"Source" -> "transpiler_target", "PhysicalQubits" -> {0, 1, ..., 12, 14, ..., 20}, "GateNames" -> {"x", "cz", "rz", "sx"}|> -->

`"GateErrors"` / `"GateDurations"` are the Error / Duration projections of `"Gates"`; with a gate-name argument they return that gate's map. The generic `qm["GateMetric", gate, metric]` projects any published field, so `"GateErrors"` / `"GateDurations"` / `"CZBellFidelity"` are all the same projection at `"Error"` / `"Duration"` / `"BellStateFidelity"`. `"CZErrors"` equals `qm["GateErrors", "cz"]`, `"CZBellFidelity"` equals `qm["GateMetric", "cz", "BellStateFidelity"]`, and `"CouplingMap"` equals the cz keys:

```wl
#| eval: false
qm["CZErrors"] === qm["GateErrors", "cz"]
```

```wl
#| file: artifacts/pr_czerrors_eq.wxf
#| style: Output
```

<!-- => True -->

```wl
#| eval: false
qm["CZBellFidelity"] === qm["GateMetric", "cz", "BellStateFidelity"]
```

```wl
#| file: artifacts/pr_czbell_eq.wxf
#| style: Output
```

<!-- => True -->

`"ReadoutErrors"` is the per-qubit measurement error and `"Coherence"` the per-qubit `<|"T1", "T2star"|>` in ns. `"TargetSpec"` and `"QiskitTarget"` assemble these into an error-aware transpiler target (see Applications). Physical indices here are orthogonal to the qubit *names* of `"Qubits"` / `"Calibration"`:

```wl
#| eval: false
{qm["Qubits"][[;; 3]], Keys[qm["ReadoutErrors"]][[;; 3]]}
```

```wl
#| file: artifacts/pr_names_vs_idx.wxf
#| style: Output
```

<!-- => {{"qA1", "qA2", "qA3"}, {0, 1, 2}}  (names vs physical indices) -->

## Possible Issues

### Unrecognized "Mode" value

`QUAConnect::badMode` fires and a `Failure["BadMode", …]` is returned when `"Mode"` is neither `"Direct"` nor `"Cloud"`:

```wl
#| eval: false
QUAConnect["192.168.1.1", "Mode" -> "Bogus"]
```

```wl
#| file: artifacts/iss_badmode.wxf
#| style: Output
```

<!-- => Failure["BadMode", <|"Mode" -> "Bogus", ...|>] -->

---

### Python or qm-qua not installed

`QUAConnect::noPython` fires and a `Failure["NoPython", …]` is returned when Python or its quantum-machines bindings are missing:

```wl
#| eval: false
QUAConnect["192.168.1.1"]
```

```wl
#| file: artifacts/iss_nopython.wxf
#| style: Output
```

<!-- => Failure["NoPython", <|"Address" -> "192.168.1.1", ...|>] -->

---

### Cloud-mode "Backend" is not a string

`QUAConnect::missingBackend` fires and a `Failure["MissingBackend", …]` is returned when the resolved Cloud backend is not a string:

```wl
#| eval: false
QUAConnect["dummy", "Mode" -> "Cloud", "Backend" -> 42]
```

```wl
#| file: artifacts/iss_missingbackend.wxf
#| style: Output
```

<!-- => Failure["MissingBackend", <|"Got" -> 42, ...|>] -->

---

### No JWT cached for the backend

`QUAConnect::noCloudToken` fires and a `Failure["NoCloudToken", …]` is returned when ``~/.config/iqcc_cloud/config.toml`` has no ``[tokens]`` entry for the backend. Refresh with <code>[QUACloudToken]()</code>:

```wl
#| eval: false
QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/iss_nocloudtoken.wxf
#| style: Output
```

<!-- => Failure["NoCloudToken", <|"Backend" -> "arbel", "ConfigPath" -> ...|>] -->

---

### Cached JWT past its expiry

`QUAConnect::cloudTokenExpired` fires and a `Failure["CloudTokenExpired", …]` is returned when the cached JWT for the backend has expired:

```wl
#| eval: false
QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/iss_tokenexpired.wxf
#| style: Output
```

<!-- => Failure["CloudTokenExpired", <|"Backend" -> "arbel", "Expires" -> ...|>] -->

---

### iqcc_cloud_client not installed

`QUAConnect::noIQCCClient` fires and a `Failure["NoIQCCClient", …]` is returned when the ``iqcc_cloud_client`` package is not on the Python path:

```wl
#| eval: false
QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/iss_noiqccclient.wxf
#| style: Output
```

<!-- => Failure["NoIQCCClient", <|"Backend" -> "arbel"|>] -->

---

### Cloud connect raised an exception

`QUAConnect::cloudConnectFailure` fires and a `Failure["CloudConnectFailure", …]` is returned when the `ExternalEvaluate` call into ``iqcc_cloud_client`` fails (network or server-side error):

```wl
#| eval: false
QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/iss_cloudconnectfail.wxf
#| style: Output
```

<!-- => Failure["CloudConnectFailure", <|"Backend" -> "arbel"|>] -->

---

### Cloud authentication rejected

`QUAConnect::cloudAuthFailure` fires and a `Failure["CloudAuthFailure", …]` is returned when the cloud accepts the JWT shape but rejects it on auth (token revoked or scope insufficient):

```wl
#| eval: false
QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/iss_cloudauthfail.wxf
#| style: Output
```

<!-- => Failure["CloudAuthFailure", <|"ErrorClass" -> ..., "ErrorMessage" -> ...|>] -->

---

### Calibration snapshot is stale

`QUAConnect::staleCal` is a warning issued when the cached calibration is older than `$CalibrationStalenessHours` (default `12`). The connect still succeeds; live fits (T1, Rabi, Ramsey, Echo) may be dominated by readout-angle drift. Lowering the threshold forces the warning on any non-fresh calibration:

```wl
#| eval: false
Block[{$CalibrationStalenessHours = 0},
   QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]]
```

```wl
#| file: artifacts/iss_stalecal.wxf
#| style: Output
```

<!-- => QUAConnect[...] (handle still returned; QUAConnect::staleCal printed) -->

---

### Cached JWT expires soon

`QUAConnect::tokenExpiringSoon` is a soft warning issued when the cached JWT expires within 3 days. The current connect still succeeds; refresh with <code>[QUACloudToken]()</code> before the token lapses:

```wl
#| eval: false
QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"]
```

```wl
#| file: artifacts/iss_tokenexpiring.wxf
#| style: Output
```

<!-- => QUAConnect[...] (handle still returned; QUAConnect::tokenExpiringSoon printed) -->

---

### Unknown property key

`QUAConnect::undefprop` fires and `Missing["KeyAbsent", …]` is returned when a property accessor is called with a key not in the connection's table. The catalog of valid keys lives in `conn["Properties"]`:

```wl
#| eval: false
QUAConnect["192.168.1.1"]["Bogus"]
```

```wl
#| file: artifacts/iss_undefprop.wxf
#| style: Output
```

<!-- => Missing["KeyAbsent", "Bogus"] -->

---

### Connecting with no target

`QUAConnect::missingTarget` fires and a `Failure["MissingTarget", …]` is returned when `QUAConnect` is called with no positional target and a mode other than `"Simulator"`: Direct needs a host and Cloud needs a backend, while only Simulator mode is called targetless:

```wl
QUAConnect["Mode" -> "Direct"]
```

<!-- => Failure["MissingTarget", <|"MessageTemplate" :> QUAConnect::missingTarget, "MessageParameters" :> {"Direct"}, "Mode" -> "Direct"|>] -->

---

### qm-saas authentication rejected

`QUAConnect::simAuth` fires and a `Failure["SimAuthFailure", …]` is returned when the qm-saas service rejects the stored email and password. Inspect or reset the login with <code>[QUASimulatorCredential]()</code>:

```wl
#| eval: false
QUAConnect["Mode" -> "Simulator"]
```

```wl
#| file: artifacts/iss_simauth.wxf
#| style: Output
```

<!-- => Failure["SimAuthFailure", <|"MessageTemplate" :> QUAConnect::simAuth, ...|>] -->

---

### qm-saas package not installed

`QUAConnect::qmSaasMissing` fires and a `Failure["QmSaasMissing", …]` is returned when the ``qm_saas`` package is not installed in the qm-qua Python environment; install it with ``pip install qm-saas``:

```wl
#| eval: false
QUAConnect["Mode" -> "Simulator"]
```

```wl
#| file: artifacts/iss_qmsaas.wxf
#| style: Output
```

<!-- => Failure["QmSaasMissing", <|"MessageTemplate" :> QUAConnect::qmSaasMissing, ...|>] -->

---

### Unrecognized entry in the device error model

`QUAConnect::deviceModelUnknown` is a warning issued when the backend's `transpiler_target` holds an entry the parser does not recognize (a new datatype or an unexpected shape). The entry is preserved under `conn["DeviceModel"]["Unknown"]` and left out of the error-aware target, never dropped silently. On `arbel` today the bucket is empty (no warning); a non-empty result here means the warning fired:

```wl
#| eval: false
qm["DeviceModel"]["Unknown"]
```

```wl
#| file: artifacts/iss_devmodel_unknown.wxf
#| style: Output
```

<!-- => <||>  (empty: nothing unrecognized) -->

---

### Backend publishes no error model

`QUAConnect::noDeviceModel` is a warning from `conn["TargetSpec"]` / `conn["QiskitTarget"]` when the backend exposed no `transpiler_target` gate model (a Direct-mode server, or a backend that does not publish one). The returned spec then carries connectivity only, with empty `"InstructionProperties"`:

```wl
#| eval: false
QUAConnect["192.168.1.1"]["TargetSpec"]
```

```wl
#| file: artifacts/iss_nodevicemodel.wxf
#| style: Output
```

<!-- => <|"BasisGates" -> {}, "NumQubits" -> 0, "CouplingMap" -> {}, "InstructionProperties" -> {}|>  (QUAConnect::noDeviceModel printed) -->

---

### QuantumFramework not loaded

`QUAConnect::noQuantumFramework` fires and `Missing["QuantumFrameworkNotLoaded"]` is returned when `conn["QiskitTarget"]` is called without the QuantumFramework paclet loaded. Use `conn["TargetSpec"]` for a plain [Association]() instead, or load the paclet first:

```wl
#| eval: false
qm["QiskitTarget", {"x", "sx", "rz", "cz"}]
```

```wl
#| file: artifacts/iss_noqf.wxf
#| style: Output
```

<!-- => Missing["QuantumFrameworkNotLoaded"]  (when Wolfram`QuantumFramework` is not on $Packages) -->

## Neat Examples

### The whole chip as one error map

A Cloud handle's entire calibrated error model condenses into a single figure with `conn["ErrorMap"]`. (Output below is from a live `arbel` connection.) Open the handle:

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud"]
```

```wl
#| file: artifacts/neat_qm.wxf
#| style: Output
```

<!-- => the cloud connection handle -->

The default is a four-channel dark-background map: each bond is colored by its log per-gate `cz` RB error and thickened by its Bell fidelity, and each qubit is sized by its readout error and filled by its `T1` on an avocado ramp (bright = short-lived). A qubit that is both hard to read out and short-lived stands out as a big bright disk; the uncalibrated qubit is a dashed defect site. Hovering any bond or qubit reveals its exact numbers, and the four legends below decode the channels:

```wl
#| eval: false
qm["ErrorMap"]
```

```wl
#| file: artifacts/neat_errormap.wxf
#| style: Output
```

<!-- => a Legended dark-background graph: 20 active qubits on the chip grid plus 1 dashed inactive site, 28 directed cz bonds colored by RB error and thickened by Bell fidelity, vertices sized by readout error and avocado-colored by T1, with cz-RB-error, Bell-fidelity, T1, and readout-error legends below -->

Every channel is reconfigurable. For a screening view that makes the worst pairs the boldest, swap edge thickness to Bell infidelity; for a printable figure, switch to the light theme:

```wl
#| eval: false
qm["ErrorMap", "EdgeThickness" -> "BellInfidelity", Background -> Automatic]
```

```wl
#| file: artifacts/neat_errormap_light.wxf
#| style: Output
```

<!-- => the same map on a white background, now with the worst-Bell pairs drawn thickest (thickness = Bell infidelity) -->


