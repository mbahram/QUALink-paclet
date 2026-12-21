(* ::Package:: *)

(* WolframQuantumComputation`QUALink`IR` -- Intermediate representation for QUA programs.

   One IR, three consumers: Python emitter (this file), TransmonLab input
   (future), and timeline renderer. The IR is the single source of
   truth -- no other part of QUALink reconstructs a program by string
   matching against emitted Python.

   Byte-for-byte contract: iIRToPython[iLowerToIR[...]] must equal the
   Python text produced by the previous (string-concat) emitter, on every
   golden snapshot in Tests/Snapshots/. Any diff is a regression. *)

BeginPackage["WolframQuantumComputation`QUALink`IR`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  $indentStep,
  iIndent,
  iIRProgram, iIRDeclare, iIRDeclareSizedArray, iIRDeclareStream,
  iIRDeclareAdcStream, iIRInput1Op,
  iIRFor, iIRForSweep,
  iIRForEachScope, iIRIfScope, iIRIfElseScope, iIRStrictTimingScope,
  iIRWhileScope,
  iIRPlay, iIRPlayChirp, iIRMeasure, iIRWait, iIRAlign, iIRPass,
  iIRSave, iIRSliceSave, iIRSaveOp, iIRSaveAllOp, iIRStreamPipeline,
  iIRBufferOp, iIRAverageOp,
  iIRRealOp, iIRImageOp,
  iIRDualDemodFull, iIRDemodSliced, iIRDemodMovingWindow,
  iIRDemodAccumulated, iIRTimeTagging,
  iIRFrameRotation2Pi, iIRResetFrame, iIRDeclareArray, iFrameTableRef,
  iResolveSweptPhases, iIRRaw, iIRSwitchPlay,
  iBuildMeasureNode, iBuildElementVarDecls, iBuildElementStreamDecls,
  iBuildElementSaveActions, iBuildElementStreamPipelines,
  iIRSetDCOffset, iIRUpdateFrequency,
  iLowerToIR, iLowerSequenceToIR, iLowerLoopBodyToIR,
  iLowerActionBodyToIR, iLowerStreamProcessingToIR, iThermResetActions,
  iFreqSweepRetuneActions,
  iIRToPython, iIRToTimeline,
  iEmitDeclaration, iEmitAction, iEmitMeasureProcess,
  iEmitMeasureProcessDispatch, iEmitStreamOp, iEmitStreamPipeline,
  iConditionToPython, iForLoopHeader, iSweepVarName, iSweepVarTypePython,
  iFreqSweepExpr,
  iReadoutFEMKind, iActionToTimeline,
  iIRStreamSaveNames, iIRResultSchema
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

iIRToPython::badir =
  "IR is missing required key(s) `1`. The IR must contain Body, Declarations, \
Streams, and StreamProcessing (typically built via iIRProgram).";

iIRToPython::badproc =
  "no measure-process emitter for Kind=`1`, FEMKind=`2`. Supported Kinds: \
\"DualDemodFull\", \"DemodSliced\", \"DemodMovingWindow\", \
\"DemodAccumulated\", \"TimeTagging\". Each Kind dispatches on FEMKind \
\"LFFEM\" or \"MWFEM\" (TimeTagging is FEM-agnostic).";

iIRToPython::badop =
  "no stream-op emitter for `1`. Supported ops: \"Buffer\", \"Average\", \
\"Save\", \"SaveAll\", \"Input1\", \"Input2\", \"Real\", \"Image\".";

iIRToTimeline::badir =
  "IR is missing required key(s) `1`. The IR must contain Header and Body \
(typically built via iIRProgram).";

iForLoopHeader::badsweep =
  "sweepData is missing required key(s) `1`. Required keys: Key, VarType, \
Min, Max, Step, Values.";

iIRToPython::badaction =
  "no emitter for action Head=`1`. The action will appear as a Raw comment \
in the emitted Python; downstream execution will skip it.";

iIRToPython::baddecl =
  "no emitter for declaration Head=`1`. The declaration will appear as a \
Raw comment in the preamble; the variable will not be declared.";

iIRToPython::badseqaction =
  "sequence action `1` is not implemented; emitting a Python comment \
placeholder. The action will be silently skipped at execute-time.";

iIRToPython::badphase =
  "sequence phase `1` is neither a real number nor an expression in the program's \
one-dimensional custom sweep that is real at every sweep value; the frame \
rotation is skipped.";

iIRToTimeline::skipaction =
  "no timeline mapping for action Head=`1`; dropping from timeline. The \
WL local simulator will not render this action.";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Helpers moved from QUAProgram.wl                                          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Sweep key -> QUA variable name. Keep in sync with Presets.wl. *)
iSweepVarName["Amplitude"] := "a";
iSweepVarName["Duration"] := "dur";
iSweepVarName["Frequency"] := "f";
iSweepVarName["Wait"] := "tau";
iSweepVarName["Flux"] := "v";
iSweepVarName[key_String] := ToLowerCase[key];

(* QUA declare() type for a sweep's loop variable. A custom (parametric) sweep
   declares an integer loop INDEX that drives switch_/case_ selection among
   precompiled variant pulses; standard sweeps keep their value-derived type
   ("int" for Frequency / integer ranges, "fixed" otherwise). *)
iSweepVarTypePython[sweepData_Association] :=
  If[TrueQ[sweepData["IsCustom"]], "int", sweepData["VarType"]];

(* A Frequency sweep is a detuning around the target element's configured IF:
   the loop variable holds the detuning (Hz) and update_frequency receives the
   absolute IF, configuredIF + f. A zero-IF element keeps the bare variable so
   no "0 + f" term is emitted. *)
iFreqSweepExpr[ifHz_?NumericQ] /; Round[ifHz] == 0 := iSweepVarName["Frequency"];
iFreqSweepExpr[ifHz_?NumericQ] :=
  ToString[Round[ifHz]] <> " + " <> iSweepVarName["Frequency"];
iFreqSweepExpr[_] := iSweepVarName["Frequency"];


(* A sweep renders as `for_(start, ..., step)` ONLY when its values form an
   arithmetic progression (constant step). Any other explicit list (e.g.
   {1,2,4,8,16} or a log-spaced wait sweep) must render as `for_each_` so the
   loop visits exactly the requested values and the stream buffer length
   matches the iteration count. A list of <= 2 points is trivially uniform.
   sweepData["Step"] is only the FIRST difference, so it cannot be trusted to
   decide this; check the full Differences here. *)
iUniformSweepQ[vals_List] := With[{n = Length[vals]},
  n <= 2 ||
  With[{d = Differences[N[vals]]},
    Max[Abs[d - First[d]]] <= 1.*^-9 (1 + Max[Abs[N[vals]]])]];


iForLoopHeader::subcycle =
  "`1` sweep minimum `2` ns rounds to `3` clock cycle(s), below the QUA \
minimum of 4 clock cycles (16 ns): the QM compiler rejects wait()/duration \
values < 4. Raise the sweep start to >= 16 ns.";

(* Emit the `for_(...)` header line (no leading indent) from a sweepData assoc.
   Handles the Wait/Duration cycle-scaling and the for_each_ fallback for
   single-point or explicit-list sweeps. Behaviour must match iGenerateBody's
   historical emission byte-for-byte. *)
