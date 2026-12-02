(* ::Package:: *)

(* WolframQuantumComputation`QUALink`Presets` -- Canonical experiment presets.

   A preset is a rule-level macro: `"Preset" -> "TimeRabi"` plus element
   rules expands into the canonical rule set that QUAProgram already
   consumes. The preset dispatcher never builds an IR directly -- it just
   produces rules, and the existing QUAProgram / IR / ConfigGeneration /
   Python-emit pipeline does the rest.

   First wave (six presets):
     TimeRabi      play(drive, duration=\[Tau]); measure                   -- Duration sweep
     PowerRabi     play(drive * amp(a)); measure                      -- Amplitude sweep
     T1            play(\[Pi]); wait(\[Tau]); measure                          -- Wait sweep
     RamseyT2      play(\[Pi]/2); wait(\[Tau]); play(\[Pi]/2); measure             -- Wait sweep
     HahnEcho      \[Pi]/2  7  \[Tau]/2  7  \[Pi]  7  \[Tau]/2  7  \[Pi]/2 ; measure        -- Wait sweep
     Spectroscopy  update_frequency(f); play; measure                 -- Frequency sweep

   Deferred to a follow-up wave (typed NotYetImplemented on invocation):
     AllXY           -- needs QUA switch/case emission
     CZCalibration   -- needs multi-drive body (lift Prob: driveElem = First[...])
     iSWAP           -- multi-drive + flux coordination
     CrossResonance  -- multi-drive *)

BeginPackage["WolframQuantumComputation`QUALink`Presets`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  iExtractQubit, iQubitRule, iMergeRules, iExpandPreset, iDispatchPreset,
  iPresetPowerRabi, iPresetTimeRabi, iPresetT1, iPresetRamseyT2,
  iPresetHahnEcho, iPresetSpectroscopy
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAProgram::missingQubit =
  "preset requires a \"Qubit\" -> {freq, pulse} rule.";

QUAProgram::badQubit =
  "preset expects \"Qubit\" -> {freq, pulse} or \"Qubit\" -> \
{freq, pulse, {t, tmin, tmax}}; got `1`.";

QUAProgram::presetNotImpl =
  "preset `1` is declared but not yet implemented (next step: `2`).";

QUAProgram::unknownPreset =
  "`1` is not a recognized preset. Known: TimeRabi, PowerRabi, T1, \
RamseyT2, HahnEcho, Spectroscopy. Deferred: AllXY, CZCalibration, \
iSWAP, CrossResonance.";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Entry point                                                               *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* iExpandPreset[ruleList] returns a new rule list. If no "Preset" rule is
   present, the input is returned unchanged. If a preset is present, it is
   removed and replaced with its expansion; other user-supplied rules
   override preset defaults (user wins). *)

