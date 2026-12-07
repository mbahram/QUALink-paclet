---
Template: Symbol
Name: QUAExecute
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUAExecute
Keywords: [QUAExecute, QUALink, OPX, OPX1000, IQCC, Arbel, execute, job, atomic execute, streams, qm-qua, hardware]
SeeAlso: [QUAConnect, QUAProgram, QUAFetch, QUAControllerSimulate]
RelatedTutorials: [QUALinkWorkflow, CloudExecutionOnIQCC]
RelatedGuides: [QUALink]
Links: ["[Quantum Machines QUA documentation](https://docs.quantum-machines.co/)"]
---

## Usage

<code>[QUAExecute]()[$qm$, $prog$]</code> submits the compiled program $prog$ to the OPX through the connection $qm$, dispatching on the connection mode and returning a job handle that carries the job ID, status, progress, and pre-fetched I/Q streams.

## Details & Options

- The result is a `QUAExecute` object wrapping an [Association](); read a field with `job["prop"]`, and the full key catalog with `job["Properties"]`.
- Submission is atomic. Direct mode runs a single `ExternalEvaluate` block (open_qm, validate_qua_config, execute, wait_for_all_values) and returns only once the streams are populated. Cloud mode is likewise synchronous because the IQCC adapter's ``execute()`` blocks. There is no live job handle, no pause or resume, no IO values, and no input streams; anything adaptive drops to Python.
- The connection's `qm["Mode"]` selects the path: Direct wraps bare ``qm.QuantumMachinesManager(host=...).execute``, Cloud wraps the ``iqcc_cloud_client`` adapter. Both expose the same property surface.
- Both arguments are typed: the first must be a <code>[QUAConnect]()</code> handle, the second a compiled <code>[QUAProgram]()</code>. A call with any other argument shape stays unevaluated.
- Direct-mode submission passes through typed failure surfaces before the QM session opens: `Failure["NotConnected", …]` (when `qm["Connected"]` is `False`), `Failure["QmQuaVersionMismatch", …]` (server ``qm.__version__`` outside the pinned range in ``PacletInfo.wl``), and `Failure["ConfigInvalid", …]` (server ``qmm.validate_qua_config`` rejected). A bare `ExternalEvaluate` failure falls through to an Error-status handle.
- Cloud-mode submission stamps the connection's calibration snapshot (timestamp, age, producer, staleness flag) onto the result so downstream fits know which calibration produced their data.
- `job["Cancel"]` is an action accessor: evaluating it cancels the job rather than returning a value. Direct mode calls ``qmm.get_job(id).cancel()``; Cloud mode probes `cancel`, `cancel_run`, and `stop` on the IQCC client and reports `"Unsupported"` when none is exposed.
- The handle exposes `"Status"`, `"Streams"`, `"ID"`, `"Progress"`, `"ShotsCompleted"`, `"Elapsed"`, `"ETA"`, and `"Cancel"` as its user-facing properties.
- Property access on a stored key returns its value directly; a key the dispatcher cannot resolve emits `QUAExecute::undefprop` and returns `Missing["KeyAbsent", key]`, while a stored key whose value is itself a `Failure` re-emits that `Failure` with `QUAExecute::failprop`.

## Basic Examples

Submit a compiled program to the OPX through an open cloud connection; the returned handle's `Status` reports "Completed" once the atomic execute block returns:

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
prog = QUAProgram[
   "Qubit"     -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9,
   "Amplitude" -> Range[0, 1, 0.02],
   "Hardware"  -> qm,
   "QubitMap"  -> <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>];
job = QUAExecute[qm, prog]
```

<!-- => QUAExecute[<|"ID" -> "cloud-arbel", "Status" -> "Completed", "Streams" -> <|"I" -> {...}, "Q" -> {...}|>, ...|>] -->

A returned handle has the same shape whether it came from hardware or was built in-kernel, so the rest of these examples use a local mock job. Build one carrying a completed-run payload; the bare object renders as a summary box:

```wl
job = QUAExecute[<|"ID" -> "job-001", "Status" -> "Completed", "Progress" -> 1.,
   "Elapsed" -> Quantity[12, "Seconds"], "ETA" -> Quantity[0, "Seconds"],
   "ShotsCompleted" -> 600, "TotalShots" -> 600, "Name" -> "Power Rabi",
   "Error" -> None, "Address" -> "192.168.1.1",
   "Streams" -> <|"I" -> {0.12, 0.31, 0.55}, "Q" -> {0.08, 0.21, 0.45}|>|>]
