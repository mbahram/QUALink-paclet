(* ::Package:: *)

(* WolframQuantumComputation`QUALink`WaveformSampling` -- Convert Mathematica functions to QUA waveform samples *)

BeginPackage["WolframQuantumComputation`QUALink`WaveformSampling`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  iExtractDuration,
  iIsConstant, iConstantValue, iNormalize,
  iSampleWaveform, iSampleParametric, iResampleForDuration,
  iTwoChannelPulseQ, iChannelWithIterator,
  iSampleChannelRaw, iSampleWaveformPair,
  iSampleFluxWaveform, iFluxClip, iDiabaticCZDuration, iFluxSquareWaveform,
  iSquarePulseWaveforms, iDragCosineWaveforms,
  iCalibratedDrivePulse,
  iNamedPulseShapeQ, iNamedShapeNames,
  iPulseName, iWaveformName
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

iDragCosineWaveforms::args =
  "expected (amplitude, length, alpha, anharmonicity, [detuning, axis_angle]) \
with numeric amplitude/alpha/anharmonicity and integer length; got `1`.";

iSampleWaveform::unknownShape =
  "pulse shape \"`1`\" is not a recognized named shape. Supported names: `2`. \
Give an explicit waveform instead (a numeric list of samples, a sampled \
InterpolatingFunction / TimeSeries, or a symbolic {expr, {t, min, max}}), or use \
one of the supported names.";

iSampleFluxWaveform::dacClip =
  "flux trajectory peak `1` exceeds the DAC range [-1, 1]; clipping to that \
range. The flux amplitude is physical (it sets the detuning at the avoided \
crossing), so scale the trajectory to stay within [-1, 1].";

iSampleFluxWaveform::unknownShape =
  "flux trajectory \"`1`\" is not a recognized waveform. Give a numeric sample \
list, a named shape (`2`), a numeric constant, an InterpolatingFunction / \
NumericArray, or a symbolic {expr, {t, min, max}}.";

iSampleWaveformPair::chanlen =
  "two-channel drive envelope: the I and Q channels sampled to different \
lengths (`1` vs `2` samples). Both channels play on the same 1 GS/s grid, so \
they must cover the same duration; give them the same iterator range or \
sample lists of equal length.";

iSampleWaveformPair::badchan =
  "two-channel drive envelope: the `1` channel spec `2` did not sample to a \
numeric vector. Give each channel a numeric sample list, an \
InterpolatingFunction / TimeSeries / NumericArray, a numeric constant, or a \
symbolic expression with an iterator ({expr, {t, min, max}} or the element \
rule's own {t, tMin, tMax}). A free (unswept) symbol in a channel also lands \
here.";

iSampleWaveformPair::badpair =
  "expected a two-channel {iSpec, qSpec} pair; got `1`.";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Named Pulse Shapes                                                        *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* String aliases the user may give in place of an explicit waveform. Each maps
   to a constant amplitude (the QUA "constant" waveform). "Square" is a flat
   envelope at unit amplitude; downstream scaling (DriveAmplitude or the
   calibrated integral-match in iProcessWaveforms) sets the physical drive
   level, exactly as for a bare numeric pulse value. The duration comes from
   context (the element Duration or a Duration sweep), so a named shape carries
   no length of its own.

   To add a constant-amplitude named shape, add one entry here. Anything more
   structured than a constant needs its own iSampleWaveform rule. *)
$namedConstantShapes = <|"Square" -> 1.0|>;

iNamedPulseShapeQ[s_String] := KeyExistsQ[$namedConstantShapes, s];
iNamedPulseShapeQ[_] := False;

iNamedShapeNames[] := Keys[$namedConstantShapes];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Duration Extraction                                                       *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Extract pulse duration in ns from various types *)

(* InterpolatingFunction -- has domain *)
iExtractDuration[f_InterpolatingFunction] :=
  With[{domain = f["Domain"]},
    Round[domain[[1, 2]] - domain[[1, 1]]]
  ];

(* TimeSeries *)
iExtractDuration[ts_TimeSeries] :=
  With[{times = ts["Times"]},
    Round[Last[times] - First[times]]
  ];

