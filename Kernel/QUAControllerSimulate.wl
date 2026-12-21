(* ::Package:: *)

(* WolframQuantumComputation`QUALink`QUAControllerSimulateImpl`: Simulation on QMM or local fallback *)
(* Timeline-based simulation engine with full QUA feature coverage *)

BeginPackage["WolframQuantumComputation`QUALink`QUAControllerSimulateImpl`", {"WolframQuantumComputation`QUALink`", "WolframQuantumComputation`QUALink`Common`"}];

(* Forward declarations: see CLAUDE.md "Submodule context layout". *)
{
  $propertyGuideDrillSim,
  iAdvanceClock, iAmplitudeOf, iAutoExtendCycles,
  iBuildAmplitude, iBuildEnvelope, iBuildIQ,
  iBuildSweepAmplitude, iBuildSweepEnvelope, iBuildSweepIQ,
  iDriveClockFallback, iEnvelopeOf, iExecuteTimeline, iIQOf,
  iLocalSimulate, iPairWithTime, iPlayRecord, iProcessOp,
  iPropertyGuideDrillSim, iPropertyGuideSim,
  iPushAdc, iPushDigital, iPushEvent, iPushPlayed,
  iRenderWaveforms, iResolveDurationCycles,
  iSetElementField, iSetElementFields,
  iSimConfigPython, iSimResultIngestPython, iSimulateSweep,
  iAutoPlotSimulate,
  iSimulateVia, iAssembleSimResult, iSimEvaluatePython,
  iSaaSSimulatePython, iSaaSAuthProbePython, iQOPVersionForProgram,
  iWarnSaaSVersionMismatch
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAControllerSimulate::irMissing =
  "requires progData[\"IR\"]; regenerate the QUAProgram.";

QUAControllerSimulate::localFallback =
  "QMM simulation unavailable (`1`); falling back to local timeline \
simulation. Pass a connected QUAConnect[...] and ensure Python + qm-qua \
are installed to use the QMM simulator instead.";

QUAControllerSimulate::durationAuto =
  "`1` sweep span (max `2` ns) exceeds the requested DurationCycles \
(`3` cycles = `4` ns). Extending integration window to `5` cycles \
(= `6` ns) so QUAPhysics's Lindblad solve covers every sweep point. \
Pass an explicit \"DurationCycles\" larger than `7` to silence this.";

QUAControllerSimulate::undefprop =
  "property `1` is undefined for this object. Use obj[\"Properties\"] to list \
the available properties.";

QUAControllerSimulate::failprop =
  "property `1` computation returned a Failure: `2`.";

QUAControllerSimulate::saasVersionMismatch =
  "the qm-saas simulator generation `1` does not match this program's \
controller family (`2`). The cloud waveforms may not reflect your hardware. \
Pin a matching \"QOPVersion\" on QUAConnect (v2_x for OPX+, v3_x for OPX1000).";

(* iPack / iMakeSparse are imported from WolframQuantumComputation`QUALink`Common`. *)

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAControllerSimulate                                                                *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

Options[QUAControllerSimulate] = {
  "DurationCycles" -> 1000,
  (* "Duration" is a user-facing alias for "DurationCycles". When set (any
     numeric value), it overrides "DurationCycles". Default Automatic means
     "fall back to whatever DurationCycles is set to". This resolves the
     longstanding doc-vs-kernel mismatch where ::usage advertised "Duration"
     but Options[] declared only "DurationCycles", causing OptionValue::nodef
     warnings on user calls that followed the documented API. *)
  "Duration" -> Automatic,
  (* Loopback: None, or a list of port pairs where each pair is
       {{srcController, srcPort}, {dstController, dstPort}}.
     Example:
       "Loopback" -> {{{"con1", 1}, {"con1", 2}}}
     threads into qm.LoopbackInterface([("con1", 1, "con1", 2)], ...). *)
  "Loopback" -> None,
  (* Gaussian noise power (W) on the simulated ADC path. Applied via
     LoopbackInterface(noisePower=...); 0 means no noise. *)
  "Noise" -> 0.0
};

(* Resolve the duration option: explicit "Duration" wins, else "DurationCycles". *)
iResolveDurationCycles[opts___] := With[
  {durArg = OptionValue[QUAControllerSimulate, {opts}, "Duration"]},
  If[durArg === Automatic,
    OptionValue[QUAControllerSimulate, {opts}, "DurationCycles"],
    durArg]];


(* Auto-extend the integration window when a time-domain sweep ("Wait" or
   "Duration") would otherwise overshoot the requested DurationCycles. Without
   this bump, NDSolve inside QUAPhysics is asked to evaluate the timeline
   beyond its interpolating-function support and silently returns the ground
   state for the overshooting sweep points. Surfaces as ::durationAuto so the
   user knows the window was widened. Handles 1D Wait/Duration sweeps and 2D
   sweeps that have a Wait/Duration axis. *)
iAutoExtendCycles[prog_QUAProgram, durationCycles_Integer] := Module[
  {progData = prog[[1]], sweepKey, sweepValues, timeAxisValues, maxSweepNs,
   neededCycles},
  sweepKey    = Lookup[progData, "SweepKey", None];
  sweepValues = Lookup[progData, "SweepValues", {}];
  timeAxisValues = Which[
    MemberQ[{"Wait", "Duration"}, sweepKey] && ListQ[sweepValues],
      sweepValues,
    sweepKey === "2D" && AssociationQ[sweepValues],
      Flatten @ KeyValueMap[
        Function[{k, v}, If[MemberQ[{"Wait", "Duration"}, k] && ListQ[v], v, {}]],
        sweepValues],
    True, {}];
  If[Length[timeAxisValues] === 0, Return[durationCycles]];
  maxSweepNs = Max[N[timeAxisValues]];
  If[maxSweepNs <= durationCycles * 4, Return[durationCycles]];
  neededCycles = Ceiling[(maxSweepNs + 2000) / 4]; (* 2 us pulse+readout buffer *)
  Message[QUAControllerSimulate::durationAuto,
    sweepKey, Round[maxSweepNs], durationCycles, durationCycles * 4,
    neededCycles, neededCycles * 4, neededCycles];
  neededCycles
];


(* --- Helper: Python snippet that constructs a SimulationConfig given the
       WL-side loopback spec + noise power. Pure-string-building so this
       is unit-testable without ExternalEvaluate. ------------------------- *)

iSimConfigPython[durationCycles_Integer, loopback_, noise_?NumericQ] := Module[
  {noiseArg, pairs, pairsPy},
  noiseArg = If[noise > 0, ", noisePower=" <> ToString[N[noise]], ""];
  Which[
    loopback === None && noise == 0,
      (* Bare config, no loopback *)
      {"from qm import SimulationConfig",
       "sim_config = SimulationConfig(duration=" <> ToString[durationCycles] <>
         ", include_analog_waveforms=True, include_digital_waveforms=True)"},

    ListQ[loopback] && MatchQ[loopback,
        {{{_String, _Integer}, {_String, _Integer}}..}],
      pairs = loopback;
      pairsPy = "[" <> StringRiffle[
        Map[Function[pair,
          "(\"" <> pair[[1, 1]] <> "\", " <> ToString[pair[[1, 2]]] <>
            ", \"" <> pair[[2, 1]] <> "\", " <> ToString[pair[[2, 2]]] <> ")"
        ], pairs],
        ", "] <> "]";
      {"from qm import SimulationConfig",
       "from qm.simulate import LoopbackInterface",
       "sim_config = SimulationConfig(duration=" <> ToString[durationCycles] <>
         ", include_analog_waveforms=True, include_digital_waveforms=True" <>
         ", simulation_interface=LoopbackInterface(" <> pairsPy <>
         noiseArg <> "))"},

    noise > 0,
      (* Noise requested but no loopback: noise goes on a trivial loopback.
         Use an empty LoopbackInterface so the noise power is applied. *)
      {"from qm import SimulationConfig",
       "from qm.simulate import LoopbackInterface",
       "sim_config = SimulationConfig(duration=" <> ToString[durationCycles] <>
         ", include_analog_waveforms=True, include_digital_waveforms=True" <>
         ", simulation_interface=LoopbackInterface([]" <>
         noiseArg <> "))"},

    True,
      {"from qm import SimulationConfig",
       "sim_config = SimulationConfig(duration=" <> ToString[durationCycles] <>
         ", include_analog_waveforms=True, include_digital_waveforms=True)"}
  ]
];