```

Inspect the status of a completed job, the universal check before consuming streams:

```wl
job["Status"]
```

The `Streams` association carries the pre-fetched I/Q payload, the same data <code>[QUAFetch]()</code> reshapes into a [Tabular]():

```wl
job["Streams"]
```

## Scope

### Direct vs Cloud dispatch

`QUAExecute` takes a uniform pair, the connection and the program; the path is decided by `qm["Mode"]`. Direct calls a local QMM server via ``qm.QuantumMachinesManager(host=...).execute``, while Cloud calls the IQCC adapter's ``execute()``. Both are synchronous and produce the same property surface, so the same invocation works for either backend; the Basic Examples above show the canonical cloud submission.

### The completed-job property surface

Every accessor reads from the wrapped Association. Build a completed-job mock:

```wl
completedJob = QUAExecute[<|"ID" -> "job-001", "Status" -> "Completed",
   "Progress" -> 1., "Elapsed" -> Quantity[12, "Seconds"],
   "ETA" -> Quantity[0, "Seconds"], "ShotsCompleted" -> 600, "TotalShots" -> 600,
   "Name" -> "Power Rabi", "Error" -> None, "Address" -> "192.168.1.1",
   "Streams" -> <|"I" -> {0.12, 0.31, 0.55}, "Q" -> {0.08, 0.21, 0.45}|>|>]
```

`Properties` is the sorted catalog of every available key, including the action accessor `"Cancel"`:

```wl
completedJob["Properties"]
```

The status reports the terminal state of the run:

```wl
completedJob["Status"]
```

The streams hold the pre-fetched I/Q payload:

```wl
completedJob["Streams"]
```

### Inspecting a running job

While a job runs, its live properties update; reading them is the out-of-kernel way to watch progress. Build a running-job mock:

```wl
runningJob = QUAExecute[<|"ID" -> "job-002", "Status" -> "Running",
   "Progress" -> 0.42, "Elapsed" -> Quantity[12, "Seconds"],
   "ETA" -> Quantity[16, "Seconds"], "ShotsCompleted" -> 210, "TotalShots" -> 500,
   "Name" -> "Power Rabi", "Error" -> None, "Address" -> "192.168.1.1",
   "Streams" -> <||>|>]
```

The live status, progress fraction, and estimated time remaining read out as a triple:

```wl
{runningJob["Status"], runningJob["Progress"], runningJob["ETA"]}
```

## Options

## Applications

## Properties and Relations

### Identity and status

Build a completed-job mock:

```wl
completedJob = QUAExecute[<|"ID" -> "job-001", "Status" -> "Completed",
   "Progress" -> 1., "Elapsed" -> Quantity[12, "Seconds"],
   "ETA" -> Quantity[0, "Seconds"], "ShotsCompleted" -> 600, "TotalShots" -> 600,
   "Name" -> "Power Rabi", "Error" -> None, "Address" -> "192.168.1.1",
   "Streams" -> <|"I" -> {0.12, 0.31, 0.55}, "Q" -> {0.08, 0.21, 0.45}|>|>]
```

`"ID"` is the job identifier, server-assigned in Direct mode and adapter-assigned in Cloud mode; it is stable across the lifetime of the handle:

```wl
completedJob["ID"]
```

`"Status"` is the universal check before consuming streams, one of "Running", "Completed", or "Error":

```wl
completedJob["Status"]
```

### Streams payload

Build a completed-job mock carrying an I/Q payload:

```wl
completedJob = QUAExecute[<|"ID" -> "job-001", "Status" -> "Completed",
   "Progress" -> 1., "ShotsCompleted" -> 600, "TotalShots" -> 600,
   "Name" -> "Power Rabi", "Error" -> None, "Address" -> "192.168.1.1",
   "Streams" -> <|"I" -> {0.12, 0.31, 0.55}, "Q" -> {0.08, 0.21, 0.45}|>|>]
```

`"Streams"` is the pre-fetched I/Q payload from the atomic execute block, which <code>[QUAFetch]()</code> reshapes into a [Tabular]():

```wl
completedJob["Streams"]
```

The stream keys are the readout quadratures the program declared:

```wl
Keys @ completedJob["Streams"]
```

### Live progress

Build a running-job mock:

```wl
runningJob = QUAExecute[<|"ID" -> "job-002", "Status" -> "Running",
   "Progress" -> 0.42, "Elapsed" -> Quantity[12, "Seconds"],
   "ETA" -> Quantity[16, "Seconds"], "ShotsCompleted" -> 210, "TotalShots" -> 500,
   "Name" -> "Power Rabi", "Error" -> None, "Address" -> "192.168.1.1",
   "Streams" -> <||>|>]