(* List of samples -- length IS duration in ns *)
iExtractDuration[samples_List] := Length[samples] /; AllTrue[samples, NumericQ];

(* NumericArray *)
iExtractDuration[na_NumericArray] := Length[Normal[na]];

(* Constant number -- duration must come from context *)
iExtractDuration[_?NumericQ] := Null;

(* Symbolic expression with iterator: {expr, {var, min, max}} *)
iExtractDuration[{_,  {_Symbol, min_?NumericQ, max_?NumericQ}}] :=
  Round[max - min];

(* Named constant shape -- duration must come from context *)
iExtractDuration[s_String] := Null /; iNamedPulseShapeQ[s];

(* Fallback *)
iExtractDuration[_] := Null;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Waveform Sampling                                                         *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Sample a function at 1 GS/s, return normalized list of floats *)

(* InterpolatingFunction *)
iSampleWaveform[f_InterpolatingFunction] :=
  With[{domain = f["Domain"][[1]]},
    iNormalize[f /@ Range[domain[[1]], domain[[2]] - 1]]
  ];

(* Sample with explicit duration override *)
iSampleWaveform[f_InterpolatingFunction, nSamples_Integer] :=
  With[{domain = f["Domain"][[1]]},
    With[{tMin = domain[[1]], tMax = domain[[2]]},
      iNormalize[f /@ Table[tMin + (tMax - tMin) * i / nSamples,
                            {i, 0, nSamples - 1}]]
    ]
  ];

(* TimeSeries *)
iSampleWaveform[ts_TimeSeries] :=
  With[{times = ts["Times"]},
    With[{tMin = First[times], tMax = Last[times]},
      iNormalize[ts /@ Range[tMin, tMax - 1]]
    ]
  ];

(* List of numbers -- already sampled *)
iSampleWaveform[samples_List] := iNormalize[samples] /; AllTrue[samples, NumericQ];

(* NumericArray *)
iSampleWaveform[na_NumericArray] := iNormalize[Normal[na]];

(* Constant -- return a single-element constant *)
iSampleWaveform[val_?NumericQ] := Developer`ToPackedArray[{N[val]}];

(* Named constant shape ("Square") -- a single-element constant at the shape's
   unit amplitude. iProcessWaveforms routes named constant shapes through the
   iIsConstant / iConstantValue path, so this rule is the safety net for any
   caller that samples the shape directly (e.g. a concrete custom-sweep pulse). *)
iSampleWaveform[s_String] := Developer`ToPackedArray[{N[$namedConstantShapes[s]]}] /;
  iNamedPulseShapeQ[s];

(* Unrecognized shape string -- fail loudly rather than leave iSampleWaveform
   unevaluated and emit a stringified expression into config["waveforms"]. *)
iSampleWaveform[s_String] := (
  Message[iSampleWaveform::unknownShape, s, iNamedShapeNames[]];
  $Failed
) /; !iNamedPulseShapeQ[s];

(* Symbolic expression with iterator: {expr, {var, min, max}}.
   Two-stage strategy: first try vectorized substitution on a packed Range
   (Listable primitives like Sin / Cos / Exp / Power propagate elementwise
   without unpacking, ~3x faster than Map-of-Function and emits zero
   On["Packing"] events). If the result isn't a numeric vector of the
   expected length -- non-Listable head (Piecewise, If, ...) or a constant
   that didn't capture the iterator -- fall back to the general Function
   path so we keep correctness for arbitrary expressions. *)
iSampleWaveform[{expr_, {var_Symbol, min_?NumericQ, max_?NumericQ}}] :=
  Module[{dur = Round[max - min], grid, vec, fn},
    grid = Range[min, min + dur - 1];
    vec = N[expr] /. var -> grid;
    If[VectorQ[vec, NumericQ] && Length[vec] === dur,
      iNormalize[vec],
      fn = Function @@ {var, N[expr]};
      iNormalize[fn /@ grid]
    ]
  ];

