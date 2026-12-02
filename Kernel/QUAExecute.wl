(* ::Package:: *)

(* WolframQuantumComputation`QUALink`QUAExecuteImpl` -- Hardware execution on OPX (Direct) or IQCC cloud *)
(* Mode-dispatched: the Direct path wraps bare QuantumMachinesManager, the
   Cloud path wraps iqcc_cloud_client.CloudQuantumMachinesManager adapter.
   Both branches use a single atomic ExternalEvaluate to avoid Python session
   persistence issues. *)

BeginPackage["WolframQuantumComputation`QUALink`QUAExecuteImpl`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  iExecuteDirect, iExecuteDirectPython, iExecuteCloud, iExecuteCloudPython,
  iCancelJob, iCancelJobDirect, iCancelJobCloud,
  iExecuteErrorObject, iWarnIfUncalibrated,
  iStreamNamesPython, iEvaluatePython, $silenceMarshmallowPython,
  iQmQuaVersionRange
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAExecute::notConnected =
  "not connected to `1`. Call QUAConnect first.";

QUAExecute::versionMismatch =
  "qm-qua `1` is outside the tested range `2` .. `3`. Either upgrade or \
downgrade qm-qua, or bump the range in PacletInfo.wl after re-running \
SDKContractTests.wl.";

QUAExecute::configInvalid =
  "QUA server rejected the configuration: `1`.";

QUAExecute::uncalibrated =
  "program `1` was built without \"Hardware\" -> connection, so its config uses \
idealized defaults (LO/IF, time_of_flight, readout weights, pulse shapes) that \
need not match the QPU. Rebuild with QUAProgram[..., \"Hardware\" -> conn] for a \
device-calibrated config, or pass an explicit Hardware Association.";

QUAExecute::undefprop =
  "property `1` is undefined for this job.";

QUAExecute::failprop =
  "property `1` computation returned a Failure: `2`.";

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  qm-qua version pin (SDK drift defense)                                     *)
(*                                                                            *)
(*  The tested range is declared in PacletInfo.wl. We look it up once at      *)
(*  package-load time and pass the window into the emitted Python so the      *)
(*  check runs server-side before open_qm / validate_qua_config.              *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* The paclet's registered name is the namespaced "WolframQuantumComputation/QUALink"
   (PublisherID/Name), not the bare "QUALink". Looking it up by short name returns
   {} under PacletDirectoryLoad, which would silently widen the pin to the
   {"0.0.0","99.0.0"} fallback and make the SDK-drift check a no-op. We resolve the
   namespaced name and read the window off the resolved object directly. *)
iQmQuaVersionRange[] := Module[{pi, info},
  pi = FirstCase[PacletFind["WolframQuantumComputation/QUALink"], _PacletObject, None];
  If[pi === None, Return[{"0.0.0", "99.0.0"}]];
  info = pi[[1]];
  {Lookup[info, "QmQuaVersionMin", "0.0.0"],
   Lookup[info, "QmQuaVersionMax", "99.0.0"]}
];