(* --- Helper: Python snippet that ingests simulate results (waveform report
       + per-controller samples) back into a serializable dict. --------- *)

iSimResultIngestPython[] := StringRiffle[{
  "# Ingest simulate results safely: the exact shape varies between",
  "# qm-qua versions, so we degrade gracefully on any exception.",
  "_analog = {}",
  "_digital = {}",
  "try:",
  "    _samples = job.get_simulated_samples()",
  "    for _ctrl_name in dir(_samples):",
  "        if _ctrl_name.startswith('_'):",
  "            continue",
  "        _ctrl = getattr(_samples, _ctrl_name, None)",
  "        if _ctrl is None or not hasattr(_ctrl, 'analog'):",
  "            continue",
  "        _analog[_ctrl_name] = {str(_p): list(map(float, _v))",
  "                               for _p, _v in _ctrl.analog.items()}",
  "        if hasattr(_ctrl, 'digital'):",
  "            _digital[_ctrl_name] = {str(_p): list(map(int, _v))",
  "                                    for _p, _v in _ctrl.digital.items()}",
  "except Exception as _e:",
  "    _analog = {'error': type(_e).__name__ + ': ' + str(_e)[:200]}",
  "try:",
  "    _report_str = str(job.get_simulated_waveform_report())[:4000]",
  "except Exception as _e:",
  "    _report_str = 'error: ' + type(_e).__name__"},
  "\n"];


QUAControllerSimulate[qm_QUAConnect, prog_QUAProgram, opts:OptionsPattern[]] := Module[
  {duration, progData, loopback, noise, mode, result},

  duration = iAutoExtendCycles[prog, iResolveDurationCycles[opts]];
  loopback = OptionValue["Loopback"];
  noise    = OptionValue["Noise"];
  progData = prog[[1]];

  If[!TrueQ[qm["Connected"]],
    Message[QUAControllerSimulate::localFallback, "QUAConnect handle is not connected"];
    Return[iLocalSimulate[prog, duration]];
  ];

  (* Pick the simulation transport from the handle's Mode: a rented qm-saas
     cloud instance ("Simulator") or a reachable QMM server (Direct/Cloud).
     Both transports return the same result dict, ingested the same way. *)
  mode = Lookup[qm[[1]], "Mode", "Direct"];
  result = iSimulateVia[mode, qm, prog, duration, loopback, noise];

  Which[
    MatchQ[result, _Failure],
      (* Hard, user-actionable transport failure (e.g. no credential): surface
         it, do not mask it with an idealized local result. A bare $Failed is a
         transient/Python error and falls through to the local fallback below
         (note FailureQ[$Failed] is True, so we match _Failure, not FailureQ). *)
      result,
    result === $Failed || !AssociationQ[result] || Lookup[result, "status", "ok"] =!= "ok",
      Message[QUAControllerSimulate::localFallback,
        "simulation transport returned " <>
          If[AssociationQ[result], Lookup[result, "status", "?"], ToString[Head[result]]]];
      iLocalSimulate[prog, duration],
    True,
      iAssembleSimResult[result, duration, progData, loopback, noise,
        If[mode === "Simulator", "QMSaaS", "QMM"]]
  ]
];

(* Convenience: simulate without explicit connection *)
QUAControllerSimulate[prog_QUAProgram, opts:OptionsPattern[]] :=
  iLocalSimulate[prog, iAutoExtendCycles[prog, iResolveDurationCycles[opts]]];


(* \[LongDash] Shared result assembly: turn a transport result dict into the
   QUAControllerSimulate[<data>] object. `source` records which transport ran
   ("QMM" or "QMSaaS"). Missing keys degrade to empty (older qm-qua versions or
   the degraded-ingest path). \[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash] *)
iAssembleSimResult[result_Association, duration_, progData_Association,
                   loopback_, noise_, source_String] :=
  QUAControllerSimulate[<|
    "AnalogOutputs"     -> Lookup[result, "analog",  <||>],
    "Envelopes"         -> <||>,
    "DigitalOutputs"    -> Lookup[result, "digital", <||>],
    "PlayedWaveforms"   -> {},
    "AdcAcquisitions"   -> {},
    "Events"            -> {},
    "SweepFrames"       -> <||>,
    "WaveformReport"    -> Lookup[result, "report", ""],
    "Timeline"          -> {},
    "Duration"          -> duration * 4,  (* ns *)
    "DurationCycles"    -> duration,
    "Elements"          -> Keys[progData["Elements"]],
    "ElementTypes"      -> Association @ KeyValueMap[
      #1 -> Lookup[#2, "Type", "Unknown"] &, progData["Elements"]],
    "Name"              -> progData["Name"],
    "CompilationStatus" -> "OK",
    "Source"            -> source,
    "Loopback"          -> loopback,
    "Noise"             -> noise
  |>];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Simulation transport seam: QMM host vs qm-saas cloud                       *)
(*                                                                             *)
(*  Every qm_saas-specific token in the kernel lives in this section (the      *)
(*  builders below) plus the iSimEvaluatePython seam. A change to the qm-saas  *)
(*  package is a one-section edit; nothing else in QUALink names qm_saas.      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* The Python-evaluation seam. Both transports send their emitted code through
   this one helper. In production it sets the qm-saas credentials on the
   process environment (the channel qm_saas reads) when `creds` is supplied,
   then runs ExternalEvaluate. The credentials are never interpolated into
   `code` (which stays secret-free and unit-testable) nor returned anywhere.
   A test can Block this symbol to a canned result dict, exercising the whole
   transport dispatch with no Python. *)
iSimEvaluatePython[code_String, creds_:None] := (
  If[AssociationQ[creds],
    If[StringQ[creds["Email"]],    SetEnvironment["QM_SAAS_EMAIL" -> creds["Email"]]];
    If[StringQ[creds["Password"]], SetEnvironment["QM_SAAS_PASSWORD" -> creds["Password"]]];
  ];
  Check[ExternalEvaluate["Python", code], $Failed]
);


(* QMM-host transport: a reachable QuantumMachinesManager(host=...) server. *)
iSimulateVia[mode_, qm_QUAConnect, prog_QUAProgram, duration_, loopback_, noise_] /;
    mode =!= "Simulator" := Module[
  {progData = prog[[1]], simCfgLines, code},
  simCfgLines = iSimConfigPython[duration, loopback, noise];
  code =
    "from qm import QuantumMachinesManager\n" <>
    "from qm.qua import *\n" <>
    StringRiffle[simCfgLines, "\n"] <> "\n" <>
    "import json\n" <>
    "config = " <> progData["ConfigPython"] <> "\n" <>
    progData["Python"] <> "\n" <>
    "qmm = QuantumMachinesManager(host='" <> qm["Address"] <> "')\n" <>
    "job = qmm.simulate(config, prog, sim_config)\n" <>
    iSimResultIngestPython[] <> "\n" <>
    "{'status': 'ok', 'duration': " <> ToString[duration * 4] <> ",\n" <>
    " 'analog': _analog, 'digital': _digital,\n" <>
    " 'report': _report_str}";
  With[{res = iSimEvaluatePython[code, None]},
    If[FailureQ[res], $Failed, res]]
];

(* qm-saas cloud transport: rent a simulator instance, simulate, close. A
   credential failure propagates (hard); a transport/Python failure degrades to
   $Failed so the caller falls back to the local simulator. *)