(* Pure function with explicit sample count *)
iSampleWaveform[f_, nSamples_Integer] /; !MatchQ[f, _InterpolatingFunction] :=
  iNormalize[N[f /@ Range[0, nSamples - 1]]];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Two-Channel (I, Q) Drive Sampling                                         *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* An {iSpec, qSpec} two-channel drive pair: a 2-item list that is neither a
   numeric sample vector (that is a 2-sample single-channel waveform) nor the
   single-channel symbolic form {expr, {var, min, max}}, and carries no string
   items (strings belong to the sequence-list grammar: "Wait"-style markers
   and named shapes). Each item is one channel's spec, so a DRAG-family pulse
   carries its derivative Q quadrature explicitly instead of the constant-0
   Q the single-channel forms emit. *)
iTwoChannelPulseQ[{iSpec_, qSpec_}] :=
  !VectorQ[{iSpec, qSpec}, NumericQ] &&
  !MatchQ[qSpec, {_Symbol, _?NumericQ, _?NumericQ}] &&
  !StringQ[iSpec] && !StringQ[qSpec];
iTwoChannelPulseQ[_] := False;

(* Canonicalize one channel of an {iSpec, qSpec} pair against the element
   rule's iterator: a self-durationed spec (sample list, NumericArray,
   InterpolatingFunction, TimeSeries) stands alone; anything else (symbolic
   expression, numeric constant) samples on the iterator's grid as the
   single-channel canonical {expr, {var, min, max}} form. *)
iChannelWithIterator[
    chan : (_List | _NumericArray | _InterpolatingFunction | _TimeSeries), _] :=
  chan;
iChannelWithIterator[chan_, iter : {_Symbol, _?NumericQ, _?NumericQ}] :=
  {chan, iter};

(* Raw (un-normalized) single-channel sampling for the two-channel drive
   path. Mirrors iSampleWaveform's shape rules on the same 1 GS/s grid but
   keeps the caller's amplitudes: the two channels of an {I, Q} pair are one
   complex envelope and must be leveled JOINTLY (on max sqrt(I^2 + Q^2), by
   the caller), so the per-channel peak normalization iSampleWaveform applies
   would corrupt the I:Q ratio (e.g. a DRAG derivative relation). Returns a
   numeric vector, or $Failed on a spec that yields no numeric samples. *)
iSampleChannelRaw[samples_List] := N[samples] /; VectorQ[samples, NumericQ];

iSampleChannelRaw[na_NumericArray] := N[Normal[na]];

iSampleChannelRaw[f_InterpolatingFunction] :=
  With[{domain = f["Domain"][[1]]},
    N[f /@ Range[domain[[1]], domain[[2]] - 1]]];

iSampleChannelRaw[ts_TimeSeries] :=
  With[{times = ts["Times"]},
    N[ts /@ Range[First[times], Last[times] - 1]]];

(* Symbolic expression with iterator: the same two-stage vectorized-then-
   Function strategy as iSampleWaveform (a numeric-constant expression lands
   on the Function path, which broadcasts it across the full grid). *)
iSampleChannelRaw[{expr_, {var_Symbol, min_?NumericQ, max_?NumericQ}}] :=
  Module[{dur = Round[max - min], grid, vec, fallback},
    grid = Range[min, min + dur - 1];
    vec = N[expr] /. var -> grid;
    If[VectorQ[vec, NumericQ] && Length[vec] === dur,
      vec,
      fallback = (Function @@ {var, N[expr]}) /@ grid;
      If[VectorQ[fallback, NumericQ], N[fallback], $Failed]
    ]
  ];

iSampleChannelRaw[_] := $Failed;

(* Sample an {iSpec, qSpec} pair to raw {I, Q} sample vectors on a shared
   grid. A bare numeric channel is a flat level with no duration of its own
   and samples on its partner's grid (a pair of two bare numerics never
   reaches here: a 2-number list is a single-channel sample vector). Unequal
   channel lengths and un-sampleable channels fail loudly with $Failed; the
   caller then emits no waveform for the element. *)
