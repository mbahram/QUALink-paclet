---
Template: TechNote
Name: CloudExecutionOnIQCC
Title: Cloud Execution on IQCC
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/tutorial/CloudExecutionOnIQCC
Keywords: [QUALink, IQCC, cloud, Arbel, JWT, OPX1000, calibration, QUAConnect, QUACloudToken, QUAExecute, QUAFetch, QUAProgram, measurement mode]
RelatedGuides: [QUALink]
RelatedTutorials: [QUALinkWorkflow, OneSpecThreeConsumers, QUALinkAndTransmonLab, SingleQubitCharacterization]
---

JWT setup, cloud connect, automatic hardware derivation, and the typed failure surfaces. Cloud mode lets a Wolfram Language user drive a real OPX1000 on the IQCC cluster without provisioning a local QMM server, and the entire workflow stays inside the same [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) / [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) / [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) surface used in Direct mode.

## Why Cloud mode is different

The IQCC cloud lets a Wolfram Language user execute a QUALink program against real OPX1000 hardware (for example the `"arbel"` backend) without provisioning a local QMM server. Cloud mode is built on top of `iqcc_cloud_client`: a JWT cached at `~/.config/iqcc_cloud/config.toml` authenticates each session, and the live cloud-state blob exposes the qubit wiring and per-qubit calibration that QUALink auto-derives into the OPX config.

This tutorial walks the end-to-end Cloud workflow: token management, connection, automatic hardware derivation, calibration access, and the typed failures you will encounter at each step.

```wl
#| eval: false
Needs["WolframQuantumComputation`QUALink`"]
```

## Token management