iSimulateVia["Simulator", qm_QUAConnect, prog_QUAProgram, duration_, loopback_, noise_] :=
  Module[{progData = prog[[1]], qopVer, family, creds, simCfgLines, code, res},
    qopVer = Lookup[qm[[1]], "QOPVersion", Automatic];
    family = iQOPVersionForProgram[prog];
    iWarnSaaSVersionMismatch[qopVer, prog];
    creds = WolframQuantumComputation`QUALink`SimCredential`iSimCredResolve[
      Lookup[qm[[1]], "Authentication", Automatic]];
    If[FailureQ[creds], Return[creds]];
    simCfgLines = iSimConfigPython[duration, loopback, noise];
    code = iSaaSSimulatePython[qopVer, family, simCfgLines, progData["ConfigPython"], progData["Python"]];
    res = iSimEvaluatePython[code, creds];
    If[FailureQ[res] || res === $Failed, $Failed, res]
  ];


(* \[LongDash] qm-saas Python expression for the requested QOP generation.
   An explicit version pins exactly; Automatic selects the server's latest
   version of the program's controller family (v2_x for OPX+, v3_x for
   OPX1000), so an OPX+ program is never handed an OPX1000 simulator. The
   available list moves, so we resolve it on the server, never a stale
   literal. \[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash] *)
iQOPVersionPyExpr[v_String, _]            :=
  "QOPVersion(" <> WolframQuantumComputation`QUALink`Common`iPyString[v] <> ")";
iQOPVersionPyExpr[_, family_String]       :=
  "next((v for v in _client.versions() if v.name.startswith(" <>
    WolframQuantumComputation`QUALink`Common`iPyString[family] <> ")), _client.latest_version())";


(* \[LongDash] Auth/spawn probe: validate credentials (latest_version requires
   auth) and optionally spawn+close one instance. Returns a status dict. Used
   by QUASimulatorCredential["Verify"] and QUAConnect Simulator-mode connect. *)
iSaaSAuthProbePython[doSpawn_:True] := StringRiffle[
  Join[
    {"import os",
     "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')",
     "_out = {'status': 'Unknown'}",
     "try:",
     "    from qm_saas import QmSaas, QOPVersion",
     "except Exception as _e:",
     "    _out = {'status': 'QmSaasMissing', 'detail': type(_e).__name__ + ': ' + str(_e)[:200]}",
     "else:",
     "    try:",
     "        _client = QmSaas(email=os.environ['QM_SAAS_EMAIL'], password=os.environ['QM_SAAS_PASSWORD'])",
     "        _ver = _client.latest_version()"},
    If[TrueQ[doSpawn],
      {"        with _client.simulator(_ver) as _inst:",
       "            _ = (_inst.host, _inst.port)"},
      {}],
    {"        _out = {'status': 'ok'}",
     "    except Exception as _e:",
     "        _out = {'status': 'AuthFailure', 'detail': type(_e).__name__ + ': ' + str(_e)[:200]}",
     "_out"}],
  "\n"];


(* \[LongDash] Full cloud-simulate program: spawn an instance, connect a
   QuantumMachinesManager to its (dynamic) host/port/headers, simulate inside
   the context manager (so the instance stays alive through the fetch), then
   close on block exit. Reuses iSimConfigPython / iSimResultIngestPython
   verbatim. The simulate + ingest are indented under the `with`. \[LongDash]\[LongDash]\[LongDash]\[LongDash] *)
iSaaSSimulatePython[qopVersion_, family_String, simCfgLines_List, configPython_String, pythonCode_String] :=
  Module[{indent, body},
    indent = Function[s, StringRiffle[("    " <> # &) /@ StringSplit[s, "\n", All], "\n"]];
    body = StringRiffle[{
      "qmm = QuantumMachinesManager(host=_inst.host, port=_inst.port, connection_headers=_inst.default_connection_headers)",
      "job = qmm.simulate(config, prog, sim_config)",
      iSimResultIngestPython[],
      "_result = {'status': 'ok', 'analog': _analog, 'digital': _digital, 'report': _report_str}"},
      "\n"];
    "import os\n" <>
    "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
    "from qm_saas import QmSaas, QOPVersion\n" <>
    "from qm import QuantumMachinesManager\n" <>
    "from qm.qua import *\n" <>
    StringRiffle[simCfgLines, "\n"] <> "\n" <>
    "import json\n" <>
    "config = " <> configPython <> "\n" <>
    pythonCode <> "\n" <>
    "_client = QmSaas(email=os.environ['QM_SAAS_EMAIL'], password=os.environ['QM_SAAS_PASSWORD'])\n" <>
    "_ver = " <> iQOPVersionPyExpr[qopVersion, family] <> "\n" <>
    "with _client.simulator(_ver) as _inst:\n" <>
    indent[body] <> "\n" <>
    "_result"
  ];


(* \[LongDash] OPX+ (v2_x) vs OPX1000 (v3_x) family of a program, from its
   emitted config (OPX1000 carries an FEM dict). A warning surface only; the
   simulate runs regardless. \[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash] *)
iQOPVersionForProgram[prog_QUAProgram] := If[
  StringContainsQ[Lookup[prog[[1]], "ConfigPython", ""], "fems"], "v3", "v2"];

(* Fire ::saasVersionMismatch only when the user pinned an explicit version and
   it disagrees with the program's family. Automatic resolves to the latest
   (v3 / OPX1000) inside Python at spawn time, which WL cannot see in advance,
   so we stay silent there rather than warn on a value we don't yet know. *)
iWarnSaaSVersionMismatch[Automatic, _QUAProgram] := Null;
iWarnSaaSVersionMismatch[qopVer_String, prog_QUAProgram] := Module[
  {progFamily, verMajor},
  progFamily = iQOPVersionForProgram[prog];
  verMajor = If[StringMatchQ[qopVer, "v" ~~ DigitCharacter ~~ ___],
    "v" <> StringTake[StringDrop[qopVer, 1], 1], "?"];
  If[verMajor =!= "?" && verMajor =!= progFamily,
    Message[QUAControllerSimulate::saasVersionMismatch, qopVer,
      If[progFamily === "v3", "OPX1000", "OPX+"]]]
];
iWarnSaaSVersionMismatch[_, _] := Null;



(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Timeline Executor: Execute for a single sweep point                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Execute the parsed timeline for one sweep point.
   sweepSubstitutions: <|"Duration" -> value, "Amplitude" -> value, ...|>
   Returns: <|"PlayedWaveforms" -> {...}, "AnalogOut" -> ..., ...|> *)

iExecuteTimeline[timeline_List, progData_Association,
                  sweepSubs_Association, duration_Integer] := Module[
  {elementsData, waveformsData, initElemState,
   analogOutputs, envelopes, digitalOutputs,
   driveElem, readoutElem, driveElems, readoutElems,
   finalState},

  elementsData = progData["Elements"];
  waveformsData = progData["Waveforms"];

  (* Identify primary elements for event timestamp fallback *)
  driveElems = Select[elementsData, #["Type"] === "Drive" &];
  readoutElems = Select[elementsData, #["Type"] === "Readout" &];
  driveElem = If[Length[driveElems] > 0, Keys[driveElems][[1]], None];
  readoutElem = If[Length[readoutElems] > 0, Keys[readoutElems][[1]], None];

  (* Initialize per-element state *)
  initElemState = Association @ KeyValueMap[
    Function[{elem, data},
      elem -> <|
        "Clock" -> 0,       (* current time in ns *)
        "Phase" -> 0.,      (* accumulated phase in radians *)
        "IF" -> data["IF"],  (* current intermediate frequency *)
        "DCOffset" -> 0.    (* current DC offset *)
      |>
    ],
    elementsData
  ];

  (* Walk the timeline via Fold, threading accumulated state through each op.
     State: <| "es" -> elemState, "pw" -> playedWaveforms,
               "adc" -> adcAcquisitions, "ev" -> events, "dm" -> digitalMarkers |> *)
  finalState = Fold[
    Function[{st, op},
      iProcessOp[st, op, elementsData, waveformsData, sweepSubs, driveElem, readoutElem]
    ],
    <|"es" -> initElemState, "pw" -> {}, "adc" -> {}, "ev" -> {}, "dm" -> {}|>,
    timeline
  ];

  (* \[HorizontalLine]\[HorizontalLine] Render placed waveforms into continuous arrays \[HorizontalLine]\[HorizontalLine] *)
  {analogOutputs, envelopes, digitalOutputs} =
    iRenderWaveforms[finalState["pw"], finalState["dm"],
                     elementsData, finalState["es"], duration];

  <|
    "PlayedWaveforms" -> finalState["pw"],
    "AnalogOutputs" -> analogOutputs,
    "Envelopes" -> envelopes,
    "DigitalOutputs" -> digitalOutputs,
    "AdcAcquisitions" -> finalState["adc"],
    "Events" -> finalState["ev"],
    "ElementState" -> finalState["es"]
  |>
];

(* \[HorizontalLine]\[HorizontalLine] Per-operation handler for the Fold; returns updated state \[HorizontalLine]\[HorizontalLine]
   Pattern dispatch on the Action key. Action clauses that need a valid
   target element use a KeyValuePattern with an `elem_String` slot plus a
   `/; KeyExistsQ[st["es"], elem]` guard: both "no Element" and "Element
   not in state" fall through to the catch-all at the bottom. State updates
   go through small helpers (iAdvanceClock / iSetElementField / iPushPlayed
   / iPushAdc / iPushEvent / iPushDigital) so each clause focuses on its
   per-action shape. *)

(* Helper: get drive-element clock for event timestamps. *)
iDriveClockFallback[elemState_, driveElem_] :=
  If[driveElem =!= None && KeyExistsQ[elemState, driveElem],
    elemState[driveElem]["Clock"], 0];

(* State-update helpers: all return a new state Assoc; nothing mutates. *)
iAdvanceClock[st_, elem_, dt_] :=
  With[{es = st["es"]},
    <|st, "es" -> <|es, elem -> <|es[elem], "Clock" -> es[elem]["Clock"] + dt|>|>|>];

iSetElementField[st_, elem_, field_, val_] :=
  With[{es = st["es"]},
    <|st, "es" -> <|es, elem -> <|es[elem], field -> val|>|>|>];

iSetElementFields[st_, elem_, fields_Association] :=
  With[{es = st["es"]},
    <|st, "es" -> <|es, elem -> Join[es[elem], fields]|>|>];

iPushPlayed[st_, record_]  := <|st, "pw"  -> Append[st["pw"],  record]|>;
iPushAdc[st_, record_]     := <|st, "adc" -> Append[st["adc"], record]|>;
iPushEvent[st_, record_]   := <|st, "ev"  -> Append[st["ev"],  record]|>;
iPushDigital[st_, record_] := <|st, "dm"  -> Append[st["dm"],  record]|>;

(* Build a PlayedWaveforms record, capturing the current element state's
   IF / Phase / DCOffset at play time. *)
iPlayRecord[es_, elem_, timestamp_, pulseDur_, wfName_, pulseName_,
            ampScale_, samples_] :=
  <|"Element" -> elem,
    "Timestamp" -> timestamp,
    "Length" -> pulseDur,
    "WaveformName" -> wfName,
    "PulseName" -> pulseName,
    "AmpScale" -> ampScale,
    "IF" -> es[elem]["IF"],
    "Phase" -> es[elem]["Phase"],
    "DCOffset" -> es[elem]["DCOffset"],
    "ChirpInfo" -> None,
    "Samples" -> samples|>;

(* Play action: Element must be a String present in st["es"]. WL has a
   quirk where pattern variables inside a multi-rule KeyValuePattern[{...}]
   do not propagate to the `/;` condition (e.g. `KVP[{"A" -> "x",
   "B" -> e_String}] /; foo[e]` never sees `e` bound), so we dispatch on
   Action via single-rule KVP and pull Element + check it in the condition. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "Play"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  Module[{elem = op["Element"], pulse = op["Pulse"],
          wfName, wfData, origSamples, pulseDur,
          samples, ampScale, timestamp, es = st["es"]},
    wfName = If[pulse =!= None,
      Which[
        StringEndsQ[pulse, "_flux"],
          StringDrop[pulse, -5] <> "_flux_wf",
        StringContainsQ[pulse, "readout"],
          StringReplace[pulse, RegularExpression["_readout$"] -> ""] <> "_readout_wf",
        True,
          StringReplace[pulse, RegularExpression["_drive$"] -> ""] <> "_drive_wf"],
      WolframQuantumComputation`QUALink`WaveformSampling`iWaveformName[elem, "drive"]];

    wfData = If[KeyExistsQ[waveformsData, wfName],
      waveformsData[wfName],
      With[{fallback = ToLowerCase[elem] <> "_drive_wf"},
        If[KeyExistsQ[waveformsData, fallback], waveformsData[fallback], None]]];
    If[wfData === None, Return[st, Module]];

    (* Constant waveforms carry no length: recover from the element record.
       Readout: "ReadoutDuration"; Drive: "Duration". The 200-ns fallback
       used to silently mask a real bug where a 40-ns constant Drive
       rendered as 200 ns. *)
    origSamples = Which[
      ListQ[wfData], wfData,
      NumericQ[wfData],
        With[{dur = Which[
            KeyExistsQ[elementsData[elem], "ReadoutDuration"],
              elementsData[elem]["ReadoutDuration"],
            KeyExistsQ[elementsData[elem], "Duration"],
              elementsData[elem]["Duration"],
            True, 200]},
          iPack[ConstantArray[N[wfData], dur]]],
      True, {}];
    If[Length[origSamples] == 0, Return[st, Module]];
    pulseDur = Length[origSamples];

    {samples, pulseDur} = If[
      op["SweepParam"] === "Duration" && KeyExistsQ[sweepSubs, "Duration"],
      With[{td = Max[4, 4 * Ceiling[Round[sweepSubs["Duration"]] / 4]]},
        If[td != pulseDur,
          {WolframQuantumComputation`QUALink`WaveformSampling`iResampleForDuration[origSamples, td], td},
          {origSamples, pulseDur}]],
      {origSamples, pulseDur}];

    (* A fixed factor (e.g. the Hahn echo's pi pulse, amp(2.)) arrives as a
       numeric AmpExpr string; an amplitude sweep arrives as the sweep
       variable's name and takes its value from sweepSubs. *)
    ampScale = Which[
      StringQ[op["AmpExpr"]] && StringMatchQ[op["AmpExpr"], NumberString],
        ToExpression[op["AmpExpr"]],
      op["SweepParam"] === "Amplitude" && KeyExistsQ[sweepSubs, "Amplitude"],
        sweepSubs["Amplitude"],
      True, 1.0];
    samples = iPack[N[ampScale * samples]];

    timestamp = es[elem]["Clock"];
    iPushPlayed[
      iAdvanceClock[st, elem, pulseDur],
      iPlayRecord[es, elem, timestamp, pulseDur, wfName,
        If[pulse =!= None, pulse, "unknown"], ampScale, samples]]
  ];

(* Wait action: elem required. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "Wait"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  With[{elem = op["Element"]},
  With[{waitDur = Which[
      (* Sweep-bound wait. SweepScale (default 1) lets HahnEcho emit
         wait(tau >> 1, elem) while the renderer still knows it's half
         the sweep value. *)
      op["SweepParam"] === "Wait" && KeyExistsQ[sweepSubs, "Wait"],
        Round[sweepSubs["Wait"] * Lookup[op, "SweepScale", 1]],
      (* Non-sweep-bound wait. DurationExpr is in clock cycles (IR canonical
         unit); multiply by 4 to get ns. *)
      StringQ[op["DurationExpr"]],
        With[{nums = StringCases[op["DurationExpr"], x : NumberString :> x]},
          If[Length[nums] == 0, 100, 4 * Round[ToExpression[nums[[1]]]]]],
      True, 100]},
    iAdvanceClock[st, elem, Max[4, waitDur]]]];

(* Align action: filters to elements present in state; no elem guard. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "Align"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] :=
  Module[{es = st["es"], alignElems, maxClock},
    alignElems = Select[
      If[KeyExistsQ[op, "Elements"], op["Elements"], Keys[elementsData]],
      KeyExistsQ[es, #] &];
    If[Length[alignElems] == 0, Return[st, Module]];
    maxClock = Max[es[#]["Clock"] & /@ alignElems];
    <|st, "es" -> Fold[
      Function[{acc, e}, <|acc, e -> <|acc[e], "Clock" -> maxClock|>|>],
      es, alignElems]|>];

(* Measure action: elem required. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "Measure"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  Module[{elem = op["Element"], pulse = op["Pulse"],
          wfName, wfData, samples, pulseDur, timestamp,
          es = st["es"]},
    wfName = ToLowerCase[elem] <> "_readout_wf";
    wfData = If[KeyExistsQ[waveformsData, wfName], waveformsData[wfName], None];
    If[wfData === None, Return[st, Module]];

    samples = Which[
      ListQ[wfData], wfData,
      NumericQ[wfData],
        With[{dur = If[KeyExistsQ[elementsData[elem], "ReadoutDuration"],
            elementsData[elem]["ReadoutDuration"], 200]},
          iPack[ConstantArray[N[wfData], dur]]],
      True, {}];
    If[Length[samples] == 0, Return[st, Module]];
    pulseDur = Length[samples];
    timestamp = es[elem]["Clock"];

    iPushDigital[
      iPushAdc[
        iPushPlayed[
          iAdvanceClock[st, elem, pulseDur],
          iPlayRecord[es, elem, timestamp, pulseDur, wfName,
            If[pulse =!= None, pulse, "readout"], 1.0, samples]],
        <|"Element" -> elem, "Start" -> timestamp,
          "End" -> timestamp + pulseDur, "Process" -> "demod"|>],
      <|"Element" -> elem, "Timestamp" -> timestamp, "Length" -> pulseDur|>]];

(* UpdateFrequency action: elem required. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "UpdateFrequency"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  With[{elem = op["Element"]},
    With[{newIF = If[KeyExistsQ[sweepSubs, "Frequency"],
        sweepSubs["Frequency"], elementsData[elem]["IF"]]},
      iPushEvent[
        iSetElementField[st, elem, "IF", newIF],
        <|"Type" -> "FrequencyUpdate",
          "Timestamp" -> st["es"][elem]["Clock"],
          "Element" -> elem, "Frequency" -> newIF|>]]];

(* SetDCOffset action: elem required. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "SetDCOffset"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  With[{elem = op["Element"],
        offset = If[KeyExistsQ[sweepSubs, "Flux"], sweepSubs["Flux"], 0.]},
    iPushEvent[
      iSetElementField[st, elem, "DCOffset", offset],
      <|"Type" -> "DCOffsetUpdate",
        "Timestamp" -> st["es"][elem]["Clock"],
        "Element" -> elem, "Offset" -> offset|>]];

(* FrameRotation action: elem required. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "FrameRotation"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  With[{elem = op["Element"],
        rawAngle = Which[
          (* swept angle: the table entry for this point's sweep value *)
          AssociationQ[Lookup[op, "Sweep", None]] &&
            KeyExistsQ[sweepSubs, op["Sweep"]["SweepKey"]],
            Lookup[AssociationThread[op["Sweep"]["Values"], op["Sweep"]["Fractions"]],
              Key[sweepSubs[op["Sweep"]["SweepKey"]]], 0.],
          StringQ[op["AngleExpr"]], ToExpression[op["AngleExpr"]],
          True, 0.]},
    With[{angle = If[NumericQ[rawAngle], rawAngle, 0.]},
      iPushEvent[
        iSetElementField[st, elem, "Phase",
          st["es"][elem]["Phase"] + 2 Pi * N[angle]],
        <|"Type" -> "FrameRotation",
          "Timestamp" -> st["es"][elem]["Clock"],
          "Element" -> elem, "Angle" -> angle|>]]];

(* ResetFrame action: elem required; the element's frame phase returns to 0. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "ResetFrame"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  iPushEvent[
    iSetElementField[st, op["Element"], "Phase", 0.],
    <|"Type" -> "ResetFrame",
      "Timestamp" -> st["es"][op["Element"]]["Clock"],
      "Element" -> op["Element"]|>];

(* RampToZero action: elem required; also skips when current DC is ~0. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "RampToZero"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] /;
    StringQ[op["Element"]] && KeyExistsQ[st["es"], op["Element"]] :=
  Module[{elem = op["Element"], rampDur = 100, currentDC, rampSamples,
          timestamp, es = st["es"]},
    currentDC = es[elem]["DCOffset"];
    If[Abs[currentDC] < 1.*^-10, Return[st, Module]];

    rampSamples = iPack[Table[
      N[currentDC * (1 - i/rampDur)], {i, 0, rampDur - 1}]];
    timestamp = es[elem]["Clock"];

    iPushPlayed[
      iSetElementFields[st, elem,
        <|"Clock" -> timestamp + rampDur, "DCOffset" -> 0.|>],
      <|"Element" -> elem, "Timestamp" -> timestamp, "Length" -> rampDur,
        "WaveformName" -> "ramp_to_zero", "PulseName" -> "ramp_to_zero",
        "AmpScale" -> 1.0, "IF" -> 0., "Phase" -> 0., "DCOffset" -> 0.,
        "ChirpInfo" -> None, "Samples" -> rampSamples|>]];

(* StrictTiming: elem is optional fallback for the timestamp. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "StrictTiming"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] :=
  iPushEvent[st,
    <|"Type" -> "StrictTimingBegin",
      "Timestamp" -> If[op["Element"] =!= None && KeyExistsQ[st["es"], op["Element"]],
        st["es"][op["Element"]]["Clock"], 0],
      "Element" -> op["Element"]|>];

(* If / Else / ForEach: no per-element state update. *)
iProcessOp[st_,
    op : KeyValuePattern["Action" -> "If"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] :=
  iPushEvent[st,
    <|"Type" -> "ConditionalBranch",
      "Timestamp" -> iDriveClockFallback[st["es"], driveElem],
      "Condition" -> op["ConditionExpr"]|>];

iProcessOp[st_,
    op : KeyValuePattern["Action" -> "Else"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] :=
  iPushEvent[st,
    <|"Type" -> "ElseBranch",
      "Timestamp" -> iDriveClockFallback[st["es"], driveElem]|>];

iProcessOp[st_,
    op : KeyValuePattern["Action" -> "ForEach"],
    elementsData_, waveformsData_, sweepSubs_, driveElem_, readoutElem_] :=
  iPushEvent[st,
    <|"Type" -> "ForEachLoop",
      "Timestamp" -> iDriveClockFallback[st["es"], driveElem],
      "Content" -> Lookup[op, "ContentExpr", ""]|>];

(* Catch-all: Save action, unknown actions, ops with no Element or with
   an Element that isn't in state: all pass through unchanged. *)
iProcessOp[st_, _, ___] := st;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Waveform Renderer: Convert placed waveforms to continuous arrays         *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iRenderWaveforms[playedWaveforms_List, digitalMarkers_List,
                  elementsData_Association, elemState_Association,
                  duration_Integer] := Module[
  {elemKeys, nElems, elemIdx,
   allEnv, allI, allQ, allDig,
   analogOutputs, envResult, digResult},

  (* Strategy: use 2D Lists indexed by [elementPosition, sampleIndex].
     Module-local symbols support nested Part assignment:
       allEnv[[pos, idx]] = val    \[LeftArrow] works (allEnv$NNN is a symbol)
     But DownValues / Association nesting does NOT:
       dict[key][[idx]] = val      \[LeftArrow] fails (dict[key] evaluates first) *)

  elemKeys = Keys[elementsData];
  nElems = Length[elemKeys];
  elemIdx = Association @ Table[elemKeys[[i]] -> i, {i, nElems}];

  (* Initialize 2D packed arrays: {nElems x duration}. ConstantArray with a
     2D dimension spec returns a contiguous packed-array (faster Part /
     Span / += than Table[ConstantArray[0., d], {n}] which produces a list
     of packed vectors at the outer level: not a packed 2D). *)
  allEnv = ConstantArray[0., {nElems, duration}];
  allI   = ConstantArray[0., {nElems, duration}];
  allQ   = ConstantArray[0., {nElems, duration}];
  allDig = ConstantArray[0,  {nElems, duration}];

  (* Place each played waveform. Vectorized: one packed Span-assign per
     played waveform instead of per-sample scalar Part-assignment. Cos/Sin
     are Listable, so the IF-modulation evaluates as a single packed-array
     op over the time grid: measured 10-100x speedup vs the scalar Do form
     for typical pulse durations. *)
  Do[
    Module[{elem = pw["Element"], timestamp = pw["Timestamp"],
            samples = pw["Samples"], ifFreq = pw["IF"],
            phase = pw["Phase"], dcOffset = pw["DCOffset"],
            pulseDur, startIdx, endIdx, eIdx, n,
            tVec, phases, sampSlice},

      If[!KeyExistsQ[elemIdx, elem], Continue[]];
      eIdx = elemIdx[elem];

      pulseDur = Length[samples];
      startIdx = timestamp + 1;  (* Mathematica 1-indexed *)
      endIdx = Min[startIdx + pulseDur - 1, duration];

      If[startIdx > duration || startIdx < 1, Continue[]];

      n = endIdx - startIdx + 1;
      (* tVec[k] = (startIdx + k - 2) * 1e-9 for k = 1..n, matching the original
         scalar loop where t = (startIdx + idx - 2) * 1e-9 with idx = 1..n. *)
      tVec = N[(Range[startIdx - 1, endIdx - 1]) * 1.*^-9];
      phases = 2. Pi * ifFreq * tVec + phase;
      sampSlice = N @ Take[samples, n];

      allEnv[[eIdx, startIdx ;; endIdx]] += sampSlice;
      allI[[eIdx, startIdx ;; endIdx]]   += sampSlice * Cos[phases];
      allQ[[eIdx, startIdx ;; endIdx]]   += sampSlice * Sin[phases];

      (* Add DC offset if nonzero (broadcasts scalar to slice). *)
      If[Abs[dcOffset] > 1.*^-10,
        allI[[eIdx, startIdx ;; endIdx]] += dcOffset
      ];
    ],
    {pw, playedWaveforms}
  ];

  (* Place digital markers. Vectorized Span-assign. *)
  Do[
    Module[{elem = dm["Element"], timestamp = dm["Timestamp"],
            pulseDur = dm["Length"], startIdx, endIdx, eIdx},
      If[!KeyExistsQ[elemIdx, elem], Continue[]];
      eIdx = elemIdx[elem];
      startIdx = timestamp + 1;
      endIdx = Min[startIdx + pulseDur - 1, duration];
      If[startIdx > duration || startIdx < 1, Continue[]];
      allDig[[eIdx, startIdx ;; endIdx]] =
        ConstantArray[1, endIdx - startIdx + 1];
    ],
    {dm, digitalMarkers}
  ];

  (* Assemble into Associations keyed by element name: pack for memory *)
  analogOutputs = Association @ Table[
    With[{ei = elemIdx[elem]},
      elem -> <|"I" -> iPack[allI[[ei]]], "Q" -> iPack[allQ[[ei]]]|>
    ],
    {elem, elemKeys}
  ];
  envResult = Association @ Table[
    With[{ei = elemIdx[elem]}, elem -> iPack[allEnv[[ei]]]],
    {elem, elemKeys}
  ];
  digResult = Association @ Table[
    With[{ei = elemIdx[elem]}, elem -> iMakeSparse[allDig[[ei]]]],
    {elem, elemKeys}
  ];

  {analogOutputs, envResult, digResult}
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Sweep Iterator: Execute timeline across all sweep points                 *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iSimulateSweep[timeline_List, progData_Association, duration_Integer] := Module[
  {sweepKey, sweepValues, sweepFramesList,
   allPlayedWaveforms, allAdcAcquisitions, allEvents,
   firstFrameResult, sweepFramesAssoc},

  sweepKey = Lookup[progData, "SweepKey", None];
  sweepValues = Lookup[progData, "SweepValues", {}];

  If[sweepKey === None || Length[sweepValues] == 0 || !ListQ[sweepValues],
    (* No sweep, unsupported, or 2D (sweepValues is Association): single execution *)
    firstFrameResult = iExecuteTimeline[timeline, progData, <||>, duration];
    Return[<|
      "PlayedWaveforms" -> firstFrameResult["PlayedWaveforms"],
      "AnalogOutputs" -> firstFrameResult["AnalogOutputs"],
      "Envelopes" -> firstFrameResult["Envelopes"],
      "DigitalOutputs" -> firstFrameResult["DigitalOutputs"],
      "AdcAcquisitions" -> firstFrameResult["AdcAcquisitions"],
      "Events" -> firstFrameResult["Events"],
      "SweepFrames" -> <|1 -> firstFrameResult|>
    |>];
  ];

  (* 1D sweep: execute timeline for each sweep value, collect as Table of rules *)
  sweepFramesList = Table[
    Module[{subs = <|sweepKey -> sweepValues[[i]]|>, frameResult},
      frameResult = iExecuteTimeline[timeline, progData, subs, duration];
      i -> frameResult
    ],
    {i, Length[sweepValues]}
  ];

  (* Build Association from collected rules *)
  sweepFramesAssoc = Association[sweepFramesList];

  (* Accumulate tagged metadata across all frames via Join@Map *)
  allPlayedWaveforms = Join @@ Map[
    Function[{rule}, Module[{i = rule[[1]], fr = rule[[2]]},
      Map[Append[#, "SweepIndex" -> i] &, fr["PlayedWaveforms"]]
    ]],
    sweepFramesList
  ];
  allAdcAcquisitions = Join @@ Map[
    Function[{rule}, Module[{i = rule[[1]], fr = rule[[2]]},
      Map[Append[#, "SweepIndex" -> i] &, fr["AdcAcquisitions"]]
    ]],
    sweepFramesList
  ];
  allEvents = Join @@ Map[
    Function[{rule}, Module[{i = rule[[1]], fr = rule[[2]]},
      Map[Append[#, "SweepIndex" -> i] &, fr["Events"]]
    ]],
    sweepFramesList
  ];

  (* Use first frame as the "default" analog output *)
  firstFrameResult = sweepFramesAssoc[1];

  <|
    "PlayedWaveforms" -> allPlayedWaveforms,
    "AnalogOutputs" -> firstFrameResult["AnalogOutputs"],
    "Envelopes" -> firstFrameResult["Envelopes"],
    "DigitalOutputs" -> firstFrameResult["DigitalOutputs"],
    "AdcAcquisitions" -> allAdcAcquisitions,
    "Events" -> allEvents,
    "SweepFrames" -> sweepFramesAssoc
  |>
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Local Simulation: Rewritten entry point                                  *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iLocalSimulate[prog_QUAProgram, durationCycles_Integer] := Module[
  {progData, timeline, simResult, duration},

  progData = prog[[1]];
  duration = durationCycles * 4;  (* ns *)

  (* Step 1: Read timeline from the IR (no regex-parse of emitted Python). *)
  If[!KeyExistsQ[progData, "IR"] || !AssociationQ[progData["IR"]],
    Message[QUAControllerSimulate::irMissing];
    Return[Failure["IRMissing", <|"MessageTemplate" :> QUAControllerSimulate::irMissing|>]]];
  timeline = WolframQuantumComputation`QUALink`IR`iIRToTimeline[progData["IR"]];

  (* Step 2: Execute with sweep iteration *)
  simResult = iSimulateSweep[timeline, progData, duration];

  (* Step 3: Package result *)
  QUAControllerSimulate[<|
    "AnalogOutputs" -> simResult["AnalogOutputs"],
    "Envelopes" -> simResult["Envelopes"],
    "DigitalOutputs" -> simResult["DigitalOutputs"],
    "PlayedWaveforms" -> simResult["PlayedWaveforms"],
    "AdcAcquisitions" -> simResult["AdcAcquisitions"],
    "Events" -> simResult["Events"],
    "SweepFrames" -> simResult["SweepFrames"],
    "WaveformReport" -> simResult["PlayedWaveforms"],
    "Timeline" -> timeline,
    "Duration" -> duration,
    "DurationCycles" -> durationCycles,
    "Elements" -> Keys[progData["Elements"]],
    (* Per-element Drive/Readout/DC type, carried so single-qubit-aware
       consumers (QUAPhysics) can count qubit drives by true type rather than
       by element-name heuristic. *)
    "ElementTypes" -> Association @ KeyValueMap[
      #1 -> Lookup[#2, "Type", "Unknown"] &, progData["Elements"]],
    "Name" -> progData["Name"],
    "SweepKey" -> Lookup[progData, "SweepKey", None],
    "SweepValues" -> Lookup[progData, "SweepValues", {}],
    "SweepPoints" -> Lookup[progData, "SweepPoints", 1],
    "CompilationStatus" -> "OK (local)",
    "Source" -> "Local"
  |>]
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Property Access                                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Central property dispatcher: mirrors the other four QUALink heads
   (QUAProgram, QUAExecute, QUAConnect, QUAPhysics).
   A property that resolves to no QUAControllerSimulateProp clause leaves a literal
   _QUAControllerSimulateProp expression unevaluated, which the Which catches to issue
   ::undefprop instead of silently returning Missing. *)
(obj:QUAControllerSimulate[_Association])[prop_String, args___] :=
  With[{result = QUAControllerSimulateProp[obj, prop, args]},
    Which[
      FailureQ[result],
        Message[QUAControllerSimulate::failprop, prop, result]; result,
      MatchQ[result, _QUAControllerSimulateProp],
        Message[QUAControllerSimulate::undefprop,
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]];
        Missing["KeyAbsent",
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]],
      True, result
    ]
  ];

QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "Properties"] :=
  Sort @ DeleteDuplicates @ Join[Keys[data],
    {"Properties", "PropertyGuide", "Envelope", "IQ", "Amplitude",
     "SweepEnvelope", "SweepIQ", "SweepAmplitude", "Plot"}];

(* PropertyGuide: interactive documentation of all properties *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "PropertyGuide"] :=
  Dataset[iPropertyGuideSim[]];

QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "PropertyGuide", prop_String] :=
  iPropertyGuideDrillSim[prop];