iSampleWaveformPair[{iSpec_, qSpec_}] := Module[{iRaw, qRaw},
  iRaw = If[NumericQ[iSpec], iSpec, iSampleChannelRaw[iSpec]];
  qRaw = If[NumericQ[qSpec], qSpec, iSampleChannelRaw[qSpec]];
  Which[
    NumericQ[iRaw] && VectorQ[qRaw, NumericQ],
      iRaw = ConstantArray[N[iRaw], Length[qRaw]],
    NumericQ[qRaw] && VectorQ[iRaw, NumericQ],
      qRaw = ConstantArray[N[qRaw], Length[iRaw]]];
  Which[
    !VectorQ[iRaw, NumericQ],
      Message[iSampleWaveformPair::badchan, "I", iSpec]; $Failed,
    !VectorQ[qRaw, NumericQ],
      Message[iSampleWaveformPair::badchan, "Q", qSpec]; $Failed,
    Length[iRaw] =!= Length[qRaw],
      Message[iSampleWaveformPair::chanlen, Length[iRaw], Length[qRaw]];
      $Failed,
    True,
      {Developer`ToPackedArray[N[iRaw]], Developer`ToPackedArray[N[qRaw]]}
  ]
];

iSampleWaveformPair[spec_] := (
  Message[iSampleWaveformPair::badpair, spec];
  $Failed);


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Constant Detection                                                        *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Detect if a function is constant (for efficient QUA waveform type) *)

iIsConstant[val_?NumericQ] := True;

iIsConstant[f_InterpolatingFunction] :=
  With[{domain = f["Domain"][[1]]},
    With[{samples = f /@ Range[domain[[1]], domain[[2]] - 1,
                                Max[1, (domain[[2]] - domain[[1]])/10]]},
      Max[samples] - Min[samples] < 10^-10
    ]
  ];

iIsConstant[samples_List] /; VectorQ[samples, NumericQ] :=
  Max[samples] - Min[samples] < 10^-10;

(* Symbolic expression with iterator. Mirrors iSampleWaveform's two-stage
   substitution: vectorized for Listable expressions, Function/Map fallback
   otherwise. *)
iIsConstant[{expr_, {var_Symbol, min_?NumericQ, max_?NumericQ}}] :=
  Module[{dur = Round[max - min], grid, samples, fn, n},
    grid = Range[min, min + dur - 1, Max[1, dur/10]];
    n = Length[grid];
    samples = N[expr] /. var -> grid;
    If[!(VectorQ[samples, NumericQ] && Length[samples] === n),
      fn = Function @@ {var, N[expr]};
      samples = fn /@ grid
    ];
    Max[samples] - Min[samples] < 10^-10
  ];

(* Named constant shape ("Square") is constant by construction. *)
iIsConstant[s_String] := True /; iNamedPulseShapeQ[s];

iIsConstant[_] := False;

(* Extract constant value *)
iConstantValue[val_?NumericQ] := N[val];

(* Named constant shape ("Square") -- its unit amplitude. *)
iConstantValue[s_String] := N[$namedConstantShapes[s]] /; iNamedPulseShapeQ[s];

iConstantValue[f_InterpolatingFunction] :=
  With[{domain = f["Domain"][[1]]},
    N[f[domain[[1]]]]
  ];

iConstantValue[samples_List] := N[First[samples]] /; AllTrue[samples, NumericQ];