iForLoopHeader[sweepData_Association] := Module[
  {key, varName, vType, mn, mx, step, guardMax, fmt, scale,
   missing = Complement[
     {"Key", "VarType", "Min", "Max", "Step", "Values"},
     Keys[sweepData]]},

  If[missing =!= {},
    Message[iForLoopHeader::badsweep, missing];
    Return["# ERROR: malformed sweep -- missing keys: " <> ToString[missing]]];

  key = sweepData["Key"];
  varName = iSweepVarName[key];

  (* Custom parametric sweep: the loop variable is a 0-based integer index that
     selects a precompiled variant pulse via switch_/case_. Iterate the index
     over [0, Points), not the real sweep values (those are baked into the
     variant waveforms and kept in "SweepValues" for plotting). *)
  If[TrueQ[sweepData["IsCustom"]],
    Return[
      "with for_(" <> varName <> ", 0, " <>
        varName <> " < " <> ToString[sweepData["Points"]] <> ", " <>
        varName <> " + 1):"]];

  vType = sweepData["VarType"];
  mn = sweepData["Min"];
  mx = sweepData["Max"];
  step = sweepData["Step"];

  (* For Wait / Duration sweeps (values in ns), QUA's wait(tau, ...) and
     play(..., duration=dur) expect CLOCK CYCLES (4 ns each). We pre-divide
     the loop bounds so the loop variable holds cycles directly. *)
  scale = If[key === "Wait" || key === "Duration", 1/4, 1];

  mn   = mn scale;
  mx   = mx scale;
  step = step scale;

  (* Wait / play(duration=) require >= 4 clock cycles (16 ns) on the QM
     compiler. Surface a sweep whose smallest value rounds below that, rather
     than emit a program the server will reject. We warn (not clamp) because
     clamping the loop start would corrupt the arithmetic progression. *)
  If[(key === "Wait" || key === "Duration") &&
     Length[sweepData["Values"]] > 0 &&
     Round[scale Min[sweepData["Values"]]] < 4,
    Message[iForLoopHeader::subcycle, key,
      Min[sweepData["Values"]], Round[scale Min[sweepData["Values"]]]]];

  (* Guard: use max + step/2 to include the last value *)
  guardMax = If[step != 0, mx + step/2, mx + 1];

  (* CForm renders Reals in Python-compatible scientific notation (3e-6) and
     avoids Mathematica's display form `3.72665 10^-6`, which is two tokens
     in Python and breaks the for_() loop header on large/small magnitudes
     (Frequency sweeps in particular). Same fix as ConfigGeneration.wl
     iValueToPython[_Real, _]. *)
  (* Round (not IntegerPart) so a non-multiple-of-4 ns Wait/Duration value
     maps to the NEAREST clock cycle instead of truncating toward zero. *)
  fmt = If[vType === "int",
    ToString[Round[#]] &,
    ToString[CForm[N[#]]] &];

  If[step == 0 || Length[sweepData["Values"]] <= 1 ||
     ! iUniformSweepQ[sweepData["Values"]],
    (* Single point or non-uniform explicit list -- use for_each_ *)
    "with for_each_(" <> varName <> ", " <>
      "[" <> StringRiffle[fmt[scale #] & /@ sweepData["Values"], ", "] <> "]):",

    (* Regular range -- use for_ *)
    "with for_(" <> varName <> ", " <>
      fmt[mn] <> ", " <>
      varName <> " < " <> fmt[guardMax] <> ", " <>
      varName <> " + " <> fmt[step] <> "):"
  ]
];


(* Convert a symbolic sequence condition (Greater/Less/etc.) to Python text *)
iConditionToPython[Greater[a_, b_]] :=
  ToString[a] <> " > " <> ToString[N[b]];
iConditionToPython[Less[a_, b_]] :=
  ToString[a] <> " < " <> ToString[N[b]];
iConditionToPython[GreaterEqual[a_, b_]] :=
  ToString[a] <> " >= " <> ToString[N[b]];
iConditionToPython[LessEqual[a_, b_]] :=
  ToString[a] <> " <= " <> ToString[N[b]];
iConditionToPython[Equal[a_, b_]] :=
  ToString[a] <> " == " <> ToString[N[b]];
iConditionToPython[x_] := ToString[x];


(* Readout FEM family for an element: "MWFEM" when it sits on an MW-FEM line,
   else "LFFEM". The MW-FEM line is detected via the "Line" -> "rr" tag
   populated by iAssignPortsFromHardware when the user passes
   "Hardware" -> <|..., "Type" -> "OPX1000", ...|>. The FEMKind selects both
   the demod port-arg convention (implicit out1/out2 on MW-FEM, explicit on
   LF-FEM) and the RawADC stream path (complex .real()/.image() on MW-FEM). *)
iReadoutFEMKind[elementsData_Association, elemName_String] :=
  Module[{elem, ports},
    elem = Lookup[elementsData, elemName, <||>];
    ports = Lookup[elem, "Ports", <||>];
    If[AssociationQ[ports] && Lookup[ports, "Line", None] === "rr",
      "MWFEM", "LFFEM"]
  ];
iReadoutFEMKind[_, _] := "LFFEM";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  IR constructors                                                           *)
(*                                                                            *)
(*  Every action record has a "Head" field. Control-flow records (For,        *)
(*  ForSweep, IfScope, IfElseScope, StrictTimingScope, ForEachScope) carry a  *)
(*  nested "Body" (list of action records). Leaves (Play, Wait, etc.) do not. *)
(*                                                                            *)
(*  These are pure data constructors -- no Python text anywhere at IR level.   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* --- Top-level wrapper --- *)

iIRProgram[header_Association, declarations_List, streams_List,
           body_List, streamProcessing_List] := <|
  "Header" -> header,
  "Declarations" -> declarations,
  "Streams" -> streams,
  "Body" -> body,
  "StreamProcessing" -> streamProcessing
|>;

(* --- Declarations --- *)

iIRDeclare[name_String, type_String] := <|
  "Head" -> "Declare", "Name" -> name, "Type" -> type
|>;

(* Sized fixed[size=N] arrays -- used for the per-shot result buffers of
   dual_demod.sliced, .moving_window, .accumulated, which write N scalars
   into a pre-allocated array each shot. *)
iIRDeclareSizedArray[name_String, type_String, size_Integer] := <|
  "Head" -> "Declare", "Name" -> name, "Type" -> type, "Size" -> size
|>;

iIRDeclareStream[name_String] := <|
  "Head" -> "DeclareStream", "Name" -> name
|>;

(* Raw-ADC streams -- declare_stream(adc_trace=True). Used by RawADC mode
   to capture the full 1 GS/s ADC trace through measure(..., adc_stream). *)
iIRDeclareAdcStream[name_String] := <|
  "Head" -> "DeclareStream", "Name" -> name, "AdcTrace" -> True
|>;

(* --- Structural / control-flow --- *)

iIRFor[var_String, startExpr_String, endExpr_String, stepExpr_String,
       body_List] := <|
  "Head" -> "For",
  "Var" -> var,
  "Start" -> startExpr,
  "EndExpr" -> endExpr,
  "StepExpr" -> stepExpr,
  "Body" -> body
|>;

(* Carries a sweepData assoc verbatim so iForLoopHeader produces exactly
   today's loop header (incl. Wait/Duration cycle rescaling and for_each_
   fallback). *)
iIRForSweep[sweepData_Association, body_List] := <|
  "Head" -> "ForSweep",
  "SweepData" -> sweepData,
  "Body" -> body
|>;

iIRIfScope[conditionExpr_String, body_List] := <|
  "Head" -> "IfScope", "ConditionExpr" -> conditionExpr, "Body" -> body
|>;

iIRIfElseScope[conditionExpr_String, body_List, elseBody_List] := <|
  "Head" -> "IfElseScope",
  "ConditionExpr" -> conditionExpr,
  "Body" -> body,
  "ElseBody" -> elseBody
|>;

iIRStrictTimingScope[body_List] := <|
  "Head" -> "StrictTimingScope", "Body" -> body
|>;

iIRWhileScope[conditionExpr_String, body_List] := <|
  "Head" -> "WhileScope", "ConditionExpr" -> conditionExpr, "Body" -> body
|>;

iIRForEachScope[var_String, valueStrings_List, body_List] := <|
  "Head" -> "ForEachScope",
  "Var" -> var,
  "ValueStrings" -> valueStrings,
  "Body" -> body
|>;

(* --- Leaf actions --- *)

iIRPlay[pulse_String, element_String, opts_Association:<||>] :=
  Join[<|"Head" -> "Play", "Pulse" -> pulse, "Element" -> element,
         "AmpExpr" -> None, "DurationExpr" -> None, "Chirp" -> None|>, opts];

(* Custom parametric sweep selector: play one of N precompiled variant pulses,
   chosen by an integer index variable, via switch_(idx) / case_(i). The swept
   parameter changes the waveform SHAPE, so it cannot ride amp()/duration=; each
   value gets its own pulse (built by iHandleCustomSweep) and the loop variable
   is the 0-based index into `pulses`. *)
iIRSwitchPlay[indexVar_String, element_String, pulses_List] := <|
  "Head" -> "SwitchPlay",
  "IndexVar" -> indexVar,
  "Element" -> element,
  "Pulses" -> pulses
|>;

iIRWait[durationExpr_String, element_:None, comment_:None] := <|
  "Head" -> "Wait",
  "DurationExpr" -> durationExpr,
  "Element" -> element,
  "Comment" -> comment,
  "Kind" -> If[StringQ[comment] && StringContainsQ[comment, "settling"],
               "FluxSettling", "Normal"]
|>;

iIRAlign[elements_List] := <|
  "Head" -> "Align", "Elements" -> elements
|>;

iIRUpdateFrequency[element_String, freqExpr_String] := <|
  "Head" -> "UpdateFrequency",
  "Element" -> element,
  "FrequencyExpr" -> freqExpr
|>;

iIRSetDCOffset[element_String, port_String, valueExpr_String] := <|
  "Head" -> "SetDCOffset",
  "Element" -> element,
  "Port" -> port,
  "ValueExpr" -> valueExpr
|>;

iIRFrameRotation2Pi[angleExpr_String, element_String] := <|
  "Head" -> "FrameRotation2Pi",
  "AngleExpr" -> angleExpr,
  "Element" -> element
|>;

(* A frame rotation whose angle follows a custom sweep: angleExpr indexes a
   declared table of angles (in units of 2 Pi), and sweep carries the sweep key,
   its values and the table, so the local simulator can apply the same angle at
   each sweep point. *)
iIRFrameRotation2Pi[angleExpr_String, element_String, sweep_Association] :=
  Join[iIRFrameRotation2Pi[angleExpr, element], <|"Sweep" -> sweep|>];

(* Return the element's frame to zero phase. QUA keeps a frame rotation for the
   rest of the program, across loop iterations, so a shot that rotates a frame
   must start from a reset frame or it inherits every earlier shot's rotation. *)
iIRResetFrame[element_String] := <|
  "Head" -> "ResetFrame", "Element" -> element
|>;

(* A QUA array initialised with values: declare(type, value=[...]). *)
iIRDeclareArray[name_String, type_String, values_List] := <|
  "Head" -> "Declare", "Name" -> name, "Type" -> type, "Values" -> values
|>;

(* Inert reference to a swept-angle table, placed in a parsed "Phase" action by
   iResolveSweptPhases: table name, index variable, angles in units of 2 Pi
   (one per sweep value), the sweep key and the sweep values. It has no
   definitions; lowering reads its arguments. *)

iIRSave[source_String, stream_String] := <|
  "Head" -> "Save", "Source" -> source, "Stream" -> stream
|>;

(* Sliced-array save: qm-qua does not let you save() a whole array in
   one call. The canonical idiom (per qua-libs) is to spell out an
   explicit for_(ind, 0, ind < N, ind + 1) loop over the array indices
   and call save(arr[ind], stream) inside it. *)
iIRSliceSave[source_String, stream_String, indexVar_String, size_Integer] := <|
  "Head" -> "SliceSave",
  "Source" -> source,
  "Stream" -> stream,
  "IndexVar" -> indexVar,
  "Size" -> size
|>;

iIRPass[comment_String] := <|
  "Head" -> "Pass", "Comment" -> comment
|>;

iIRRaw[line_String] := <|
  "Head" -> "Raw", "Line" -> line
|>;

(* --- Measurement --- *)

(* A Measure carries a list of process records (one per demod/integration arg).
   Each process has a "Kind" and a "FEMKind" tag; emitters dispatch on both. *)

iIRMeasure[pulse_String, element_String, rawStream_, processes_List] := <|
  "Head" -> "Measure",
  "Pulse" -> pulse,
  "Element" -> element,
  "RawStream" -> rawStream,  (* None or a stream name *)
  "Processes" -> processes
|>;

iIRDualDemodFull[weight1_String, weight2_String, target_String,
                 backend_String] := <|
  "Kind" -> "DualDemodFull",
  "Weight1" -> weight1,
  "Weight2" -> weight2,
  "Target" -> target,
  "FEMKind" -> backend  (* "LFFEM" or "MWFEM" *)
|>;

(* Sliced demod: time-resolved within a single readout pulse. The FPGA
   chunks the readout into ChunkSize-cycle slices (each cycle = 4 ns) and
   emits one demod result per slice into a pre-declared fixed[] array.

   qm-qua does not provide a dual_demod.sliced primitive (raises
   NotImplementedError), so each (weight, target, output) triple becomes
   one *single* demod.sliced call. iBuildMeasureNode emits two of these
   per readout -- one for the I quadrature, one for Q. *)
iIRDemodSliced[weight_String, target_String, chunkSize_Integer,
               output_String, backend_String] := <|
  "Kind" -> "DemodSliced",
  "Weight1" -> weight,
  "Target" -> target,
  "ChunkSize" -> chunkSize,
  "Output" -> output,
  "FEMKind" -> backend
|>;

(* Moving-window demod: a rolling window of WindowChunks chunks slides
   across the readout, producing one demod result per window position
   into the target array of length Segments. Same single-demod constraint
   as Sliced (no dual_demod.moving_window). *)
iIRDemodMovingWindow[weight_String, target_String, chunkSize_Integer,
                     windowChunks_Integer, output_String, backend_String] := <|
  "Kind" -> "DemodMovingWindow",
  "Weight1" -> weight,
  "Target" -> target,
  "ChunkSize" -> chunkSize,
  "WindowChunks" -> windowChunks,
  "Output" -> output,
  "FEMKind" -> backend
|>;

(* Accumulated demod: cumulative running sum across the chunks of one
   readout. Result[i] = sum_{j<=i} demod(j-th chunk). Same single-demod
   constraint. *)
iIRDemodAccumulated[weight_String, target_String, chunkSize_Integer,
                    output_String, backend_String] := <|
  "Kind" -> "DemodAccumulated",
  "Weight1" -> weight,
  "Target" -> target,
  "ChunkSize" -> chunkSize,
  "Output" -> output,
  "FEMKind" -> backend
|>;

(* Time tagging: FPGA edge detector populates an int[] array of timestamps
   and an int scalar with the count of detected events. Used with single-
   photon detectors / arbitrary edge counting; not an I/Q-style process. *)
iIRTimeTagging[targetTimes_String, maxTime_Integer, countsVar_String,
               highRes_:False] := <|
  "Kind" -> "TimeTagging",
  "TargetTimes" -> targetTimes,
  "MaxTime" -> maxTime,
  "Counts" -> countsVar,
  "HighRes" -> highRes
|>;

(* --- Per-mode emission helpers ---
   Each measurement mode needs different IR nodes at three places: the local
   variable declarations, the in-loop measure() call, and the trailing
   save-into-stream. Centralising the Switch keeps every Switch synchronised:
   when a mode is added, all five helpers gain one clause. *)

iBuildMeasureNode[mode_Association, pulse_String, elem_String,
                  iV_String, qV_String, backend_String] :=
  Switch[mode["Mode"],
    "DualDemodFull",
      iIRMeasure[pulse, elem, None,
        {iIRDualDemodFull["cos", "sin", iV, backend],
         iIRDualDemodFull["minus_sin", "cos", qV, backend]}],
    "DualDemodSliced",
      (* qm-qua has no dual_demod.sliced -- emit two single-quadrature
         demod.sliced calls (cos -> I from out1, sin -> Q from out2). *)
      iIRMeasure[pulse, elem, None,
        {iIRDemodSliced["cos", iV, mode["ChunkSize"], "out1", backend],
         iIRDemodSliced["sin", qV, mode["ChunkSize"], "out2", backend]}],
    "DualDemodMovingWindow",
      iIRMeasure[pulse, elem, None,
        {iIRDemodMovingWindow["cos", iV, mode["ChunkSize"], mode["WindowChunks"], "out1", backend],
         iIRDemodMovingWindow["sin", qV, mode["ChunkSize"], mode["WindowChunks"], "out2", backend]}],
    "DualDemodAccumulated",
      iIRMeasure[pulse, elem, None,
        {iIRDemodAccumulated["cos", iV, mode["ChunkSize"], "out1", backend],
         iIRDemodAccumulated["sin", qV, mode["ChunkSize"], "out2", backend]}],
    "TimeTagging",
      iIRMeasure[pulse, elem, None,
        {iIRTimeTagging[mode["TimesVar"], mode["MaxTime"], mode["CountsVar"],
                        TrueQ[mode["HighRes"]]]}],
    "RawADC",
      iIRMeasure[pulse, elem, mode["StreamName"], {}],
    _,
      iIRMeasure[pulse, elem, None,
        {iIRDualDemodFull["cos", "sin", iV, backend],
         iIRDualDemodFull["minus_sin", "cos", qV, backend]}]];

iBuildElementVarDecls[mode_Association, iName_String, qName_String] :=
  Switch[mode["Mode"],
    "DualDemodSliced" | "DualDemodMovingWindow" | "DualDemodAccumulated",
      {iIRDeclareSizedArray[iName, "fixed", mode["Segments"]],
       iIRDeclareSizedArray[qName, "fixed", mode["Segments"]]},
    "TimeTagging",
      {iIRDeclareSizedArray[mode["TimesVar"], "int", mode["MaxTags"]],
       iIRDeclare[mode["CountsVar"], "int"]},
    "RawADC",
      {},
    _,
      {iIRDeclare[iName, "fixed"], iIRDeclare[qName, "fixed"]}];

iBuildElementStreamDecls[mode_Association, iName_String, qName_String] :=
  Switch[mode["Mode"],
    "RawADC",
      {iIRDeclareAdcStream[mode["StreamName"]]},
    "TimeTagging",
      {iIRDeclareStream[mode["TimesVar"] <> "_st"],
       iIRDeclareStream[mode["CountsVar"] <> "_st"]},
    _,
      {iIRDeclareStream[iName <> "_st"], iIRDeclareStream[qName <> "_st"]}];

iBuildElementSaveActions[mode_Association, iName_String, qName_String] :=
  Switch[mode["Mode"],
    "DualDemodSliced" | "DualDemodMovingWindow" | "DualDemodAccumulated",
      {iIRSliceSave[iName, iName <> "_st", "ind", mode["Segments"]],
       iIRSliceSave[qName, qName <> "_st", "ind", mode["Segments"]]},
    "TimeTagging",
      {iIRSliceSave[mode["TimesVar"], mode["TimesVar"] <> "_st", "ind",
                    mode["MaxTags"]],
       iIRSave[mode["CountsVar"], mode["CountsVar"] <> "_st"]},
    "RawADC", {},
    _,        {iIRSave[iName, iName <> "_st"], iIRSave[qName, qName <> "_st"]}];

(* iBuildElementStreamPipelines: build the per-element stream-processing
   pipelines. sweepBufferOps is the buffer prefix dictated by the sweep
   shape (computed by the caller).

     DualDemodFull       (averaged):   <sweepBufferOps>.average().save(name)
     DualDemodFull       (SaveAll):    <sweepBufferOps>.save_all(name)
     DualDemodSliced     (averaged):   .buffer(Segments)<sweepBufferOps>.average().save(name)
     RawADC (MW-FEM):                  .input1().average().real().save(adc_<elem>_I)
                                       .input1().average().image().save(adc_<elem>_Q)
     RawADC (LF-FEM):                  .input1().average().save(adc_<elem>_I)
                                       .input2().average().save(adc_<elem>_Q)

   Returns a List of one or two iIRStreamPipeline nodes per element. *)
iBuildElementStreamPipelines[mode_Association, iName_String, qName_String,
                             elem_String, backend_String,
                             sweepBufferOps_List] :=
  Module[{iSave, qSave, reduce, mt, innerAxis, timesUnits},
    (* Per-pipeline semantic tag, read back by iIRResultSchema. The value-column
       units are best-effort: time-tag units are QOP/FEM-version dependent (basic
       OPX1000 QOP>=3.5 is 0.5 ns), so high-res is reported as "ps" and basic as
       "ns" with that caveat; full version-aware conversion is deferred. *)
    mt[role_, axis_, units_] := <|
      "Element" -> elem, "Role" -> role, "InnerAxis" -> axis, "Units" -> units|>;
    innerAxis = Switch[mode["Mode"],
      "DualDemodSliced", "Slice",
      "DualDemodMovingWindow", "Window",
      "DualDemodAccumulated", "Chunk",
      _, None];
    timesUnits = If[TrueQ[mode["HighRes"]], "ps", "ns"];
    Switch[mode["Mode"],
      "DualDemodFull",
        reduce = If[TrueQ[mode["SaveAll"]],
          {iIRSaveAllOp[iName]}, {iIRAverageOp[], iIRSaveOp[iName]}];
        iSave = iIRStreamPipeline[iName <> "_st", Join[sweepBufferOps, reduce],
          mt["I", None, "Demod"]];
        reduce = If[TrueQ[mode["SaveAll"]],
          {iIRSaveAllOp[qName]}, {iIRAverageOp[], iIRSaveOp[qName]}];
        qSave = iIRStreamPipeline[qName <> "_st", Join[sweepBufferOps, reduce],
          mt["Q", None, "Demod"]];
        {iSave, qSave},

      "DualDemodSliced" | "DualDemodMovingWindow" | "DualDemodAccumulated",
        (* The inner buffer is always Segments -- one stream value per
           target-array slot, regardless of which demod variant produced
           it. The sweep buffer (if any) sits outside, then .average(). *)
        iSave = iIRStreamPipeline[iName <> "_st",
          Join[{iIRBufferOp[mode["Segments"]]}, sweepBufferOps,
               {iIRAverageOp[], iIRSaveOp[iName]}],
          mt["I", innerAxis, "Demod"]];
        qSave = iIRStreamPipeline[qName <> "_st",
          Join[{iIRBufferOp[mode["Segments"]]}, sweepBufferOps,
               {iIRAverageOp[], iIRSaveOp[qName]}],
          mt["Q", innerAxis, "Demod"]];
        {iSave, qSave},

      "TimeTagging",
        (* Time-tag streams: the times array buffered by MaxTags, the
           counts scalar buffered (or not) per sweep iter. Both averaged
           across averaging iterations. *)
        {iIRStreamPipeline[mode["TimesVar"] <> "_st",
           Join[{iIRBufferOp[mode["MaxTags"]]}, sweepBufferOps,
                {iIRAverageOp[], iIRSaveOp[mode["TimesVar"]]}],
           mt["Times", "Tag", timesUnits]],
         iIRStreamPipeline[mode["CountsVar"] <> "_st",
           Join[sweepBufferOps, {iIRAverageOp[], iIRSaveOp[mode["CountsVar"]]}],
           mt["Counts", None, "Count"]]},

      "RawADC",
        With[{adcStream = mode["StreamName"],
              iSaveName = "adc_" <> elem <> "_I",
              qSaveName = "adc_" <> elem <> "_Q"},
          If[backend === "MWFEM",
            {iIRStreamPipeline[adcStream,
               Join[{iIRInput1Op[], iIRAverageOp[], iIRRealOp[],
                     iIRSaveOp[iSaveName]}],
               mt["ADC_I", "Sample", "ADC"]],
             iIRStreamPipeline[adcStream,
               Join[{iIRInput1Op[], iIRAverageOp[], iIRImageOp[],
                     iIRSaveOp[qSaveName]}],
               mt["ADC_Q", "Sample", "ADC"]]},
            {iIRStreamPipeline[adcStream,
               Join[{iIRInput1Op[], iIRAverageOp[], iIRSaveOp[iSaveName]}],
               mt["ADC_I", "Sample", "ADC"]]}]],

      _,
        {iIRStreamPipeline[iName <> "_st",
           Join[sweepBufferOps, {iIRAverageOp[], iIRSaveOp[iName]}],
           mt["I", None, "Demod"]],
         iIRStreamPipeline[qName <> "_st",
           Join[sweepBufferOps, {iIRAverageOp[], iIRSaveOp[qName]}],
           mt["Q", None, "Demod"]]}]];


(* --- Chirp (emitted via the Sequence escape hatch today) --- *)

iIRPlayChirp[pulse_String, element_String, rate_, unit_String] := <|
  "Head" -> "PlayChirp",
  "Pulse" -> pulse,
  "Element" -> element,
  "Rate" -> rate,
  "Unit" -> unit
|>;

(* --- Stream processing pipelines --- *)

(* A stream-processing pipeline node. The optional `meta` carries QUALink's own
   semantic description of the result this pipeline produces (Element, Role,
   InnerAxis, Units), stamped at construction by iBuildElementStreamPipelines so
   iIRResultSchema never has to parse stream-handle name strings. It is omitted
   when empty, so non-measure pipelines stay byte-identical and the emitter
   (iEmitStreamPipeline, which reads only Source/Ops) is unaffected. *)
iIRStreamPipeline[source_String, ops_List, meta_Association : <||>] :=
  Join[
    <|"Head" -> "StreamPipeline", "Source" -> source, "Ops" -> ops|>,
    If[meta === <||>, <||>, <|"Meta" -> meta|>]
  ];

(* The fetchable result-stream names: every .save(...) / .save_all(...) target in
   the IR's stream-processing pipelines. These are exactly the handle names a
   `result_handles.get(name)` call must use, so QUAExecute reads this list rather
   than assuming {"I","Q"} (which only holds for a single DualDemodFull readout):
     single DualDemodFull   -> {"I","Q"}
     multiplexed readout    -> I_<elem> / Q_<elem>
     RawADC                 -> adc_<elem>_I / adc_<elem>_Q
     TimeTagging            -> <times var> / <counts var>
   Derived from the IR itself, so it cannot drift from the emitted Python. *)
iIRStreamSaveNames[ir_Association] := DeleteDuplicates @ Cases[
  Lookup[ir, "StreamProcessing", {}],
  KeyValuePattern[{"Op" -> "Save" | "SaveAll", "Name" -> n_String}] :> n,
  Infinity];
iIRStreamSaveNames[_] := {};

(* The result schema: one descriptor Association per fetchable handle, derived
   structurally from the IR's stream-processing pipelines. QUAFetch consumes this
   instead of string-matching QUA stream-name conventions, so the reshape is
   driven by QUALink's own semantic model. Per descriptor:

     "Name"      -- the .save/.save_all handle (matches iIRStreamSaveNames).
     "PerShot"   -- terminal is save_all (one row per shot), vs averaged.
     "Reduced"   -- an .average() op is present in the pipeline.
     "BufferDims"-- the .buffer(N) sizes in pipeline (op) order: inner process
                    dimension first, sweep dimension(s) after. The fetched array
                    nests outer-to-inner as Reverse[BufferDims] (the last buffer
                    applied is the outermost axis), with a Shot axis prepended
                    when PerShot. QUAFetch reads actual array dims and uses this
                    only to know whether an inner (process) axis exists.

   The semantic fields ("Element", "Role", "InnerAxis", "Units") come from the
   pipeline's "Meta", stamped at construction (iBuildElementStreamPipelines). A
   pipeline without "Meta" (e.g. a user save outside a measure) yields a
   descriptor with those fields Missing, which QUAFetch surfaces via a message
   rather than dropping silently. *)
iIRResultSchema[ir_Association] := Map[
  iPipelineDescriptor,
  Cases[Lookup[ir, "StreamProcessing", {}],
    KeyValuePattern["Head" -> "StreamPipeline"], Infinity]];
iIRResultSchema[_] := {};

iPipelineDescriptor[pipe_Association] := Module[
  {ops = Lookup[pipe, "Ops", {}], meta = Lookup[pipe, "Meta", <||>],
   name, perShot, bufferDims},
  name = FirstCase[ops,
    KeyValuePattern[{"Op" -> "Save" | "SaveAll", "Name" -> n_String}] :> n,
    Missing["NoTerminal"]];
  perShot = ! FreeQ[ops, KeyValuePattern["Op" -> "SaveAll"]];
  bufferDims = Cases[ops, KeyValuePattern[{"Op" -> "Buffer", "N" -> n_}] :> n];
  <|
    "Name"       -> name,
    "Element"    -> Lookup[meta, "Element", Missing["NoMeta"]],
    "Role"       -> Lookup[meta, "Role", Missing["NoMeta"]],
    "InnerAxis"  -> Lookup[meta, "InnerAxis", None],
    "Units"      -> Lookup[meta, "Units", Missing["NoMeta"]],
    "PerShot"    -> perShot,
    "Reduced"    -> (! FreeQ[ops, KeyValuePattern["Op" -> "Average"]]),
    "BufferDims" -> bufferDims
  |>];

iIRBufferOp[n_Integer] := <|"Op" -> "Buffer", "N" -> n|>;
iIRAverageOp[] := <|"Op" -> "Average"|>;
iIRSaveOp[name_String] := <|"Op" -> "Save", "Name" -> name|>;
iIRSaveAllOp[name_String] := <|"Op" -> "SaveAll", "Name" -> name|>;

(* Raw-ADC stream input selectors. .input1() picks ADC channel 1 (the only
   one on MW-FEM, port 1 on LF-FEM); .input2() picks port 2 on LF-FEM
   (not used on MW-FEM). They must precede any further ops in the pipeline. *)
iIRInput1Op[] := <|"Op" -> "Input1"|>;
iIRInput2Op[] := <|"Op" -> "Input2"|>;

(* MW-FEM raw-ADC quadrature splitters. The MW-FEM analog-input port returns
   ADC samples as complex `I + jQ` because the input is internally
   downconverted to baseband. .real() / .image() peel off real-valued I and
   Q sub-streams, which is what every downstream WL consumer expects.
   On LF-FEM these are not emitted (the input is already a real scalar). *)
iIRRealOp[]  := <|"Op" -> "Real"|>;
iIRImageOp[] := <|"Op" -> "Image"|>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Lowering:   Rules & sweep data   ->   IR                                   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Entry point. Inputs match the old iGeneratePython signature so QUAProgram.wl
   can route through it with minimal change. *)

(* Swept frame phases. A sequence "Phase" -> expr whose angle is not a number
   is an expression in the program's one-dimensional custom sweep symbol (the
   symbol named like the sweep key). Each distinct expression becomes a table
   of angles in units of 2 Pi, one per sweep value, reduced to [0, 1) since a
   frame rotation is periodic; the table is declared as a fixed array and the
   Phase action is rewritten to an iFrameTableRef that indexes it with the
   sweep's loop index. An expression that is not real at every sweep value
   is left as it is, and lowering reports it (iIRToPython::badphase). Returns {rewritten sequence, array declarations}. A
   sequence with only numeric phases, or no sequence, is returned unchanged. *)
iResolveSweptPhases[sequenceSpec_List, sweepData_Association] := Module[
  {key = sweepData["Key"], vals = Lookup[sweepData, "Values", {}], angles, tables},
  angles = DeleteDuplicates @ Cases[sequenceSpec,
    HoldPattern[Rule["Phase", a_]] /; !NumericQ[N[a]] :> a, Infinity];
  tables = If[!StringQ[key] || !TrueQ[sweepData["IsCustom"]] || !ListQ[vals], {},
    MapIndexed[
      Function[{a, j},
        With[{fr = Mod[N[(a /. s_Symbol /; SymbolName[s] === key :> #)/(2 Pi)], 1] & /@ vals},
          If[MatchQ[fr, {__Real}],
            a -> iFrameTableRef[iSweepVarName[key] <> "_frame" <> If[j[[1]] > 1, ToString[j[[1]]], ""],
              iSweepVarName[key], fr, key, vals],
            Nothing]]],
      angles]];
  {Replace[sequenceSpec, Apply[(HoldPattern[Rule["Phase", #1]] :> Rule["Phase", #2]) &, tables, {1}], Infinity],
   iIRDeclareArray[#[[2, 1]], "fixed", #[[2, 3]]] & /@ tables}];
iResolveSweptPhases[sequenceSpec_, _] := {sequenceSpec, {}};

iLowerToIR[elementsData_Association, sweepData_Association, sequenceSpec0_,
          averages_Integer, sweep2D_,
          modesByElem_Association: <||>, thermCycles_Integer: 0,
          twpaPumps_Association: <||>] := Module[
  {sequenceSpec, phaseTableDecls,
   driveElems, readoutElems, dcElems,
   driveElem, drivePulse,
   readoutElemList, nReadouts,
   iVarNames, qVarNames, modeFor,
   sweepKey, declarations, streams, body, streamProcessing,
   header, avgVarExpr, innerBody, pumpPreamble},

  {sequenceSpec, phaseTableDecls} = iResolveSweptPhases[sequenceSpec0, sweepData];

  driveElems = Select[elementsData, #["Type"] === "Drive" &];
  readoutElems = Select[elementsData, #["Type"] === "Readout" &];
  dcElems = Select[elementsData, #["Type"] === "DC" &];

  driveElem = If[Length[driveElems] > 0, Keys[driveElems][[1]], None];

  drivePulse = If[driveElem =!= None,
    WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[driveElem, "drive"], None];

  (* Multiplexed stream naming: "I"/"Q" for single readout, "I_<elem>"/"Q_<elem>"
     for multiplexed. *)
  readoutElemList = Keys[readoutElems];
  nReadouts = Length[readoutElemList];
  If[nReadouts <= 1,
    iVarNames   = {"I"};
    qVarNames   = {"Q"},
    iVarNames   = ("I_" <> #) & /@ readoutElemList;
    qVarNames   = ("Q_" <> #) & /@ readoutElemList
  ];

  sweepKey = sweepData["Key"];

  (* Per-element mode lookup with a default-mode fallback. Used by every
     per-element helper below (declarations, measure-node body, stream-
     processing, save actions). *)
  modeFor[k_Integer] :=
    Lookup[modesByElem,
      If[1 <= k <= Length[readoutElemList], readoutElemList[[k]], None],
      <|"Mode" -> "DualDemodFull", "SaveAll" -> False|>];

  (* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Declarations \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
  declarations = Flatten @ {
    (* 1D sweep variable. A custom sweep declares an integer loop INDEX (the
       switch_/case_ selector), not a fixed value variable. *)
    If[sweepKey =!= None && sweepKey =!= "2D",
      iIRDeclare[iSweepVarName[sweepKey], iSweepVarTypePython[sweepData]],
      Nothing
    ],
    (* 2D sweep variables *)
    If[sweepKey === "2D",
      Module[{s1 = sweepData["Sweep1"], s2 = sweepData["Sweep2"]},
        {iIRDeclare[iSweepVarName[s1["Key"]], iSweepVarTypePython[s1]],
         iIRDeclare[iSweepVarName[s2["Key"]], iSweepVarTypePython[s2]]}
      ],
      Nothing
    ],
    (* Per-readout local variables (mode-aware: scalar fixed for DualDemodFull,
       sized fixed[] array for DualDemodSliced, none for RawADC). *)
    Table[iBuildElementVarDecls[modeFor[k], iVarNames[[k]], qVarNames[[k]]],
      {k, 1, nReadouts}],
    iIRDeclare["n", "int"],
    (* Tables of swept frame phases (iResolveSweptPhases). *)
    phaseTableDecls,
    (* `ind` is the index variable used by the SliceSave for_ loops that
       elementwise-save sized fixed[]/int[] arrays into their streams.
       Declared once when any readout element uses a mode whose save
       actions need indexed array access. *)
    If[AnyTrue[Range[nReadouts],
        MemberQ[{"DualDemodSliced", "DualDemodMovingWindow",
                  "DualDemodAccumulated", "TimeTagging"},
                modeFor[#]["Mode"]] &],
      iIRDeclare["ind", "int"], Nothing],
    (* Sequence-bound readout variables (active reset) *)
    If[sequenceSpec =!= None,
      Map[
        If[MatchQ[#, Rule["Readout", sym_Symbol]],
          iIRDeclare[ToString[#[[2]]], "fixed"],
          Nothing] &,
        sequenceSpec
      ],
      Nothing
    ],
    (* Nested ForEach loop variables (e.g. the CPMG strict-timing train).
       for_each_(var, [...]) requires var to be a declared QUA variable, so
       collect every ForEach symbol in the sequence (at any nesting depth)
       and declare it. Deduplicate by name. *)
    If[sequenceSpec =!= None,
      DeleteDuplicatesBy[
        Cases[sequenceSpec,
          Rule["ForEach", {v_Symbol, vals_List, _}] :>
            iIRDeclare[ToString[v],
              If[AllTrue[vals, IntegerQ], "int", "fixed"]],
          Infinity],
        #["Name"] &],
      Nothing
    ]
  };

  (* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Stream declarations (mode-aware: I_st/Q_st for demod modes,
     adc_<elem> declare_stream(adc_trace=True) for RawADC). \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
  streams = Flatten @ Table[
    iBuildElementStreamDecls[modeFor[k], iVarNames[[k]], qVarNames[[k]]],
    {k, 1, nReadouts}];

  (* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Inner body (sweep loops + element actions) \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
  innerBody = iLowerLoopBodyToIR[
    elementsData, sweepData, sequenceSpec, sweep2D,
    driveElem, readoutElemList, drivePulse, dcElems,
    iVarNames, qVarNames, modesByElem, thermCycles, Keys[twpaPumps]];

  (* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] TWPA pump preamble \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]
     A TWPA-served readout needs the parametric amplifier's pump tone on, so
     each pump element (sticky in the config) is retuned to its calibrated
     frequency and played once, before the averaging loop; the sticky hold
     keeps the tone up for the whole program. The update_frequency argument is
     emitted as `<pump Hz> - <port LO Hz>` so both calibrated numbers stay
     visible in the generated program. *)
  pumpPreamble = Flatten @ KeyValueMap[
    Function[{pumpElem, spec},
      {With[{pf = Lookup[spec, "PumpFrequency", None],
             lo = Lookup[spec, "UpconverterFrequency", None]},
         If[NumericQ[pf] && NumericQ[lo],
           iIRUpdateFrequency[pumpElem,
             ToString[Round[pf]] <> " - " <> ToString[Round[lo]]],
           Nothing]],
       With[{amp = Lookup[spec, "AmplitudeScale", None]},
         iIRPlay[Lookup[spec, "Operation", "pump"], pumpElem,
           If[NumericQ[amp], <|"AmpExpr" -> ToString @ CForm @ N[amp]|>, <||>]]]}],
    twpaPumps];

  (* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Averaging loop wraps the inner body \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
  avgVarExpr = "n < " <> ToString[averages];
  body = Join[pumpPreamble, {iIRFor["n", "0", avgVarExpr, "n + 1", innerBody]}];

  (* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Stream processing \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
  streamProcessing = iLowerStreamProcessingToIR[
    sweepKey, sweepData, iVarNames, qVarNames, nReadouts,
    modesByElem, readoutElemList];

  (* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Header metadata \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)
  header = <|
    "Averages" -> averages,
    "DriveElement" -> driveElem,
    "ReadoutElements" -> readoutElemList,
    "AllElements" -> Keys[elementsData],
    "DCElements" -> Keys[dcElems],
    "DrivePulse" -> drivePulse,
    "IVars" -> iVarNames,
    "QVars" -> qVarNames,
    "SweepKey" -> sweepKey,
    "SweepData" -> sweepData,
    "Sweep2D" -> sweep2D,
    "HasSequence" -> (sequenceSpec =!= None)
  |>;

  iIRProgram[header, declarations, streams, body, streamProcessing]
];


(* Lower the inner (sweep-scope) body: either nested 2D for_ loops, one 1D
   for_ loop, or no sweep (direct body). Matches iGeneratePython's structure
   in QUAProgram.wl lines 780-806. *)

iLowerLoopBodyToIR[elementsData_, sweepData_, sequenceSpec_, sweep2D_,
                   driveElem_, readoutElemList_, drivePulse_, dcElems_,
                   iVarNames_, qVarNames_,
                   modesByElem_Association: <||>, thermCycles_Integer: 0,
                   pumpElems_List: {}] := Module[
  {sweepKey = sweepData["Key"], sweep1, sweep2, actionBody,
   reset = iThermResetActions[thermCycles, readoutElemList, driveElem],
   shotSync},

  (* Per-shot pump re-reference. A TWPA pump element is sticky, but its held
     output survives only while the element remains referenced in the compiled
     schedule: with the preamble as its last reference, the pump thread ends a
     few tens of microseconds into the program and the parametric gain drops
     out. An argument-less align() at every shot boundary references every
     config element (the pump included), keeping the pump scheduled for the
     whole acquisition; a single post-preamble align is not sufficient
     (hardware-bisected on arbel, ClaudeNotes/verification/sqc-compare-2026-07-08).
     Pump-free programs emit nothing here and stay byte-identical. *)
  shotSync = If[pumpElems === {}, {}, {iIRAlign[{}]}];

  (* Per-shot frame reset. A sequence "Phase" rotates the drive element's frame,
     and QUA keeps that rotation across loop iterations, so without a reset each
     shot would start from the sum of all earlier shots' rotations. Every shot of
     a sequence with a Phase action therefore starts by returning the drive
     element's frame to zero. Sequences without Phase emit nothing here. *)
  shotSync = Join[shotSync,
    If[driveElem =!= None && sequenceSpec =!= None &&
       !FreeQ[sequenceSpec, HoldPattern[Rule["Phase", _]]],
      {iIRResetFrame[driveElem]}, {}]];

  Which[
    sweepKey === "2D",
      sweep1 = sweepData["Sweep1"];
      sweep2 = sweepData["Sweep2"];
      actionBody = Join[shotSync, iLowerActionBodyToIR[
        elementsData, sweep2["Key"], sequenceSpec,
        driveElem, readoutElemList, drivePulse, dcElems,
        iVarNames, qVarNames, sweep1["Key"], modesByElem], reset];
      {iIRForSweep[sweep1,
        {iIRForSweep[sweep2, actionBody]}]},

    sweepKey =!= None,
      actionBody = Join[shotSync, iLowerActionBodyToIR[
        elementsData, sweepKey, sequenceSpec,
        driveElem, readoutElemList, drivePulse, dcElems,
        iVarNames, qVarNames, None, modesByElem], reset];
      {iIRForSweep[sweepData, actionBody]},

    True,  (* No sweep -- direct body *)
      Join[shotSync, iLowerActionBodyToIR[
        elementsData, None, sequenceSpec,
        driveElem, readoutElemList, drivePulse, dcElems,
        iVarNames, qVarNames, None, modesByElem], reset]
  ]
];

(* Inter-shot passive reset: a wait on the readout element (or drive, if no
   readout) at the end of each shot, so the qubit relaxes between averaging
   iterations. Empty unless an opt-in "Thermalization" > 0 was requested, so
   default programs are byte-identical. thermCycles is in QUA clock cycles. *)
iThermResetActions[thermCycles_Integer, readoutElemList_List, driveElem_] :=
  If[thermCycles > 0,
    With[{elem = If[Length[readoutElemList] > 0, First[readoutElemList], driveElem]},
      If[elem === None, {},
        {iIRWait[ToString[thermCycles], elem, "thermalization reset"]}]],
    {}];
iThermResetActions[_, _, _] := {};


(* The Frequency-sweep retune action(s): apply the swept detuning variable to
   its target element via update_frequency, once per sweep iteration, before
   any play. The sweep variable holds a detuning around the target's
   configured IF (iFreqSweepExpr); the target is the drive element when
   present, else the readout element (the same resolution
   QUAProgram`iFrequencyTargetElement uses for the ::ifzero warning). Covers
   both a 1D Frequency sweep (sweepKey) and a 2D program whose OUTER axis is
   Frequency (outerSweepKey). Returns {} when no Frequency axis is active.
   Shared by the default action body and the sequence path, so a standard
   Frequency sweep is applied identically whichever body shape the program
   lowers to. *)
iFreqSweepRetuneActions[elementsData_, sweepKey_, outerSweepKey_,
                        driveElem_, readoutElem_] := Flatten @ {
  If[sweepKey === "Frequency" && driveElem =!= None,
    iIRUpdateFrequency[driveElem,
      iFreqSweepExpr[Lookup[elementsData[driveElem], "IF", 0]]],
    Nothing],
  If[sweepKey === "Frequency" && driveElem === None && readoutElem =!= None,
    iIRUpdateFrequency[readoutElem,
      iFreqSweepExpr[Lookup[elementsData[readoutElem], "IF", 0]]],
    Nothing],
  If[outerSweepKey === "Frequency",
    With[{target = If[driveElem =!= None, driveElem, readoutElem]},
      If[target =!= None,
        iIRUpdateFrequency[target,
          iFreqSweepExpr[Lookup[elementsData[target], "IF", 0]]],
        Nothing]],
    Nothing]
};


(* Lower the deepest body of actions: frequency update, flux settling, drive
   pulses, align, measures, saves, DC reset. Mirrors iGenerateBody in
   QUAProgram.wl lines 937-1083 exactly. *)

iLowerActionBodyToIR[elementsData_, sweepKey_, sequenceSpec_,
                     driveElem_, readoutElemList_, drivePulse_, dcElems_,
                     iVarNames_List, qVarNames_List, outerSweepKey_,
                     modesByElem_Association: <||>] := Module[
  {allElems = Keys[elementsData],
   readoutElem = If[Length[readoutElemList] > 0, First[readoutElemList], None],
   nRO = Length[readoutElemList], modeFor},

  modeFor[k_Integer] :=
    Lookup[modesByElem,
      If[1 <= k <= Length[readoutElemList], readoutElemList[[k]], None],
      <|"Mode" -> "DualDemodFull", "SaveAll" -> False|>];

  If[sequenceSpec =!= None,
    (* Sequence body. A standard Frequency sweep applies to the sequence path
       exactly as it does to the default body: retune first, then the user's
       actions, so every play in the sequence sees the swept frequency. *)
    Join[
      iFreqSweepRetuneActions[elementsData, sweepKey, outerSweepKey,
        driveElem, readoutElem],
      iLowerSequenceToIR[
        sequenceSpec, elementsData, driveElem, readoutElem,
        drivePulse, sweepKey]]
    ,
    Flatten @ {
      (* Pre-drive: update_frequency for a Frequency sweep axis. The sweep is a
         detuning around the target element's configured IF (iFreqSweepExpr). *)
      iFreqSweepRetuneActions[elementsData, sweepKey, outerSweepKey,
        driveElem, readoutElem],

      (* DC offset + settling wait for Flux sweep *)
      If[sweepKey === "Flux",
        {Map[
          iIRSetDCOffset[#, "single", iSweepVarName["Flux"]] &,
          Keys[dcElems]],
         iIRWait["25", None, "100 ns settling"]},
        Nothing],

      (* Drive pulse(s) + wait(s) *)
      Module[{driveSeq = If[driveElem =!= None,
               Lookup[elementsData[driveElem], "DriveSequence", None], None]},
        If[driveSeq =!= None && sweepKey === "Wait" && drivePulse =!= None,
          (* Multi-play sequence: play, wait, play, ... (Ramsey / Echo shape).
             Vocabulary (per-item):
               "Wait"              -> wait(tau, elem)
               "HalfWait"          -> wait(tau >> 1, elem)     (HahnEcho half)
               {<anything>, amp}   -> play(pulse * amp(amp))   (HahnEcho \[Pi] ~~ \[Pi]/2 * 2)
               <anything else>     -> play(pulse)
             The first element of a pair is only used to preserve a shape
             reference; QUALink emits the stored drivePulse regardless, since
             we're in the single-pulse-per-element model. *)
          Map[
            Which[
              StringQ[#] && # === "Wait",
                iIRWait[iSweepVarName["Wait"], driveElem, None],
              StringQ[#] && # === "HalfWait",
                iIRWait[iSweepVarName["Wait"] <> " >> 1", driveElem, None],
              MatchQ[#, {_, _?NumericQ}],
                iIRPlay[drivePulse, driveElem,
                  <|"AmpExpr" -> ToString[N[#[[2]]]]|>],
              True,
                iIRPlay[drivePulse, driveElem]] &,
            driveSeq]
          ,
          (* Default: single play (+ optional wait). Amplitude / Duration may
             come from EITHER the inner sweepKey or the outer (2D) axis, and a
             2D Amplitude\:05c4uration sweep applies both at once. *)
          {
            If[driveElem =!= None && drivePulse =!= None,
              With[{
                ampActive = (sweepKey === "Amplitude" ||
                             outerSweepKey === "Amplitude"),
                durActive = (sweepKey === "Duration" ||
                             outerSweepKey === "Duration"),
                (* The custom (parametric) sweep axis, if any. Its loop variable
                   is the integer index into this element's variant pulses. *)
                customKey = Which[
                  WolframQuantumComputation`QUALink`Inference`iIsCustomSweep[sweepKey],
                    sweepKey,
                  WolframQuantumComputation`QUALink`Inference`iIsCustomSweep[outerSweepKey],
                    outerSweepKey,
                  True, None],
                variantPulses = Lookup[elementsData[driveElem], "PulseNames", {}]},
                If[customKey =!= None && Length[variantPulses] > 1,
                  (* Custom parametric sweep: switch_/case_ on the loop index
                     selects the precompiled variant pulse for this sweep value.
                     amp()/duration= do not apply -- the parameter is baked into
                     the variant waveform's shape. *)
                  iIRSwitchPlay[iSweepVarName[customKey], driveElem, variantPulses],
                  iIRPlay[drivePulse, driveElem, Association[
                    If[ampActive,
                      "AmpExpr" -> iSweepVarName["Amplitude"], Nothing],
                    If[durActive,
                      "DurationExpr" -> iSweepVarName["Duration"], Nothing]]]]],
              Nothing],
            If[sweepKey === "Wait",
              iIRWait[iSweepVarName["Wait"],
                      If[driveElem =!= None, driveElem, readoutElem], None],
              Nothing]
          }
        ]
      ],

      (* Align *)
      If[Length[allElems] > 1,
        iIRAlign[allElems],
        Nothing],

      (* Measure -- one per readout element, mode-dispatched. *)
      If[nRO >= 1,
        Flatten @ Table[
          Module[{elem = readoutElemList[[k]],
                  pulse = WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[
                    readoutElemList[[k]], "readout"],
                  iV = iVarNames[[k]], qV = qVarNames[[k]],
                  backend},
            backend = iReadoutFEMKind[elementsData, elem];
            iBuildMeasureNode[modeFor[k], pulse, elem, iV, qV, backend]],
          {k, 1, nRO}],
        Nothing],

      (* Save into per-element streams (skipped for RawADC, which writes
         directly into its declare_stream(adc_trace=True) handle). *)
      Flatten @ Table[
        iBuildElementSaveActions[modeFor[k], iVarNames[[k]], qVarNames[[k]]],
        {k, 1, nRO}],

      (* DC reset after Flux sweep (non-sticky; see QUAProgram.wl:1070-1079) *)
      If[sweepKey === "Flux",
        Map[iIRSetDCOffset[#, "single", "0.0"] &, Keys[dcElems]],
        Nothing]
    }
  ]
];


(* Lower a parsed-sequence action list (from iParseSequence) to IR actions.
   Mirrors iGenerateSequenceBody in QUAProgram.wl lines 1091-1201. *)

iLowerSequenceToIR[sequenceSpec_List, elementsData_, driveElem_, readoutElem_,
                   drivePulse_, sweepKey_] := Module[
  {allElems, readoutPulse, backend, lowerOne, lowerSeq},

  allElems = Keys[elementsData];
  readoutPulse = If[readoutElem =!= None,
    WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[readoutElem, "readout"], None];
  backend = If[readoutElem =!= None,
               iReadoutFEMKind[elementsData, readoutElem], "LFFEM"];

  (* lowerSeq parses + lowers a (possibly nested) sequence spec; lowerOne
     lowers one parsed action. They are mutually recursive so StrictTiming /
     ForEach bodies lower to real IR instead of a `pass` placeholder. *)
  lowerSeq[spec_List] :=
    Flatten[lowerOne /@ WolframQuantumComputation`QUALink`Inference`iParseSequence[spec]];
  lowerSeq[spec_] := lowerOne[WolframQuantumComputation`QUALink`Inference`iParseSequenceItem[spec]];

  lowerOne[action_] :=
    Switch[action["Action"],
      "MeasureBind",
        If[readoutElem =!= None && readoutPulse =!= None,
          {iIRAlign[allElems],
           iIRMeasure[readoutPulse, readoutElem, None, {
             iIRDualDemodFull["cos", "sin", ToString[action["Symbol"]], backend],
             iIRDualDemodFull["minus_sin", "cos", "Q", backend]
           }]},
          Nothing],

      "Measure",
        If[readoutElem =!= None && readoutPulse =!= None,
          {iIRAlign[allElems],
           iIRMeasure[readoutPulse, readoutElem, None, {
             iIRDualDemodFull["cos", "sin", "I", backend],
             iIRDualDemodFull["minus_sin", "cos", "Q", backend]
           }],
           iIRSave["I", "I_st"],
           iIRSave["Q", "Q_st"]},
          Nothing],

      "If",
        With[{inner = lowerSeq[
                If[ListQ[action["Then"]], action["Then"], {action["Then"]}]]},
          iIRIfScope[iConditionToPython[action["Condition"]],
            If[inner === {}, {iIRPass["if body"]}, inner]]],

      "IfElse",
        With[{thenInner = lowerSeq[
                If[ListQ[action["Then"]], action["Then"], {action["Then"]}]],
              elseInner = lowerSeq[
                If[ListQ[action["Else"]], action["Else"], {action["Else"]}]]},
          iIRIfElseScope[iConditionToPython[action["Condition"]],
            If[thenInner === {}, {iIRPass["if body"]}, thenInner],
            If[elseInner === {}, {iIRPass["else body"]}, elseInner]]],

      "Wait",
        If[sweepKey === "Wait",
          iIRWait[iSweepVarName["Wait"],
                  If[driveElem =!= None, driveElem, readoutElem], None],
          iIRWait[ToString[Ceiling[action["Duration"] / 4]], None, None]],

      "Phase",
        With[{angle = action["Angle"]},
          Which[
            (* a fixed angle, in units of 2 Pi reduced to [0, 1) since a frame
               rotation is periodic; CForm keeps it one valid Python literal *)
            NumericQ[N[angle]] && Im[N[angle]] == 0,
              iIRFrameRotation2Pi[ToString[CForm[Mod[N[angle / (2 Pi)], 1]]], driveElem],
            (* swept angle: index the table iResolveSweptPhases declared *)
            MatchQ[angle, iFrameTableRef[_String, _String, _List, _String, _List]],
              iIRFrameRotation2Pi[angle[[1]] <> "[" <> angle[[2]] <> "]", driveElem,
                <|"SweepKey" -> angle[[4]], "Values" -> angle[[5]], "Fractions" -> angle[[3]]|>],
            True,
              (Message[iIRToPython::badphase, angle]; iIRPass["unresolved phase"])]],

      "Play",
        Which[
          (* Element-addressed play ("Play" -> "<elem>"): play that element's
             OWN first pulse, on any element type (xy drive, z flux, ...). This
             lifts the single-driveElem assumption -- a native cz plays its flux
             trajectory on the z line this way. *)
          KeyExistsQ[action, "Element"],
            With[{elem = action["Element"],
                  pname = First[
                    Lookup[Lookup[elementsData, action["Element"], <||>],
                           "PulseNames", {}], None]},
              If[pname === None,
                (Message[iIRToPython::badseqaction,
                   "Play -> \"" <> ToString[elem] <>
                     "\" (element has no playable pulse)"];
                 Nothing),
                iIRPlay[pname, elem]]],
          (* Bare-item play: the single-drive shorthand. *)
          driveElem =!= None,
            Which[
              sweepKey === "Amplitude",
                iIRPlay[drivePulse, driveElem, <|
                  "AmpExpr" -> iSweepVarName["Amplitude"]|>],
              True,
                iIRPlay[drivePulse, driveElem]
            ],
          True, Nothing
        ],

      "Align",
        iIRAlign[
          If[KeyExistsQ[action, "Elements"], action["Elements"], allElems]],

      "StrictTiming",
        With[{inner = lowerSeq[action["Body"]]},
          iIRStrictTimingScope[
            If[inner === {}, {iIRPass["strict timing body"]}, inner]]],

      "ForEach",
        iIRForEachScope[ToString[action["Var"]],
          ToString /@ action["Values"],
          lowerSeq[action["Body"]]],

      "Chirp",
        If[driveElem =!= None,
          iIRPlayChirp[drivePulse, driveElem,
            action["Params"][[1]], "Hz/nsec"],
          Nothing],

      "While",
        With[{inner = lowerSeq[action["Body"]]},
          iIRWhileScope[iConditionToPython[action["Condition"]],
            If[inner === {}, {iIRPass["while body"]}, inner]]],

      _,
        Message[iIRToPython::badseqaction, action["Action"]];
        iIRRaw["# Unknown sequence action: " <> ToString[action["Action"]]]
    ];

  lowerSeq[sequenceSpec]
];


(* Build the `with stream_processing(): ...` block.

   The buffer prefix is uniform per sweep shape:
     2D:                buffer(s2).buffer(s1)
     1D, multi-point:   buffer(nPoints)
     1D, single-point:  (no buffer)

   The trailing reduction is per-element-mode:
     mode["SaveAll"] == False:   .average().save(name)    (FPGA-averaged scalar)
     mode["SaveAll"] == True:    .save_all(name)          (every shot preserved)

   With an empty modesByElem every element defaults to SaveAll -> False,
   which produces the averaged-scalar pipeline. *)

iLowerStreamProcessingToIR[sweepKey_, sweepData_, iVarNames_List,
                           qVarNames_List, nReadouts_Integer,
                           modesByElem_Association: <||>,
                           readoutElemList_List: {}] := Module[
  {sweepBufferOps, modeFor, backendFor},

  modeFor[k_Integer] :=
    Lookup[modesByElem,
      If[1 <= k <= Length[readoutElemList], readoutElemList[[k]], None],
      <|"Mode" -> "DualDemodFull", "SaveAll" -> False|>];

  (* MW-FEM vs OPX+ backend -- only RawADC pipelines care, but pre-compute
     here once per element. Inferred from the per-element mode StreamName:
     RawADC modes carry an "adc_<elem>" stream-name; for those we'd need
     the backend to choose .real()/.image() vs single channel. The Sliced
     and Full modes do not consult backend at the pipeline level. *)
  backendFor[k_Integer] :=
    With[{m = modeFor[k]},
      Which[
        m["Mode"] === "RawADC" && StringContainsQ[
            Lookup[m, "StreamName", ""], "adc_"],
          "MWFEM",            (* default to MW-FEM for raw ADC *)
        True, "LFFEM"]];

  sweepBufferOps = Which[
    sweepKey === "2D",
      With[{s1 = sweepData["Sweep1"], s2 = sweepData["Sweep2"]},
        {iIRBufferOp[s2["Points"]], iIRBufferOp[s1["Points"]]}],
    True,
      With[{nPoints = sweepData["Points"]},
        If[nPoints > 1, {iIRBufferOp[nPoints]}, {}]]
  ];

  Flatten @ Table[
    iBuildElementStreamPipelines[
      modeFor[k], iVarNames[[k]], qVarNames[[k]],
      If[1 <= k <= Length[readoutElemList], readoutElemList[[k]], ""],
      backendFor[k], sweepBufferOps],
    {k, 1, nReadouts}]
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Emission:   IR  ->  Python text                                            *)
(*                                                                            *)
(*  Per-opcode iEmit* functions. When QM changes a DSL signature we update    *)
(*  ONE function; there is no string-concat call site elsewhere in the Kernel *)
(*  that has to be kept in sync.                                              *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

$indentStep = "    ";   (* 4 spaces per level *)

iIndent[n_Integer] := StringRepeat[$indentStep, n];


(* Top-level entry. Produces the same string that iGeneratePython used to. *)

iIRToPython[ir_Association] := Module[
  {ind1, bodyLines, pipelineLines,
   missing = Complement[
     {"Body", "Declarations", "Streams", "StreamProcessing"},
     Keys[ir]]},

  If[missing =!= {},
    Message[iIRToPython::badir, missing];
    Return[Failure["BadIR", <|
      "MessageTemplate" :> iIRToPython::badir,
      "MessageParameters" -> {missing},
      "Missing" -> missing|>]]];

  ind1 = iIndent[1];
  bodyLines = Flatten @ Map[iEmitAction[#, 1] &, ir["Body"]];
  pipelineLines = Flatten @ Map[iEmitStreamPipeline[#, 2] &,
                                ir["StreamProcessing"]];

  StringRiffle[
    Flatten @ {
      "with program() as prog:",
      (ind1 <> iEmitDeclaration[#]) & /@ ir["Declarations"],
      (ind1 <> iEmitDeclaration[#]) & /@ ir["Streams"],
      "",
      bodyLines,
      "",
      ind1 <> "with stream_processing():",
      pipelineLines
    },
    "\n"
  ]
];


(* --- Declarations --- *)

iEmitDeclaration[<|"Head" -> "Declare", "Name" -> name_,
                   "Type" -> type_|>] :=
  name <> " = declare(" <> type <> ")";

(* Sized fixed[] arrays: declare(fixed, size=N). Used by DualDemodSliced
   to allocate a per-shot result array large enough to hold one demod
   scalar per time slice. *)
iEmitDeclaration[<|"Head" -> "Declare", "Name" -> name_,
                   "Type" -> type_, "Size" -> size_Integer|>] :=
  name <> " = declare(" <> type <> ", size=" <> ToString[size] <> ")";

(* Initialised arrays: declare(type, value=[...]). Used for swept frame-phase
   tables. *)
iEmitDeclaration[<|"Head" -> "Declare", "Name" -> name_,
                   "Type" -> type_, "Values" -> values_List|>] :=
  name <> " = declare(" <> type <> ", value=[" <>
    StringRiffle[ToString[CForm[N[#]]] & /@ values, ", "] <> "])";

iEmitDeclaration[<|"Head" -> "DeclareStream", "Name" -> name_|>] :=
  name <> " = declare_stream()";

(* ADC streams: declare_stream(adc_trace=True) is the QM idiom for raw
   ADC capture. Used by RawADC mode. *)
iEmitDeclaration[<|"Head" -> "DeclareStream", "Name" -> name_,
                   "AdcTrace" -> True|>] :=
  name <> " = declare_stream(adc_trace=True)";

iEmitDeclaration[decl_Association] := (
  Message[iIRToPython::baddecl, Lookup[decl, "Head", Missing[]]];
  "# unsupported declaration: " <> ToString[Lookup[decl, "Head", "?"]]
);


(* --- Action dispatch ---
   Each emitter returns a list of lines (possibly nested for structural
   actions). The caller flattens. *)

(* Structural: For -- used for the averaging loop. *)
iEmitAction[action:<|"Head" -> "For", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  Flatten @ {
    ind <> "with for_(" <> action["Var"] <> ", " <>
      action["Start"] <> ", " <> action["EndExpr"] <> ", " <>
      action["StepExpr"] <> "):",
    Map[iEmitAction[#, depth + 1] &, action["Body"]]
  }
];

(* Structural: ForSweep -- uses iForLoopHeader for byte-for-byte parity. *)
iEmitAction[action:<|"Head" -> "ForSweep", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  Flatten @ {
    ind <> iForLoopHeader[action["SweepData"]],
    Map[iEmitAction[#, depth + 1] &, action["Body"]]
  }
];

iEmitAction[action:<|"Head" -> "IfScope", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  Flatten @ {
    ind <> "with if_(" <> action["ConditionExpr"] <> "):",
    Map[iEmitAction[#, depth + 1] &, action["Body"]]
  }
];

iEmitAction[action:<|"Head" -> "IfElseScope", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  Flatten @ {
    ind <> "with if_(" <> action["ConditionExpr"] <> "):",
    Map[iEmitAction[#, depth + 1] &, action["Body"]],
    ind <> "with else_():",
    Map[iEmitAction[#, depth + 1] &, action["ElseBody"]]
  }
];

iEmitAction[action:<|"Head" -> "StrictTimingScope", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  Flatten @ {
    ind <> "with strict_timing_():",
    Map[iEmitAction[#, depth + 1] &, action["Body"]]
  }
];

iEmitAction[action:<|"Head" -> "ForEachScope", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  Flatten @ {
    ind <> "with for_each_(" <> action["Var"] <> ", [" <>
      StringRiffle[action["ValueStrings"], ", "] <> "]):",
    Map[iEmitAction[#, depth + 1] &, action["Body"]]
  }
];

iEmitAction[action:<|"Head" -> "WhileScope", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  Flatten @ {
    ind <> "with while_(" <> action["ConditionExpr"] <> "):",
    Map[iEmitAction[#, depth + 1] &, action["Body"]]
  }
];

(* --- Leaves --- *)

iEmitAction[action:<|"Head" -> "Play", ___|>, depth_Integer] :=
  With[{ind = iIndent[depth], pulse = action["Pulse"], elem = action["Element"],
        amp = action["AmpExpr"], dur = action["DurationExpr"]},
  With[{
    (* amp() scaling and duration= are independent; a 2D Amplitude-by-Duration
       sweep applies both. *)
    pulseExpr = If[amp =!= None,
      "\"" <> pulse <> "\" * amp(" <> amp <> ")",
      "\"" <> pulse <> "\""],
    durArg = If[dur =!= None, ", duration=" <> dur, ""]},
    {ind <> "play(" <> pulseExpr <> ", \"" <> elem <> "\"" <> durArg <> ")"}
  ]
];

iEmitAction[action:<|"Head" -> "SwitchPlay", ___|>, depth_Integer] :=
  With[{ind = iIndent[depth], indCase = iIndent[depth + 1],
        indBody = iIndent[depth + 2],
        idx = action["IndexVar"], elem = action["Element"]},
    Flatten @ {
      ind <> "with switch_(" <> idx <> "):",
      MapIndexed[
        With[{caseNum = ToString[First[#2] - 1], pulse = #1},
          {indCase <> "with case_(" <> caseNum <> "):",
           indBody <> "play(\"" <> pulse <> "\", \"" <> elem <> "\")"}] &,
        action["Pulses"]]
    }
  ];

iEmitAction[action:<|"Head" -> "PlayChirp", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "play(\"" <> action["Pulse"] <> "\", \"" <> action["Element"] <>
   "\", chirp=(" <> ToString[action["Rate"]] <> ", \"" <>
   action["Unit"] <> "\"))"}
];

iEmitAction[action:<|"Head" -> "Wait", ___|>, depth_Integer] :=
  With[{ind = iIndent[depth], dur = action["DurationExpr"],
        elem = action["Element"], comment = action["Comment"]},
  With[{base = If[elem === None,
                  ind <> "wait(" <> dur <> ")",
                  ind <> "wait(" <> dur <> ", \"" <> elem <> "\")"]},
    {If[comment === None, base, base <> "  # " <> comment]}
  ]];

(* An empty element list emits the argument-less align(), which in QUA
   synchronizes every element in the config. *)
iEmitAction[action:<|"Head" -> "Align", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "align(" <>
    StringRiffle[("\"" <> # <> "\"") & /@ action["Elements"], ", "] <> ")"}
];

iEmitAction[action:<|"Head" -> "UpdateFrequency", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "update_frequency(\"" <> action["Element"] <> "\", " <>
   action["FrequencyExpr"] <> ")"}
];

iEmitAction[action:<|"Head" -> "SetDCOffset", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "set_dc_offset(\"" <> action["Element"] <> "\", \"" <>
   action["Port"] <> "\", " <> action["ValueExpr"] <> ")"}
];

iEmitAction[action:<|"Head" -> "FrameRotation2Pi", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "frame_rotation_2pi(" <> action["AngleExpr"] <> ", \"" <>
   action["Element"] <> "\")"}
];

iEmitAction[action:<|"Head" -> "ResetFrame", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "reset_frame(\"" <> action["Element"] <> "\")"}
];

iEmitAction[action:<|"Head" -> "Save", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "save(" <> action["Source"] <> ", " <> action["Stream"] <> ")"}
];

iEmitAction[action:<|"Head" -> "SliceSave", ___|>, depth_Integer] :=
  With[{ind = iIndent[depth], indInner = iIndent[depth + 1],
        src = action["Source"], stream = action["Stream"],
        idx = action["IndexVar"], n = ToString[action["Size"]]},
    {ind <> "with for_(" <> idx <> ", 0, " <> idx <> " < " <> n <>
       ", " <> idx <> " + 1):",
     indInner <> "save(" <> src <> "[" <> idx <> "], " <> stream <> ")"}
  ];

iEmitAction[action:<|"Head" -> "Pass", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> "pass  # " <> action["Comment"]}
];

iEmitAction[action:<|"Head" -> "Raw", ___|>, depth_Integer] := With[{ind = iIndent[depth]},
  {ind <> action["Line"]}
];

(* Measure has two emission shapes:
     - With one or more demod/integration processes: opening line, then N
       process lines (each comma-terminated except the last, which closes
       the outer paren).
     - With an empty processes list (RawADC mode -- measure(...) just
       captures into a raw ADC stream): one-line emission that closes the
       paren immediately after the rawStream argument. *)
iEmitAction[action:<|"Head" -> "Measure", ___|>, depth_Integer] :=
  With[{ind = iIndent[depth], indInner = iIndent[depth + 1],
        pulse = action["Pulse"], elem = action["Element"],
        rawStr = action["RawStream"], procs = action["Processes"]},
  With[{rawArg = If[rawStr === None, "None", "\"" <> ToString[rawStr] <> "\""],
        n = Length[procs]},
    If[n === 0,
      (* RawADC path: no demod arguments, close on the opening line. *)
      {ind <> "measure(\"" <> pulse <> "\", \"" <> elem <> "\", " <>
        rawArg <> ")"},
      (* Standard path: trailing comma after rawArg, multi-line processes. *)
      With[{procLines = Table[
              With[{pLine = iEmitMeasureProcess[procs[[k]]]},
                If[k < n,
                  indInner <> pLine <> ",",
                  indInner <> pLine <> ")"]
              ],
              {k, 1, n}]},
        Flatten @ {
          ind <> "measure(\"" <> pulse <> "\", \"" <> elem <> "\", " <>
            rawArg <> ",",
          procLines
        }
      ]
    ]
  ]];

iEmitAction[action_Association, depth_Integer] := With[{ind = iIndent[depth]},
  Message[iIRToPython::badaction, Lookup[action, "Head", Missing[]]];
  {ind <> "# unsupported action: " <> ToString[Lookup[action, "Head", "?"]]}
];


(* --- Measure process emitters (per Kind + Backend) ---
   Single responsibility per function. When QM renames a process, change
   the matching function here; nothing else in the Kernel needs to move.

   Use KeyValuePattern (not literal Association syntax) for key-based
   matching -- literal <|k -> v, ___|> in a pattern is positional in WL. *)

iEmitMeasureProcess[proc_?AssociationQ] := iEmitMeasureProcessDispatch[
  Lookup[proc, "Kind", None], Lookup[proc, "FEMKind", None], proc];

iEmitMeasureProcessDispatch["DualDemodFull", "LFFEM", proc_] :=
  "dual_demod.full(\"" <> proc["Weight1"] <> "\", \"out1\", \"" <>
    proc["Weight2"] <> "\", \"out2\", " <> proc["Target"] <> ")";

iEmitMeasureProcessDispatch["DualDemodFull", "MWFEM", proc_] :=
  "dual_demod.full(\"" <> proc["Weight1"] <> "\", \"" <>
    proc["Weight2"] <> "\", " <> proc["Target"] <> ")";

(* qm-qua's dual_demod.sliced raises NotImplementedError ("currently not
   supported in QUA"). Sliced demod must therefore be emitted as two
   *single* demod.sliced calls, one per quadrature.

   Signature: demod.sliced(integration_weight, target_array, chunk_size, output)
   The OPX+ form needs the output port name; the MW-FEM form omits it
   (the same out1/out2 simplification as the DualDemodFull pair). *)
iEmitMeasureProcessDispatch["DemodSliced", "LFFEM", proc_] :=
  "demod.sliced(\"" <> proc["Weight1"] <> "\", " <> proc["Target"] <>
    ", " <> ToString[proc["ChunkSize"]] <> ", \"" <> proc["Output"] <> "\")";

iEmitMeasureProcessDispatch["DemodSliced", "MWFEM", proc_] :=
  "demod.sliced(\"" <> proc["Weight1"] <> "\", " <> proc["Target"] <>
    ", " <> ToString[proc["ChunkSize"]] <> ")";

(* demod.moving_window(weight, target, samples_per_chunk, chunks_per_window, output) *)
iEmitMeasureProcessDispatch["DemodMovingWindow", "LFFEM", proc_] :=
  "demod.moving_window(\"" <> proc["Weight1"] <> "\", " <> proc["Target"] <>
    ", " <> ToString[proc["ChunkSize"]] <> ", " <>
    ToString[proc["WindowChunks"]] <> ", \"" <> proc["Output"] <> "\")";

iEmitMeasureProcessDispatch["DemodMovingWindow", "MWFEM", proc_] :=
  "demod.moving_window(\"" <> proc["Weight1"] <> "\", " <> proc["Target"] <>
    ", " <> ToString[proc["ChunkSize"]] <> ", " <>
    ToString[proc["WindowChunks"]] <> ")";

(* demod.accumulated(weight, target, samples_per_chunk, output) *)
iEmitMeasureProcessDispatch["DemodAccumulated", "LFFEM", proc_] :=
  "demod.accumulated(\"" <> proc["Weight1"] <> "\", " <> proc["Target"] <>
    ", " <> ToString[proc["ChunkSize"]] <> ", \"" <> proc["Output"] <> "\")";

iEmitMeasureProcessDispatch["DemodAccumulated", "MWFEM", proc_] :=
  "demod.accumulated(\"" <> proc["Weight1"] <> "\", " <> proc["Target"] <>
    ", " <> ToString[proc["ChunkSize"]] <> ")";

(* time_tagging.analog(target, max_time, counts) -- TimeTagging is
   backend-agnostic; the qm-qua API is identical on OPX+ and MW-FEM. *)
iEmitMeasureProcessDispatch["TimeTagging", _, proc_] :=
  "time_tagging." <> If[TrueQ[proc["HighRes"]], "high_res", "analog"] <>
    "(" <> proc["TargetTimes"] <> ", " <> ToString[proc["MaxTime"]] <>
    ", " <> proc["Counts"] <> ")";

iEmitMeasureProcessDispatch[kind_, backend_, _] := (
  Message[iIRToPython::badproc, kind, backend];
  "<unsupported_measure_process " <> ToString[kind] <> "/" <>
    ToString[backend] <> ">"
);


(* --- Stream processing pipelines --- *)

iEmitStreamPipeline[pipe:<|"Head" -> "StreamPipeline", ___|>, depth_Integer] :=
  With[{ind = iIndent[depth],
        opChain = StringJoin[iEmitStreamOp /@ pipe["Ops"]]},
    {ind <> pipe["Source"] <> opChain}
  ];

iEmitStreamOp[<|"Op" -> "Buffer", "N" -> n_|>] :=
  ".buffer(" <> ToString[n] <> ")";
iEmitStreamOp[<|"Op" -> "Average"|>] := ".average()";
iEmitStreamOp[<|"Op" -> "Save", "Name" -> name_|>] :=
  ".save(\"" <> name <> "\")";
iEmitStreamOp[<|"Op" -> "SaveAll", "Name" -> name_|>] :=
  ".save_all(\"" <> name <> "\")";

(* ADC stream channel selectors (.input1() / .input2()) -- pick which
   analog-input port to read from. Required on every raw-ADC stream-
   processing pipeline; must precede subsequent ops. *)
iEmitStreamOp[<|"Op" -> "Input1"|>] := ".input1()";
iEmitStreamOp[<|"Op" -> "Input2"|>] := ".input2()";

(* Complex-stream splitters used by MW-FEM raw ADC: the analog input
   port returns each sample as `I + jQ`, and .real()/.image() peel off
   the quadratures into separate real-valued sub-streams. On LF-FEM the
   raw stream is already scalar and these ops are not emitted. *)
iEmitStreamOp[<|"Op" -> "Real"|>]  := ".real()";
iEmitStreamOp[<|"Op" -> "Image"|>] := ".image()";

iEmitStreamOp[op_] := (
  Message[iIRToPython::badop, op];
  ".<unsupported_op>"
);


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Emission:   IR   ->   Timeline action records                              *)
(*                                                                            *)
(*  The timeline consumed by QUAControllerSimulate's waveform renderer is a FLAT,       *)
(*  ordered list of action records keyed by "Action". This is the same shape  *)
(*  the deprecated iParseTimeline regex path produced from emitted Python --   *)
(*  we just source it from the IR instead of from string-matching.            *)
(*                                                                            *)
(*  When QM or the IR itself evolves, one iActionToTimeline clause changes;   *)
(*  the renderer (iProcessOp in QUAControllerSimulate) does not have to move.           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iIRToTimeline[ir_Association] := Module[
  {header, driveElem, readoutElem, dcElems, fallbackDC,
   missing = Complement[{"Header", "Body"}, Keys[ir]]},

  If[missing =!= {},
    Message[iIRToTimeline::badir, missing];
    Return[Failure["BadIR", <|
      "MessageTemplate" :> iIRToTimeline::badir,
      "MessageParameters" -> {missing},
      "Missing" -> missing|>]]];

  header = ir["Header"];
  driveElem = Lookup[header, "DriveElement", None];
  readoutElem = If[Length[Lookup[header, "ReadoutElements", {}]] > 0,
    First[header["ReadoutElements"]], None];
  dcElems = Lookup[header, "DCElements", {}];
  fallbackDC = If[Length[dcElems] > 0, First[dcElems], driveElem];

  Flatten[iActionToTimeline[#, driveElem, readoutElem, fallbackDC] & /@
          ir["Body"]]
];

(* --- Structural nodes: descend into body, emit nothing at the scope itself
       for the plain averaging / sweep loops (same as regex behaviour: the
       regex never captured `with for_(...)`). ForSweep DOES emit a ForEach
       marker when it lowers to `for_each_` (single-point / explicit list
       sweeps), preserving parity with the regex which DID capture those. *)

iActionToTimeline[action:<|"Head" -> "For", ___|>, drv_, ro_, dc_] :=
  Flatten[iActionToTimeline[#, drv, ro, dc] & /@ action["Body"]];

iActionToTimeline[action:<|"Head" -> "ForSweep", ___|>, drv_, ro_, dc_] :=
  Module[{sweepData = action["SweepData"], usesForEach, bodyTimeline},
    usesForEach = (sweepData["Step"] == 0) ||
                  (Length[sweepData["Values"]] <= 1) ||
                  (! iUniformSweepQ[sweepData["Values"]]);
    bodyTimeline = Flatten[iActionToTimeline[#, drv, ro, dc] & /@
                           action["Body"]];
    If[usesForEach,
      Prepend[bodyTimeline,
        <|"Action" -> "ForEach",
          "ContentExpr" -> iSweepVarName[sweepData["Key"]] <> ", [" <>
            StringRiffle[ToString /@ sweepData["Values"], ", "] <> "]"|>],
      bodyTimeline
    ]
  ];

iActionToTimeline[action:<|"Head" -> "IfScope", ___|>, drv_, ro_, dc_] :=
  Flatten @ {
    <|"Action" -> "If", "ConditionExpr" -> action["ConditionExpr"]|>,
    iActionToTimeline[#, drv, ro, dc] & /@ action["Body"]
  };

iActionToTimeline[action:<|"Head" -> "IfElseScope", ___|>, drv_, ro_, dc_] :=
  Flatten @ {
    <|"Action" -> "If", "ConditionExpr" -> action["ConditionExpr"]|>,
    iActionToTimeline[#, drv, ro, dc] & /@ action["Body"],
    <|"Action" -> "Else"|>,
    iActionToTimeline[#, drv, ro, dc] & /@ action["ElseBody"]
  };

iActionToTimeline[action:<|"Head" -> "StrictTimingScope", ___|>, drv_, ro_, dc_] :=
  Flatten @ {
    <|"Action" -> "StrictTiming", "Element" -> drv|>,
    iActionToTimeline[#, drv, ro, dc] & /@ action["Body"]
  };

iActionToTimeline[action:<|"Head" -> "ForEachScope", ___|>, drv_, ro_, dc_] :=
  Flatten @ {
    <|"Action" -> "ForEach",
      "ContentExpr" -> action["Var"] <> ", [" <>
        StringRiffle[action["ValueStrings"], ", "] <> "]"|>,
    iActionToTimeline[#, drv, ro, dc] & /@ action["Body"]
  };

(* The local timeline does not evaluate the runtime QUA condition, so the
   body is rendered once (a single representative pass), mirroring IfScope. *)
iActionToTimeline[action:<|"Head" -> "WhileScope", ___|>, drv_, ro_, dc_] :=
  Flatten @ {
    <|"Action" -> "While", "ConditionExpr" -> action["ConditionExpr"]|>,
    iActionToTimeline[#, drv, ro, dc] & /@ action["Body"]
  };

(* --- Leaf actions. Element fallback mirrors the regex parser: None ->
       driveElem for Play/Wait/FrameRotation; None -> readoutElem for
       Measure; the Flux-settling wait resolves to the first DC element. *)

iActionToTimeline[action:<|"Head" -> "Play", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "Play",
    "Element" -> If[action["Element"] =!= None, action["Element"], drv],
    "Pulse" -> action["Pulse"],
    "DurationExpr" -> action["DurationExpr"],
    "AmpExpr" -> action["AmpExpr"],
    "ChirpExpr" -> None,
    "SweepParam" -> Which[
      action["AmpExpr"] =!= None, "Amplitude",
      action["DurationExpr"] =!= None, "Duration",
      True, None]
  |>;

(* Custom-sweep switch: the local timeline renders a single representative
   pass, so map it to a Play of the first variant pulse (index 0). The per-shot
   waveform actually played varies with the loop index on hardware; the WL
   simulator does not resolve index-dependent shapes. *)
iActionToTimeline[action:<|"Head" -> "SwitchPlay", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "Play",
    "Element" -> If[action["Element"] =!= None, action["Element"], drv],
    "Pulse" -> If[Length[action["Pulses"]] > 0, First[action["Pulses"]], ""],
    "DurationExpr" -> None,
    "AmpExpr" -> None,
    "ChirpExpr" -> None,
    "SweepParam" -> None
  |>;

iActionToTimeline[action:<|"Head" -> "PlayChirp", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "Play",
    "Element" -> If[action["Element"] =!= None, action["Element"], drv],
    "Pulse" -> action["Pulse"],
    "DurationExpr" -> None,
    "AmpExpr" -> None,
    "ChirpExpr" -> "(" <> ToString[action["Rate"]] <> ", \"" <>
                  action["Unit"] <> "\")",
    "SweepParam" -> None
  |>;

iActionToTimeline[action:<|"Head" -> "Wait", ___|>, drv_, ro_, dc_] :=
  Module[{kind = Lookup[action, "Kind", "Normal"],
          durExpr = action["DurationExpr"],
          elem = action["Element"],
          waitVar = iSweepVarName["Wait"],
          sweepParam, sweepScale},
    If[kind === "FluxSettling",
      (* Flux-settling wait. DurationExpr stays in cycles (25) like every
         other non-sweep-bound wait; the executor multiplies by 4 to get
         ns. Element falls back to a DC line. *)
      Return[<|"Action" -> "Wait",
        "Element" -> dc,
        "DurationExpr" -> "25",
        "SweepParam" -> None,
        "SweepScale" -> 1|>]];
    (* Regular wait. Detect three forms, in order:
         durExpr = "tau"      -> SweepParam "Wait", scale 1
         durExpr = "tau >> N" -> SweepParam "Wait", scale 1/2^N  (HahnEcho half-wait)
         anything else         -> SweepParam None, scale 1         (absolute wait)
       A right-shift by N on a QUA int variable is integer division by 2^N
       (QUA expression objects implement >> but not //), so SweepScale is
       1/2^N. The SweepScale field is applied by QUAControllerSimulate's timeline
       executor when substituting the sweep value per shot. *)
    Which[
      StringQ[durExpr] && durExpr === waitVar,
        sweepParam = "Wait"; sweepScale = 1,
      StringQ[durExpr] && StringMatchQ[durExpr,
          waitVar ~~ " >> " ~~ DigitCharacter ..],
        sweepParam = "Wait";
        sweepScale = 1 / 2^ToExpression[
          StringTrim @ StringDrop[durExpr, StringLength[waitVar] + 4]],
      True,
        sweepParam = None; sweepScale = 1
    ];
    <|"Action" -> "Wait",
      "Element" -> If[elem =!= None, elem, drv],
      "DurationExpr" -> durExpr,
      "SweepParam" -> sweepParam,
      "SweepScale" -> sweepScale|>
  ];

(* An empty element list is the argument-less align(): it synchronizes every
   element. The timeline action omits "Elements" in that case, which the local
   executor's iProcessOp[Align] resolves to all elements. *)
iActionToTimeline[action:<|"Head" -> "Align", ___|>, drv_, ro_, dc_] :=
  If[action["Elements"] === {},
    <|"Action" -> "Align"|>,
    <|"Action" -> "Align", "Elements" -> action["Elements"]|>];

iActionToTimeline[action:<|"Head" -> "Measure", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "Measure",
    "Element" -> If[action["Element"] =!= None, action["Element"], ro],
    "Pulse" -> action["Pulse"]
  |>;

iActionToTimeline[action:<|"Head" -> "UpdateFrequency", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "UpdateFrequency",
    "Element" -> action["Element"],
    "FrequencyVar" -> action["FrequencyExpr"]
  |>;

iActionToTimeline[action:<|"Head" -> "SetDCOffset", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "SetDCOffset",
    "Element" -> action["Element"],
    "OffsetVar" -> action["ValueExpr"]
  |>;

iActionToTimeline[action:<|"Head" -> "FrameRotation2Pi", ___|>, drv_, ro_, dc_] :=
  Join[<|"Action" -> "FrameRotation",
    "Element" -> If[action["Element"] =!= None, action["Element"], drv],
    "AngleExpr" -> action["AngleExpr"]
  |>, KeyTake[action, {"Sweep"}]];

iActionToTimeline[action:<|"Head" -> "ResetFrame", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "ResetFrame", "Element" -> action["Element"]|>;

iActionToTimeline[action:<|"Head" -> "Save", ___|>, drv_, ro_, dc_] :=
  <|"Action" -> "Save",
    "Var" -> action["Source"],
    "Stream" -> action["Stream"]
  |>;

(* Pass / Raw / other markers contribute nothing executable to the timeline. *)
iActionToTimeline[action_Association, _, _, _] := (
  Message[iIRToTimeline::skipaction, Lookup[action, "Head", Missing[]]];
  Nothing
);


End[]; (* `Private` *)

EndPackage[];