(* "Envelope": baseband pulse shape per element, before IF modulation.
   Returns: <| "Qubit" -> {{0,v0},{1,v1},...}, "Resonator" -> ... |>
   This is what the physicist designed: the Gaussian, the constant readout, etc. *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "Envelope"] := iBuildEnvelope[data];

(* "IQ": post-modulation DAC outputs per element.
   Returns: <| "Qubit" -> <| "I" -> {{0,v0},...}, "Q" -> {{0,v0},...} |>, ... |>
   This is what the OPX DAC actually sends: envelope x cos/sin(2pi fIF t). *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "IQ"] := iBuildIQ[data];

(* "Amplitude": sqrt(I^2 + Q^2) per element, recovers envelope from modulated.
   Returns: <| "Qubit" -> {{0,a0},{1,a1},...}, "Resonator" -> ... |>
   Sanity check: should match the original envelope. *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "Amplitude"] := iBuildAmplitude[data];

(* "SweepEnvelope": baseband envelope for each sweep point.
   Returns: <| 1 -> <|elem -> {{t,v},...}|>, 2 -> ..., ...|> *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "SweepEnvelope"] :=
  iBuildSweepEnvelope[data];

(* "SweepIQ": modulated DAC output for each sweep point. *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "SweepIQ"] :=
  iBuildSweepIQ[data];