(* Python-evaluation seam. Both execute branches send their emitted Python
   through this one helper instead of calling ExternalEvaluate directly. In
   production it is exactly ExternalEvaluate["Python", code]; a test can Block
   this symbol to a stub that returns a canned result dict, so the full
   QUAExecute[qm, prog] dispatch (Mode routing, Connected guard, builder
   composition, status mapping, stream unpacking) runs with no Python or
   hardware. Tests can also inspect the code string the stub receives to
   confirm the program's StreamNames flow into the emitted fetch loop. *)
iEvaluatePython[code_String] := ExternalEvaluate["Python", code];

(* Python preamble that ignores marshmallow's "removed in marshmallow 4"
   deprecation warnings. qm-qua's config schema raises them on every
   submission against marshmallow 3.x; they describe the SDK's own use of
   marshmallow, not the program, and would otherwise print on every run.
   Matched by warning class, so other deprecation warnings still show.
   Importing qm prepends its own "default" rule for DeprecationWarnings raised
   in qm modules, and the newest rule wins; so qm is imported first and this
   rule is added after it, in front of qm's. *)
$silenceMarshmallowPython =
  "import warnings\n" <>
  "try:\n" <>
  "    import qm as _qm_filters\n" <>
  "    from marshmallow.warnings import Marshmallow4Warning as _mw4\n" <>
  "    warnings.filterwarnings('ignore', category=_mw4)\n" <>
  "except ImportError:\n" <>
  "    pass\n";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAExecute dispatcher                                                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

QUAExecute[qm_QUAConnect, prog_QUAProgram] :=
  Switch[Lookup[qm[[1]], "Mode", "Direct"],
    "Cloud",  iExecuteCloud[qm, prog],
    _,        iExecuteDirect[qm, prog]
  ];


(* Warn, at execute time, when a program built with Hardware -> Automatic (a
   fully idealized config) is about to run on the QPU. "Connect" and "Manual"
   provenance stay quiet -- those are deliberate hardware specs. Programs without
   the provenance key (e.g. hand-built mocks) read as "Unknown" and stay quiet. *)
iWarnIfUncalibrated[progData_Association] :=
  If[Lookup[progData, "HardwareProvenance", "Unknown"] === "None",
    Message[QUAExecute::uncalibrated, Lookup[progData, "Name", "?"]]];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Direct branch -- bare QuantumMachinesManager(host=...)                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iExecuteDirect[qm_QUAConnect, prog_QUAProgram] := Module[
  {progData, pythonCode, configPython, result,
   jobId, totalShots, startTime, streamNames, fetchTimeout,
   qmQuaMin, qmQuaMax, status},

  progData = prog[[1]];
  pythonCode = progData["Python"];
  configPython = progData["ConfigPython"];
  totalShots = progData["TotalShots"];
  startTime = Now;
  streamNames = If[KeyExistsQ[progData, "StreamNames"],
    progData["StreamNames"], {"I", "Q"}];
  fetchTimeout = If[KeyExistsQ[progData, "FetchTimeout"],
    progData["FetchTimeout"], 600];
  {qmQuaMin, qmQuaMax} = iQmQuaVersionRange[];

  If[!TrueQ[qm["Connected"]],
    Message[QUAExecute::notConnected, "QMM"];
    Return[Failure["NotConnected",
      <|"MessageTemplate" :> QUAExecute::notConnected,
        "MessageParameters" -> {"QMM"}|>]];
  ];

  iWarnIfUncalibrated[progData];

  result = Check[
    iEvaluatePython[
      iExecuteDirectPython[qm["Address"], configPython, pythonCode,
        streamNames, fetchTimeout, qmQuaMin, qmQuaMax]
    ],
    $Failed
  ];

  If[result === $Failed || FailureQ[result],
    Return @ iExecuteErrorObject[qm, prog, progData, startTime, totalShots,
      "Failed to execute on hardware. Check connection and config."]];

  (* Typed-failure dispatch on Python-side status. Version/Config errors are
     distinct from NotConnected and from generic ExternalEvaluate failures --
     users need to know which guard tripped. *)
  status = Lookup[result, "status", "Unknown"];
  Switch[status,
    "VersionMismatch",
      Message[QUAExecute::versionMismatch,
        Lookup[result, "qm_qua_version", "?"],
        Lookup[result, "qm_qua_min", qmQuaMin],
        Lookup[result, "qm_qua_max", qmQuaMax]];
      Return[Failure["QmQuaVersionMismatch", <|
        "MessageTemplate" :> QUAExecute::versionMismatch,
        "MessageParameters" -> {
          Lookup[result, "qm_qua_version", "?"],
          Lookup[result, "qm_qua_min", qmQuaMin],
          Lookup[result, "qm_qua_max", qmQuaMax]},
        "QmQuaVersion" -> Lookup[result, "qm_qua_version", "?"],
        "Min" -> qmQuaMin, "Max" -> qmQuaMax
      |>]],
    "ConfigInvalid",
      Message[QUAExecute::configInvalid, Lookup[result, "error", "<no message>"]];
      Return[Failure["ConfigInvalid", <|
        "MessageTemplate" :> QUAExecute::configInvalid,
        "MessageParameters" -> {Lookup[result, "error", "<no message>"]},
        "Error" -> Lookup[result, "error", "<no message>"]
      |>]]
  ];

  jobId = Lookup[result, "job_id", ""];
  QUAExecute[<|
    "ID" -> jobId,
    "Status" -> "Completed",
    "Progress" -> 1.,
    "Elapsed" -> Now - startTime,
    "ETA" -> Quantity[0, "Seconds"],
    "ShotsCompleted" -> totalShots,
    "TotalShots" -> totalShots,
    "Name" -> progData["Name"],
    "Error" -> None,
    "StartTime" -> startTime,
    "Address" -> qm["Address"],
    "Program" -> prog,
    "QmQuaVersion" -> Lookup[result, "qm_qua_version", "?"],
    "Streams" -> If[AssociationQ[result["streams"]],
      result["streams"], Association @@ Normal[result["streams"]]]
  |>]
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Cloud branch -- iqcc_cloud_client.CloudQuantumMachinesManager adapter     *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Cloud adapter probe findings (see /Users/mohammadb/.claude/plans/...):
     - execute() is synchronous (blocks until completion or server error)
     - CloudJob.status is hardcoded "completed"; CloudJob.id is hardcoded ""
     - Backend errors are logged to stdout, not raised -- detection = empty streams
     - CloudFetchedResults.get(name) returns the numpy array directly (no wrapper)
     - options={"timeout": N} is honoured
     - No cancel API on any of the cloud classes                               *)

iExecuteCloud[qm_QUAConnect, prog_QUAProgram] := Module[
  {progData, pythonCode, configPython, result,
   backend, totalShots, startTime, streamNames, fetchTimeout,
   calibSnapshot},

  progData = prog[[1]];
  pythonCode = progData["Python"];
  configPython = progData["ConfigPython"];
  totalShots = progData["TotalShots"];
  startTime = Now;
  streamNames = If[KeyExistsQ[progData, "StreamNames"],
    progData["StreamNames"], {"I", "Q"}];
  fetchTimeout = If[KeyExistsQ[progData, "FetchTimeout"],
    progData["FetchTimeout"], 600];
  backend = Lookup[qm[[1]], "Backend", "arbel"];

  (* Snapshot the calibration state in effect at execute-time so the job
     carries ground-truth metadata alongside the streams. Downstream analysis
     can re-rotate, recompute magnitudes, or cross-reference a stale angle. *)
  calibSnapshot = <|
    "Backend"        -> backend,
    "StateTimestamp" -> Lookup[qm[[1]], "StateTimestamp", None],
    "StateAgeHours"  -> Lookup[qm[[1]], "StateAgeHours", None],
    "StateProducer"  -> Lookup[qm[[1]], "StateProducer", None],
    "Warning"        -> Lookup[qm[[1]], "CalibrationWarning", None]
  |>;

  If[!TrueQ[qm["Connected"]],
    Message[QUAExecute::notConnected, "IQCC cloud"];
    Return[Failure["NotConnected",
      <|"MessageTemplate" :> QUAExecute::notConnected,
        "MessageParameters" -> {"IQCC cloud"}|>]];
  ];

  iWarnIfUncalibrated[progData];

  result = Check[
    iEvaluatePython[
      iExecuteCloudPython[backend, configPython, pythonCode,
        streamNames, fetchTimeout]
    ],
    $Failed
  ];

  If[result === $Failed || FailureQ[result],
    iExecuteErrorObject[qm, prog, progData, startTime, totalShots,
      "Cloud execute failed. Check backend, token, and config."]
    ,
    If[result["status"] === "Error",
      (* Backend returned empty streams -- surface as Error but preserve the
         partial streams association (may be empty {}). *)
      QUAExecute[<|
        "ID" -> result["job_id"],
        "Status" -> "Error",
        "Progress" -> 0.,
        "Elapsed" -> Now - startTime,
        "ETA" -> Quantity[0, "Seconds"],
        "ShotsCompleted" -> 0,
        "TotalShots" -> totalShots,
        "Name" -> progData["Name"],
        "Error" -> Lookup[result, "error", "Cloud backend returned no data."],
        "StartTime" -> startTime,
        "Address" -> qm["Address"],
        "Program" -> prog,
        "Streams" -> If[AssociationQ[result["streams"]],
          result["streams"], Association @@ Normal[result["streams"]]]
      |>]
      ,
      (* Success *)
      QUAExecute[<|
        "ID" -> result["job_id"],
        "Status" -> "Completed",
        "Progress" -> 1.,
        "Elapsed" -> Now - startTime,
        "ETA" -> Quantity[0, "Seconds"],
        "ShotsCompleted" -> totalShots,
        "TotalShots" -> totalShots,
        "Name" -> progData["Name"],
        "Error" -> None,
        "StartTime" -> startTime,
        "Address" -> qm["Address"],
        "Program" -> prog,
        "Calibration" -> calibSnapshot,
        "Streams" -> If[AssociationQ[result["streams"]],
          result["streams"], Association @@ Normal[result["streams"]]]
      |>]
    ]
  ]
];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Shared error-object constructor \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
iExecuteErrorObject[qm_, prog_, progData_, startTime_, totalShots_, msg_] :=
  QUAExecute[<|
    "ID" -> CreateUUID[],
    "Status" -> "Error",
    "Progress" -> 0.,
    "Elapsed" -> Now - startTime,
    "ETA" -> Quantity[0, "Seconds"],
    "ShotsCompleted" -> 0,
    "TotalShots" -> totalShots,
    "Name" -> progData["Name"],
    "Error" -> msg,
    "StartTime" -> startTime,
    "Address" -> qm["Address"],
    "Program" -> prog,
    "Streams" -> <||>
  |>];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Helper: WL stream-name list -> Python list literal \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
iStreamNamesPython[names_List] :=
  "[" <> StringRiffle["'" <> # <> "'" & /@ names, ", "] <> "]";


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Pure Python-string builders (unit-testable without ExternalEvaluate) \[HorizontalLine]\[HorizontalLine]
   The Direct-path script runs two SDK-drift guards before it touches the
   hardware:

     1. Version pin check. qm.__version__ is compared against the tested
        window from PacletInfo.wl. Out-of-range -> {'status': 'VersionMismatch'}.
     2. qmm.validate_qua_config(config). If the server rejects the config,
        we surface {'status': 'ConfigInvalid', 'error': <msg>} BEFORE
        open_qm / execute, so failures show up at WL error-surfacing time,
        not at the cryostat.

   Both guards return a structured dict; the WL caller maps each to a
   typed Failure[...] object.                                                *)

iExecuteDirectPython[address_String, configPython_String, pythonCode_String,
                     streamNames_List, fetchTimeout_Integer,
                     qmQuaMin_String, qmQuaMax_String] :=
  (* Silence qm-qua's INFO stdout (the "Starting session: <uuid>" lines) by
     setting QM_DISABLE_STREAMOUTPUT before the qm import, so config_loggers
     attaches no stdout handler. *)
  "import os\n" <>
  "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
  $silenceMarshmallowPython <>
  "from qm import QuantumMachinesManager\n" <>
  "from qm.qua import *\n" <>
  "import qm as _qm\n" <>
  "import numpy as np\n" <>
  "\n" <>
  "# Version range accepted by QUALink (PacletInfo.wl). Bump after vetting\n" <>
  "# a new qm-qua release against SDKContractTests.wl.\n" <>
  "_qmqua_min = '" <> qmQuaMin <> "'\n" <>
  "_qmqua_max = '" <> qmQuaMax <> "'\n" <>
  "_qmqua_version = getattr(_qm, '__version__', '0.0.0')\n" <>
  "\n" <>
  "def _ver_tuple(s):\n" <>
  "    out = []\n" <>
  "    for p in str(s).split('.'):\n" <>
  "        digits = ''.join(c for c in p if c.isdigit())\n" <>
  "        out.append(int(digits) if digits else 0)\n" <>
  "    while len(out) < 3:\n" <>
  "        out.append(0)\n" <>
  "    return tuple(out[:3])\n" <>
  "\n" <>
  "_vmin = _ver_tuple(_qmqua_min)\n" <>
  "_vmax = _ver_tuple(_qmqua_max)\n" <>
  "_vcur = _ver_tuple(_qmqua_version)\n" <>
  "_version_ok = _vmin <= _vcur <= _vmax\n" <>
  "\n" <>
  "if not _version_ok:\n" <>
  "    _r = {'status': 'VersionMismatch', 'streams': {}, 'job_id': '',\n" <>
  "          'qm_qua_version': str(_qmqua_version),\n" <>
  "          'qm_qua_min': _qmqua_min, 'qm_qua_max': _qmqua_max}\n" <>
  "else:\n" <>
  "    # --- Config ---\n" <>
  "    config = " <> configPython <> "\n" <>
  "\n" <>
  "    # --- QUA Program ---\n" <>
  (* Indent each line of the generated program by 4 spaces so it sits inside
     the else: block. Split-riffle preserves blank-line spacing exactly. *)
  StringRiffle[
    ("    " <> # &) /@ StringSplit[pythonCode, "\n", All], "\n"] <> "\n" <>
  "\n" <>
  "    # --- Server-side config validation (SDK-drift guard) ---\n" <>
  "    qmm = QuantumMachinesManager(host=" <>
    WolframQuantumComputation`QUALink`Common`iPyString[address] <> ")\n" <>
  "    try:\n" <>
  "        qmm.validate_qua_config(config)\n" <>
  "        _cfg_err = None\n" <>
  "    except Exception as _e:\n" <>
  "        _cfg_err = type(_e).__name__ + ': ' + str(_e)[:400]\n" <>
  "\n" <>
  "    if _cfg_err is not None:\n" <>
  "        _r = {'status': 'ConfigInvalid', 'streams': {}, 'job_id': '',\n" <>
  "              'error': _cfg_err,\n" <>
  "              'qm_qua_version': str(_qmqua_version)}\n" <>
  "    else:\n" <>
  "        # --- Open QM, execute, wait, fetch (atomic) ---\n" <>
  "        qm_instance = qmm.open_qm(config)\n" <>
  "        job = qm_instance.execute(prog)\n" <>
  "        job.result_handles.wait_for_all_values(timeout=" <>
    ToString[fetchTimeout] <> ")\n" <>
  "\n" <>
  "        # --- Collect all stream results ---\n" <>
  "        _r = {\n" <>
  "            'job_id': job.id(),\n" <>
  "            'status': str(job.status),\n" <>
  "            'streams': {},\n" <>
  "            'qm_qua_version': str(_qmqua_version),\n" <>
  "        }\n" <>
  "        for _sname in " <> iStreamNamesPython[streamNames] <> ":\n" <>
  "            _handle = job.result_handles.get(_sname)\n" <>
  "            if _handle is not None:\n" <>
  (* flat_struct=True so buffered (multi-dimensional) streams arrive with their
     inner dimensions in the array shape, not hidden in the numpy structured
     dtype. Without it, .tolist() on a sliced/accumulated/moving-window, RawADC,
     time-tag, or per-shot stream yields record tuples instead of a clean numeric
     nested list. Scalar/1D results are unaffected. *)
  "                _r['streams'][_sname] = _handle.fetch_all(flat_struct=True).tolist()\n" <>
  "\n" <>
  "_r";


iExecuteCloudPython[backend_String, configPython_String, pythonCode_String,
                    streamNames_List, fetchTimeout_Integer] :=
  (* Silence qm-qua's INFO stdout by setting QM_DISABLE_STREAMOUTPUT before the
     iqcc_cloud_client import (which pulls in qm), so config_loggers attaches
     no stdout handler. *)
  "import os\n" <>
  "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
  $silenceMarshmallowPython <>
  "from iqcc_cloud_client import CloudQuantumMachinesManager\n" <>
  "from qm.qua import *\n" <>
  "import numpy as np\n" <>
  "\n" <>
  "# --- Config ---\n" <>
  "config = " <> configPython <> "\n" <>
  "\n" <>
  "# --- QUA Program ---\n" <>
  pythonCode <> "\n" <>
  "\n" <>
  "# --- Cloud connect, open_qm, execute (synchronous), fetch ---\n" <>
  "qmm = CloudQuantumMachinesManager(" <>
    WolframQuantumComputation`QUALink`Common`iPyString[backend] <> ")\n" <>
  "qm_instance = qmm.open_qm(config)\n" <>
  "job = qm_instance.execute(prog, options={\"timeout\": " <>
    ToString[fetchTimeout] <> "})\n" <>
  "\n" <>
  "# CloudJob.status is hardcoded 'completed'; detect success via stream contents.\n" <>
  "# CloudFetchedResults.get(name) returns numpy array directly (see adapter source).\n" <>
  "# We collect ALL streams the server returns (including metadata like\n" <>
  "# __qpu_execution_time_seconds / __fridge_info) so the user can distinguish\n" <>
  "# 'backend unreachable' from 'backend ran but program failed server-side'.\n" <>
  "def _plain(_v):\n" <>
  "    # Flatten numpy structured/record arrays into clean nested numeric lists.\n" <>
  "    # Buffered (multi-dimensional) streams carry their inner dimensions in the\n" <>
  "    # numpy dtype; the IQCC cloud adapter only un-wraps the single-field\n" <>
  "    # 'value' case, so a nested-buffer result (sliced/accumulated/moving-window,\n" <>
  "    # RawADC, time-tag, per-shot) would otherwise reach WL as record tuples.\n" <>
  "    _names = getattr(getattr(_v, 'dtype', None), 'names', None)\n" <>
  "    if _names:\n" <>
  "        if 'value' in _names:\n" <>
  "            _v = _v['value']\n" <>
  "        elif len(_names) == 1:\n" <>
  "            _v = _v[_names[0]]\n" <>
  "        else:\n" <>
  "            from numpy.lib import recfunctions as _rfn\n" <>
  "            _v = _rfn.structured_to_unstructured(_v)\n" <>
  "    return _v.tolist() if hasattr(_v, 'tolist') else (\n" <>
  "        list(_v) if hasattr(_v, '__iter__') else _v)\n" <>
  "\n" <>
  "_rh = job.result_handles\n" <>
  "_fetched = _rh.fetch_results()\n" <>
  "_all_keys = list(_rh.keys())\n" <>
  "_streams = {}\n" <>
  "for _sname in _all_keys:\n" <>
  "    try:\n" <>
  "        _val = _fetched.get(_sname)\n" <>
  "    except (KeyError, AttributeError):\n" <>
  "        _val = None\n" <>
  "    if _val is not None:\n" <>
  "        _streams[_sname] = _plain(_val)\n" <>
  "\n" <>
  "_expected = " <> iStreamNamesPython[streamNames] <> "\n" <>
  "_has_payload = any(_sname in _streams and (\n" <>
  "    hasattr(_streams[_sname], '__len__') and len(_streams[_sname]) > 0\n" <>
  ") for _sname in _expected)\n" <>
  "_error_msg = None if _has_payload else (\n" <>
  "    'Cloud execute returned only metadata streams (' + ', '.join(sorted(_streams.keys())) +\n" <>
  "    '); expected payload streams ' + str(_expected) + ' are missing. '\n" <>
  "    'Check stdout above for backend compile/runtime error with timestamp.')\n" <>
  "_result = {\n" <>
  "    'job_id': " <>
    WolframQuantumComputation`QUALink`Common`iPyString["cloud-" <> backend] <> ",\n" <>
  "    'status': 'Completed' if _has_payload else 'Error',\n" <>
  "    'streams': _streams,\n" <>
  "    'error': _error_msg,\n" <>
  "}\n" <>
  "_result";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Property access + Cancel                                                  *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(obj:QUAExecute[_Association])[prop_String, args___] :=
  With[{result = QUAExecuteProp[obj, prop, args]},
    Which[
      FailureQ[result],
        Message[QUAExecute::failprop, prop, result]; result,
      MatchQ[result, _QUAExecuteProp],
        Message[QUAExecute::undefprop,
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]];
        Missing["KeyAbsent",
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]],
      True, result
    ]
  ];

QUAExecuteProp[QUAExecute[data_Association], "Properties"] :=
  Sort @ DeleteDuplicates @ Join[Keys[data], {"Properties", "Cancel"}];

QUAExecuteProp[QUAExecute[data_Association], "Cancel"] := iCancelJob[data];

QUAExecuteProp[QUAExecute[data_Association], key_String] /;
  KeyExistsQ[data, key] := data[key];


(* Cancel dispatches on whether the Address is a cloud sentinel.
   Always returns a structured association so programmatic callers can branch
   on "Status" without string-parsing. *)
iCancelJob[data_Association] := Module[{address},
  address = Lookup[data, "Address", ""];
  If[StringStartsQ[address, "cloud://"],
    iCancelJobCloud[data],
    iCancelJobDirect[data]
  ]
];

(* Direct cancel: `qmm.get_job(id).cancel()` on a bare QuantumMachinesManager.
   QUAExecute runs synchronously, so a returned job is already "Completed" (or
   "Error") and there is nothing live to cancel: the guard below returns a
   structured no-op. The get_job().cancel() path runs only if a job is ever seen
   in "Running" state (reserved for a future asynchronous execution path). *)
iCancelJobDirect[data_Association] := Module[{address, jobId, reply},
  If[data["Status"] =!= "Running",
    Return[<|"Status" -> "NotRunning",
      "Message" -> "Job already finished (status: " <>
        ToString[data["Status"]] <> "); there is nothing to cancel."|>]];
  address = ToString @ Lookup[data, "Address", ""];
  jobId   = ToString @ Lookup[data, "ID", ""];
  reply = Check[
    ExternalEvaluate["Python",
      (* Set QM_DISABLE_STREAMOUTPUT before the qm import to silence its INFO
         stdout. *)
      "import os\n" <>
      "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
      $silenceMarshmallowPython <>
      "from qm import QuantumMachinesManager\n" <>
      "qmm = QuantumMachinesManager(host=" <>
        WolframQuantumComputation`QUALink`Common`iPyString[address] <> ")\n" <>
      "try:\n" <>
      "    _job = qmm.get_job(" <>
        WolframQuantumComputation`QUALink`Common`iPyString[jobId] <> ")\n" <>
      "    _job.cancel()\n" <>
      "    {'ok': True, 'detail': 'cancelled via get_job'}\n" <>
      "except Exception as _e:\n" <>
      "    {'ok': False, 'detail': type(_e).__name__ + ': ' + str(_e)[:120]}"
    ],
    $Failed
  ];
  If[reply === $Failed || !AssociationQ[reply],
    <|"Status" -> "Error",
      "Message" -> "ExternalEvaluate failed -- Python session or QMM unreachable."|>
    ,
    If[TrueQ[reply["ok"]],
      <|"Status" -> "Cancelled",
        "Message" -> "Job " <> jobId <> " cancelled via get_job."|>,
      <|"Status" -> "Error",
        "Message" -> "Cancel failed: " <> ToString[Lookup[reply, "detail", "?"]]|>
    ]]
];

(* Cloud cancel: the iqcc_cloud_client adapter's CloudJob has no cancel(), but
   some IQCC_Cloud builds expose `IQCC_Cloud(backend).cancel(workflow_id)` or
   `.cancel_run(...)`. Probe for either via hasattr; if absent, report the
   limitation machine-readably. Never raises. *)
iCancelJobCloud[data_Association] := Module[{backend, jobId, reply},
  backend = Lookup[data, "Address", "cloud://arbel"];
  backend = StringReplace[backend, "cloud://" -> ""];
  jobId   = ToString @ Lookup[data, "ID", ""];
  reply = Check[
    ExternalEvaluate["Python",
      (* Set QM_DISABLE_STREAMOUTPUT before the iqcc import (which pulls in qm)
         to silence qm's INFO stdout. *)
      "import os\n" <>
      "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
      $silenceMarshmallowPython <>
      "try:\n" <>
      "    from iqcc_cloud_client import IQCC_Cloud\n" <>
      "    _qc = IQCC_Cloud(" <>
        WolframQuantumComputation`QUALink`Common`iPyString[backend] <> ")\n" <>
      "    _fn = (getattr(_qc, 'cancel', None)\n" <>
      "           or getattr(_qc, 'cancel_run', None)\n" <>
      "           or getattr(_qc, 'stop', None))\n" <>
      "    if callable(_fn) and " <>
        WolframQuantumComputation`QUALink`Common`iPyString[jobId] <> ":\n" <>
      "        try:\n" <>
      "            _fn(" <>
        WolframQuantumComputation`QUALink`Common`iPyString[jobId] <> ")\n" <>
      "            _out = {'ok': True, 'via': _fn.__name__, 'detail': 'cancel invoked'}\n" <>
      "        except Exception as _e:\n" <>
      "            _out = {'ok': False, 'via': _fn.__name__,\n" <>
      "                    'detail': type(_e).__name__ + ': ' + str(_e)[:120]}\n" <>
      "    elif callable(_fn):\n" <>
      "        _out = {'ok': False, 'via': _fn.__name__,\n" <>
      "                'detail': 'no job id recorded on QUAExecute (Cloud sets id=\"\")'}\n" <>
      "    else:\n" <>
      "        _out = {'ok': False, 'via': 'none',\n" <>
      "                'detail': 'iqcc_cloud_client exposes no cancel/cancel_run/stop method'}\n" <>
      "except Exception as _e:\n" <>
      "    _out = {'ok': False, 'via': 'import',\n" <>
      "            'detail': type(_e).__name__ + ': ' + str(_e)[:120]}\n" <>
      "_out"
    ],
    $Failed
  ];
  If[reply === $Failed || !AssociationQ[reply],
    Return[<|"Status" -> "Error",
      "Message" -> "ExternalEvaluate failed while probing Cloud cancel API."|>]];
  Which[
    TrueQ[reply["ok"]],
      <|"Status" -> "Cancelled",
        "Via"     -> Lookup[reply, "via", "?"],
        "Message" -> "Cancel invoked: " <> ToString[Lookup[reply, "detail", ""]]|>,
    Lookup[reply, "via", ""] === "none",
      <|"Status" -> "Unsupported",
        "Via"     -> "none",
        "Message" -> "Cloud cancel not supported by this iqcc_cloud_client version. Job runs to completion (typically a few seconds)."|>,
    True,
      <|"Status" -> "Error",
        "Via"     -> Lookup[reply, "via", "?"],
        "Message" -> "Cancel failed: " <> ToString[Lookup[reply, "detail", "?"]]|>
  ]
];


End[]; (* `Private` *)

EndPackage[];