```

`"Progress"` is the fraction of total shots completed, from 0.0 to 1.0:

```wl
runningJob["Progress"]
```

`"ShotsCompleted"` is the absolute number of shots finished:

```wl
runningJob["ShotsCompleted"]
```

`"Elapsed"` is the wall-clock duration since submission, a [Quantity]():

```wl
runningJob["Elapsed"]
```

`"ETA"` is the estimated time remaining, also a [Quantity](); it approaches zero as `"Progress"` approaches 1.0:

```wl
runningJob["ETA"]
```

### Control actions

Build a running-job mock:

```wl
runningJob = QUAExecute[<|"ID" -> "job-002", "Status" -> "Running",
   "Progress" -> 0.42, "Elapsed" -> Quantity[12, "Seconds"],
   "ETA" -> Quantity[16, "Seconds"], "ShotsCompleted" -> 210, "TotalShots" -> 500,
   "Name" -> "Power Rabi", "Error" -> None, "Address" -> "192.168.1.1",
   "Streams" -> <||>|>]
```

`job["Cancel"]` is an action accessor: evaluating it cancels the running job rather than returning a value, probing the live backend through `ExternalEvaluate`. Direct mode calls ``qmm.get_job(id).cancel()`` on the live manager, while Cloud mode probes `cancel`, `cancel_run`, and `stop` on the IQCC client at runtime:

```wl
#| eval: false
runningJob["Cancel"]
```

<!-- => <|"Status" -> "Cancelled", "Message" -> "Job job-002 cancelled via get_job."|> -->

## Possible Issues

### Connection is not open

`QUAExecute::notConnected` fires and a `Failure["NotConnected", …]` is returned when `qm["Connected"]` is `False`; the guard runs before any QM session is opened, so a closed connection fails locally without touching hardware. Submit through a closed mock connection:

```wl
QUAExecute[QUAConnect[<|"Connected" -> False, "Mode" -> "Direct"|>],
   QUAProgram["Qubit" -> {5.1*^9, Exp[-(t - 20)^2/100], {t, 0, 40}}]]
```

---

### qm-qua version outside the tested range

`QUAExecute::versionMismatch` fires and a `Failure["QmQuaVersionMismatch", …]` is returned when the server's ``qm.__version__`` falls outside the window declared in ``PacletInfo.wl`` (QmQuaVersionMin to QmQuaVersionMax). The check runs server-side before open_qm, so triggering it needs a live server whose installed qm-qua is out of range:

```wl
#| eval: false
QUAExecute[qm, prog]
```

```wl
#| file: artifacts/exec_versionmismatch.msg1.wxf
#| style: Message
```

```wl
#| file: artifacts/exec_versionmismatch.wxf
#| style: Output
```

---

### Server rejected the configuration

`QUAExecute::configInvalid` fires and a `Failure["ConfigInvalid", …]` is returned when the server's ``qmm.validate_qua_config`` rejects the generated configuration. The QM server is the schema authority, so QUALink does not reimplement validation, and surfacing this needs a live server to validate against:

```wl
#| eval: false
QUAExecute[qm, brokenProg]
```

```wl
#| file: artifacts/exec_configinvalid.msg1.wxf
#| style: Message
```

```wl
#| file: artifacts/exec_configinvalid.wxf
#| style: Output
```

---

### Program built without a hardware connection

`QUAExecute::uncalibrated` is a warning issued at execute time when the submitted program was built with `"Hardware" -> Automatic` (its `"HardwareProvenance"` is `"None"`), so its config uses idealized defaults (LO/IF, time-of-flight, readout weights, pulse shapes) that need not match the QPU. The job still runs; rebuild with `QUAProgram[…, "Hardware" -> conn]` for a device-calibrated config. Submit a program built with no `"Hardware"` to the backend:

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
prog = QUAProgram["Qubit" -> {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
   "Resonator" -> 6.012*^9, "Amplitude" -> Range[0, 1, 0.02]];
QUAExecute[qm, prog]
```

<!-- => QUAExecute[<|"Status" -> "Completed", ...|>] (QUAExecute::uncalibrated printed) -->

---

### Unknown property key

`QUAExecute::undefprop` fires and `Missing["KeyAbsent", …]` is returned when a property accessor is called with a key not in the job's table. Build a mock job:

```wl
mockJob = QUAExecute[<|"ID" -> "job-001", "Status" -> "Completed",
   "Streams" -> <|"I" -> {0.12, 0.31}, "Q" -> {0.08, 0.21}|>|>]
```

Accessing an unknown key returns Missing, and the catalog of valid keys lives in `mockJob["Properties"]`:

```wl
mockJob["Bogus"]
```

---

### Property computation failed

`QUAExecute::failprop` fires when a stored property's value is itself a `Failure`, for example a stream fetch that expired after submission and was stored as a `Failure`. Build a mock job whose Streams were stored as a Failure:

```wl
mockJob = QUAExecute[<|"ID" -> "job-003", "Status" -> "Error",
   "Streams" -> Failure["StreamFetch", <|"Reason" -> "fetch expired after submission"|>]|>]
```

Reading it re-emits that inner Failure, preserving it for diagnostics:

```wl
mockJob["Streams"]
```

## Neat Examples