iExpandPreset[ruleList_List] := Module[{presetRule, otherRules, name},
  presetRule = SelectFirst[ruleList, MatchQ[#, "Preset" -> _] &, None];
  If[presetRule === None, Return[ruleList]];
  name = presetRule[[2]];
  otherRules = DeleteCases[ruleList, "Preset" -> _];
  iDispatchPreset[name, otherRules]
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Helpers                                                                   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Merge user-supplied rules over preset defaults. User values win on key
   collision; rule order is preserved with user rules appended. *)
iMergeRules[defaults_List, user_List] :=
  With[{userKeys = First /@ user},
    Join[Select[defaults, !MemberQ[userKeys, #[[1]]] &], user]
  ];

(* Pull the (freq, pulse) pair for the drive element out of a user-supplied
   rule list. Supports today's two surface shapes:
     "Qubit" -> {freq, pulse}
     "Qubit" -> {freq, pulse, {t, tmin, tmax}}          -- explicit iterator
   Returns {freq, pulse, iteratorOrNone}. *)

iExtractQubit[user_List] := Module[{r = SelectFirst[user, MatchQ[#, "Qubit" -> _] &, None]},
  If[r === None,
    Message[QUAProgram::missingQubit];
    Return[Failure["MissingQubit", <|
      "MessageTemplate" :> QUAProgram::missingQubit|>]]];
  Switch[r[[2]],
    {_?NumericQ, _, {_Symbol, _?NumericQ, _?NumericQ}},
      {r[[2, 1]], r[[2, 2]], r[[2, 3]]},
    {_?NumericQ, _},
      {r[[2, 1]], r[[2, 2]], None},
    _,
      (Message[QUAProgram::badQubit, r[[2]]];
       Failure["BadQubitSpec", <|
        "MessageTemplate" :> QUAProgram::badQubit,
        "MessageParameters" -> {r[[2]]}|>])
  ]
];

(* Present the iterator back as either a single-element or full 3-list so
   the constructed "Qubit" rule keeps the same canonical shape. *)
iQubitRule[elemName_String, freq_, pulse_, iter_] :=
  elemName -> If[iter === None, {freq, pulse}, {freq, pulse, iter}];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Preset dispatcher                                                         *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iDispatchPreset["TimeRabi", user_List]     := iPresetTimeRabi[user];
iDispatchPreset["PowerRabi", user_List]    := iPresetPowerRabi[user];
iDispatchPreset["T1", user_List]           := iPresetT1[user];
iDispatchPreset["RamseyT2", user_List]     := iPresetRamseyT2[user];
iDispatchPreset["HahnEcho", user_List]     := iPresetHahnEcho[user];
iDispatchPreset["Spectroscopy", user_List] := iPresetSpectroscopy[user];

(* Deferred -- report clearly at construction time. *)
iDispatchPreset[name_String /;
    MemberQ[{"AllXY", "CZCalibration", "iSWAP", "CrossResonance"}, name],
  _] := Module[{nextWave = Switch[name,
      "AllXY", "needs QUA switch/case emission",
      "CZCalibration" | "iSWAP" | "CrossResonance",
        "needs multi-drive body (lift driveElem single-drive assumption)"]},
  Message[QUAProgram::presetNotImpl, name, nextWave];
  Failure["PresetNotYetImplemented", <|
    "MessageTemplate" :> QUAProgram::presetNotImpl,
    "MessageParameters" -> {name, nextWave},
    "Preset" -> name
  |>]];

iDispatchPreset[name_, _] := (
  Message[QUAProgram::unknownPreset, name];
  Failure["UnknownPreset", <|
    "MessageTemplate" :> QUAProgram::unknownPreset,
    "MessageParameters" -> {name}, "Preset" -> name|>]);


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Single-qubit presets                                                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* --- TimeRabi ------------------------------------------------------------- *)

iPresetTimeRabi[user_List] := Module[{q, defaults},
  q = iExtractQubit[user];
  If[FailureQ[q], Return[q]];
  defaults = {
    iQubitRule["Qubit", q[[1]], q[[2]], q[[3]]],
    "Duration"  -> Range[16, 400, 4],
    "Averages"  -> 100,
    "Name"      -> "Time Rabi"
  };
  iMergeRules[defaults, DeleteCases[user, "Qubit" -> _]]
];


(* --- PowerRabi ------------------------------------------------------------ *)

iPresetPowerRabi[user_List] := Module[{q, defaults},
  q = iExtractQubit[user];
  If[FailureQ[q], Return[q]];
  defaults = {
    iQubitRule["Qubit", q[[1]], q[[2]], q[[3]]],
    "Amplitude" -> Range[0., 1.5, 0.03],
    "Averages"  -> 100,
    "Name"      -> "Power Rabi"
  };
  iMergeRules[defaults, DeleteCases[user, "Qubit" -> _]]
];


(* --- T1 (single \[Pi] pulse, then wait, then measure) ------------------------- *)

iPresetT1[user_List] := Module[{q, defaults},
  q = iExtractQubit[user];
  If[FailureQ[q], Return[q]];
  defaults = {
    iQubitRule["Qubit", q[[1]], q[[2]], q[[3]]],
    "Wait"     -> Range[100, 50000, 500],  (* 100 ns -> 50 \[Mu]s *)
    "Averages" -> 100,
    "Name"     -> "T1"
  };
  iMergeRules[defaults, DeleteCases[user, "Qubit" -> _]]
];


(* --- RamseyT2 (two \[Pi]/2 pulses with a Wait between) ------------------------- *)

(* The physicist provides a single "Qubit" -> {freq, pulse} expecting `pulse`
   to be a \[Pi]/2 shape. We build a DriveSequence that plays `pulse` twice with
   a "Wait" marker between, letting QUAProgram's existing Wait-sweep path
   emit play(drive); wait(tau); play(drive); measure. *)

iPresetRamseyT2[user_List] := Module[{q, pulse, defaults},
  q = iExtractQubit[user];
  If[FailureQ[q], Return[q]];
  pulse = q[[2]];
  defaults = {
    iQubitRule["Qubit", q[[1]], {pulse, "Wait", pulse}, q[[3]]],
    "Wait"     -> Range[16, 2000, 20],
    "Averages" -> 100,
    "Name"     -> "Ramsey T2"
  };
  iMergeRules[defaults, DeleteCases[user, "Qubit" -> _]]
];


(* --- HahnEcho (\[Pi]/2 7 \[Tau]/2 7 \[Pi] 7 \[Tau]/2 7 \[Pi]/2) --------------------------------- *)

(* The user provides a \[Pi]/2 pulse shape. The middle \[Pi] pulse is emitted as
   play(pulse * amp(2.0)) via the {shape, 2.0} pair in the DriveSequence
   (see IR.wl). Half-waits come from the "HalfWait" marker (tau >> 1). *)

iPresetHahnEcho[user_List] := Module[{q, pulse, seq, defaults},
  q = iExtractQubit[user];
  If[FailureQ[q], Return[q]];
  pulse = q[[2]];
  seq = {pulse, "HalfWait", {pulse, 2.0}, "HalfWait", pulse};
  defaults = {
    iQubitRule["Qubit", q[[1]], seq, q[[3]]],
    "Wait"     -> Range[100, 5000, 100],
    "Averages" -> 100,
    "Name"     -> "Hahn Echo"
  };
  iMergeRules[defaults, DeleteCases[user, "Qubit" -> _]]
];


(* --- Spectroscopy (IF-frequency sweep) ------------------------------------ *)

iPresetSpectroscopy[user_List] := Module[{q, defaults},
  q = iExtractQubit[user];
  If[FailureQ[q], Return[q]];
  defaults = {
    iQubitRule["Qubit", q[[1]], q[[2]], q[[3]]],
    "Frequency" -> Range[-30.*^6, 30.*^6, 1.*^6],
    "Averages"  -> 100,
    "Name"      -> "Qubit Spectroscopy"
  };
  iMergeRules[defaults, DeleteCases[user, "Qubit" -> _]]
];


End[]; (* `Private` *)

EndPackage[];