(* Symbolic expression with iterator. iIsConstant routed here, so the expression
   is constant over the grid: evaluate it at the first grid point. Mirrors
   iIsConstant's two-stage substitution (vectorized, Function/Map fallback). *)
iConstantValue[{expr_, {var_Symbol, min_?NumericQ, max_?NumericQ}}] :=
  Module[{val},
    val = N[expr] /. var -> min;
    If[!NumericQ[val], val = (Function @@ {var, N[expr]})[min]];
    N[val]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Resampling for Duration Sweeps                                            *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Resample a waveform to a target duration.
   The shape is preserved: maps [0, origDuration] -> [0, targetDuration] *)

iResampleForDuration[f_InterpolatingFunction, targetDuration_Integer] :=
  With[{domain = f["Domain"][[1]]},
    With[{tMin = domain[[1]], origDur = domain[[2]] - domain[[1]]},
      iNormalize[f /@ Table[tMin + origDur * t / targetDuration,
                            {t, 0, targetDuration - 1}]]
    ]
  ];

(* Symbolic expression with iterator -- resample by rescaling domain *)
iResampleForDuration[{expr_, {var_Symbol, min_?NumericQ, max_?NumericQ}},
                      targetDuration_Integer] :=
  With[{fn = Function @@ {var, N[expr]},
        origDur = max - min},
    iNormalize[fn[min + origDur * # / targetDuration] & /@
      Range[0, targetDuration - 1]]
  ];

(* A single-sample target has no interval to resample across; take the leading
   sample directly. The general formula below divides by (targetDuration - 1),
   which is 0 here. *)
iResampleForDuration[samples_List, 1] /; VectorQ[samples, NumericQ] :=
  iNormalize[{N @ First[samples]}];

iResampleForDuration[samples_List, targetDuration_Integer] /;
    VectorQ[samples, NumericQ] :=
  With[{origLen = Length[samples]},
    iNormalize[samples[[Clip[Round[1 + (origLen - 1) *
                                        Range[0, targetDuration - 1] /
                                        (targetDuration - 1)],
                              {1, origLen}]]]]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Parametric Waveform Sampling                                              *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* For custom sweep keys: evaluate parameterized function at each sweep value,
   sample each resulting waveform *)

iSampleParametric[funcTemplate_, paramSymbol_Symbol, paramValues_List] :=
  Association @ Table[
    (* InputForm key, not Round[val, 0.001]: two distinct sweep values within
       0.001 of each other would otherwise collide to the same key and the
       earlier waveform would be silently dropped. *)
    ToString[paramSymbol] <> "_" <> ToString[val, InputForm] ->
      iSampleWaveform[funcTemplate /. paramSymbol -> val],
    {val, paramValues}
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Normalization                                                             *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Normalize samples to [-1, 1] *)
iNormalize[samples_List] :=
  With[{maxAbs = Max[Abs[N[samples]]]},
    Developer`ToPackedArray @
      If[maxAbs == 0 || maxAbs == 0., N[samples], N[samples / maxAbs]]
  ];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Waveform Name Generation                                                  *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Generate a waveform name from element name and pulse info *)
iWaveformName[elemName_String, "drive"] :=
  ToLowerCase[elemName] <> "_drive_wf";
iWaveformName[elemName_String, "readout"] :=
  ToLowerCase[elemName] <> "_readout_wf";
iWaveformName[elemName_String, "flux"] :=
  ToLowerCase[elemName] <> "_flux_wf";
iWaveformName[elemName_String, idx_Integer] :=
  ToLowerCase[elemName] <> "_wf_" <> ToString[idx];

(* Pulse name generation *)
iPulseName[elemName_String, "drive"] :=
  ToLowerCase[elemName] <> "_drive";
iPulseName[elemName_String, "readout"] :=
  ToLowerCase[elemName] <> "_readout";
iPulseName[elemName_String, "flux"] :=
  ToLowerCase[elemName] <> "_flux";
iPulseName[elemName_String, idx_Integer] :=
  ToLowerCase[elemName] <> "_pulse_" <> ToString[idx];


(* Synthesize DRAG-corrected x180 waveforms following the
   qualang_tools.config.waveform_tools.drag_cosine_pulse_waveforms formula
   (verified against Python ground truth 2026-04-29).

       t           = 0, 1, ..., length-1                      (integer ns)
       end_point   = length - 1
       I_cos(t)    = 0.5 * A * (1 - cos(2 pi t / end_point))
       I_sin(t)    = 0.5 * A * (2 pi / end_point * 1e9) * sin(2 pi t / end_point)
       z(t)        = I_cos(t) + I * I_sin(t) * alpha / (2 pi (anh - det))
       z(t)       *= exp(I * 2 pi det t * 1e-9)               (detuning rotation)
       I_rot(t)    =  Re[z(t)] cos(angle) - Im[z(t)] sin(angle)
       Q_rot(t)    =  Re[z(t)] sin(angle) + Im[z(t)] cos(angle)

   Returns {I_samples, Q_samples} as packed real arrays of length `length`.
   Used when "DriveShape" -> "Calibrated" + Hardware -> conn,
   so the emitted Drive waveform exactly matches what state's calibrated
   x180_DragCosine pulse would synthesize on the QM SDK side.

   Anharmonicity is in Hz (positive or negative -- formula is sign-agnostic).
   Detuning is in Hz, axisAngle in rad. *)

iDragCosineWaveforms[amplitude_?NumericQ, length_Integer, alpha_?NumericQ,
                     anharmonicity_?NumericQ, detuning_:0, axisAngle_:0] := Module[
  {tList, endPoint, cosWave, sinWave, zReal, zImag, dragCoeff,
   detRot, expRe, expIm, zNewRe, zNewIm,
   ca, sa, IRot, QRot},
  tList = N[Range[0, length - 1]];
  (* Max[..., 1] guards length == 1: endPoint would be 0 and the cosine/sine
     envelopes below divide by it. A 1 ns drag pulse is degenerate anyway. *)
  endPoint = N[Max[length - 1, 1]];
  cosWave = 0.5 * amplitude * (1 - Cos[2 Pi tList / endPoint]);
  sinWave = 0.5 * amplitude * (2 Pi / endPoint * 1.*^9) * Sin[2 Pi tList / endPoint];
  (* Real part = cos envelope. Imaginary part = DRAG correction *)
  zReal = cosWave;
  dragCoeff = If[anharmonicity =!= detuning && alpha =!= 0,
    alpha / (2 Pi (anharmonicity - detuning)),
    0];
  zImag = sinWave * dragCoeff;
  (* Detuning rotation: z *= exp(I * 2 pi detuning t * 1e-9) *)
  If[detuning =!= 0,
    expRe = Cos[2 Pi detuning tList * 1.*^-9];
    expIm = Sin[2 Pi detuning tList * 1.*^-9];
    zNewRe = zReal expRe - zImag expIm;
    zNewIm = zReal expIm + zImag expRe;
    zReal = zNewRe; zImag = zNewIm];
  (* Axis-angle rotation in IQ plane *)
  ca = Cos[axisAngle]; sa = Sin[axisAngle];
  IRot = zReal ca - zImag sa;
  QRot = zReal sa + zImag ca;
  {Developer`ToPackedArray[N[IRot]], Developer`ToPackedArray[N[QRot]]}
];
iDragCosineWaveforms[args___] := (
  Message[iDragCosineWaveforms::args, {args}];
  $Failed);


(* Synthesize a Square (constant-amplitude) calibrated drive: I = amp,
   Q = 0, with optional axis_angle rotation. *)
iSquarePulseWaveforms[amplitude_?NumericQ, length_Integer, axisAngle_:0] := Module[
  {ones, IRot, QRot, ca = Cos[axisAngle], sa = Sin[axisAngle]},
  ones = ConstantArray[N[amplitude], length];
  IRot = ones ca;
  QRot = ones sa;
  {Developer`ToPackedArray[N[IRot]], Developer`ToPackedArray[N[QRot]]}
];

(* Top-level dispatch from a shape string + parameter assoc to {I, Q}.
   Returns $Failed if the shape isn't supported by the calibrated path
   (caller falls back to integral-match on the user's envelope). *)
iCalibratedDrivePulse[shape_String, params_Association] := Module[
  {amp = Lookup[params, "Amplitude", None],
   len = Lookup[params, "Duration", None],
   alpha = Lookup[params, "Alpha", 0],
   anh = Lookup[params, "Anharmonicity", 0],
   det = Lookup[params, "Detuning", 0],
   ang = Lookup[params, "AxisAngle", 0]},
  Which[
    !NumericQ[amp] || !IntegerQ[len], $Failed,
    shape === "DragCosine",
      iDragCosineWaveforms[amp, len, N[alpha], N[anh], N[det], N[ang]],
    shape === "Square",
      iSquarePulseWaveforms[amp, len, N[ang]],
    True, $Failed
  ]
];
iCalibratedDrivePulse[___] := $Failed;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Flux (z-line) Waveform Sampling                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Sample a flux trajectory delta(t) to DAC samples, AMPLITUDE-PRESERVING.
   Unlike iSampleWaveform (which peak-normalizes drive envelopes to [-1,1] and
   lets DriveAmplitude / integral-match set the level), a flux pulse's
   amplitude is physical: it sets the detuning that parks |11> at the
   {|11>,|02>} avoided crossing. So we keep the user's amplitude and only clip
   to the DAC range [-1, 1], warning when a clip happens.

   Accepts the same trajectory shapes the drive path does: a numeric sample
   list, a symbolic {expr, {t, min, max}}, an InterpolatingFunction /
   NumericArray, a numeric constant, or the named "Square" shape. Returns a
   packed real array. *)

iFluxClip[samples_List] :=
  With[{vec = N[samples], peak = Max[Abs[N[samples]]]},
    If[peak > 1. + 1.*^-9, Message[iSampleFluxWaveform::dacClip, peak]];
    Developer`ToPackedArray[Clip[vec, {-1., 1.}]]];

(* Numeric sample list -- already sampled, one sample per ns. *)
iSampleFluxWaveform[samples_List] := iFluxClip[samples] /; AllTrue[samples, NumericQ];

(* NumericArray *)
iSampleFluxWaveform[na_NumericArray] := iFluxClip[Normal[na]];

(* InterpolatingFunction -- sample at 1 GS/s across its domain. *)
iSampleFluxWaveform[f_InterpolatingFunction] :=
  With[{domain = f["Domain"][[1]]},
    iFluxClip[f /@ Range[domain[[1]], domain[[2]] - 1]]];

(* Symbolic {expr, {var, min, max}} -- two-stage vectorized / Function sampling,
   matching iSampleWaveform's strategy but without normalization. *)
iSampleFluxWaveform[{expr_, {var_Symbol, min_?NumericQ, max_?NumericQ}}] :=
  Module[{dur = Round[max - min], grid, vec},
    grid = Range[min, min + dur - 1];
    vec = N[expr] /. var -> grid;
    If[VectorQ[vec, NumericQ] && Length[vec] === dur,
      iFluxClip[vec],
      iFluxClip[(Function @@ {var, N[expr]}) /@ grid]]];

(* Numeric constant -- a single-sample flat flux level (the duration comes from
   the element context, exactly as for a constant drive). *)
iSampleFluxWaveform[val_?NumericQ] := iFluxClip[{N[val]}];

(* Named "Square" shape -- a unit-amplitude flat level. *)
iSampleFluxWaveform[s_String] := iFluxClip[{N[$namedConstantShapes[s]]}] /;
  iNamedPulseShapeQ[s];

iSampleFluxWaveform[s_String] := (
  Message[iSampleFluxWaveform::unknownShape, s, iNamedShapeNames[]];
  $Failed) /; !iNamedPulseShapeQ[s];


(* Diabatic CZ flux trajectory (the minimal closed-form model).

   Hold the flux at the {|11>,|02>} avoided crossing (detuning delta = 0) for
   one full coupling period T = pi / (sqrt2 g), where g is the |11>-|02>
   coupling. Over that period the |11> amplitude returns with a -1, giving
   U_cz = diag(1, 1, 1, -1). iDiabaticCZDuration returns T in ns from g in
   rad/s; iFluxSquareWaveform builds the constant-amplitude square of that
   length (amplitude in DAC units -- the flux that reaches the crossing, a
   per-device calibration quantity). *)
iDiabaticCZDuration[g_?NumericQ] := Pi / (Sqrt[2.] g) * 1.*^9;

iFluxSquareWaveform[amplitude_?NumericQ, durationNs_Integer] :=
  Developer`ToPackedArray[ConstantArray[N[amplitude], durationNs]];


End[]; (* `Private` *)

EndPackage[];
