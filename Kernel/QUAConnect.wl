(* ::Package:: *)

(* WolframQuantumComputation`QUALink`QUAConnectImpl` -- Connection to Quantum Machines Manager *)

BeginPackage["WolframQuantumComputation`QUALink`QUAConnectImpl`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  iConnectDirect, iConnectCloud, iConnectSimulator,
  iCorrectionMatrixFromState,
  iFirstPresent, iParseFluxPortRef,
  iPythonAvailable,
  iResolveAbsoluteAlias, iResolveStateAlias, iResolveUpconverterLO,
  iShapeTimeAverage, iX180ShapeFromOp, iSquareReadoutClassQ, iSquareReadoutPulseQ, iSelectReadoutPulse,
  iDrachmaReadoutClassQ, iSampleGradient, iCavityFactor, iDrachmaReadout,
  iParseDeviceModel, iEmitTargetSpec, iDevProps, iCamelKey, iGateField,
  iCoordToken, iNormalizeGridCoord, iLocateQubitCoord,
  iQubitNameTopology, iDeriveGridFromTopology
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAConnect::badMode =
  "unknown Mode `1`; expected \"Direct\", \"Cloud\", or \"Simulator\".";

QUAConnect::missingTarget =
  "QUAConnect[\"Mode\" -> `1`] needs a target: a host address for \"Direct\", \
a backend name for \"Cloud\". Only \"Simulator\" mode takes no target (qm-saas \
provides the host); call QUAConnect[\"Mode\" -> \"Simulator\"].";

QUAConnect::simAuth =
  "qm-saas authentication failed (`1`). Inspect the stored credential with \
QUASimulatorCredential[], or set one with QUASimulatorCredential[\"Set\"].";

QUAConnect::qmSaasMissing =
  "the qm-saas package is not installed in the qm-qua Python environment. \
Run: pip install qm-saas.";

QUAConnect::noPython =
  "Python is not available. QUAConnect `1` requires Python with `2`. \
Install with: pip install `3`.";

QUAConnect::missingBackend =
  "Cloud mode requires \"Backend\" -> \"<name>\" (e.g. \"arbel\"); got `1`.";

QUAConnect::noCloudToken =
  "no IQCC cloud token cached for backend `1` in `2`. Refresh via \
QUACloudToken[\"`1`\" -> \"<paste fresh JWT>\"]. Fresh JWTs come from \
the IQCC dashboard at https://cloud.i-qcc.com.";

QUAConnect::cloudTokenExpired =
  "IQCC cloud token for backend `1` expired `2`. Refresh via \
QUACloudToken[\"`1`\" -> \"<paste fresh JWT>\"]. Fresh JWTs come from \
the IQCC dashboard at https://cloud.i-qcc.com (Settings -> API Tokens).";

QUAConnect::noIQCCClient =
  "iqcc_cloud_client is not installed. Run: pip install \
'iqcc_cloud_client[all]' then iqcc-cloud setup.";

QUAConnect::directConnectFailure =
  "could not connect to a QMM server at `1`. Check the address, that the \
server is reachable, and that qm-qua is installed and importable.";

QUAConnect::cloudConnectFailure =
  "ExternalEvaluate failed while calling iqcc_cloud_client for backend `1`.";

QUAConnect::cloudAuthFailure =
  "could not reach IQCC cloud backend `1` (`2`: `3`). Cached JWT in \
~/.config/iqcc_cloud/config.toml may be expired or missing. Refresh via \
QUACloudToken[\"`1`\" -> \"<paste fresh JWT>\"]; inspect status with \
QUACloudToken[\"`1`\"].";

QUAConnect::staleCal =
  "calibration on backend `1` is `2` hours old (>= `3` h threshold). \
Live fits (T1, Rabi, Ramsey, Echo) may be dominated by readout-angle drift. \
Re-run calibration or increase $CalibrationStalenessHours.";

QUAConnect::tokenExpiringSoon =
  "IQCC cloud token for backend `1` expires in `2`. \
Refresh with  QUACloudToken[\"`1`\" -> \"<fresh JWT>\"]  before it lapses.";

QUAConnect::undefprop =
  "property `1` is undefined for this connection.";

QUAConnect::failprop =
  "property `1` computation returned a Failure: `2`.";

QUAConnect::deviceModelUnknown =
  "transpiler_target contained unrecognized entr(y/ies) under `1`; preserved \
under DeviceModel[\"Unknown\"] but not used for error-aware transpilation.";

QUAConnect::noDeviceModel =
  "backend `1` exposes no transpiler_target gate error model; error-aware \
transpilation is unavailable (the spec carries connectivity only).";

QUAConnect::noQuantumFramework =
  "[\"QiskitTarget\"] needs the QuantumFramework paclet loaded. Use \
[\"TargetSpec\"] for a plain spec, or load QuantumFramework first.";

QUAConnect::gridDerived =
  "backend `1` publishes no per-qubit grid coordinate; the layout for `2` \
qubit(s) was derived from the coupling topology. Derived coordinates are a \
topological embedding, not the device's own grid.";

QUAConnect::noGrid =
  "backend `1` exposes neither a per-qubit grid coordinate nor a coupling \
topology; no qubit layout is available.";

QUAConnect::noErrorMap =
  "backend `1` publishes no coupling map / device error model (the \
transpiler_target is empty), so no ErrorMap can be drawn. ErrorMap needs the \
Cloud-mode device model (CouplingMap / CZErrors / ReadoutErrors).";

QUAConnect::errorMapSpring =
  "could not verify the qubit-name to physical-index correspondence for backend \
`1`; the ErrorMap is laid out with a spring embedding instead of the device \
grid. Edge/vertex error encodings are unaffected.";

QUAConnect::errorMapMetric =
  "ErrorMap option `1` -> `2` is not a recognized metric; using the default `3` \
instead.";

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAConnect entry point                                                     *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

Options[QUAConnect] = {
  "Mode"    -> "Direct",   (* "Direct" = bare QuantumMachinesManager(host=...);
                              "Cloud"  = IQCC cloud via iqcc_cloud_client;
                              "Simulator" = qm-saas cloud pulse simulator.     *)
  "Backend" -> None,       (* Required when Mode -> "Cloud", e.g. "arbel".     *)
  (* Simulator mode only. "Authentication" resolves the qm-saas credential:
     Automatic checks the keychain then the environment; SystemCredential["key"]
     (which evaluates to a SystemCredentialData) or an explicit
     <|"Email" -> ..., "Password" -> ...|> are also accepted. "QOPVersion"
     Automatic resolves to the server's latest generation at spawn time. *)
  "Authentication" -> Automatic,
  "QOPVersion"     -> Automatic
};

QUAConnect[target_String, opts:OptionsPattern[]] := Module[
  {mode, backend},
  mode    = OptionValue["Mode"];
  backend = OptionValue["Backend"];
  Switch[mode,
    "Direct",
      iConnectDirect[target],
    "Cloud",
      iConnectCloud[If[backend === None, target, backend]],
    "Simulator",
      (* qm-saas needs no target; ignore the (meaningless) one for symmetry. *)
      iConnectSimulator[opts],
    _,
      (Message[QUAConnect::badMode, mode];
       Failure["BadMode",
        <|"MessageTemplate" :> QUAConnect::badMode,
          "MessageParameters" -> {mode},
          "Mode" -> mode|>])
  ]
];

(* Options-only entry: the canonical Simulator-mode call. qm-saas supplies the
   host/port and there is no IQCC backend, so no positional target is taken.
   Direct/Cloud genuinely need a target, hence a typed MissingTarget failure. *)
QUAConnect[opts:OptionsPattern[]] := With[{mode = OptionValue["Mode"]},
  If[mode === "Simulator",
    iConnectSimulator[opts],
    (Message[QUAConnect::missingTarget, mode];
     Failure["MissingTarget",
      <|"MessageTemplate" :> QUAConnect::missingTarget,
        "MessageParameters" -> {mode},
        "Mode" -> mode|>])
  ]
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Direct path -- bare QuantumMachinesManager(host=...)                       *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iConnectDirect[address_String] := Module[
  {version, controllers, pythonAvailable, result},

  pythonAvailable = iPythonAvailable[];

  If[!pythonAvailable,
    Message[QUAConnect::noPython, "(Direct mode)", "the qm-qua package", "qm-qua"];
    Return[Failure["NoPython",
      <|"MessageTemplate" :> QUAConnect::noPython,
        "MessageParameters" -> {"(Direct mode)", "the qm-qua package", "qm-qua"},
        "Address" -> address|>
    ]];
  ];

  result = Check[
    ExternalEvaluate["Python",
      (* Silence qm-qua's INFO stdout stream (the "Starting session: <uuid>"
         lines) the same way the Cloud path does: set before the qm import so
         config_loggers attaches no stdout handler. version()/get_controllers()
         return values, so nothing useful is lost. *)
      "import os\n" <>
      "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
      "from qm import QuantumMachinesManager\n" <>
      "qmm = QuantumMachinesManager(host=" <>
        WolframQuantumComputation`QUALink`Common`iPyString[address] <> ")\n" <>
      "_v = qmm.version()\n" <>
      "_ctrls = qmm.get_controllers()\n" <>
      "{'version': _v.qm_qua + ' (QOP ' + str(_v.QOP or _v.gateway) + ')', " <>
      "'controllers': [str(c) for c in _ctrls]}"
    ],
    $Failed
  ];

  If[result === $Failed || FailureQ[result],
    (* A failed connection is a typed Failure, matching iConnectCloud and the
       documented "QUAConnect[<data>] or Failure" contract (not a QUAConnect
       object with Connected -> False, which callers branching on FailureQ would
       mistake for success). *)
    Message[QUAConnect::directConnectFailure, address];
    Failure["DirectConnectFailure", <|
      "MessageTemplate"   :> QUAConnect::directConnectFailure,
      "MessageParameters" -> {address},
      "Address" -> address|>]
    ,
    version = result["version"];
    controllers = result["controllers"];
    QUAConnect[<|
      "Address" -> address,
      "Version" -> version,
      "Controllers" -> controllers,
      "Connected" -> True,
      "Error" -> None,
      "PythonSession" -> None,
      "Mode" -> "Direct"
    |>]
  ]
];


(* \[LongDash]\[LongDash] Simulator path -- qm-saas cloud pulse simulator \[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]\[LongDash]
   Authenticate to qm-saas (no instance is spawned here: the per-simulate model
   rents an instance only when QUAControllerSimulate runs, so the 15-minute
   instance lifetime never races the handle). The qm_saas surface itself lives
   entirely in the QUAControllerSimulate transport; this resolves credentials
   and runs the shared auth probe through the seam. *)
iConnectSimulator[opts:OptionsPattern[QUAConnect]] := Module[
  {qopVer, auth, creds, probePy, result, status},

  qopVer = OptionValue[QUAConnect, {opts}, "QOPVersion"];
  auth   = OptionValue[QUAConnect, {opts}, "Authentication"];

  If[!iPythonAvailable[],
    Message[QUAConnect::noPython, "(Simulator mode)", "the qm-saas package", "qm-saas"];
    Return[Failure["NoPython", <|
      "MessageTemplate" :> QUAConnect::noPython,
      "MessageParameters" -> {"(Simulator mode)", "the qm-saas package", "qm-saas"}|>]]];

  creds = WolframQuantumComputation`QUALink`SimCredential`iSimCredResolve[auth];
  If[FailureQ[creds], Return[creds]];  (* NoSimulatorCredential, already messaged *)

  (* Auth-only probe (no spawn): latest_version() already requires a valid login. *)
  probePy = WolframQuantumComputation`QUALink`QUAControllerSimulateImpl`iSaaSAuthProbePython[False];
  result  = WolframQuantumComputation`QUALink`QUAControllerSimulateImpl`iSimEvaluatePython[probePy, creds];
  status  = If[AssociationQ[result], Lookup[result, "status", "Unknown"], "Unknown"];

  Switch[status,
    "ok",
      QUAConnect[<|
        "Address"       -> "saas://",
        "Version"       -> "qm-saas",
        "Controllers"   -> {},
        "Connected"     -> True,
        "Error"         -> None,
        "PythonSession" -> None,
        "Mode"          -> "Simulator",
        "QOPVersion"    -> qopVer,
        "Authentication" -> auth,
        "CredentialKey" -> WolframQuantumComputation`QUALink`SimCredential`$simCredKey
      |>],
    "QmSaasMissing",
      (Message[QUAConnect::qmSaasMissing];
       Failure["QmSaasMissing", <|
         "MessageTemplate" :> QUAConnect::qmSaasMissing,
         "MessageParameters" -> {}|>]),
    _,
      With[{detail = If[AssociationQ[result], Lookup[result, "detail", status], ToString[result]]},
        Message[QUAConnect::simAuth, detail];
        Failure["SimAuthFailure", <|
          "MessageTemplate" :> QUAConnect::simAuth,
          "MessageParameters" -> {detail},
          "Status" -> status|>]]
  ]
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Cloud path -- IQCC cloud via iqcc_cloud_client                             *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* The adapter CloudQuantumMachinesManager exposes only __init__(backend) and
   open_qm(config) -- NO version(), get_controllers(), or simulate(). See
   https://docs.i-qcc.com/remote-access/api/#quantum-machines-manager-adapter
   For T1 we therefore prove auth + reachability via the native IQCC_Cloud
   client (.access_rights, .summary()) and construct the adapter handle that
   the rest of QUALink will consume. *)

iConnectCloud[backendArg_] := Module[
  {backend, pythonAvailable, clientAvailable, result, tokenStatus},

  (* Backend must be a string; None (default) is a user error. *)
  If[!StringQ[backendArg],
    Message[QUAConnect::missingBackend, backendArg];
    Return[Failure["MissingBackend",
      <|"MessageTemplate" :> QUAConnect::missingBackend,
        "MessageParameters" -> {backendArg},
        "Got" -> backendArg|>]];
  ];
  backend = backendArg;

  (* Pre-flight JWT check. iqcc_cloud_client logs 'Invalid token or expired
     token' to stdout but DOESN'T raise on access_rights / summary(), so the
     downstream Python path silently returns Connected=True with empty
     rights. Catch the expired/missing-token case here while we still have
     a clean error path to surface. QUACloudToken returns a status Association
     unconditionally (NoToken when the cache is empty), so no wrapper needed. *)
  tokenStatus = QUACloudToken[backend];
  Switch[Lookup[tokenStatus, "Status", "Unknown"],
    "NoToken",
      Message[QUAConnect::noCloudToken, backend, Lookup[tokenStatus, "Path", "?"]];
      Return[Failure["NoCloudToken", <|
        "MessageTemplate" :> QUAConnect::noCloudToken,
        "MessageParameters" -> {backend, Lookup[tokenStatus, "Path", "?"]},
        "Backend"    -> backend,
        "ConfigPath" -> Lookup[tokenStatus, "Path", "?"]
      |>]],
    "Expired",
      Message[QUAConnect::cloudTokenExpired, backend, Lookup[tokenStatus, "Expires", "?"]];
      Return[Failure["CloudTokenExpired", <|
        "MessageTemplate" :> QUAConnect::cloudTokenExpired,
        "MessageParameters" -> {backend, Lookup[tokenStatus, "Expires", "?"]},
        "Backend" -> backend,
        "Expires" -> Lookup[tokenStatus, "Expires", "?"],
        "ExpiresIn" -> Lookup[tokenStatus, "ExpiresIn", "?"]
      |>]],
    _, Null  (* OK / ExpiringSoon / Unknown -- proceed; emit warning for ExpiringSoon *)
  ];

  If[Lookup[tokenStatus, "Status", ""] === "ExpiringSoon",
    Message[QUAConnect::tokenExpiringSoon, backend,
      Lookup[tokenStatus, "ExpiresIn", "?"]]];

  pythonAvailable = iPythonAvailable[];
  If[!pythonAvailable,
    Message[QUAConnect::noPython, "(Cloud mode)", "iqcc_cloud_client", "'iqcc_cloud_client[all]'"];
    Return[Failure["NoPython",
      <|"MessageTemplate" :> QUAConnect::noPython,
        "MessageParameters" -> {"(Cloud mode)", "iqcc_cloud_client", "'iqcc_cloud_client[all]'"},
        "Backend" -> backend|>]];
  ];

  (* Probe for iqcc_cloud_client -- distinguish missing-package from auth failure.
     QM_DISABLE_STREAMOUTPUT is read by qm-qua's config_loggers at import time
     (qm.user_config.enable_user_stdout): when set, qm attaches no stdout log
     handler, so its INFO "Starting session: <uuid>" lines never print. Set it
     here, before the first iqcc_cloud_client import pulls in qm, so the probe
     itself stays quiet too. Genuine qm failures still surface as raised
     exceptions, which QUALink catches and reports as proper messages. *)
  clientAvailable = Check[
    ExternalEvaluate["Python",
      "import os\n" <>
      "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
      "try:\n" <>
      "    import iqcc_cloud_client as _icc\n" <>
      "    _ok = True\n" <>
      "except ImportError:\n" <>
      "    _ok = False\n" <>
      "_ok"
    ],
    False
  ];
  If[clientAvailable =!= True,
    Message[QUAConnect::noIQCCClient];
    Return[Failure["NoIQCCClient",
      <|"MessageTemplate" :> QUAConnect::noIQCCClient,
        "Backend" -> backend|>]];
  ];

  (* Connect. Capture exception class+short message on failure so the user can
     triage without having the JWT leak into QUALink state. The token never
     transits QUALink -- it's read server-side from ~/.config/iqcc_cloud/config.toml.
     Also fetch the live state blob + its timestamp so QUALink can
     warn the user when calibrations are stale (default threshold 12 h).

     IQCC_Cloud.summary() returns the backend-info dict (online status,
     state datatypes, on-demand workflows, native gates, VISA instruments)
     but ALSO renders it as several rich tables to stdout. We want the dict
     for the "Summary" property, not the tables, so the call runs inside
     redirect_stdout. QM_DISABLE_STREAMOUTPUT (set in the probe above, and
     again here for a fresh Python session) suppresses qm's INFO logs. The
     only connect-time output left is QUALink's own messages, e.g.
     QUAConnect::tokenExpiringSoon and ::staleCal. *)
  result = Check[
    ExternalEvaluate["Python",
      "import os, io, contextlib\n" <>
      "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
      "from iqcc_cloud_client import IQCC_Cloud, CloudQuantumMachinesManager\n" <>
      "from datetime import datetime, timezone\n" <>
      "try:\n" <>
      "    _qc = IQCC_Cloud(" <>
        WolframQuantumComputation`QUALink`Common`iPyString[backend] <> ")\n" <>
      "    _rights  = _qc.access_rights\n" <>
      "    with contextlib.redirect_stdout(io.StringIO()):\n" <>
      "        _summary = _qc.summary()\n" <>
      "    _qmm = CloudQuantumMachinesManager(" <>
        WolframQuantumComputation`QUALink`Common`iPyString[backend] <> ")\n" <>
      (* Wiring fetch is best-effort -- absence should not fail the connect.
         Needed for QUAProgram[..., \"Hardware\" -> conn] auto-derive. *)
      "    try:\n" <>
      "        _wobj = _qc.state.get_latest('wiring')\n" <>
      "        _wiring = _wobj.data\n" <>
      "        _wts = str(_wobj.timestamp) if _wobj.timestamp else None\n" <>
      "    except Exception:\n" <>
      "        _wiring = {}\n" <>
      "        _wts = None\n" <>
      (* transpiler_target carries the native gate set + the directed cz coupling
         map (with per-pair errors), the device property a gate-level circuit
         routes onto. Best-effort: absence must not fail the connect. *)
      "    try:\n" <>
      "        _ttobj = _qc.state.get_latest('transpiler_target')\n" <>
      "        _ttarget = _ttobj.data\n" <>
      "    except Exception:\n" <>
      "        _ttarget = {}\n" <>
      (* Pull live calibration state + its age. *)
      "    try:\n" <>
      "        _sobj = _qc.state.get_latest('state')\n" <>
      "        _state = _sobj.data\n" <>
      "        _sts_raw = _sobj.timestamp\n" <>
      "        _sts = str(_sts_raw) if _sts_raw else None\n" <>
      "        if _sts_raw is not None:\n" <>
      "            _now = datetime.now(timezone.utc)\n" <>
      "            _ts_aware = _sts_raw if _sts_raw.tzinfo else _sts_raw.replace(tzinfo=timezone.utc)\n" <>
      "            _age_h = (_now - _ts_aware).total_seconds() / 3600.0\n" <>
      "        else:\n" <>
      "            _age_h = None\n" <>
      "        _producer = getattr(_sobj, 'producer', None)\n" <>
      "    except Exception as _se:\n" <>
      "        _state = {}\n" <>
      "        _sts = None\n" <>
      "        _age_h = None\n" <>
      "        _producer = 'error: ' + type(_se).__name__\n" <>
      "    _out = {'ok': True, 'rights': _rights, 'summary': _summary,\n" <>
      "            'wiring': _wiring, 'wiring_ts': _wts,\n" <>
      "            'transpiler_target': _ttarget,\n" <>
      "            'state': _state, 'state_ts': _sts,\n" <>
      "            'state_age_hours': _age_h, 'state_producer': _producer,\n" <>
      "            'adapter_ready': _qmm is not None}\n" <>
      "except Exception as _e:\n" <>
      "    _out = {'ok': False,\n" <>
      "            'error_class': type(_e).__name__,\n" <>
      "            'error_msg': str(_e).splitlines()[0][:200] if str(_e) else ''}\n" <>
      "_out"
    ],
    $Failed
  ];

  If[result === $Failed || FailureQ[result],
    Message[QUAConnect::cloudConnectFailure, backend];
    Return[Failure["CloudConnectFailure",
      <|"MessageTemplate" :> QUAConnect::cloudConnectFailure,
        "MessageParameters" -> {backend},
        "Backend" -> backend|>]];
  ];

  If[TrueQ[result["ok"]],
    Module[{ageH = Lookup[result, "state_age_hours", None],
            stateTs = Lookup[result, "state_ts", None],
            warn = None,
            threshold = WolframQuantumComputation`QUALink`$CalibrationStalenessHours},
      (* Warn when calibration is older than the configured threshold.
         Single-line message printed at connect time so it shows up in
         wolframscript output too. Users can access via conn["CalibrationWarning"]. *)
      If[NumericQ[ageH] && ageH > threshold,
        warn = StringJoin["Calibration on backend ", backend, " is ",
          ToString[NumberForm[ageH, {4, 1}]],
          " h old (> ", ToString[threshold], " h). Live fits may ",
          "be dominated by readout-weight drift."];
        Message[QUAConnect::staleCal, backend, ageH, threshold];
      ];
      QUAConnect[<|
        "Address"            -> "cloud://" <> backend,  (* sentinel; not a real host *)
        "Version"            -> "IQCC cloud adapter",
        "Controllers"        -> {},                      (* adapter does not expose get_controllers *)
        "Connected"          -> True,
        "Error"              -> None,
        "PythonSession"      -> None,
        "Mode"               -> "Cloud",
        "Backend"            -> backend,
        "Rights"             -> result["rights"],
        "Summary"            -> result["summary"],
        "Wiring"             -> Lookup[result, "wiring", <||>],
        "WiringTimestamp"    -> Lookup[result, "wiring_ts", None],
        "TranspilerTarget"   -> Lookup[result, "transpiler_target", <||>],
        "State"              -> Lookup[result, "state", <||>],
        "StateTimestamp"     -> stateTs,
        "StateAgeHours"      -> ageH,
        "StateProducer"      -> Lookup[result, "state_producer", None],
        "CalibrationWarning" -> warn
      |>]
    ]
    ,
    Message[QUAConnect::cloudAuthFailure, backend, result["error_class"], result["error_msg"]];
    Failure["CloudAuthFailure",
      <|"MessageTemplate" :> QUAConnect::cloudAuthFailure,
        "MessageParameters" -> {backend, result["error_class"], result["error_msg"]},
        "Backend"      -> backend,
        "ErrorClass"   -> result["error_class"],
        "ErrorMessage" -> result["error_msg"],
        "ConfigPath"   -> QUACloudToken["Path"]|>]
  ]
];

(* Staleness threshold: 12 h is conservative for IQCC Arbel (calibrations are
   run on a roughly 12-24 h cadence). The symbol and its default live in the
   public WolframQuantumComputation`QUALink` context (see QUALink.wl) so a
   top-level `$CalibrationStalenessHours = ...` actually reaches the value
   iConnectCloud reads above. *)


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Property access                                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(obj:QUAConnect[_Association])[prop_String, args___] :=
  With[{result = QUAConnectProp[obj, prop, args]},
    Which[
      FailureQ[result],
        Message[QUAConnect::failprop, prop, result]; result,
      MatchQ[result, _QUAConnectProp],
        Message[QUAConnect::undefprop,
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]];
        Missing["KeyAbsent",
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]],
      True, result
    ]
  ];

QUAConnectProp[QUAConnect[data_Association], "Properties"] :=
  Sort @ DeleteDuplicates @ Join[Keys[data],
    {"Properties", "Calibration", "Qubits", "QubitGrid", "Ports", "CouplingMap", "CZErrors",
     "CZBellFidelity", "DeviceModel", "GateErrors", "GateDurations", "ReadoutErrors",
     "Coherence", "TargetSpec", "QiskitTarget", "ErrorMap"}];

(* Directed cz coupling map straight off the live transpiler_target, so a
   gate-level circuit routes onto exactly the pairs the backend calibrates --
   never a hardcoded list. Each cz entry is [[i,j],{"error"->..,"duration"->..}]. *)
QUAConnectProp[QUAConnect[data_Association], "CouplingMap"] :=
  Cases[Lookup[Lookup[data, "TranspilerTarget", <||>], "cz", {}],
    {{i_Integer, j_Integer}, ___} :> {i, j}];

(* Per-pair cz error, so a caller can screen for a high-fidelity pair (cz quality
   is pair-dependent) without hardcoding any pair. Pairs reporting error 0 are
   uncalibrated sentinels, not perfect gates -- the consumer filters those. *)
QUAConnectProp[QUAConnect[data_Association], "CZErrors"] :=
  Association @ Cases[Lookup[Lookup[data, "TranspilerTarget", <||>], "cz", {}],
    {{i_Integer, j_Integer}, d_Association} :> ({i, j} -> Lookup[d, "error", Missing[]])];

(* ============================================================================ *)
(*  Device error model (from transpiler_target) + error-aware QiskitTarget spec  *)
(* ============================================================================ *)

(* snake_case -> CamelCase, so every field the device publishes is carried under a
   stable WL-style key with NO per-field hardcoding: "error" -> "Error",
   "duration" -> "Duration", "bell_state_fidelity" -> "BellStateFidelity". A field the
   contract surface adds in the future is named and carried automatically. *)
iCamelKey[k_] := StringJoin[Capitalize /@ StringSplit[ToString[k], "_"]];

(* Normalize one raw transpiler_target property assoc, preserving EVERY field the
   device publishes -- not just error/duration -- so a new per-gate metric on the
   contract surface (for instance a per-pair Bell-state fidelity) is ingested with no
   kernel change. "Error" and "Duration" are guaranteed present (Missing when absent) so
   the spec emitter and the GateErrors / GateDurations projections never have to guard. *)
iDevProps[d_Association] := Join[
  <|"Error" -> Lookup[d, "error", Missing["NotAvailable"]],
    "Duration" -> Lookup[d, "duration", Missing["NotAvailable"]]|>,
  KeyMap[iCamelKey, KeyDrop[d, {"error", "duration"}]]];

(* Parse the raw transpiler_target into a normalized, provider-neutral error model.
   Robust by construction: gate entries are classified by ARITY (one physical index = a
   per-qubit gate, a pair = a per-pair gate), so a renamed or newly added gate is ingested
   with no code change; the reserved categories measure / reset / characterization are matched
   case-insensitively; anything that fits no recognized shape is preserved under "Unknown"
   rather than crashing or being dropped silently. Physical-qubit indexed throughout (the only
   indexing a qiskit Target understands; QuAM qubit names are a separate concern). *)
iParseDeviceModel[tt_Association] := Module[
  {catKey, readoutK, resetK, coherK, readout, reset, coherence,
   gateKeys, gates, unknown = <||>, loci, physQ},
  catKey[name_] := SelectFirst[Keys[tt], ToLowerCase[ToString[#]] === name &, Missing[]];
  readoutK = catKey["measure"]; resetK = catKey["reset"]; coherK = catKey["characterization"];

  readout = If[MissingQ[readoutK], <||>, Association @ Cases[Lookup[tt, readoutK, {}],
    {q_Integer, d_Association} :> (q -> <|"Error" -> Lookup[d, "error", Missing["NotAvailable"]]|>)]];
  reset = If[MissingQ[resetK], <||>, Association @ Cases[Lookup[tt, resetK, {}],
    {q_Integer, d_Association} :> (q -> <|"Duration" -> Lookup[d, "duration", Missing["NotAvailable"]]|>)]];
  coherence = If[MissingQ[coherK], <||>, Association @ Cases[Lookup[tt, coherK, {}],
    {q_Integer, d_Association} :> (q -> <|
      "T1" -> Lookup[d, "T1", Missing["NotAvailable"]],
      "T2star" -> Lookup[d, "T2star", Lookup[d, "T2*", Missing["NotAvailable"]]]|>)]];

  gateKeys = DeleteCases[Keys[tt], readoutK | resetK | coherK];
  gates = Association @ Map[
    Function[k, Module[{entries = Lookup[tt, k, {}], pairs, singles, bad},
      If[! ListQ[entries], unknown[k] = entries; k -> <||>,
        pairs = Association @ Cases[entries, {{i_Integer, j_Integer}, d_Association} :> ({i, j} -> iDevProps[d])];
        singles = Association @ Cases[entries, {q_Integer, d_Association} :> (q -> iDevProps[d])];
        bad = Cases[entries, e_ /; ! MatchQ[e, {{_Integer, _Integer}, _Association} | {_Integer, _Association}]];
        If[bad =!= {}, unknown[k] = bad];
        k -> Join[pairs, singles]]
    ]],
    gateKeys];
  gates = Select[gates, # =!= <||> &];

  loci = Join[Flatten[Keys /@ Values[gates], 1], Keys[readout], Keys[reset], Keys[coherence]];
  physQ = Union @ Flatten[loci];

  <|"Gates" -> gates, "Readout" -> readout, "Reset" -> reset, "Coherence" -> coherence,
    "Unknown" -> unknown,
    "Meta" -> <|"Source" -> "transpiler_target", "PhysicalQubits" -> physQ, "GateNames" -> Keys[gates]|>|>
];
iParseDeviceModel[_] := <|"Gates" -> <||>, "Readout" -> <||>, "Reset" -> <||>, "Coherence" -> <||>,
  "Unknown" -> <||>, "Meta" -> <|"Source" -> "transpiler_target", "PhysicalQubits" -> {}, "GateNames" -> {}|>|>;

(* Project the device model into a plain QiskitTarget spec (CamelCase keys QuantumFramework
   normalizes). InstructionProperties rows: per gate (virtual rz skipped), per locus, with
   Error/Duration when numeric. A cz pair with error 0 is an uncalibrated sentinel, so its
   Error is omitted while the pair stays in CouplingMap; readout (measure) error is emitted so
   the layout scorer also steers away from high-readout-error qubits. No QuantumFramework
   dependency: the result is plain data the caller passes to QiskitTarget. *)
iEmitTargetSpec[model_Association, basis_ : Automatic] := Module[
  {gates = model["Gates"], readout = model["Readout"], physQ = model["Meta"]["PhysicalQubits"],
   basisGates, gateRows, measureRows},
  basisGates = If[basis === Automatic, Keys[gates], basis];
  gateRows = Flatten[Map[
    Function[g,
      If[ToLowerCase[ToString[g]] === "rz", {},
        KeyValueMap[
          Function[{locus, props}, With[{
            tup = If[IntegerQ[locus], {locus}, locus],
            keep = Association[
              If[NumericQ[props["Error"]] && ! (ToLowerCase[ToString[g]] === "cz" && props["Error"] == 0),
                "Error" -> props["Error"], Nothing],
              If[NumericQ[props["Duration"]], "Duration" -> props["Duration"], Nothing]]},
            If[keep === <||>, Nothing, {g, tup, keep}]]],
          Lookup[gates, g, <||>]]]],
    Select[basisGates, KeyExistsQ[gates, #] &]], 1];
  measureRows = KeyValueMap[
    Function[{q, props}, If[NumericQ[props["Error"]], {"measure", {q}, <|"Error" -> props["Error"]|>}, Nothing]],
    readout];
  <|"BasisGates" -> basisGates, "NumQubits" -> If[physQ === {}, 0, Max[physQ] + 1],
    "CouplingMap" -> Keys @ Lookup[gates, "cz", <||>],
    "InstructionProperties" -> Join[gateRows, measureRows]|>
];

(* Project the parsed gate model to a single field, keyed gate -> locus -> value.
   GateErrors / GateDurations / GateMetric are this same projection at different fields,
   so a newly published per-gate metric needs no new projection code. *)
iGateField[gates_Association, field_String] :=
  Map[Map[Lookup[#, field, Missing["NotAvailable"]] &, #] &, gates];

(* --- public accessors over the device model (physical-index keyed) --- *)

QUAConnectProp[QUAConnect[data_Association], "DeviceModel"] := Module[{m},
  m = iParseDeviceModel[Lookup[data, "TranspilerTarget", <||>]];
  If[m["Unknown"] =!= <||>, Message[QUAConnect::deviceModelUnknown, Keys[m["Unknown"]]]];
  m];

QUAConnectProp[QUAConnect[data_Association], "GateErrors"] :=
  iGateField[iParseDeviceModel[Lookup[data, "TranspilerTarget", <||>]]["Gates"], "Error"];
QUAConnectProp[QUAConnect[data_Association], "GateErrors", gate_String] :=
  Lookup[QUAConnectProp[QUAConnect[data], "GateErrors"], gate, <||>];

QUAConnectProp[QUAConnect[data_Association], "GateDurations"] :=
  iGateField[iParseDeviceModel[Lookup[data, "TranspilerTarget", <||>]]["Gates"], "Duration"];
QUAConnectProp[QUAConnect[data_Association], "GateDurations", gate_String] :=
  Lookup[QUAConnectProp[QUAConnect[data], "GateDurations"], gate, <||>];

(* Generic per-gate metric projection over ANY field the device publishes (the parsed,
   CamelCased keys: "Error", "Duration", "BellStateFidelity", and whatever the contract
   surface adds next). This is the design-law-clean way a new transpiler_target metric
   becomes reachable with no new accessor:
     conn["GateErrors", g]    === conn["GateMetric", g, "Error"]
     conn["GateDurations", g] === conn["GateMetric", g, "Duration"]. *)
QUAConnectProp[QUAConnect[data_Association], "GateMetric", gate_String, metric_String] :=
  Lookup[
    iGateField[iParseDeviceModel[Lookup[data, "TranspilerTarget", <||>]]["Gates"], metric],
    gate, <||>];

(* Per-pair Bell-state fidelity (higher is better), the direct entangling-quality number
   IQCC publishes on transpiler_target['cz'] alongside error / duration. A pure projection
   of the device model, parallel to CZErrors: CZBellFidelity === GateMetric["cz",
   "BellStateFidelity"]. Purity is deliberately NOT surfaced: the backend's
   readout-mitigated purity is not constrained to be physical (it exceeds 1 on
   low-fidelity pairs), so it is not a reliable screen input. Pairs missing the field
   report Missing, so a screen filters with NumericQ exactly as it does for CZErrors. *)
QUAConnectProp[QUAConnect[data_Association], "CZBellFidelity"] :=
  QUAConnectProp[QUAConnect[data], "GateMetric", "cz", "BellStateFidelity"];

QUAConnectProp[QUAConnect[data_Association], "ReadoutErrors"] :=
  Map[#["Error"] &, iParseDeviceModel[Lookup[data, "TranspilerTarget", <||>]]["Readout"]];

QUAConnectProp[QUAConnect[data_Association], "Coherence"] :=
  iParseDeviceModel[Lookup[data, "TranspilerTarget", <||>]]["Coherence"];

QUAConnectProp[QUAConnect[data_Association], "TargetSpec", basis_ : Automatic] := Module[
  {m = iParseDeviceModel[Lookup[data, "TranspilerTarget", <||>]]},
  If[m["Gates"] === <||>, Message[QUAConnect::noDeviceModel, Lookup[data, "Backend", "?"]]];
  iEmitTargetSpec[m, basis]];

(* Convenience: a live QiskitTarget. The ONLY optional QuantumFramework touch-point; QUALink
   core stays QF-free. Returns $Failed (with a message) when QuantumFramework is not loaded. *)
QUAConnectProp[QUAConnect[data_Association], "QiskitTarget", basis_ : Automatic] :=
  If[MemberQ[$Packages, "Wolfram`QuantumFramework`"],
    Wolfram`QuantumFramework`QiskitTarget[QUAConnectProp[QUAConnect[data], "TargetSpec", basis]],
    Message[QUAConnect::noQuantumFramework]; Missing["QuantumFrameworkNotLoaded"]];

(* QUALink hides the IQCC state schema (qubits[qXY][xy][...] and
   qubits[qXY][resonator][...]) behind a flat per-qubit association so user
   code doesn't depend on the server JSON layout. *)
QUAConnectProp[QUAConnect[data_Association], "Qubits"] := Module[{state, qubits},
  state = Lookup[data, "State", <||>];
  qubits = Lookup[state, "qubits", <||>];
  If[AssociationQ[qubits], Sort[Keys[qubits]], {}]
];

(* The cloud `ports` section (state blob's "ports": mw_outputs / mw_inputs /
   analog_* keyed by con/fem/port). Carries per-port full_scale_power_dbm,
   which iHardwareFromWiring resolves via each element's opx_output pointer.
   Returns <||> when the state blob is absent so callers needn't guard. *)
QUAConnectProp[QUAConnect[data_Association], "Ports"] := With[
  {state = Lookup[data, "State", <||>]},
  If[AssociationQ[state], Lookup[state, "ports", <||>], <||>]
];

(* Per-qubit plot-grid coordinate {col, row}: the logical lattice site a qubit
   occupies in the connectivity embedding (grid-adjacent = cz-coupled), NOT a
   metric silicon position. Source-layered and never silently wrong:
     1. the device's published per-qubit coordinate, read field-name- and
        value-shape-agnostically (iLocateQubitCoord). The normal path; a qubit
        with none reports Missing and the map is returned as-is (Device/Mixed).
     2. only when NO qubit publishes one, a layout derived from the coupling
        topology, flagged with QUAConnect::gridDerived.
     3. QUAConnect::noGrid + <||> when neither exists.
   Keeping the grid a DERIVED property of the device model -- not a 1:1 read of
   one server-JSON field -- is what lets an Arbel/QUA rename, reshape, or drop of
   the coordinate be absorbed here at the boundary instead of at every caller. *)
QUAConnectProp[QUAConnect[data_Association], "QubitGrid"] := Module[
  {qubits, qmap, coords, present, topo, derived},
  qubits  = QUAConnect[data]["Qubits"];
  qmap    = Lookup[Lookup[data, "State", <||>], "qubits", <||>];
  coords  = AssociationMap[iLocateQubitCoord[Lookup[qmap, #, <||>]] &, qubits];
  present = Select[coords, ! MissingQ[#] &];
  If[present =!= <||>, Return[coords]];
  topo    = iQubitNameTopology[data];
  derived = iDeriveGridFromTopology[topo["Vertices"], topo["Edges"]];
  If[derived === <||>,
    Message[QUAConnect::noGrid, Lookup[data, "Backend", "?"]]; <||>,
    Message[QUAConnect::gridDerived, Lookup[data, "Backend", "?"], Length[derived]];
    derived]
];
QUAConnectProp[QUAConnect[data_Association], "QubitGrid", qubit_String] :=
  Lookup[QUAConnectProp[QUAConnect[data], "QubitGrid"], qubit,
    Missing["UnknownQubit", qubit]];

(* A derived diagnostic view of the backend: the cz coupling map drawn on the
   device grid and annotated with the live error model in four channels, each a
   chosen metric, with every per-edge / per-qubit number in a Tooltip and one
   legend per channel. Defaults: edge color = log cz RB error/gate, edge
   thickness = Bell fidelity (thick = stronger entangling link), vertex size =
   readout error, vertex color = T1 (avocado fill, bright = short-lived). Dark
   background, light text/defect markers, and the avocado vertex ramp (hue-disjoint
   from the blue->red edges) follow the IBM-style device map. Every value is
   DERIVED from the public accessors; nothing device-specific is hardcoded.
   Inactive transmons are dashed defect sites so the lattice -- holes included --
   is complete. Layout is the device grid (QubitGrid), bridged from qubit name to
   physical index by sorted-name position and VERIFIED against the coupling map
   (spring fallback + QUAConnect::errorMapSpring if unverifiable). Options (every
   channel free; an unrecognized metric -> default + QUAConnect::errorMapMetric):
     "EdgeColor"        -> "RBError" | "BellInfidelity" | "BellFidelity" | "Duration"
     "EdgeThickness"    -> "BellFidelity" | "BellInfidelity" | "RBError" | "Duration" | None
     "VertexSize"       -> "ReadoutError" | "T1" | "T2star" | "GateError" | None
     "VertexColor"      -> "T1" | "T2star" | "ReadoutError" | "GateError" | None
     "VertexColorStyle" -> "Fill" | "Ring"
     "EdgeColorScheme" / "VertexColorScheme" -> any ColorData gradient
     "VertexColorReversed" -> Automatic (bad = salient) | True | False
     Background         -> dark (default) | Automatic (light) | any color *)
QUAConnectProp[QUAConnect[data_Association], "ErrorMap", opts___Rule] := Module[
  {conn = QUAConnect[data], o, backend, ts, cmap, czRB, czBell, czDur, roErr, xErr, coher,
   names, grid, state, activeNames, pairNames, toIndex, toName, nameEdges, bridgeOK, allIdx,
   activeIdx, g, vlist, elist, coords, useGrid, qT1, qT2, pct, us2, ns2, eMetric, qMetric, vLabel,
   eColorM, eThickM, vSizeM, vColorM, vStyle, eScheme, vScheme, vRevOpt, bg, bgLum, dark, fg, vEdge,
   ecVals, ecGood, ecLog, ecLab, ecFmt, ecNums, eclo, echi, edgeColor,
   etVals, etLab, etFmt, etNums, etlo, ethi, edgeThick, etR,
   vsVals, vsLab, vsFmt, vsNums, vslo, vshi, vsMid, vertRadius,
   vcVals, vcGood, vcLab, vcFmt, vcRev, vcNums, vclo, vchi, avo, vColor,
   defect, qTip, esf, vsf, roForGVP,
   legText, colorKey, thickKey, sizeKey, plotG, legPanels, nPanels, legendPrims},

  o[k_, d_] := Lookup[{opts}, k, d];
  backend = Lookup[data, "Backend", "?"];   ts = Lookup[data, "StateTimestamp", Missing[]];
  cmap   = conn["CouplingMap"];        czRB  = conn["CZErrors"];   czBell = conn["CZBellFidelity"];
  czDur  = conn["GateDurations", "cz"]; roErr = conn["ReadoutErrors"]; xErr = conn["GateErrors", "x"];
  coher  = conn["Coherence"];          names = conn["Qubits"];     grid  = conn["QubitGrid"];
  If[cmap === {} || names === {},
    Message[QUAConnect::noErrorMap, backend]; Return[Missing["NoDeviceMap", backend]]];

  state       = Lookup[data, "State", <||>];
  activeNames = Lookup[state, "active_qubit_names", names];
  pairNames   = Lookup[state, "active_qubit_pair_names", {}];

  (* name <-> physical-index bridge, verified against the coupling map *)
  toIndex = AssociationThread[names, Range[0, Length[names] - 1]];
  toName  = AssociationThread[Values[toIndex], Keys[toIndex]];
  nameEdges = Select[StringSplit[#, "-"] & /@ pairNames, Length[#] == 2 &];
  bridgeOK  = nameEdges =!= {} && With[{m = Sort /@ Map[toIndex, nameEdges, {2}]},
     Sort[DeleteDuplicates[m]] === Sort[DeleteDuplicates[Sort /@ cmap]]];
  allIdx    = Sort[Values[toIndex]];   activeIdx = DeleteMissing[toIndex /@ activeNames];
  g     = Graph[allIdx, DirectedEdge @@@ cmap];
  vlist = VertexList[g]; elist = cmap;   coords = grid[toName[#]] & /@ vlist;
  useGrid = bridgeOK && VectorQ[coords, MatchQ[#, {_?NumericQ, _?NumericQ}] &];
  If[! useGrid, Message[QUAConnect::errorMapSpring, backend]];

  (* formatters + per-qubit coherence in microseconds *)
  pct[x_] := If[NumericQ[x], ToString[Round[100 x, 0.01]] <> "%", "n/a"];
  us2[x_] := If[NumericQ[x], ToString[Round[x, 0.1]] <> " \[Mu]s", "n/a"];
  ns2[x_] := If[NumericQ[x], ToString[Round[x]] <> " ns", "n/a"];
  qT1 = AssociationMap[With[{t = Lookup[coher[#], "T1", Missing[]]}, If[NumericQ[t], t/1000., Missing["NotAvailable"]]] &, activeIdx];
  qT2 = AssociationMap[With[{t = Lookup[coher[#], "T2star", Missing[]]}, If[NumericQ[t], t/1000., Missing["NotAvailable"]]] &, activeIdx];

  (* metric registries: a new per-edge / per-qubit metric is one Switch arm.
     per-edge -> {vals(ij->v), goodHigh, logScale, label, fmt};
     per-qubit -> {vals(idx->v), goodHigh, label, fmt}. Nothing device-specific. *)
  eMetric[name_] := Switch[name,
    "RBError",        {czRB, False, True,  "cz RB error/gate", pct},
    "BellInfidelity", {Association[(# -> 1 - czBell[#]) & /@ Keys[czBell]], False, False, "Bell infidelity", pct},
    "BellFidelity",   {czBell, True, False, "Bell fidelity", pct},
    "Duration",       {czDur, False, False, "cz duration", ns2},
    None,             {<||>, True, False, None, ns2}, _, $Failed];
  qMetric[name_] := Switch[name,
    "ReadoutError",   {KeyTake[roErr, activeIdx], False, "readout error", pct},
    "GateError" | "x",{KeyTake[xErr, activeIdx], False, "x-gate error", pct},
    "T1",             {qT1, True, "T1 (\[Mu]s)", us2},
    "T2star",         {qT2, True, "T2* (\[Mu]s)", us2},
    None,             {<||>, True, None, pct}, _, $Failed];
  (* plain qubit-index label: bold, font size scaled to the disk radius (floored so
     small disks stay legible). col is the text color (black on the colored fills;
     the theme fg on the fill-less defect site). *)
  vLabel[s_, pos_, r_, col_] := Text[Style[s, Round @ Clip[120 r, {13, 28}], Bold, FontColor -> col], pos];

  (* options *)
  eColorM = o["EdgeColor", "RBError"];       eThickM = o["EdgeThickness", "BellFidelity"];
  vSizeM  = o["VertexSize", "ReadoutError"]; vColorM = o["VertexColor", "T1"];
  vStyle  = o["VertexColorStyle", "Fill"];   eScheme = o["EdgeColorScheme", "TemperatureMap"];
  vScheme = o["VertexColorScheme", "AvocadoColors"]; vRevOpt = o["VertexColorReversed", Automatic];
  bg = Replace[o[Background, GrayLevel[0.1]], {Automatic | None -> White}];
  bgLum = Replace[ColorConvert[bg, "GrayLevel"], {GrayLevel[y_, ___] :> y, _ -> 1.}];
  dark = bgLum < 0.5; fg = If[dark, GrayLevel[0.92], GrayLevel[0.15]]; vEdge = If[dark, GrayLevel[0.85], GrayLevel[0.3]];

  (* EDGE COLOR *)
  If[eMetric[eColorM] === $Failed, Message[QUAConnect::errorMapMetric, "EdgeColor", eColorM, "RBError"]; eColorM = "RBError"];
  {ecVals, ecGood, ecLog, ecLab, ecFmt} = eMetric[eColorM];
  ecNums = Select[ecVals[#] & /@ elist, NumericQ[#] && (! ecLog || # > 0) &]; If[ecNums === {}, ecNums = {0.001, 0.01}];
  {eclo, echi} = MinMax[ecNums]; If[eclo == echi, echi = eclo*(1 + 1.*^-3) + 1.*^-6];
  edgeColor[v_] := If[NumericQ[v] && (! ecLog || v > 0),
    ColorData[eScheme][With[{r = If[ecLog, Rescale[Log[v], Log[{eclo, echi}]], Rescale[v, {eclo, echi}]]}, If[ecGood, 1 - r, r]]], GrayLevel[0.55]];

  (* EDGE THICKNESS *)
  If[eThickM =!= None && eMetric[eThickM] === $Failed, Message[QUAConnect::errorMapMetric, "EdgeThickness", eThickM, "BellFidelity"]; eThickM = "BellFidelity"];
  {etVals, etLab, etFmt} = eMetric[eThickM][[{1, 4, 5}]]; etR = {2., 8.};
  etNums = Select[etVals[#] & /@ elist, NumericQ]; If[etNums === {}, etNums = {0., 1.}];
  {etlo, ethi} = MinMax[etNums]; If[etlo == ethi, ethi = etlo + Abs[etlo] 0.01 + 1.*^-9];
  edgeThick[v_] := AbsoluteThickness[If[eThickM === None || ! NumericQ[v], Mean[etR], Rescale[v, {etlo, ethi}, etR]]];

  (* VERTEX SIZE *)
  If[vSizeM =!= None && qMetric[vSizeM] === $Failed, Message[QUAConnect::errorMapMetric, "VertexSize", vSizeM, "ReadoutError"]; vSizeM = "ReadoutError"];
  {vsVals, vsLab, vsFmt} = qMetric[vSizeM][[{1, 3, 4}]];
  vsNums = Select[Values[vsVals], NumericQ]; If[vsNums === {}, vsNums = {0., 1.}];
  {vslo, vshi} = MinMax[vsNums]; vsMid = Median[vsNums]; If[vslo == vshi, vshi = vslo + Abs[vslo] 0.01 + 1.*^-6];
  vertRadius[v_] := If[vSizeM === None || ! NumericQ[v], 0.15, Rescale[v, {vslo, vshi}, {0.09, 0.24}]];

  (* VERTEX COLOR (avocado fill; bad = salient via the metric's orientation) *)
  If[vColorM =!= None && qMetric[vColorM] === $Failed, Message[QUAConnect::errorMapMetric, "VertexColor", vColorM, "T1"]; vColorM = "T1"];
  {vcVals, vcGood, vcLab, vcFmt} = qMetric[vColorM];
  vcRev = If[vRevOpt === Automatic, vcGood, TrueQ[vRevOpt]];
  vcNums = Select[Values[vcVals], NumericQ]; If[vcNums === {}, vcNums = {0., 1.}];
  {vclo, vchi} = MinMax[vcNums]; If[vclo == vchi, vchi = vclo + Abs[vclo] 0.01 + 1.*^-6];
  avo[f_] := ColorData[vScheme][0.12 + 0.88 Clip[f, {0, 1}]];   (* compress dark end so good stays visible on dark bg *)
  vColor[v_] := If[NumericQ[v], avo[If[vcRev, 1 - Rescale[v, {vclo, vchi}], Rescale[v, {vclo, vchi}]]], GrayLevel[0.6]];

  defect[c_] := {FaceForm[None], EdgeForm[Directive[vEdge, Dashing[{0.012}]]], Disk[c, 0.13], vEdge, AbsoluteThickness[1.1],
     Line[{c + {-.06, -.06}, c + {.06, .06}}], Line[{c + {-.06, .06}, c + {.06, -.06}}]};
  qTip[n_] := Grid[{{Style[toName[n] <> "  (q" <> ToString[n] <> ")", Bold], SpanFromLeft},
     {"readout err", pct[roErr[n]]}, {"x-gate err", pct[Lookup[xErr, n, Missing[]]]},
     {"T1", us2[Lookup[qT1, n, Missing[]]]}, {"T2*", us2[Lookup[qT2, n, Missing[]]]}}, Alignment -> Left, Frame -> All];

  esf = Function[{pts, e}, With[{ij = List @@ e},
     Tooltip[{edgeColor[ecVals[ij]], edgeThick[etVals[ij]], Arrowheads[{{0.032, 0.62}}], Arrow[pts]},
       Grid[{{Style["cz  " <> toName[ij[[1]]] <> " - " <> toName[ij[[2]]], Bold], SpanFromLeft},
         {"RB error/gate", pct[czRB[ij]]}, {"Bell fidelity", pct[czBell[ij]]},
         {"duration", ns2[czDur[ij]]}}, Alignment -> Left, Frame -> All]]]];
  vsf = Function[{c, n, s}, If[MemberQ[activeIdx, n],
     With[{r = vertRadius[Lookup[vsVals, n, Missing[]]], fc = If[vColorM === None, GrayLevel[0.82], vColor[Lookup[vcVals, n, Missing[]]]]},
      Tooltip[Join[
        If[vColorM =!= None && vStyle === "Ring", {EdgeForm[Directive[fc, AbsoluteThickness[4.5]]], FaceForm[GrayLevel[0.82]]}, {EdgeForm[vEdge], FaceForm[fc]}],
        {Disk[c, r], vLabel[ToString[n], c, r, Black]}], qTip[n]]],
     Tooltip[Join[defect[c], {vLabel[ToString[n], c, 0.13, fg]}], Style[toName[n] <> " inactive", fg]]]];

  roForGVP = Lookup[roErr, vlist, 0.];   (* numeric for GraphValuePlot; vsf ignores it *)

  (* The whole figure is ONE Graphics: the device graph fills the left as an Inset
     and the legend keys stack down a column on the right, all in the same canvas
     coordinates. A single ImageSize then scales the graph and every legend key
     together -- unlike Legended[], which renders the legend in a separate pane at a
     fixed pixel size. Geometry (Rectangle / Disk / Line) scales with ImageSize on its
     own; the labels scale too because they are sized with FontSize -> Scaled. Each
     color key reuses the SAME fill function as the graph (edgeColor / vColor), so a
     key can never drift from the picture it explains. *)
  plotG = GraphValuePlot[g, {roForGVP -> "VertexSize"},
    EdgeShapeFunction -> esf, VertexShapeFunction -> vsf, VertexLabels -> None,
    VertexCoordinates -> If[useGrid, coords, Automatic], ImagePadding -> 20, Background -> None];

  legText[s_, pos_, frac_] := Text[Style[s, FontSize -> Scaled[frac], FontColor -> fg], pos];
  (* gradient strip (nb solid bands) + frame + lo/mid/hi ticks; log-aware band placement
     so a log metric reads as a smooth ramp. colfun is the live fill function. *)
  colorKey[xc_, hw_, colfun_, lo_, hi_, logQ_, fmt_, title_] := With[{x0 = xc - hw, x1 = xc + hw, nb = 48},
    {Table[With[{fa = i/nb, fb = (i + 1)/nb},
       {colfun[If[logQ, Exp[Rescale[(fa + fb)/2, {0, 1}, Log[{lo, hi}]]], Rescale[(fa + fb)/2, {0, 1}, {lo, hi}]]],
        Rectangle[{x0 + (x1 - x0) fa, 1.15}, {x0 + (x1 - x0) fb + (x1 - x0)/nb/2, 1.55}]}], {i, 0, nb - 1}],
     FaceForm[None], EdgeForm[vEdge], Rectangle[{x0, 1.15}, {x1, 1.55}],
     With[{mid = If[logQ, Sqrt[lo hi], (lo + hi)/2]},
       MapThread[legText[#2, {#1, 0.78}, 0.016] &, {{x0, xc, x1}, {fmt[lo], fmt[mid], fmt[hi]}}]],
     legText[title, {xc, 1.98}, 0.018]}];
  (* three line samples at lo/mid/hi thickness; edgeThick is AbsoluteThickness, matching
     the edges (which are absolute too, so the key stays faithful at any size). *)
  thickKey[xc_, hw_, lo_, hi_, fmt_, title_] := With[{xs = xc + {-1, 0, 1} hw 0.6, vs = {lo, (lo + hi)/2, hi}},
    {legText[title, {xc, 1.98}, 0.018],
     MapThread[{vEdge, edgeThick[#2], Line[{{#1 - hw 0.2, 1.35}, {#1 + hw 0.2, 1.35}}]} &, {xs, vs}],
     MapThread[legText[fmt[#2], {#1, 0.78}, 0.016] &, {xs, vs}]}];
  (* three disks at lo/mid/hi, radii in the same proportion vertRadius gives the graph. *)
  sizeKey[xc_, hw_, lo_, mid_, hi_, fmt_, title_] := With[{xs = xc + {-1, 0, 1} hw 0.6, vs = {lo, mid, hi}, rmax = 0.40},
    {legText[title, {xc, 1.98}, 0.018],
     MapThread[{EdgeForm[vEdge], FaceForm[GrayLevel[0.75]], Disk[{#1, 1.3}, rmax vertRadius[#2]/vertRadius[hi]]} &, {xs, vs}],
     MapThread[legText[fmt[#2], {#1, 0.62}, 0.016] &, {xs, vs}]}];

  (* one panel per active channel (edge color always present); stack them evenly
     down the right column, each centered in its slot and aligned with the graph. *)
  legPanels = DeleteCases[{
     {True,             Function[{xc, hw}, colorKey[xc, hw, edgeColor, eclo, echi, ecLog, ecFmt, ecLab <> " (edge color)"]]},
     {eThickM =!= None, Function[{xc, hw}, thickKey[xc, hw, etlo, ethi, etFmt, etLab <> " (edge thickness)"]]},
     {vColorM =!= None, Function[{xc, hw}, colorKey[xc, hw, vColor, vclo, vchi, False, vcFmt, vcLab <> " (vertex " <> If[vStyle === "Ring", "ring", "color"] <> ")"]]},
     {vSizeM =!= None,  Function[{xc, hw}, sizeKey[xc, hw, vslo, vsMid, vshi, vsFmt, vsLab <> " (vertex size)"]]}
     }, {False, _}][[All, 2]];
  nPanels = Length[legPanels];
  (* every key is authored in a local frame with its title/keys/ticks around
     y = 1.30; Translate lowers panel i into its evenly spaced column slot. *)
  legendPrims = With[{xcLeg = 11.9, hwLeg = 2.1, yTop = 9.3, ySpan = 8.8, panelMid = 1.30},
    MapIndexed[Translate[#1[xcLeg, hwLeg],
       {0, (yTop - (First[#2] - 0.5) ySpan/nPanels) - panelMid}] &, legPanels]];

  Framed[
    Graphics[{
      Inset[plotG, {4.75, 4.9}, Center, {9.1, 8.8}],
      Text[Style[Row[{backend, " \[Bullet] ", Length[activeIdx], " qubits", " \[Bullet] ", ts}], FontSize -> Scaled[0.019], FontColor -> fg], {4.75, 9.85}],
      legendPrims},
     PlotRange -> {{0, 15}, {0, 10.2}}, ImageSize -> 900, Background -> bg, ImagePadding -> 4],
    Background -> bg, FrameStyle -> None, FrameMargins -> 14, RoundingRadius -> 6]
];

QUAConnectProp[QUAConnect[data_Association], "Calibration", qubit_String] := Module[
  {state, q, xy, rr, ro, roSel, xyLO, rrLO, xyCorr, rrCorr,
   xyOps, x180Op, x180Amp, x180Len, x180Shape, x180Avg, x180Int,
   x180Alpha, x180AxisAngle, x180Detuning, anh, anhRef,
   x90Op, x90Amp, x90LenRaw, x90Len, x90Int,
   z, fluxJointOffset, fluxIndependentOffset, fluxPoint, fluxOpxOutput,
   fluxPortRef, fluxPortSpec, wiring, wiringQ, wiringZ, fluxBiasValue},
  state = Lookup[data, "State", <||>];
  q = Lookup[Lookup[state, "qubits", <||>], qubit, None];
  If[!AssociationQ[q],
    Return[Missing["UnknownQubit", qubit]]];
  xy = Lookup[q, "xy", <||>];
  rr = Lookup[q, "resonator", <||>];
  (* The resonator's "readout" may be an alias ("#./readout_drachma") to a
     pulse class QUALink cannot emit; iSelectReadoutPulse resolves it and,
     if needed, picks the square readout pulse that is emitted instead. *)
  roSel = iSelectReadoutPulse[Lookup[rr, "operations", <||>], state];
  ro = Replace[roSel["Operation"], None -> <||>];

  (* Pull calibrated x180 (pi-pulse) amplitude, length,
     and envelope shape. The IQCC state uses string aliases like
     "x180" -> "#./x180_DragCosine" pointing to the real pulse entry;
     iResolveStateAlias chases one level of those refs. If x180 isn't
     aliased, the lookup just returns its assoc directly. *)
  xyOps = Lookup[xy, "operations", <||>];
  x180Op = iResolveStateAlias[xyOps, Lookup[xyOps, "x180", None]];
  x180Amp = If[AssociationQ[x180Op], Lookup[x180Op, "amplitude", None], None];
  x180Len = If[AssociationQ[x180Op], Lookup[x180Op, "length",    None], None];
  (* Shape inferred from QuAM __class__ string when present, else by key
     suffix on the resolved entry. Used to know the envelope's
     time-average factor (0.5 for raised-cosine, 1.0 for square). *)
  x180Shape = iX180ShapeFromOp[x180Op, xyOps];
  x180Avg   = iShapeTimeAverage[x180Shape];
  x180Int   = If[NumericQ[x180Amp] && NumericQ[x180Len] && NumericQ[x180Avg],
    N[x180Amp x180Len x180Avg], None];

  (* Calibrated x90 (pi/2). Same DragCosine shape as x180; in IQCC state its
     length/alpha are usually "#../x180_DragCosine/..." aliases (one level up,
     not chased by iResolveStateAlias), so length falls back to x180's. The
     amplitude is the separately-calibrated pi/2 peak (typically x180Amp/2).
     Exposed so a Ramsey/Echo can drive a calibrated pi/2 via
     "DriveAmplitude" -> conn["Calibration", q]["XYHalfPiAmplitude"]. *)
  x90Op     = iResolveStateAlias[xyOps, Lookup[xyOps, "x90", None]];
  x90Amp    = If[AssociationQ[x90Op], Lookup[x90Op, "amplitude", None], None];
  x90LenRaw = If[AssociationQ[x90Op], Lookup[x90Op, "length",    None], None];
  x90Len    = If[NumericQ[x90LenRaw], x90LenRaw, x180Len];
  x90Int    = If[NumericQ[x90Amp] && NumericQ[x90Len] && NumericQ[x180Avg],
    N[x90Amp x90Len x180Avg], None];

  (* Pull DRAG correction parameters. Anharmonicity in IQCC
     state for qA1 is stored as a top-level field on the qubit, but the
     pulse op references it via "#/qubits/<q>/anharmonicity" -- we resolve
     that absolute alias against the qubit-level dict (one level up from
     the pulse op). axis_angle is 0 for X gates, \[Pi]/2 for Y. *)
  x180Alpha     = If[AssociationQ[x180Op], Lookup[x180Op, "alpha",      None], None];
  x180AxisAngle = If[AssociationQ[x180Op], Lookup[x180Op, "axis_angle", 0],    0];
  x180Detuning  = If[AssociationQ[x180Op], Lookup[x180Op, "detuning",   0],    0];
  anhRef        = If[AssociationQ[x180Op], Lookup[x180Op, "anharmonicity", None], None];
  anh = Which[
    NumericQ[anhRef],                anhRef,
    StringQ[anhRef] && StringStartsQ[anhRef, "#/"],
      iResolveAbsoluteAlias[state, anhRef],
    True, Lookup[q, "anharmonicity", None]];

  (* Pull flux-line operating point. flux_point is "joint" or
     "independent" -- picks which offset is active. opx_output is usually a
     "#/wiring/qubits/<q>/z/opx_output" alias pointing into the wiring
     section, which itself names a "#/ports/analog_outputs/<con>/<fem>/<port>"
     ref; we resolve both levels so the consumer just sees a port spec
     <|"Controller" -> ..., "FEM" -> ..., "Port" -> ..., "Kind" -> ...|>. *)
  z = Lookup[q, "z", <||>];
  fluxJointOffset       = If[AssociationQ[z], Lookup[z, "joint_offset",       None], None];
  fluxIndependentOffset = If[AssociationQ[z], Lookup[z, "independent_offset", None], None];
  fluxPoint             = If[AssociationQ[z], Lookup[z, "flux_point",         None], None];
  fluxBiasValue = Which[
    fluxPoint === "joint"      && NumericQ[fluxJointOffset],       fluxJointOffset,
    fluxPoint === "independent" && NumericQ[fluxIndependentOffset], fluxIndependentOffset,
    NumericQ[fluxJointOffset], fluxJointOffset,
    True, None];
  fluxOpxOutput = If[AssociationQ[z], Lookup[z, "opx_output", None], None];
  fluxPortRef = Which[
    AssociationQ[fluxOpxOutput] && KeyExistsQ[fluxOpxOutput, "opx_output"],
      Lookup[fluxOpxOutput, "opx_output", None],
    StringQ[fluxOpxOutput] && StringStartsQ[fluxOpxOutput, "#/wiring/"],
      Module[{resolved = iResolveAbsoluteAlias[state,
         StringReplace[fluxOpxOutput, "#/wiring/" -> "#/", 1]]},
        If[StringQ[resolved] && StringStartsQ[resolved, "#/ports/"], resolved,
          If[AssociationQ[resolved], Lookup[resolved, "opx_output", None], None]]],
    StringQ[fluxOpxOutput], fluxOpxOutput,
    True, None];
  (* Try the wiring section directly for the qubit's z line -- schema-
     tolerant fallback when state's z.opx_output isn't a portable ref. *)
  If[fluxPortRef === None,
    wiring = Lookup[data, "Wiring", <||>];
    wiringQ = Lookup[Lookup[wiring, "wiring", <||>], "qubits", <||>];
    wiringZ = Lookup[Lookup[wiringQ, qubit, <||>], "z", <||>];
    If[AssociationQ[wiringZ],
      fluxPortRef = Lookup[wiringZ, "opx_output", None]]];
  fluxPortSpec = If[StringQ[fluxPortRef], iParseFluxPortRef[fluxPortRef], None];

  (* Also expose LO frequency + IQ correction matrix when the state blob
     carries them. Schema is conservative -- IQCC has evolved these keys, so
     we probe a few candidates and return None on miss (never silent identity). *)
  (* Prefer the calibrated upconverter LO resolved from the state's ports;
     fall back to any literal LO field on the element. *)
  xyLO = iResolveUpconverterLO[data, qubit, "xy"];
  If[!NumericQ[xyLO], xyLO = iFirstPresent[xy, {"LO_frequency", "lo_frequency", "LO"}]];
  rrLO = iResolveUpconverterLO[data, qubit, "rr"];
  If[!NumericQ[rrLO], rrLO = iFirstPresent[rr, {"LO_frequency", "lo_frequency", "LO"}]];
  xyCorr = iCorrectionMatrixFromState[xy];
  rrCorr = iCorrectionMatrixFromState[rr];

  <|
    "Qubit"                   -> qubit,
    "XYFrequency"             -> Lookup[xy, "RF_frequency", None],
    "XYLOFrequency"           -> xyLO,
    "XYCorrectionMatrix"      -> xyCorr,
    "XYDriveAmplitude"        -> x180Amp,    (* calibrated pi-pulse peak *)
    "XYDriveDuration"         -> x180Len,    (* calibrated pi-pulse length, ns *)
    "XYDriveShape"            -> x180Shape,  (* pulse-class string *)
    "XYDriveTimeAverage"      -> x180Avg,    (* <env>/peak factor *)
    "CalibratedDriveIntegral" -> x180Int,    (* amp * dur * avg, ns *)
    "XYHalfPiAmplitude"       -> x90Amp,     (* calibrated pi/2 peak (x90) *)
    "XYHalfPiDuration"        -> x90Len,     (* calibrated pi/2 length, ns *)
    "XYHalfPiIntegral"        -> x90Int,     (* x90 amp * dur * avg, ns *)
    "XYDriveAlpha"            -> x180Alpha,      (* DRAG coefficient *)
    "XYDriveAnharmonicity"    -> anh,            (* f_21 - f_10 in Hz *)
    "XYDriveAxisAngle"        -> x180AxisAngle,  (* 0=X, pi/2=Y *)
    "XYDriveDetuning"         -> x180Detuning,   (* AC-Stark correction Hz *)
    "FluxJointOffset"         -> fluxJointOffset,       (* joint operating point V *)
    "FluxIndependentOffset"   -> fluxIndependentOffset, (* indep operating point V *)
    "FluxPoint"               -> fluxPoint,             (* "joint" or "independent" *)
    "FluxBiasValue"           -> fluxBiasValue,         (* active offset to apply *)
    "FluxPortSpec"            -> fluxPortSpec,          (* <|Controller, FEM, Port, Kind|> *)
    "ResonatorFrequency"      -> Lookup[rr, "RF_frequency", None],
    "ResonatorLOFrequency"    -> rrLO,
    "ResonatorCorrectionMatrix" -> rrCorr,
    "ReadoutAmplitude"        -> Lookup[ro, "amplitude", None],
    "ReadoutDuration"         -> Lookup[ro, "length", None],
    "IntegrationWeightsAngle" -> Lookup[ro, "integration_weights_angle", None],
    "ReadoutPulse"            -> KeyDrop[roSel, {"Operation", "RequestedOperation"}], (* requested vs used operation *)
    "DrachmaReadoutOperation" -> If[iDrachmaReadoutClassQ[roSel["RequestedOperation"]],
                                   roSel["RequestedOperation"], None], (* state entry, for "ReadoutShape" -> "DRACHMA" *)
    "TimeOfFlight"            -> Lookup[rr, "time_of_flight", None],
    "StateTimestamp"          -> Lookup[data, "StateTimestamp", None],
    "StateAgeHours"           -> Lookup[data, "StateAgeHours", None]
  |>
];

(* Resolve a one-level QuAM-style alias of the form "#./<key>" against the
   given assoc. Other shapes pass through untouched. *)
iResolveStateAlias[assoc_Association, ref_String] := Module[{key},
  If[StringStartsQ[ref, "#./"],
    key = StringDrop[ref, 3];
    Lookup[assoc, key, None],
    None]
];
iResolveStateAlias[assoc_Association, ref_Association] := ref;
iResolveStateAlias[_, _] := None;

(* Resolve the calibrated MW upconverter (LO) frequency for a qubit line
   ("xy" or "rr"). The wiring section maps the line to an MW-output port ref
   ("#/ports/mw_outputs/<con>/<fem>/<port>"); the state's ports section holds
   that port's "upconverter_frequency". Returns the numeric LO, or None when
   the path is absent (caller falls back to the inferred LO). Using the
   calibrated LO is what makes the emitted IF (and MW-FEM sideband) match the
   QPU's own config -- an inferred LO above the qubit gives the opposite
   sideband and the qubit is not driven on resonance. *)
iResolveUpconverterLO[data_Association, qubit_String, line_String] := Module[
  {wiring, portRef, parts, con, fem, port, mwOut, p, lo},
  wiring  = Lookup[Lookup[data, "Wiring", <||>], "wiring", <||>];
  portRef = Lookup[
    Lookup[Lookup[Lookup[wiring, "qubits", <||>], qubit, <||>], line, <||>],
    "opx_output", None];
  If[!StringQ[portRef] || !StringContainsQ[portRef, "mw_outputs"], Return[None]];
  parts = Select[StringSplit[portRef, "/"], # =!= "" &];
  If[Length[parts] < 3, Return[None]];
  {con, fem, port} = Take[parts, -3];
  mwOut = Lookup[Lookup[Lookup[data, "State", <||>], "ports", <||>], "mw_outputs", <||>];
  p  = Lookup[Lookup[Lookup[mwOut, con, <||>], fem, <||>], port, <||>];
  lo = Lookup[p, "upconverter_frequency", None];
  If[NumericQ[lo], N[lo], None]
];
iResolveUpconverterLO[_, _, _] := None;

(* Resolve absolute QuAM aliases of the form "#/path/to/key"
   against the full state dict. Used for fields like anharmonicity which
   the pulse op references via "#/qubits/qA1/anharmonicity". Returns None
   on miss; never silently substitutes. *)
iResolveAbsoluteAlias[state_Association, ref_String] := Module[{path, cursor},
  If[!StringStartsQ[ref, "#/"], Return[None]];
  path = StringSplit[StringDrop[ref, 2], "/"];
  cursor = state;
  Do[
    If[!AssociationQ[cursor], Return[None, Module]];
    cursor = Lookup[cursor, key, None];
    If[cursor === None, Return[None, Module]],
    {key, path}];
  cursor
];
iResolveAbsoluteAlias[_, _] := None;

(* Parse a port reference of the form
     "#/ports/analog_outputs/con1/5/1"   (LF-FEM port)
     "#/ports/mw_outputs/con1/1/2"       (MW-FEM port)
   into a port spec assoc. Returns None if the string doesn't match. *)
iParseFluxPortRef[ref_String] := Module[{parts},
  If[!StringStartsQ[ref, "#/ports/"], Return[None]];
  parts = StringSplit[StringDrop[ref, 8], "/"];
  Replace[parts, {
    {kind_, ctrl_, fem_, port_} :>
      <|"Controller" -> ctrl,
        "FEM"        -> ToExpression[fem],
        "Port"       -> ToExpression[port],
        "Kind"       -> kind|>,
    {kind_, ctrl_, port_} :>
      <|"Controller" -> ctrl,
        "FEM"        -> 1,
        "Port"       -> ToExpression[port],
        "Kind"       -> kind|>,
    _ -> None
  }]
];
iParseFluxPortRef[_] := None;

(* Classify the calibrated x180 pulse shape so we know its
   time-average factor for integral-matching. Probes (in order):
     1. The op's "__class__" string from QuAM (e.g.
        "quam.components.pulses.DragCosinePulse").
     2. The ref string the original "x180" entry pointed at
        (e.g. "#./x180_DragCosine").
     3. Pattern-match on the resolved key name itself.
   Returns one of:
     "DragCosine" | "DragGaussian" | "Square" | "Gaussian" | "Cosine" | None.
   None means the caller should fall back to peak-based scaling. *)

iX180ShapeFromOp[op_Association, parentOps_Association] := Module[
  {cls, refStr, candidate},
  cls = Lookup[op, "__class__", None];
  candidate = If[StringQ[cls],
    Which[
      StringContainsQ[cls, "DragCosine"],   "DragCosine",
      StringContainsQ[cls, "DragGaussian"], "DragGaussian",
      StringContainsQ[cls, "Square"],       "Square",
      StringContainsQ[cls, "Gaussian"],     "Gaussian",
      StringContainsQ[cls, "Cosine"],       "Cosine",
      True, None],
    None];
  If[candidate =!= None, Return[candidate]];
  (* Fallback: probe the alias the original "x180" pointed at, in case
     __class__ wasn't included. *)
  refStr = Lookup[parentOps, "x180", ""];
  If[StringQ[refStr],
    Which[
      StringContainsQ[refStr, "DragCosine"],   Return["DragCosine"],
      StringContainsQ[refStr, "DragGaussian"], Return["DragGaussian"],
      StringContainsQ[refStr, "Square"],       Return["Square"],
      StringContainsQ[refStr, "Gaussian"],     Return["Gaussian"],
      StringContainsQ[refStr, "Cosine"],       Return["Cosine"]
    ]];
  None
];
iX180ShapeFromOp[_, _] := None;

(* Readout pulse selection. QUALink's readout emitter produces a constant
   envelope demodulated against square integration weights rotated by
   integration_weights_angle, so it can reproduce a resonator operation only
   when that operation is a square readout pulse.

   The requested pulse is the resonator's "readout" operation, with a
   one-level "#./<key>" alias or an absolute "#/<path>" alias into the state
   chased. It is used when it has no QuAM "__class__" (a literal entry, read
   field by field) or when its class is a square readout pulse. Otherwise the
   substitute is a square readout pulse among the resonator's operations: one
   whose class names a square readout pulse and which carries an integer
   length, a numeric amplitude and a numeric integration_weights_angle. Among those, the one whose length is closest to
   the requested length is chosen, so the readout window stays as close as
   possible to the calibrated measurement; ties go to the first in the
   state's key order. Returns
     <|"Requested" -> key or ref, "RequestedClass" -> cls, "RequestedDuration" -> len,
       "Used" -> key | None, "UsedDuration" -> len, "Operation" -> assoc | None|>.
   "Requested" is the unresolved ref string when the alias does not resolve. *)

iSquareReadoutClassQ[op_Association] := With[{cls = Lookup[op, "__class__", None]},
  StringQ[cls] && StringContainsQ[cls, "ReadoutPulse"] && StringContainsQ[cls, "Square"]];
iSquareReadoutClassQ[_] := False;

iSquareReadoutPulseQ[op_Association] :=
  iSquareReadoutClassQ[op] && IntegerQ[Lookup[op, "length", None]] &&
    NumericQ[Lookup[op, "amplitude", None]] && NumericQ[Lookup[op, "integration_weights_angle", None]];
iSquareReadoutPulseQ[_] := False;

iSelectReadoutPulse[rrOps_Association, state_] := Module[
  {ref, requestedKey, requested, reqCls, reqLen, candidates, usedKey, usedOp},
  ref = Lookup[rrOps, "readout", None];
  requestedKey = Which[
    StringQ[ref] && StringStartsQ[ref, "#./"], StringDrop[ref, 3],
    StringQ[ref], ref,
    AssociationQ[ref], "readout",
    True, None];
  requested = If[StringQ[ref] && StringStartsQ[ref, "#/"],
    iResolveAbsoluteAlias[state, ref], iResolveStateAlias[rrOps, ref]];
  reqCls = If[AssociationQ[requested], Lookup[requested, "__class__", None], None];
  reqLen = If[AssociationQ[requested], Lookup[requested, "length", None], None];
  candidates = Select[rrOps, iSquareReadoutPulseQ];
  usedKey = Which[
    !AssociationQ[requested], None,
    !StringQ[reqCls] || iSquareReadoutClassQ[requested], requestedKey,
    candidates === <||>, None,
    NumericQ[reqLen], First[Keys[MinimalBy[candidates, Abs[#["length"] - reqLen] &]]],
    True, First[Keys[candidates]]];
  usedOp = Which[
    usedKey === None, None,
    usedKey === requestedKey, requested,
    True, rrOps[usedKey]];
  <|"Requested" -> requestedKey, "RequestedClass" -> reqCls, "RequestedDuration" -> reqLen,
    "Used" -> usedKey,
    "UsedDuration" -> If[AssociationQ[usedOp], Lookup[usedOp, "length", None], None],
    "Operation" -> usedOp,
    "RequestedOperation" -> If[AssociationQ[requested], requested, None]|>];
iSelectReadoutPulse[___] := <|"Requested" -> None, "RequestedClass" -> None,
  "RequestedDuration" -> None, "Used" -> None, "UsedDuration" -> None, "Operation" -> None,
  "RequestedOperation" -> None|>;

(* DRACHMA readout (Jerger et al., arXiv:2406.04891), sampled exactly as
   quam_builder.common.pulses.DrachmaReadoutPulse samples it, so a program
   plays the waveform IQCC calibrated its amplitude, threshold and
   integration weights against.

   The target resonator field is s a_T with a_T = Sin[Pi k/(n-1)]^3 on the
   samples k = 0..n-1 of the pulse core. The drive is
     a_in = L_g L_e (s a_T) / Sqrt[kappa_g kappa_e],
     L_j  = kappa_j/2 + I (detuning_j + 4 zeta_j |a~_j|^2) + d/dt,
   with every rate converted to radians per sample (2 Pi f / sample_rate).
   a~_j = L_{1-j}(s a_T) / Sqrt[kappa_{1-j}] (zeta-free operator) is the field
   the pulse leaves in state j; it only enters when a self-Kerr zeta_j is
   nonzero. d/dt is the sampled slope numpy.gradient takes: centered
   differences inside, one-sided differences at the two ends. s puts the
   peak of the Kerr-free |a_in| at the amplitude. A padding {value, ns}
   appends a constant tail; "length" counts it.

   The samples agree with quam_builder's to floating-point rounding: about
   1e-11 of the amplitude for a 1112 ns pulse, growing with length and as
   kappa shrinks (about 1e-10 at 10000 ns), since the drive nearly cancels
   a_T and so magnifies its last bit. A core of 2 samples, where a_T is zero (numpy keeps
   only rounding noise of Sin[Pi]), is rejected rather than copied.

   Integration weights are the operation's stored integration_weights: a
   list of {weight, ns} pieces with positive whole-ns lengths (used as they are), or
   a list of weights one per 4 ns (expanded to such pieces; quam also
   rounds them to 2^-15 and averages them down to at most 100 pieces, which
   is not copied); absent or a string reference, a single {1, length}
   piece. Any other value is rejected. The pieces must cover the pulse
   length.

   Returns <|"Samples" -> complex list, "Weights" -> {{w, ns}, ...},
   "Angle" -> integration_weights_angle, "Length" -> ns,
   "Amplitude" -> peak used, "DepletionTime" -> ns|>, or a Failure whose
   "MessageTemplate" says what in the operation cannot be played. *)

iDrachmaReadoutClassQ[op_Association] := With[{cls = Lookup[op, "__class__", None]},
  StringQ[cls] && StringContainsQ[cls, "DrachmaReadoutPulse"]];
iDrachmaReadoutClassQ[_] := False;

iSampleGradient[f_List] :=
  Join[{f[[2]] - f[[1]]}, (Drop[f, 2] - Drop[f, -2])/2, {f[[-1]] - f[[-2]]}];

iCavityFactor[f_List, kappa_, detuning_] := (kappa/2 + I detuning) f + iSampleGradient[f];

iDrachmaReadout[op_Association, ampOverride_ : Automatic] := Enclose[Module[
  {get, len, amp, rate, pad, nPad, nCore, kap, det, zet, aT, drive, peak,
   samples, iw, weights},
  get = Lookup[op, #, None] &;
  len = get["length"];
  amp = If[ampOverride === Automatic, get["amplitude"], ampOverride];
  rate = Replace[get["sample_rate"], None -> 10^9];
  pad = Replace[get["padding"], None -> {0, 0}];
  ConfirmAssert[IntegerQ[len], "length is not an integer"];
  ConfirmAssert[NumericQ[amp] && 0 <= amp <= 0.99,
    "amplitude " <> ToString[amp] <> " is not a number in [0, 0.99]"];
  ConfirmAssert[rate == 10^9,
    "sample_rate " <> ToString[rate] <> " is not 1e9 (QUALink plays one sample per ns)"];
  ConfirmAssert[MatchQ[pad, {_?NumericQ, _?NumericQ}] && Abs[pad[[1]]] <= 1 && pad[[2]] >= 0,
    "padding " <> ToString[pad] <> " is not {value, ns} with |value| <= 1"];
  nPad = Round[pad[[2]]];
  nCore = len - nPad;
  ConfirmAssert[nCore >= 2, "pulse core (length - padding) is shorter than 2 samples"];
  kap = get /@ {"kappa_ground_hz", "kappa_excited_hz"};
  det = get /@ {"detuning_ground_hz", "detuning_excited_hz"};
  zet = Replace[get /@ {"zeta_ground_hz", "zeta_excited_hz"}, None -> 0, {1}];
  ConfirmAssert[AllTrue[kap, NumericQ[#] && # > 0 &], "kappa_ground_hz and kappa_excited_hz must be positive"];
  ConfirmAssert[AllTrue[Join[det, zet], NumericQ], "detunings and zetas must be numbers"];
  {kap, det, zet} = N[2 Pi {kap, det, zet}/rate];
  aT = N[Sin[Pi Range[0, nCore - 1]/(nCore - 1)]^3];
  (* drive[s, kerr]: a_in for the target field s a_T; excited-state factor first *)
  drive[s_, kerr_] := With[
    {dets = If[kerr,
       MapThread[#1 + 4 #2 Abs[iCavityFactor[s aT, kap[[#3]], det[[#3]]]/Sqrt[kap[[#3]]]]^2 &,
         {det, zet, {2, 1}}],
       det]},
    iCavityFactor[iCavityFactor[s aT, kap[[2]], dets[[2]]], kap[[1]], dets[[1]]]/Sqrt[Times @@ kap]];
  samples = If[amp == 0, ConstantArray[0. + 0. I, nCore],
    peak = Max[Abs[drive[1., False]]];
    ConfirmAssert[peak > 0, "the waveform is zero before scaling, so it cannot reach the amplitude"];
    drive[amp/peak, True]];
  ConfirmAssert[Max[Abs[Re[samples]]] <= 1 && Max[Abs[Im[samples]]] <= 1,
    "self-Kerr pushes the waveform outside [-1, 1]"];
  samples = Join[samples, ConstantArray[N[pad[[1]]] + 0. I, nPad]];
  iw = get["integration_weights"];
  weights = Which[
    MatchQ[iw, {{_?NumericQ, _?(NumericQ[#] && # == Round[#] && # > 0 &)} ..}], {#1, Round[#2]} & @@@ iw,
    MatchQ[iw, {__?NumericQ}], {#, 4} & /@ iw,
    MatchQ[iw, None | _String], {{1, len}},
    True, ConfirmAssert[False, "integration_weights are neither {weight, ns} pieces with positive whole-ns lengths nor a list of weights"]];
  ConfirmAssert[Total[weights[[All, 2]]] == len,
    "integration_weights cover " <> ToString[Total[weights[[All, 2]]]] <>
      " ns, not the pulse length " <> ToString[len] <> " ns"];
  <|"Samples" -> samples, "Weights" -> ({N[#1], #2} & @@@ weights),
    "Angle" -> Replace[get["integration_weights_angle"], None -> 0],
    "Length" -> len, "Amplitude" -> amp,
    "DepletionTime" -> Replace[get["depletion_time_ns"], None -> 16]|>]];

(* Time-average <env(t)/peak> for a known envelope class. Used to compute
   \[Integral] env dt = amp \:05e0duration \:05e0<env/peak>.

     DragCosine, Cosine: (1 - cos(2\[Pi] t/T))/2 -> average 1/2
     DragGaussian, Gaussian (truncated at 1T/2 with sigma~T/5): ~~ 0.42
     Square: constant 1 -> average 1.0

   The Gaussian average is approximate (depends on \[Sigma]/T); when the user
   needs exact match they can override "DriveAmplitude" explicitly. *)

iShapeTimeAverage["DragCosine"]   := 0.5;
iShapeTimeAverage["Cosine"]       := 0.5;
iShapeTimeAverage["DragGaussian"] := 0.4203;  (* erf(sqrt(2.5)) approx *)
iShapeTimeAverage["Gaussian"]     := 0.4203;
iShapeTimeAverage["Square"]       := 1.0;
iShapeTimeAverage[_]              := None;

(* Probe a sequence of candidate keys; return the first value that is not
   Missing/absent. Used to tolerate schema drift in the IQCC state blob
   without hardcoding a single expected key name. *)
iFirstPresent[assoc_Association, keys_List] := Module[{v},
  Do[v = Lookup[assoc, k, None];
     If[v =!= None, Return[v, Module]], {k, keys}];
  None
];
iFirstPresent[_, _] := None;

(* Extract a {c00, c01, c10, c11} correction tuple from an IQCC subsection.
   Probes several key/shape combinations so QUAConnect stays decoupled from
   the exact IQCC state schema. Returns None when nothing plausible is
   found -- the caller (QUAProgram -> ConfigGeneration) then falls back to
   identity, never silently substituting a wrong matrix. *)
iCorrectionMatrixFromState[sub_Association] := Module[{raw, flat},
  raw = iFirstPresent[sub,
    {"correction_matrix", "iq_correction", "mixer_correction", "correction"}];
  Which[
    raw === None, None,
    MatchQ[raw, {_?NumericQ, _?NumericQ, _?NumericQ, _?NumericQ}], N /@ raw,
    MatchQ[raw, {{_?NumericQ, _?NumericQ}, {_?NumericQ, _?NumericQ}}],
      flat = Flatten[N /@ raw]; flat,
    AssociationQ[raw] && And @@ (KeyExistsQ[raw, #] &) /@
        {"c00", "c01", "c10", "c11"},
      N /@ Lookup[raw, #, 0.] & /@ {"c00", "c01", "c10", "c11"},
    True, None
  ]
];
iCorrectionMatrixFromState[_] := None;


(* ============================================================================ *)
(*  Qubit layout (grid coordinate) -- normalize, locate, derive                 *)
(* ============================================================================ *)

(* Parse one numeric token. ToExpression is gated by NumberString so only a
   genuine integer/real literal is evaluated, never arbitrary code from the
   server blob. Integers stay integers; a real (a future metric layout) passes
   through unrounded. *)
iCoordToken[s_String] := With[{t = StringTrim[s]},
  If[StringMatchQ[t, NumberString], ToExpression[t], Missing["NonNumericGridToken", t]]];
iCoordToken[x_?NumericQ] := x;
iCoordToken[_] := Missing["NonNumericGridToken"];

(* Normalize a coordinate value into a numeric vector of dimension >= 2,
   independent of how the device spells it: a delimited string ("2,4", "2;4",
   "(2, 4)"), a numeric list ({2,4}), or an association ({"col"->2,"row"->4} or
   {"x"->..,"y"->..}). The string is split on its delimiters and EVERY field must
   parse to a number -- a partly-numeric value like "2,abc" is rejected, not
   silently truncated to its numeric tokens. Anything empty, under-dimensioned,
   or non-numeric returns Missing rather than a silent default. *)
iNormalizeGridCoord[v_String] := With[
  {nums = iCoordToken /@ DeleteCases[StringSplit[v,
     {",", ";", "(", ")", "[", "]", "{", "}", "|", " ", "\t", "\n"}], ""]},
  If[Length[nums] >= 2 && VectorQ[nums, NumericQ], nums,
    Missing["MalformedGridCoord", v]]];
iNormalizeGridCoord[v_List] :=
  If[Length[v] >= 2 && VectorQ[v, NumericQ], v, Missing["MalformedGridCoord", v]];
iNormalizeGridCoord[v_Association] := Module[{pick},
  pick = SelectFirst[{{"col", "row"}, {"column", "row"}, {"x", "y"}},
    AllTrue[#, KeyExistsQ[v, #] &] &, None];
  Which[
    pick =!= None, iNormalizeGridCoord[Lookup[v, pick]],
    VectorQ[Values[v], NumericQ] && Length[v] >= 2, Take[Values[v], 2],
    True, Missing["MalformedGridCoord", v]]];
iNormalizeGridCoord[_] := Missing["NotAvailable"];

(* One qubit's published coordinate, or Missing when it carries none. The
   candidate field names are probed in order (iFirstPresent), so a rename of the
   QuAM coordinate field is absorbed with no code change -- the same drift
   tolerance the LO / correction-matrix readers use. These are FIELD NAMES, not
   hardcoded device coordinates. *)
iLocateQubitCoord[q_Association] := With[
  {raw = iFirstPresent[q, {"grid_location", "grid_coordinates", "grid"}]},
  If[raw === None, Missing["NotAvailable"], iNormalizeGridCoord[raw]]];
iLocateQubitCoord[_] := Missing["NotAvailable"];

(* Name-keyed coupling topology, used only to derive a layout when no coordinate
   is published. Stays in qubit-NAME space throughout: transpiler_target's cz is
   physical-index keyed and the index<->name bridge is not a stable contract, so
   it is deliberately not used here. Source order: the top-level
   active_qubit_pair_names list (benign topology, parallel to active_qubit_names),
   else the qubit_pairs KEYS -- never the per-pair macros, which are IQCC-internal
   and not a robust read target. *)
iQubitNameTopology[data_Association] := Module[
  {state = Lookup[data, "State", <||>], verts, pairNames, edges},
  verts = Lookup[state, "active_qubit_names", Keys @ Lookup[state, "qubits", <||>]];
  pairNames = Lookup[state, "active_qubit_pair_names", {}];
  edges = Cases[pairNames, p_String :>
    With[{ab = StringSplit[p, "-"]}, If[Length[ab] === 2, ab, Nothing]]];
  If[edges === {},
    edges = Cases[Keys @ Lookup[state, "qubit_pairs", <||>], p_String :>
      With[{ab = StringSplit[p, "-"]}, If[Length[ab] === 2, ab, Nothing]]]];
  <|"Vertices" -> verts, "Edges" -> edges|>];
iQubitNameTopology[_] := <|"Vertices" -> {}, "Edges" -> {}|>;

(* Deterministic 2D embedding of the name graph. A topological layout, NOT the
   device's own grid -- the consumer is told so via QUAConnect::gridDerived. The
   seed makes repeated calls reproducible. *)
iDeriveGridFromTopology[verts_List, edges_List] :=
  If[verts === {}, <||>,
    Module[{g},
      g = Graph[verts, Cases[edges,
        {a_, b_} /; MemberQ[verts, a] && MemberQ[verts, b] :> UndirectedEdge[a, b]]];
      AssociationThread[VertexList[g],
        BlockRandom[SeedRandom[1234];
          GraphEmbedding[g, "SpringElectricalEmbedding"]]]]];
iDeriveGridFromTopology[___] := <||>;


QUAConnectProp[QUAConnect[data_Association], "Calibration"] := Module[{qubits},
  qubits = QUAConnect[data]["Qubits"];
  Association @ Map[# -> QUAConnect[data]["Calibration", #] &, qubits]
];

QUAConnectProp[QUAConnect[data_Association], key_String] /;
  KeyExistsQ[data, key] := data[key];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Python Availability Check                                                 *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iPythonAvailable[] := Module[{result},
  result = Check[
    ExternalEvaluate["Python", "1 + 1"],
    $Failed
  ];
  result === 2
];

End[]; (* `Private` *)

EndPackage[];