(* "SweepAmplitude": sqrt(I\.b2+Q\.b2) for each sweep point. *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "SweepAmplitude"] :=
  iBuildSweepAmplitude[data];

(* "Plot": auto-rendered ListLinePlot of the simulated baseband envelopes,
   one trace per element. Built on top of iBuildEnvelope so the trace shape
   matches what physicists designed (pre-IF) rather than the modulated I/Q.
   Mirrors the QUAPhysics[data]["Plot"] convention; closes the long-standing
   mismatch where ::usage advertised sim["Plot"] without a kernel definition. *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "Plot"] := iAutoPlotSimulate[data];

(* Two-argument property access for element-filtered views *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "WaveformReport", elem_String] :=
  Select[Lookup[data, "PlayedWaveforms", {}], #["Element"] === elem &];

QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "PlayedWaveforms", elem_String] :=
  Select[Lookup[data, "PlayedWaveforms", {}], #["Element"] === elem &];

QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "AdcAcquisitions", elem_String] :=
  Select[Lookup[data, "AdcAcquisitions", {}], #["Element"] === elem &];

QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "Events", type_String] :=
  Select[Lookup[data, "Events", {}], #["Type"] === type &];

QUAControllerSimulateProp[QUAControllerSimulate[data_Association], "SweepFrames", idx_Integer] :=
  Module[{frames = Lookup[data, "SweepFrames", <||>]},
    If[KeyExistsQ[frames, idx], frames[idx], Missing["KeyAbsent", idx]]
  ];

(* Generic single-key passthrough: guarded on key existence so an
   unknown key matches no clause and falls through to the dispatcher's
   ::undefprop arm, rather than silently returning Missing. *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], key_String] /;
  KeyExistsQ[data, key] := data[key];