The JWT comes from the IQCC dashboard (https://cloud.i-qcc.com). Tokens are short-lived (about two weeks on Arbel). [QUACloudToken](paclet:WolframQuantumComputation/QUALink/ref/QUACloudToken) inspects, installs, and refreshes the cached tokens, interchangeable with the `iqcc-cloud` CLI; either tool can read or write the same TOML file.

List all cached tokens with their statuses:

```wl
#| eval: false
QUACloudToken[]
```

Status values are `"OK"`, `"ExpiringSoon"` (< 3 days remaining), `"Expired"`, `"NoToken"`, or one of three diagnostic codes. When a token is expiring or expired, install a fresh JWT from the dashboard:

```wl
#| eval: false
QUACloudToken["arbel" -> "eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9..."]
```

The JWT shape is validated (three non-empty base64-url parts) before the file is touched: malformed tokens return `Failure["BadJWT", ...]` without mutating state. The file is written `chmod 0o600`.

## Connection

With a valid token in place, open the connection:

```wl
#| eval: false
qm = QUAConnect["arbel", "Mode" -> "Cloud", "Backend" -> "arbel"];
```

[QUAConnect](paclet:WolframQuantumComputation/QUALink/ref/QUAConnect) runs a preflight JWT check. A missing token short-circuits to `Failure["NoCloudToken", ...]` before invoking `iqcc_cloud_client`; an expired token returns `Failure["CloudTokenExpired", ...]`. The reason for the preflight: `iqcc_cloud_client` does not raise on expired tokens during `.access_rights` or `.summary()`; it logs and returns empty data. Without the preflight, a Cloud-mode session would silently come back with `Connected -> True` and zero rights.

```wl
#| eval: false
{qm["Connected"], qm["Mode"], qm["Backend"]}
```

```wl
#| file: artifacts/CloudExecutionOnIQCC/cell-005.wxf
#| style: Output
```

A Cloud connect also fetches the backend's `transpiler_target`, the machine-readable device description a gate-level transpiler needs: `qm["CouplingMap"]` (directed `cz` pairs), `qm["CZErrors"]` and `qm["CZBellFidelity"]` (per-pair gate error and Bell-state fidelity), and `qm["DeviceModel"]` / `qm["TargetSpec"]` (the full normalized error model and a QiskitTarget spec). Those drive gate-level transpilation of QuantumFramework circuits onto the device; this tutorial stays on the pulse-level execution path.

## Auto-derived hardware profile

The big win of Cloud mode is that the hardware specification (controllers, FEMs, upconverters, port assignment, mixer correction matrices) lives on the cloud state and is pulled into [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) automatically. Pass the connection handle as `"Hardware"` and add a `"QubitMap"` naming the qubit each element targets:

```wl
#| eval: false
cal = qm["Calibration", "qA1"];
prog = QUAProgram[
  "Qubit"          -> {cal["XYFrequency"], Exp[-(t - 24)^2/200], {t, 0, 48}},
  "Resonator"      -> cal["ResonatorFrequency"],
  "Amplitude"      -> Range[0, 1.99, 0.05],
  "Averages"       -> 500,
  "Thermalization" -> 100000,
  "DriveShape"     -> "Calibrated",
  "Hardware"       -> qm,
  "QubitMap"       -> <|"Qubit" -> "qA1.xy", "Resonator" -> "qA1.rr"|>];
```

The hardware part of the config (controllers `con1`, `con2`, MW-FEM band selection, upconverter LO frequencies, port indices, DRAG correction matrices) is built from `qm["Wiring"]` matched against the qubit map. A manual `"Hardware" -> <|...|>` Association is always supported as an escape hatch.

## Calibration access

The cloud state also carries per-qubit calibration: the readout integration angle, the calibrated readout pulse duration and amplitude, the x180 amplitude and DRAG parameters, and the flux operating-point bias. [QUAProgram](paclet:WolframQuantumComputation/QUALink/ref/QUAProgram) resolves these via a priority chain: explicit user option, then calibration from `qm`, then per-element default.

```wl
#| eval: false
Keys @ qm["Calibration", "qA1"]
```

```wl
#| file: artifacts/CloudExecutionOnIQCC/cell-007.wxf
#| style: Output
```

When `"Hardware" -> qm` is supplied, ReadoutAngle / ReadoutDuration / ReadoutAmplitude / DriveAmplitude / FluxBias resolve from the calibration snapshot automatically unless the user overrides them. Set `"DriveShape" -> "Calibrated"` to also inject the calibrated DragCosine envelope; `"FluxBias" -> Off` disables flux entirely.

## Submission

The submission API is identical to Direct mode:

```wl
#| eval: false
job = QUAExecute[qm, prog]
```

```wl
#| file: artifacts/CloudExecutionOnIQCC/cell-008.wxf
#| style: Output
```

```wl
#| eval: false
measurement = QUAFetch[job]
```

```wl
#| file: artifacts/CloudExecutionOnIQCC/cell-009.wxf
#| style: Output
```

The `iqcc_cloud_client` adapter's `execute()` is synchronous: [QUAExecute](paclet:WolframQuantumComputation/QUALink/ref/QUAExecute) returns only when the streams are already in hand. There is no live polling loop on the WL side.

The in-phase quadrature against the drive amplitude traces the Rabi oscillation of qA1:

```wl
#| eval: false
ListLinePlot[Transpose[{Normal @ measurement[All, "SweepValue"],
    Normal @ measurement[All, ExtendedKey["Resonator", "I"]]}],
  Frame -> True, FrameLabel -> {"drive amplitude (fraction of calibrated)", "I (V\[CenterDot]ns)"},
  PlotMarkers -> Automatic]
```

```wl
#| file: artifacts/CloudExecutionOnIQCC/cell-010.wxf
#| style: Output
```

## Measurement-mode hardware availability

QUALink emits the QUA-SDK primitives for every measurement mode (DualDemodFull, DualDemodSliced, DualDemodMovingWindow, DualDemodAccumulated, RawADC, TimeTagging) on every OPX variant. On a Direct-mode QMM or an OPX+ on premise, all six modes round-trip end-to-end. On the IQCC Arbel cluster (OPX1000 + MW-FEM), the production deployment currently accepts only a subset. This is an Arbel deployment limitation, not a QUALink emission bug.

As of 2026-05-19 the Arbel-qA1 status is:

Supported: DualDemodFull (default, averaged or with `"SaveAll" -> True` per shot). Hardware verification passes 21/21 tests at ~1.2 s QPU.

Rejected at server-side compile: DualDemodSliced, DualDemodMovingWindow, DualDemodAccumulated, and RawADC. Each rejection returns metadata streams only (no I/Q payload), which [QUAFetch](paclet:WolframQuantumComputation/QUALink/ref/QUAFetch) surfaces as a clear `QUAFetch::jobError`. TimeTagging is not tested (no SPCM / edge detector wired on Arbel).

The snapshot tests plus the `qm.qua` client-side compile confirm QUALink's emission is correct for every mode; the limitation is on the production MW-FEM deployment. The minimal verification probe is `Tests/HardwareRabi_arbel_NewModes.wl` in the [QUALink source repository](https://github.com/mbahram/QUALink). Re-run that script after QM / IQCC announce support for the new modes on MW-FEM to confirm the modes light up end-to-end. The script is idempotent and costs zero QPU on rejected runs (the failures happen in compile, before reaching the QPU).

## Failure modes

Every adverse path is a typed Failure:

`Failure["NoCloudToken"]` (no `[tokens].<backend>` entry), `Failure["CloudTokenExpired"]` (token expired), `Failure["NoIQCCClient"]` (`iqcc_cloud_client` not installed), `Failure["CloudConnectFailure"]` (connect raised), `Failure["CloudAuthFailure"]` (adapter rejected auth), and `Failure["MissingBackend"]` (Backend option is non-string).

All emit the QF-style red Message banner in the front end and carry MessageTemplate / MessageParameters in their Association for programmatic consumers.
