(* ::Package:: *)

(* WolframQuantumComputation`QUALink`QUAPhysicsImpl`: Physics simulation for quantum experiments *)
(* Bridges QUAControllerSimulate (electrical waveforms) to quantum dynamics (Lindblad master equation) *)

BeginPackage["WolframQuantumComputation`QUALink`QUAPhysicsImpl`", {"WolframQuantumComputation`QUALink`", "WolframQuantumComputation`TransmonLab`"}];

(* TransmonLab provides the actual Lindblad/Bloch solver (TransmonPhysics),
   the Timeline head, and all supporting DSL objects (TransmonSystem,
   PulseSequence, Sweep).  We depend on these explicitly rather than relying
   on QUALink.wl's outer Needs so the file stays correct under any load order. *)
Needs["WolframQuantumComputation`TransmonLab`"];

(* Forward declarations: see CLAUDE.md "Submodule context layout". *)
{
  $defaultParams, $requiredParamsByModel,
  iSimToTimelineData, iMakePredictedResult,
  iAutoPlotPhysics, iPropertyGuidePhysics,
  iParamDefault, iSysParamsAssoc, iPhysicsFromQUAConnect, iModelFor,
  iResolvePhysicsParams, iSelectModeledQubit, iEmitResolutionMessages,
  iCoreSimSolve, iCoreSeqSolve
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAPhysics::undefprop =
  "property `1` is undefined for this object.";

QUAPhysics::failprop =
  "property `1` computation returned a Failure: `2`.";

(* Parameter-resolution diagnostics. Each fires at most once per call; the only
   non-proceeding path is ::multiqubit, which returns a typed Failure. *)

QUAPhysics::defaulted =
  "model `1` needs `2`. Not supplied, so using generic defaults for: `3`. Of \
these, `4` are device characterization results that cannot be derived from \
calibration; recover them from data by fitting with TransmonPhysicsFit from the TransmonLab paclet. Proceeding.";

QUAPhysics::derived =
  "physics parameters computed from the QUAConnect calibration of qubit `1`: \
`2`. Assumption: the simulated drive is the calibrated x180 at its calibrated \
amplitude; frequencies converted Hz to rad/s.";

QUAPhysics::x180assumption =
  "OmegaMax was derived from the calibrated x180 pulse area, which equals the \
peak Rabi rate only at the calibrated amplitude. This is an Amplitude sweep, so \
points away from the calibrated amplitude assume a linearly scaled drive.";

QUAPhysics::multiqubit =
  "the program has `1` qubit drive elements `2`. TransmonLab models a single \
qubit, so QUAPhysics cannot run this multiplexed program; returning a Failure. \
Multi-qubit dynamics are not yet implemented.";

QUAPhysics::multireadout =
  "the program has more than one readout element. Modeling readout `1` and \
ignoring `2`; TransmonLab models a single qubit and its readout.";

QUAPhysics::needqubit =
  "the connection exposes `1` qubits `2` and the simulation does not pin one. \
Specify a qubit with QUAPhysics[sim, conn, \"name\"]. Proceeding with `3`.";

QUAPhysics::unknownqubit =
  "qubit `1` is not in this connection. Available: `2`. Proceeding with \
defaults.";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Bridge: QUAControllerSimulate \[RightArrow] TransmonPhysics timeline data                       *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* QUAControllerSimulate's payload already has the keys
   TransmonPhysics[timelineData_Association, opts] consumes:
   Elements, Envelopes, SweepFrames, AdcAcquisitions, Duration,
   SweepKey/SweepValues/SweepPoints.  The top-level "Envelopes" are baseband
   (pre-IF-modulation), matching TransmonPhysics's input contract. *)
iSimToTimelineData[sim_QUAControllerSimulate] := sim[[1]];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Constants and Defaults                                                    *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

$defaultParams = <|
  "Model" -> "QubitOnly",               (* QubitOnly | Dispersive | JaynesCummings | Duffing | FastDuffing *)
  "OmegaMax" -> 2 Pi * 30 * 10^6,     (* peak Rabi frequency, rad/s *)
  "T1" -> 50 * 10^-6,                  (* relaxation time, s *)
  "T2" -> 30 * 10^-6,                  (* dephasing time, s *)
  "DetuningQubit" -> 0,                (* qubit-drive detuning, rad/s *)
  "DetuningResonator" -> 0,            (* resonator-readout detuning, rad/s *)
  "g" -> 2 Pi * 100 * 10^6,           (* coupling strength, rad/s *)
  "Chi" -> 2 Pi * 2 * 10^6,           (* dispersive shift, rad/s *)
  "Kappa" -> 2 Pi * 1 * 10^6,         (* cavity linewidth, rad/s *)
  "EpsilonMax" -> 2 Pi * 5 * 10^6,    (* peak readout drive, rad/s *)
  "NMax" -> 5,                          (* Fock space truncation *)
  "InitialState" -> "Ground",           (* "Ground" or explicit matrix *)
  (* Readout calibration points for qubit-only mode *)
  "ICalibration" -> <|"Ground" -> 1.0, "Excited" -> -1.0|>,
  "QCalibration" -> <|"Ground" -> 0.0, "Excited" -> 0.0|>
|>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAPhysics: Main Entry Point                                             *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Option list is a Join of QUALink's historical defaults with TransmonPhysics's
   full option surface.  This way any future TransmonPhysics option (e.g.
   ChebyshevNodes, NLevels, Anharmonicity, AdditionalEquations) automatically
   flows through QUAPhysics without hand-editing.  DeleteDuplicatesBy[First]
   keeps QUALink's default when both lists name the same option. *)
Options[QUAPhysics] = DeleteDuplicatesBy[First] @
  Join[Normal[$defaultParams], Options[TransmonPhysics]];


(* ============================================================================ *)
(*  Parameter resolution core                                                   *)
(*                                                                              *)
(*  A QUAControllerSimulate object carries the pulse envelopes and timing but NO device   *)
(*  physics. The physics source (a TransmonSystem, an Association, or a         *)
(*  QUAConnect + qubit) supplies T1, T2, OmegaMax, ... per the chosen model.    *)
(*  This core resolves every required parameter, records its provenance         *)
(*  (Supplied / Derived / MissingDefaulted), and drives the once-per-call       *)
(*  messages. TransmonLab is single-qubit today, so a multi-drive (multi-qubit) *)
(*  timeline is refused with a typed Failure.                                   *)
(* ============================================================================ *)

(* Per-model required device parameters (rad/s; the envelope comes from the     *)
(* sim). Single source of truth, verified against TransmonPhysics's solver      *)
(* reads (iParsePhysicsParams). A sync test guards drift.                       *)
$requiredParamsByModel = <|
  "QubitOnly"      -> {"OmegaMax", "T1", "T2"},  (* DetuningQubit optional *)
  "Dispersive"     -> {"OmegaMax", "T1", "T2", "Chi", "Kappa", "EpsilonMax",
                       "DetuningResonator"},
  "JaynesCummings" -> {"OmegaMax", "T1", "T2", "g", "Kappa", "EpsilonMax",
                       "DetuningResonator"},
  "Duffing"        -> {"OmegaMax", "T1", "T2", "Anharmonicity", "g", "Kappa",
                       "EpsilonMax"},
  "FastDuffing"    -> {"OmegaMax", "T1", "T2", "Anharmonicity", "g", "Delta"}
|>;

(* Canonical default for a parameter is TransmonPhysics's own Option default --
   the value the solver actually uses for a MissingDefaulted param, and the one
   the ::defaulted message reports. NOTE (F9): Options[QUAPhysics] advertises
   $defaultParams for the keys both define, so OptionValue[QUAPhysics, k] can
   differ from this for those keys. The two should be reconciled to a single
   source, but the fix direction (use $defaultParams everywhere vs. use
   TransmonPhysics everywhere) changes either solver numerics or the documented
   defaults, so it must be decided + verified in a TransmonLab-equipped run. *)
iParamDefault[k_String] := OptionValue[TransmonPhysics, k];

(* TransmonSystem -> physics-param Association (rad/s), mirroring iMergeSystemOpts
   conventions and signs exactly so the report-only seq+sys path classifies the
   same values TransmonPhysics will solve with. *)
iSysParamsAssoc[sys_TransmonSystem] := <|
  "OmegaMax"          -> sys["OmegaMax"],
  "T1"                -> sys["T1"],
  "T2"                -> sys["T2"],
  "g"                 -> sys["gRadPerSec"],
  "Chi"               -> sys["ChiRadPerSec"],
  "Kappa"             -> sys["KappaRadPerSec"],
  "EpsilonMax"        -> sys["EpsilonMax"],
  "Anharmonicity"     -> 2 Pi * sys["Anharmonicity"],
  "Delta"             -> 2 Pi * sys["Detuning"],
  "DetuningResonator" -> -2 Pi * sys["Detuning"],
  "DetuningQubit"     -> 0
|>;
iSysParamsAssoc[_] := <||>;

(* QUAConnect calibration -> derivable physics params (rad/s) + human-readable
   notes. Only the coherent quantities are present in a calibration state;
   T1/T2/g/Kappa/Chi/EpsilonMax are characterization results and are left out so
   they fall through to MissingDefaulted. Each derivation is guarded on numeric
   inputs; an incomplete calibration degrades gracefully. *)
iPhysicsFromQUAConnect[conn_QUAConnect, qubit_String] := Module[
  {cal, params = <||>, notes = {}, fXY, fR, dur, avg, anh, om, delta},
  cal = conn["Calibration", qubit];
  If[!AssociationQ[cal], Return[<|"Params" -> <||>, "Notes" -> {}|>]];

  fXY = Lookup[cal, "XYFrequency", None];
  fR  = Lookup[cal, "ResonatorFrequency", None];
  dur = Lookup[cal, "XYDriveDuration", None];
  avg = Lookup[cal, "XYDriveTimeAverage", None];
  anh = Lookup[cal, "XYDriveAnharmonicity", None];

  (* OmegaMax from the calibrated x180 pi-pulse area:
     a pi rotation means OmegaMax * (duration * timeAverage) = pi. *)
  If[NumericQ[dur] && NumericQ[avg] && dur > 0 && avg > 0,
    om = Pi / (dur * avg * 1.*^-9);
    params["OmegaMax"] = om;
    AppendTo[notes, "OmegaMax = " <> ToString[om] <>
      " rad/s, from pi/(x180 duration * time-average)"]];

  (* Detuning from the calibrated frequencies. *)
  If[NumericQ[fXY] && NumericQ[fR],
    delta = 2 Pi (fXY - fR);
    params["Delta"] = delta;
    params["DetuningResonator"] = -delta;
    AppendTo[notes, "Delta = 2 Pi (f_xy - f_r) = " <> ToString[delta] <>
      " rad/s; DetuningResonator = -Delta"]];

  (* Anharmonicity Hz -> rad/s. *)
  If[NumericQ[anh],
    params["Anharmonicity"] = 2 Pi anh;
    AppendTo[notes, "Anharmonicity = 2 Pi * XYDriveAnharmonicity = " <>
      ToString[2 Pi anh] <> " rad/s"]];

  <|"Params" -> params, "Notes" -> notes|>
];

(* Resolve the model: a user-supplied "Model" option wins, else the source's
   model, else QubitOnly. *)
iModelFor[source_, optsList_List] := Module[{userModel, srcModel},
  userModel = Lookup[Association @@ Cases[optsList, _Rule], "Model", Automatic];
  If[StringQ[userModel], Return[userModel, Module]];
  srcModel = Switch[source,
    _TransmonSystem, With[{m = source["Model"]}, If[StringQ[m], m, "QubitOnly"]],
    _Association,    Lookup[source, "Model", "QubitOnly"],
    _,               "QubitOnly"];
  If[StringQ[srcModel], srcModel, "QubitOnly"]
];

(* Classify each required param for the model: user option > source > default.
   `source` is None | TransmonSystem | Association | {QUAConnect, qubitString}. *)
iResolvePhysicsParams[model_String, source_, optsList_List] := Module[
  {required, userRules, srcParams, srcKind, srcNotes,
   params = <||>, prov = <||>, missing = {}, derived = {}},

  required  = Lookup[$requiredParamsByModel, model, {}];
  userRules = Association @@ Cases[optsList, _Rule];

  {srcParams, srcKind, srcNotes} = Switch[source,
    _TransmonSystem,
      {iSysParamsAssoc[source], "System", {}},
    {_QUAConnect, _String},
      With[{r = iPhysicsFromQUAConnect[source[[1]], source[[2]]]},
        {r["Params"], "Connect", r["Notes"]}],
    _Association,
      {source, "Assoc", {}},
    _,
      {<||>, "None", {}}];

  Do[
    Which[
      KeyExistsQ[userRules, k],
        params[k] = userRules[k]; prov[k] = "Supplied",
      KeyExistsQ[srcParams, k] && NumericQ[srcParams[k]],
        params[k] = srcParams[k];
        prov[k] = If[srcKind === "Connect", "Derived", "Supplied"];
        If[srcKind === "Connect", AppendTo[derived, k]],
      True,
        params[k] = iParamDefault[k]; prov[k] = "MissingDefaulted";
        AppendTo[missing, k]
    ],
    {k, required}];

  <|"Params" -> params, "Provenance" -> prov, "Missing" -> missing,
    "Derived" -> derived, "DerivationNotes" -> srcNotes, "SourceKind" -> srcKind|>
];

(* Count qubit-drive and readout elements from a timeline. Prefers the true
   per-element types (sim payload "ElementTypes"); falls back to the same
   name heuristic TransmonPhysics's iIdentifyDriveElement uses. Single extension
   seam for future multi-qubit work: today it returns flat lists and the caller
   refuses more than one drive. *)
iSelectModeledQubit[tlData_Association] := Module[
  {types = Lookup[tlData, "ElementTypes", None],
   elems = Lookup[tlData, "Elements", {}], drives, readouts},
  If[AssociationQ[types],
    drives   = Keys @ Select[types, # === "Drive" &];
    readouts = Keys @ Select[types, # === "Readout" &],
    drives   = Select[elems, (!StringContainsQ[ToLowerCase[#], "resonator"] &&
                              !StringContainsQ[ToLowerCase[#], "readout"]) &];
    readouts = Select[elems, (StringContainsQ[ToLowerCase[#], "resonator"] ||
                              StringContainsQ[ToLowerCase[#], "readout"]) &]];
  <|"Drives" -> drives, "Readouts" -> readouts|>
];
iSelectModeledQubit[_] := <|"Drives" -> {}, "Readouts" -> {}|>;

(* Emit the consolidated, once-per-call resolution messages. *)
iEmitResolutionMessages[res_Association, model_String, qubitLabel_, sweepKey_] :=
  Module[{derived = res["Derived"], missing = res["Missing"],
          notes = res["DerivationNotes"], charSubset},
    If[derived =!= {} && notes =!= {},
      Message[QUAPhysics::derived,
        If[StringQ[qubitLabel], qubitLabel, "the connection"],
        StringRiffle[notes, "; "]];
      If[MemberQ[derived, "OmegaMax"] && sweepKey === "Amplitude",
        Message[QUAPhysics::x180assumption]]];
    If[missing =!= {},
      charSubset = Intersection[missing,
        {"T1", "T2", "g", "Kappa", "Chi", "EpsilonMax"}];
      Message[QUAPhysics::defaulted, model,
        StringRiffle[Lookup[$requiredParamsByModel, model, {}], ", "],
        StringRiffle[
          (# <> "=" <> TextString[N[iParamDefault[#]]]) & /@ missing, ", "],
        If[charSubset === {}, "none", StringRiffle[charSubset, ", "]]]];
  ];

(* Shared body for every sim-based form: single-qubit guard, parameter
   resolution + messaging, solve via TransmonPhysics, rewrap with provenance.
   `source` selects the physics source; `qubitLabel` is the connection qubit
   name (or None). *)
iCoreSimSolve[sim_QUAControllerSimulate, source_, qubitLabel_, optsList_List] := Module[
  {tlData, sel, drives, readouts, model, res, forwardOpts, tlResult,
   tlPayload, sweepKey},

  tlData = iSimToTimelineData[sim];

  (* Single-qubit guard. *)
  sel = iSelectModeledQubit[tlData];
  drives = sel["Drives"]; readouts = sel["Readouts"];
  If[Length[drives] > 1,
    Message[QUAPhysics::multiqubit, Length[drives], drives];
    Return[Failure["MultiQubitUnsupported", <|
      "MessageTemplate"   :> QUAPhysics::multiqubit,
      "MessageParameters" -> {Length[drives], drives},
      "Drives" -> drives, "Readouts" -> readouts|>], Module]];
  If[Length[readouts] > 1,
    Message[QUAPhysics::multireadout, First[readouts], Rest[readouts]]];

  (* Resolve and report. *)
  model = iModelFor[source, optsList];
  res = iResolvePhysicsParams[model, source, optsList];
  sweepKey = Lookup[tlData, "SweepKey", None];
  iEmitResolutionMessages[res, model, qubitLabel, sweepKey];

  (* Resolved physics params own their keys; everything else passes through. *)
  forwardOpts = Join[
    Normal[res["Params"]],
    {"Model" -> model},
    DeleteCases[optsList,
      HoldPattern[k_ -> _] /; (k === "Model" || KeyExistsQ[res["Params"], k])]];

  tlResult = TransmonPhysics[tlData, Sequence @@ forwardOpts];
  (* Pass through ReturnEquations / ReturnSolution / solver-failure results. *)
  If[Head[tlResult] =!= TransmonPhysics, Return[tlResult, Module]];
  tlPayload = tlResult[[1]];

  QUAPhysics[Join[tlPayload, <|
    "DensityMatrices"  -> Lookup[tlPayload, "FinalDensityMatrices", {}],
    "Simulator"        -> sim,
    "ParameterSources" -> res["Provenance"],
    "Provenance" -> <|
      "PhysicsSource"     -> Switch[source,
        None,                   "Defaults",
        _TransmonSystem,        "TransmonSystem",
        {_QUAConnect, _String}, "QUAConnect",
        _Association,           "Association",
        _,                      "Unknown"],
      "Model"             -> model,
      "DerivedParameters" -> res["Derived"],
      "MissingDefaulted"  -> res["Missing"],
      "DerivationNotes"   -> res["DerivationNotes"]|>
  |>]]
];

(* Report-only body for the TransmonLab-native seq+sys forms: runs the
   single-qubit guard and provenance messaging, then delegates the solve to
   TransmonPhysics[seq, sys, ...] unchanged so the numerics are identical. *)
iCoreSeqSolve[seq_PulseSequence, sys_TransmonSystem, sweeps_List, optsList_List] :=
  Module[{sel, drives, readouts, model, res, tlResult, data},
    sel = iSelectModeledQubit[<|"Elements" -> seq["Elements"]|>];
    drives = sel["Drives"]; readouts = sel["Readouts"];
    If[Length[drives] > 1,
      Message[QUAPhysics::multiqubit, Length[drives], drives];
      Return[Failure["MultiQubitUnsupported", <|
        "MessageTemplate"   :> QUAPhysics::multiqubit,
        "MessageParameters" -> {Length[drives], drives},
        "Drives" -> drives, "Readouts" -> readouts|>], Module]];
    If[Length[readouts] > 1,
      Message[QUAPhysics::multireadout, First[readouts], Rest[readouts]]];

    model = iModelFor[sys, optsList];
    res = iResolvePhysicsParams[model, sys, optsList];
    iEmitResolutionMessages[res, model, None, None];

    tlResult = Switch[Length[sweeps],
      0, TransmonPhysics[seq, sys, Sequence @@ optsList],
      1, TransmonPhysics[seq, sys, sweeps[[1]], Sequence @@ optsList],
      _, TransmonPhysics[seq, sys, sweeps[[1]], sweeps[[2]], Sequence @@ optsList]];
    If[Head[tlResult] =!= TransmonPhysics, Return[tlResult, Module]];
    data = tlResult[[1]];

    QUAPhysics[Join[data, <|
      "DensityMatrices"  -> Lookup[data, "FinalDensityMatrices", {}],
      "ParameterSources" -> res["Provenance"],
      "Provenance" -> <|
        "PhysicsSource"     -> "TransmonSystem",
        "Model"             -> model,
        "DerivedParameters" -> {},
        "MissingDefaulted"  -> res["Missing"],
        "DerivationNotes"   -> res["DerivationNotes"]|>
    |>]]
  ];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUA-Independent Entry Points: delegate to WolframQuantumComputation`TransmonLab`TransmonPhysics     *)
(*  These accept PulseSequence + TransmonSystem from the TransmonLab paclet.  *)
(*  The result is returned as a QUAPhysics object for backward compatibility. *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Physics source = TransmonSystem, envelope source = the sequence. Routed
   through the report-only resolver so they gain the single-qubit guard and
   provenance; the actual solve is delegated to TransmonPhysics unchanged. *)
QUAPhysics[seq_PulseSequence, sys_TransmonSystem, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    iCoreSeqSolve[seq, sys, {}, {opts}], $Failed];

QUAPhysics[seq_PulseSequence, sys_TransmonSystem, sweep_Sweep, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    iCoreSeqSolve[seq, sys, {sweep}, {opts}], $Failed];

QUAPhysics[seq_PulseSequence, sys_TransmonSystem, sw1_Sweep, sw2_Sweep, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    iCoreSeqSolve[seq, sys, {sw1, sw2}, {opts}], $Failed];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAControllerSimulate-based Entry Point: delegates to WolframQuantumComputation`TransmonLab`TransmonPhysics  *)
(*                                                                             *)
(*  QUAControllerSimulate's payload is already in the Association shape TransmonPhysics  *)
(*  consumes.  The bridge is a simple head unwrap + pass-through to the        *)
(*  superset solver.  QUALink re-wraps the result with its own head so         *)
(*  Formatting.wl MakeBoxes and historical accessors continue to work.         *)
(*                                                                             *)
(*  Users automatically gain every TransmonPhysics capability: Duffing &       *)
(*  Dispersive models, Chebyshev sweep acceleration, I/Q drive envelopes,      *)
(*  FrameRotation phase tracking, AdditionalEquations (WhenEvent injection),   *)
(*  ReturnEquations/ReturnSolution transparency modes.                          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* sim + QUAConnect + explicit qubit: physics derived from that qubit's
   calibration. Declared first (most specific). *)
QUAPhysics[sim_QUAControllerSimulate, conn_QUAConnect, qubit_String, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    If[AssociationQ[conn["Calibration", qubit]],
      iCoreSimSolve[sim, {conn, qubit}, qubit, {opts}],
      Message[QUAPhysics::unknownqubit, qubit, conn["Qubits"]];
      iCoreSimSolve[sim, None, None, {opts}]],
    $Failed];

(* sim + QUAConnect: auto-select the qubit when the connection has exactly one,
   else warn and proceed with the first. *)
QUAPhysics[sim_QUAControllerSimulate, conn_QUAConnect, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    Module[{qubits = conn["Qubits"]},
      Which[
        Length[qubits] === 1,
          iCoreSimSolve[sim, {conn, First[qubits]}, First[qubits], {opts}],
        Length[qubits] === 0,
          Message[QUAPhysics::needqubit, 0, {}, "defaults"];
          iCoreSimSolve[sim, None, None, {opts}],
        True,
          Message[QUAPhysics::needqubit, Length[qubits], qubits, First[qubits]];
          iCoreSimSolve[sim, {conn, First[qubits]}, First[qubits], {opts}]]],
    $Failed];

(* sim + explicit physics-param Association. Declared before the bare-opts form
   so an Association second argument is treated as the physics source. *)
QUAPhysics[sim_QUAControllerSimulate, params_Association, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    iCoreSimSolve[sim, params, None, {opts}], $Failed];

(* sim + TransmonSystem. *)
QUAPhysics[sim_QUAControllerSimulate, sys_TransmonSystem, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    iCoreSimSolve[sim, sys, None, {opts}], $Failed];

(* sim alone: physics = options over defaults. Retained, now loud: missing
   required params are messaged instead of silently defaulted. *)
QUAPhysics[sim_QUAControllerSimulate, opts : OptionsPattern[]] :=
  If[WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"],
    iCoreSimSolve[sim, None, None, {opts}], $Failed];



(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Property Access                                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(obj:QUAPhysics[_Association])[prop_, args___] :=
  With[{result = QUAPhysicsProp[obj, prop, args]},
    Which[
      FailureQ[result],
        Message[QUAPhysics::failprop, prop, result]; result,
      MatchQ[result, _QUAPhysicsProp],
        Message[QUAPhysics::undefprop,
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]];
        Missing["KeyAbsent",
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]],
      True, result
    ]
  ];

QUAPhysicsProp[QUAPhysics[data_Association], "Properties"] :=
  Sort @ DeleteDuplicates @ Join[Keys[data],
    {"Properties", "PropertyGuide", "Plot", "PredictedResult",
     "Magnitude", "Phase"}];

QUAPhysicsProp[QUAPhysics[_Association], "PropertyGuide"] :=
  Dataset[iPropertyGuidePhysics[]];

QUAPhysicsProp[QUAPhysics[data_Association], "Plot"] := iAutoPlotPhysics[data];

QUAPhysicsProp[QUAPhysics[data_Association], "PredictedResult"] :=
  iMakePredictedResult[data];

QUAPhysicsProp[QUAPhysics[data_Association], "Magnitude"] :=
  With[{iq = data["PredictedIQ"]},
    If[AssociationQ[iq], Sqrt[iq["I"]^2 + iq["Q"]^2], {}]];

QUAPhysicsProp[QUAPhysics[data_Association], "Phase"] :=
  With[{iq = data["PredictedIQ"]},
    If[AssociationQ[iq], ArcTan[iq["I"], iq["Q"]], {}]];

QUAPhysicsProp[QUAPhysics[data_Association], key_String] /;
  KeyExistsQ[data, key] := data[key];

QUAPhysicsProp[QUAPhysics[data_Association], key1_String, key2_] /;
  KeyExistsQ[data, key1] && AssociationQ[data[key1]] &&
    KeyExistsQ[data[key1], key2] := data[key1][key2];

QUAPhysicsProp[QUAPhysics[data_Association], key1_String, key2_Integer] /;
  KeyExistsQ[data, key1] && ListQ[data[key1]] &&
    1 <= key2 <= Length[data[key1]] := data[key1][[key2]];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Convert to Tabular: "PredictedResult" property                          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iMakePredictedResult[data_Association] :=
  With[{iq = data["PredictedIQ"]},
  With[{iVals = If[AssociationQ[iq], iq["I"], {}],
        qVals = If[AssociationQ[iq], iq["Q"], {}],
        sweepValues = Lookup[data, "SweepValues", {}]},
  With[{sweepPts = Length[iVals]},
  If[sweepPts === 0,
    Tabular[<||>],
    With[{iP = Developer`ToPackedArray[N[iVals]],
          qP = Developer`ToPackedArray[N[qVals]]},
     ToTabular[Join[
       {"SweepIndex" -> Range[sweepPts],
        "SweepValue" -> If[Length[sweepValues] === sweepPts,
                           sweepValues, Range[sweepPts]]},
       {ExtendedKey["Resonator", "I"] -> iP,
        ExtendedKey["Resonator", "Q"] -> qP,
        ExtendedKey["Resonator", "Magnitude"] ->
          Developer`ToPackedArray[Sqrt[iP^2 + qP^2]],
        ExtendedKey["Resonator", "Phase"] ->
          Developer`ToPackedArray[ArcTan[iP, qP]]}],
       "Columns"]]
  ]]]];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Auto Plot                                                                 *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iAutoPlotPhysics[data_Association] := Module[
  {pops = Lookup[data, "Populations", <||>],
   sweepValues = Lookup[data, "SweepValues", {}],
   sweepKey = Lookup[data, "SweepKey", None],
   name = Lookup[data, "Name", "Physics"],
   P1, P0, plotData},

  If[!AssociationQ[pops] || !KeyExistsQ[pops, "1"],
    Return[Graphics[Text["No physics data"], ImageSize -> {400, 300}]];
  ];

  P1 = pops["1"];
  (* "0" may be absent when only the excited population was recorded; fall back
     to its complement so the plot still renders instead of splicing Missing. *)
  P0 = Lookup[pops, "0", 1. - P1];

  If[Length[P1] == 0,
    Return[Graphics[Text["No sweep data"], ImageSize -> {400, 300}]];
  ];

  plotData = If[Length[sweepValues] == Length[P1],
    {Transpose[{sweepValues, P0}], Transpose[{sweepValues, P1}]},
    {P0, P1}
  ];

  ListLinePlot[plotData,
    PlotLabel -> name,
    AxesLabel -> {
      If[StringQ[sweepKey], sweepKey, "Sweep index"],
      "Population"
    },
    PlotLegends -> {"|0\[RightAngleBracket]", "|1\[RightAngleBracket]"},
    Joined -> True,
    PlotMarkers -> Automatic,
    GridLines -> Automatic
  ]
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  PropertyGuide                                                             *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iPropertyGuidePhysics[] := {
  <|"Property" -> "Model", "Type" -> "String",
    "Description" -> "Physics model: QubitOnly, Dispersive, JaynesCummings, Duffing, or FastDuffing"|>,
  <|"Property" -> "Parameters", "Type" -> "Association",
    "Description" -> "All physics parameters used (OmegaMax, T1, T2, g, Chi, Kappa, ...)"|>,
  <|"Property" -> "ParameterSources", "Type" -> "Association",
    "Description" -> "Per-parameter provenance: \"Supplied\", \"Derived\" (from QUAConnect calibration), or \"MissingDefaulted\""|>,
  <|"Property" -> "Provenance", "Type" -> "Association",
    "Description" -> "Resolution record: PhysicsSource, Model, DerivedParameters, MissingDefaulted, DerivationNotes"|>,
  <|"Property" -> "Populations", "Type" -> "Association",
    "Description" -> "State populations: <|\"0\" -> [...], \"1\" -> [...]|> vs sweep"|>,
  <|"Property" -> "PredictedIQ", "Type" -> "Association",
    "Description" -> "Predicted measurement: <|\"I\" -> [...], \"Q\" -> [...]|>"|>,
  <|"Property" -> "PredictedResult", "Type" -> "Tabular",
    "Description" -> "Computed: Tabular of physics-based I/Q vs sweep"|>,
  <|"Property" -> "BlochTrajectories", "Type" -> "List[Association]",
    "Description" -> "Bloch vector trajectories per sweep point (qubit-only mode)"|>,
  <|"Property" -> "DensityMatrices", "Type" -> "List[Matrix]",
    "Description" -> "Final density matrix at readout time per sweep point"|>,
  <|"Property" -> "CavityAlpha", "Type" -> "List[Complex]",
    "Description" -> "Cavity field \[LeftAngleBracket]a\[RightAngleBracket] at readout (qubit+cavity mode only)"|>,
  <|"Property" -> "Magnitude", "Type" -> "List[Real]",
    "Description" -> "Computed: Sqrt[I^2 + Q^2] from predicted I/Q"|>,
  <|"Property" -> "Phase", "Type" -> "List[Real]",
    "Description" -> "Computed: ArcTan[I, Q] from predicted I/Q"|>,
  <|"Property" -> "SweepValues", "Type" -> "List[Real]",
    "Description" -> "Sweep parameter values"|>,
  <|"Property" -> "SweepKey", "Type" -> "String | None",
    "Description" -> "Name of swept parameter"|>,
  <|"Property" -> "ExecutionTime", "Type" -> "Real (seconds)",
    "Description" -> "Wall-clock time for physics simulation"|>,
  <|"Property" -> "Plot", "Type" -> "Graphics",
    "Description" -> "Computed: population plot vs sweep parameter"|>,
  <|"Property" -> "Properties", "Type" -> "List[String]",
    "Description" -> "All available property names"|>,
  <|"Property" -> "PropertyGuide", "Type" -> "Dataset",
    "Description" -> "This guide"|>
};


End[]; (* `Private` *)

EndPackage[];