(* Two-argument generic nested access: guarded on the full path
   (outer key present AND inner key/index resolvable), the shared QUALink
   convention: a genuine miss falls through to ::undefprop. Supports both
   nested Associations and integer indexing into a stored list. *)
QUAControllerSimulateProp[QUAControllerSimulate[data_Association], key1_String, key2_] /;
  KeyExistsQ[data, key1] &&
  With[{val = data[key1]},
    (AssociationQ[val] && KeyExistsQ[val, key2]) ||
    (ListQ[val] && IntegerQ[key2] && 1 <= key2 <= Length[val])] :=
  With[{val = data[key1]},
    If[AssociationQ[val], val[key2], val[[key2]]]];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  PropertyGuide Helpers                                                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iPropertyGuideSim[] := {
  <|"Property" -> "AnalogOutputs", "Type" -> "Association",
    "Description" -> "DAC I/Q time-series per element; drill-down available",
    "SubKeys" -> True|>,
  <|"Property" -> "Envelopes", "Type" -> "Association[String \[Rule] List[Real]]",
    "Description" -> "Raw baseband envelope arrays per element (before IF modulation); 1 sample per ns",
    "SubKeys" -> False|>,
  <|"Property" -> "DigitalOutputs", "Type" -> "Association[String \[Rule] List[Integer]]",
    "Description" -> "Digital marker {0,1} arrays per element; 1 sample per ns",
    "SubKeys" -> False|>,
  <|"Property" -> "PlayedWaveforms", "Type" -> "List[Association]",
    "Description" -> "Record of each waveform play event; drill-down available. Two-arg: obj[\"PlayedWaveforms\", elem]",
    "SubKeys" -> True|>,
  <|"Property" -> "AdcAcquisitions", "Type" -> "List[Association]",
    "Description" -> "Measurement windows (Element, Start, End, Process). Two-arg: obj[\"AdcAcquisitions\", elem]",
    "SubKeys" -> True|>,
  <|"Property" -> "Events", "Type" -> "List[Association]",
    "Description" -> "Timeline events (frequency updates, frame rotations, etc.). Two-arg: obj[\"Events\", type]",
    "SubKeys" -> True|>,
  <|"Property" -> "SweepFrames", "Type" -> "Association[Integer \[Rule] Association]",
    "Description" -> "Per-sweep-point simulation snapshots; drill-down available. Two-arg: obj[\"SweepFrames\", idx]",
    "SubKeys" -> True|>,
  <|"Property" -> "WaveformReport", "Type" -> "List[Association]",
    "Description" -> "Alias for PlayedWaveforms. Two-arg: obj[\"WaveformReport\", elem]",
    "SubKeys" -> False|>,
  <|"Property" -> "Timeline", "Type" -> "List[Association]",
    "Description" -> "Parsed operation sequence with all timestamps in ns",
    "SubKeys" -> False|>,
  <|"Property" -> "Duration", "Type" -> "Integer (ns)",
    "Description" -> "Total simulation duration in nanoseconds",
    "SubKeys" -> False|>,
  <|"Property" -> "DurationCycles", "Type" -> "Integer (clock cycles)",
    "Description" -> "Duration in OPX clock cycles (1 cycle = 4 ns; Duration / 4)",
    "SubKeys" -> False|>,
  <|"Property" -> "Elements", "Type" -> "List[String]",
    "Description" -> "Element names present in simulation",
    "SubKeys" -> False|>,
  <|"Property" -> "ElementTypes", "Type" -> "Association[String \[Rule] String]",
    "Description" -> "Per-element type (\"Drive\", \"Readout\", or \"DC\"); used by QUAPhysics to count qubit drives by true type",
    "SubKeys" -> False|>,
  <|"Property" -> "Name", "Type" -> "String",
    "Description" -> "Experiment name",
    "SubKeys" -> False|>,
  <|"Property" -> "CompilationStatus", "Type" -> "String",
    "Description" -> "QM compilation status (\"OK\", error message, etc.)",
    "SubKeys" -> False|>,
  <|"Property" -> "Source", "Type" -> "String",
    "Description" -> "\"QMM\" (server) or \"Local\" (fallback)",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepKey", "Type" -> "String | None",
    "Description" -> "Swept parameter name",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepValues", "Type" -> "List[Real]",
    "Description" -> "Swept parameter values (Hz for Frequency, ns for Duration, dimensionless for Amplitude)",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepPoints", "Type" -> "Integer",
    "Description" -> "Number of sweep points",
    "SubKeys" -> False|>,
  <|"Property" -> "Envelope", "Type" -> "Association[String \[Rule] List[{t, v}]]",
    "Description" -> "Computed: baseband envelopes as {time (ns), amplitude (dimensionless)} pairs per element",
    "SubKeys" -> False|>,
  <|"Property" -> "IQ", "Type" -> "Association[String \[Rule] Association]",
    "Description" -> "Computed: IF-modulated DAC outputs {\"I\" \[Rule] {{t (ns), v},...}, \"Q\" \[Rule] ...} per element",
    "SubKeys" -> False|>,
  <|"Property" -> "Amplitude", "Type" -> "Association[String \[Rule] List[{t, v}]]",
    "Description" -> "Computed: Sqrt[I^2 + Q^2] as {time (ns), amplitude (dimensionless)} pairs per element",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepEnvelope", "Type" -> "Association[Integer \[Rule] Association]",
    "Description" -> "Computed: baseband envelopes as {time (ns), amplitude} at each sweep point. Two-arg: obj[\"SweepEnvelope\"][idx, elem]",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepIQ", "Type" -> "Association[Integer \[Rule] Association]",
    "Description" -> "Computed: IF-modulated I/Q as {time (ns), value} at each sweep point. Two-arg: obj[\"SweepIQ\"][idx, elem][\"I\"]",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepAmplitude", "Type" -> "Association[Integer \[Rule] Association]",
    "Description" -> "Computed: Sqrt[I^2+Q^2] as {time (ns), amplitude} at each sweep point",
    "SubKeys" -> False|>,
  <|"Property" -> "Plot", "Type" -> "Graphics",
    "Description" -> "Computed: ListLinePlot of baseband envelopes, one trace per element",
    "SubKeys" -> False|>,
  <|"Property" -> "Properties", "Type" -> "List[String]",
    "Description" -> "List of all available property names",
    "SubKeys" -> False|>,
  <|"Property" -> "PropertyGuide", "Type" -> "Dataset",
    "Description" -> "This guide; two-arg: obj[\"PropertyGuide\", propName]",
    "SubKeys" -> False|>
};

$propertyGuideDrillSim = <|
  "AnalogOutputs" -> {
    <|"Key" -> "[ElementName]", "Type" -> "Association",
      "Description" -> "I/Q for element; access: obj[\"AnalogOutputs\", elem]"|>,
    <|"Key" -> "I", "Type" -> "List[Real]",
      "Description" -> "In-phase DAC samples (1 ns resolution)"|>,
    <|"Key" -> "Q", "Type" -> "List[Real]",
      "Description" -> "Quadrature DAC samples (1 ns resolution)"|>},

  "PlayedWaveforms" -> {
    <|"Key" -> "Element", "Type" -> "String",
      "Description" -> "Target element name"|>,
    <|"Key" -> "Timestamp", "Type" -> "Integer (ns)",
      "Description" -> "Start time of this waveform"|>,
    <|"Key" -> "Length", "Type" -> "Integer (ns)",
      "Description" -> "Duration of played pulse"|>,
    <|"Key" -> "WaveformName", "Type" -> "String",
      "Description" -> "Waveform identifier from config"|>,
    <|"Key" -> "PulseName", "Type" -> "String",
      "Description" -> "Pulse identifier from config"|>,
    <|"Key" -> "AmpScale", "Type" -> "Real (dimensionless)",
      "Description" -> "Amplitude scale factor applied (\[Minus]2 to 2 on OPX)"|>,
    <|"Key" -> "IF", "Type" -> "Real (Hz)",
      "Description" -> "Intermediate frequency at play time"|>,
    <|"Key" -> "Phase", "Type" -> "Real (rad)",
      "Description" -> "Accumulated frame phase at play time"|>,
    <|"Key" -> "DCOffset", "Type" -> "Real (dimensionless)",
      "Description" -> "DC offset level at play time (\[Minus]0.5 to 0.5 on OPX)"|>,
    <|"Key" -> "ChirpInfo", "Type" -> "Association | None",
      "Description" -> "Chirp parameters: rate (Hz/ns) and shape"|>,
    <|"Key" -> "Samples", "Type" -> "List[Real]",
      "Description" -> "Baseband waveform samples (dimensionless amplitude, 1 sample per ns)"|>},

  "AdcAcquisitions" -> {
    <|"Key" -> "Element", "Type" -> "String",
      "Description" -> "Readout element name"|>,
    <|"Key" -> "Start", "Type" -> "Integer (ns)",
      "Description" -> "ADC window start time"|>,
    <|"Key" -> "End", "Type" -> "Integer (ns)",
      "Description" -> "ADC window end time"|>,
    <|"Key" -> "Process", "Type" -> "String",
      "Description" -> "Processing type (e.g. \"demod\")"|>},

  "Events" -> {
    <|"Key" -> "Type", "Type" -> "String",
      "Description" -> "Event type: FrequencyUpdate, DCOffsetUpdate, FrameRotation, etc."|>,
    <|"Key" -> "Timestamp", "Type" -> "Integer (ns)",
      "Description" -> "When event occurred"|>,
    <|"Key" -> "Element", "Type" -> "String",
      "Description" -> "Affected element"|>,
    <|"Key" -> "Frequency", "Type" -> "Real (Hz)",
      "Description" -> "New IF on a FrequencyUpdate event"|>,
    <|"Key" -> "Offset", "Type" -> "Real",
      "Description" -> "New DC offset on a DCOffsetUpdate event"|>,
    <|"Key" -> "Angle", "Type" -> "Real",
      "Description" -> "Frame rotation (fraction of 2\[Pi]) on a FrameRotation event"|>},

  "SweepFrames" -> {
    <|"Key" -> "[PointIndex]", "Type" -> "Association",
      "Description" -> "Per-point snapshot; access: obj[\"SweepFrames\", k]"|>,
    <|"Key" -> "AnalogOutputs", "Type" -> "Association",
      "Description" -> "Same structure as top-level AnalogOutputs"|>,
    <|"Key" -> "Envelopes", "Type" -> "Association",
      "Description" -> "Baseband envelopes for this sweep point"|>,
    <|"Key" -> "DigitalOutputs", "Type" -> "Association",
      "Description" -> "Digital markers for this sweep point"|>,
    <|"Key" -> "AdcAcquisitions", "Type" -> "List[Association]",
      "Description" -> "Measurement windows for this sweep point"|>,
    <|"Key" -> "Events", "Type" -> "List[Association]",
      "Description" -> "Events at this sweep point"|>}
|>;

iPropertyGuideDrillSim[prop_String] :=
  WolframQuantumComputation`QUALink`Common`iPropertyGuideDrill[$propertyGuideDrillSim, prop];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Computed Property Builders                                                *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Helper: time axis as {t, value} pairs *)
iPairWithTime[vals_List] := Transpose[{Range[0, Length[vals] - 1], vals}];

(* Per-element transformers. Each takes the per-element value out of the
   source Association (either "Envelopes" for envelope-only paths or
   "AnalogOutputs" for IQ paths) and produces the {t, v} structure the
   property accessor returns. Mapped over an Association preserves the
   element-name \[RightArrow] value structure. *)

iEnvelopeOf[envs_Association] /; Length[envs] > 0 := iPairWithTime /@ envs;
iEnvelopeOf[_] := <||>;

iIQOf[ao_Association] /; Length[ao] > 0 :=
  <|"I" -> iPairWithTime[#["I"]], "Q" -> iPairWithTime[#["Q"]]|> & /@ ao;
iIQOf[_] := <||>;

iAmplitudeOf[ao_Association] /; Length[ao] > 0 :=
  iPairWithTime[iPack[Sqrt[#["I"]^2 + #["Q"]^2]]] & /@ ao;
iAmplitudeOf[_] := <||>;

(* Single-frame properties. *)
iBuildEnvelope[data_Association]  := iEnvelopeOf[Lookup[data, "Envelopes", <||>]];
iBuildIQ[data_Association]        := iIQOf[Lookup[data, "AnalogOutputs", <||>]];
iBuildAmplitude[data_Association] := iAmplitudeOf[Lookup[data, "AnalogOutputs", <||>]];

(* Per-sweep-point properties: same shape, but mapped over the SweepFrames
   Association. Each frame carries its own "Envelopes" / "AnalogOutputs". *)
iBuildSweepEnvelope[data_Association] :=
  iEnvelopeOf[Lookup[#, "Envelopes", <||>]] & /@ Lookup[data, "SweepFrames", <||>];
iBuildSweepIQ[data_Association] :=
  iIQOf[Lookup[#, "AnalogOutputs", <||>]] & /@ Lookup[data, "SweepFrames", <||>];
iBuildSweepAmplitude[data_Association] :=
  iAmplitudeOf[Lookup[#, "AnalogOutputs", <||>]] & /@ Lookup[data, "SweepFrames", <||>];

(* Auto-plot for the "Plot" property: ListLinePlot of baseband envelopes,
   one trace per element. Returns Graphics[Text["No envelope data"]] when
   the simulation has no Envelopes (e.g. degraded QMM ingest path). *)
iAutoPlotSimulate[data_Association] :=
  With[{env = iBuildEnvelope[data]},
    If[Length[env] === 0,
      Graphics[Text["No envelope data"]],
      ListLinePlot[Values[env],
        PlotLegends   -> Placed[Keys[env], Above],
        PlotLabel     -> "QUAControllerSimulate: baseband envelopes",
        FrameLabel    -> {"time (ns)", "amplitude"},
        Frame         -> True,
        GridLines     -> Automatic,
        PlotRange     -> All]]];


End[]; (* `Private` *)

EndPackage[];
