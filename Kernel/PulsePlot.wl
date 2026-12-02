(* ::Package:: *)

(* WolframQuantumComputation`QUALink`PulsePlot` -- multi-lane pulse-sequence diagram for QUA objects. *)
(* Public symbol QUAPulsePlot dispatches on the object head (QUAControllerSimulate now,
   QUAProgram next) and renders one horizontal lane per element showing pulse
   envelopes, readout windows, delays, and instantaneous markers.

   Architecture: every adapter lowers its source object to a neutral lane list
   and hands it to iRenderLanes. A lane is

     <|"Name" -> elementName, "Drawables" -> { drawable... }|>

   and a drawable is one of

     <|"Kind" -> "Trace",  "Samples" -> {v...}, "T0" -> ns, "Dt" -> ns,
       "Label" -> _String | None, "Style" -> "Drive" | "Readout"|>
     <|"Kind" -> "Region", "T0" -> ns, "Duration" -> ns, "Label" -> ...|>
     <|"Kind" -> "Marker", "T" -> ns, "Label" -> ..., "Color" -> _|>

   Samples are baseband amplitudes already normalized to roughly [-1, 1]; the
   renderer scales them to lane height. T0/Dt are in nanoseconds. *)

BeginPackage["WolframQuantumComputation`QUALink`PulsePlot`", {"WolframQuantumComputation`QUALink`", "WolframQuantumComputation`QUALink`Common`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  $laneHeight, $lanePadding, $laneSpacing,
  $readoutFill, $readoutEdge, $delayColor, $markerColor, $baselineColor,
  $maxRenderPoints, $activeThreshold,
  iRenderLanes, iLaneFromSeries, iDecimate, iTraceDrawable, iRegionDrawable,
  iMarkerDrawable, iDrawLaneItem, iSimToLanes, iSeriesToSamples,
  iLaneColors, iPlot, iCropLanes, iCropDrawable,
  iActiveEnd, iItemTMax, iTracePeak, iBestSweepTrace
};

Begin["`Private`"];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Layout constants                                                          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

$laneHeight   = 0.8;                          (* envelope extent within a lane *)
$lanePadding  = 0.4;                          (* gap between lanes *)
$laneSpacing  = $laneHeight + $lanePadding;   (* center-to-center distance *)

$readoutFill   = RGBColor[0.95, 0.65, 0.12];
$readoutEdge   = RGBColor[0.80, 0.50, 0.05];
$delayColor    = GrayLevel[0.85];
$markerColor   = GrayLevel[0.35];
$baselineColor = GrayLevel[0.75];

(* A full simulation can carry tens of thousands of samples per element. Past
   this many points per trace we decimate for display; the underlying data in
   the QUAControllerSimulate object is untouched. *)
$maxRenderPoints = 2000;

(* A sample counts as "active" (pulse present, not idle baseline) when its
   absolute amplitude exceeds this. Used to auto-crop the time axis to the
   region where pulses actually play, instead of the full simulation window. *)
$activeThreshold = 0.005;

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Public entry: QUAPulsePlot                                                *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

WolframQuantumComputation`QUALink`QUAPulsePlot[sim_WolframQuantumComputation`QUALink`QUAControllerSimulate, opts:OptionsPattern[]] :=
  iPlot[iSimToLanes[sim], {opts}];

(* A QUAProgram carries no resolved timing: its Timeline holds symbolic
   durations with unexpanded loops. The local QUAControllerSimulate executor resolves
   those into per-element baseband envelopes (pure WL, no QMM), so the program
   path renders through it. Pass any "Duration"/"DurationCycles" through to the
   executor; Graphics options go to the renderer. *)
WolframQuantumComputation`QUALink`QUAPulsePlot[prog_WolframQuantumComputation`QUALink`QUAProgram, opts:OptionsPattern[]] :=
  iPlot[
    iSimToLanes[WolframQuantumComputation`QUALink`QUAControllerSimulate[prog,
      FilterRules[{opts}, Options[WolframQuantumComputation`QUALink`QUAControllerSimulate]]]],
    {opts}];

(* Driver: crop the lanes to the requested time window, then render. The
   "TimeWindow" option selects the horizontal span:
     Automatic   crop to the active pulse region plus a small margin (default),
     All         keep the full simulation window,
     {tMin,tMax} an explicit span in nanoseconds.
   Remaining options are forwarded to Graphics. *)
iPlot[lanes_List, optList_List] :=
  iRenderLanes[
    iCropLanes[lanes, Lookup[optList, "TimeWindow", Automatic]],
    Sequence @@ FilterRules[optList, Options[Graphics]]];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAControllerSimulate adapter                                                       *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* QUAControllerSimulate exposes per-element baseband traces via sim["Envelope"] (and the
   modulated/recovered variants "Amplitude" and "IQ"). The local executor fills
   "Envelope"; the QMM path may leave it empty and fill "Amplitude" instead, so
   fall back through the family before giving up. Each accessor returns
   <| element -> {{t, v}...} |>.

   The single-shot envelope is taken at the first sweep point. For a swept drive
   that often means amplitude 0, leaving the drive lane flat. To plot a
   representative pulse, each element whose first-shot trace is essentially zero
   is redrawn from the sweep frame where that element carries the most signal. *)
iSimToLanes[sim_] :=
  Module[{elements, series, sweep},
    series = SelectFirst[
      {sim["Envelope"], sim["Amplitude"]},
      (AssociationQ[#] && Length[#] > 0) &,
      <||>];
    sweep = sim["SweepEnvelope"];
    If[! AssociationQ[sweep], sweep = <||>];
    elements = sim["Elements"];
    If[!ListQ[elements] || Length[elements] === 0,
      elements = Keys[series]];
    iLaneFromSeries[#, series, sweep] & /@ elements
  ];

(* Peak absolute amplitude of an {{t, v}...} trace. *)
iTracePeak[pts_List] := If[Length[pts] === 0, 0., Max[Abs[pts[[All, 2]]]]];

(* Across all sweep frames, the per-element trace with the largest peak. Returns
   {} when no frame carries this element. *)
iBestSweepTrace[elem_String, sweep_Association] :=
  Module[{cands},
    cands = DeleteCases[
      Lookup[#, elem, {}] & /@ Values[sweep], {} | _?(Length[#] === 0 &)];
    If[cands === {}, {}, MaximalBy[cands, iTracePeak][[1]]]
  ];

(* One element -> one lane carrying a single style-appropriate trace. Elements
   named like a resonator/readout render in the readout palette. When the
   first-shot trace is flat (peak below the activity threshold), substitute the
   strongest sweep-frame trace so a swept drive still shows its pulse shape. *)
iLaneFromSeries[elem_String, series_Association, sweep_Association] :=
  Module[{pts, style, best},
    pts   = Lookup[series, elem, {}];
    style = If[StringContainsQ[elem, "Reson" | "Readout" | "RR", IgnoreCase -> True],
      "Readout", "Drive"];
    If[iTracePeak[pts] <= $activeThreshold,
      best = iBestSweepTrace[elem, sweep];
      If[iTracePeak[best] > iTracePeak[pts], pts = best]];
    <|"Name" -> elem,
      "Drawables" -> If[Length[pts] === 0, {},
        {iSeriesToSamples[pts, style]}]|>
  ];

(* Convert an {{t, v}...} series into a Trace drawable. The series is uniform at
   1 ns, so T0 is the first timestamp and Dt the step between the first two
   timestamps. *)
iSeriesToSamples[pts_List, style_String] :=
  Module[{ts, vs, t0, dt},
    ts = pts[[All, 1]];
    vs = pts[[All, 2]];
    t0 = First[ts];
    dt = If[Length[ts] >= 2, ts[[2]] - ts[[1]], 1];
    <|"Kind" -> "Trace", "Samples" -> vs, "T0" -> t0, "Dt" -> dt,
      "Label" -> None, "Style" -> style|>
  ];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Shared renderer                                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* No data: a friendly placeholder rather than an empty frame. *)
iRenderLanes[{}, ___] := Graphics[Text["No pulse data to plot"]];

iRenderLanes[lanes_List, opts:OptionsPattern[Graphics]] :=
  Module[{n, laneY, colors, allItems, tMax, baselines, prims, yMin, yMax},
    n = Length[lanes];

    (* Lane centers: first element at the top. *)
    laneY  = AssociationThread[
      (#["Name"] & /@ lanes) -> Table[(n - i) $laneSpacing, {i, n}]];
    colors = iLaneColors[#["Name"] & /@ lanes];

    allItems = Join @@ (#["Drawables"] & /@ lanes);
    tMax     = Max[1, iItemTMax /@ allItems];

    baselines = KeyValueMap[
      {Directive[$baselineColor, AbsoluteThickness[0.5]],
       Line[{{0, #2}, {tMax, #2}}]} &, laneY];

    prims = Function[lane,
      iDrawLaneItem[#, laneY[lane["Name"]], colors[lane["Name"]]] & /@
        lane["Drawables"]] /@ lanes;

    yMin = Min[Values[laneY]] - $laneHeight/2 - 0.2;
    yMax = Max[Values[laneY]] + $laneHeight/2 + 0.2;

    Graphics[{baselines, prims},
      FilterRules[{opts}, Options[Graphics]],
      Frame      -> {{True, False}, {True, False}},
      FrameLabel -> {{"", None}, {"t (ns)", None}},
      FrameTicks -> {{Thread[{Values[laneY], Keys[laneY]}], None},
                     {Automatic, None}},
      PlotRange  -> {{-tMax 0.03, tMax 1.03}, {yMin, yMax}},
      ImageSize  -> 720,
      AspectRatio -> Max[0.25, 0.22 n],
      BaseStyle  -> {FontFamily -> "Helvetica", FontSize -> 10}]
  ];

(* Per-drawable time extent, used to size the x-axis. *)
iItemTMax[d_Association] := Switch[d["Kind"],
  "Trace",  d["T0"] + d["Dt"] Max[Length[d["Samples"]] - 1, 0],
  "Region", d["T0"] + d["Duration"],
  "Marker", d["T"],
  _,        0];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Drawable -> Graphics primitives                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iDrawLaneItem[d_Association, yBase_, color_] := Switch[d["Kind"],
  "Trace",  iTraceDrawable[d, yBase, color],
  "Region", iRegionDrawable[d, yBase],
  "Marker", iMarkerDrawable[d, yBase],
  _,        {}];

(* Filled envelope + outline, in the element color or readout palette. *)
iTraceDrawable[d_Association, yBase_, color_] :=
  Module[{samples, ts, ys, fillCol, edgeCol, label},
    {samples, ts} = iDecimate[d["Samples"], d["T0"], d["Dt"]];
    ys = yBase + $laneHeight 0.45 samples;
    {fillCol, edgeCol} = If[d["Style"] === "Readout",
      {$readoutFill, $readoutEdge}, {color, Darker[color, 0.15]}];
    label = If[StringQ[d["Label"]],
      {Text[Style[d["Label"], FontSize -> 7, FontColor -> edgeCol],
        {First[ts] + (Last[ts] - First[ts])/2, yBase + $laneHeight 0.5},
        {0, -1}]},
      {}];
    {Directive[fillCol, Opacity[0.25]],
     Polygon[Join[Transpose[{ts, ys}], {{Last[ts], yBase}, {First[ts], yBase}}]],
     Directive[edgeCol, AbsoluteThickness[1.5]],
     Line[Transpose[{ts, ys}]],
     label}
  ];

(* Light shaded block for an idle/delay window. *)
iRegionDrawable[d_Association, yBase_] :=
  Module[{t0 = d["T0"], dur = d["Duration"], label},
    label = If[StringQ[d["Label"]],
      {Text[Style[d["Label"], FontSize -> 7, FontColor -> GrayLevel[0.45]],
        {t0 + dur/2, yBase}, {0, 0}]}, {}];
    {Directive[$delayColor, Opacity[0.4]],
     Rectangle[{t0, yBase - $laneHeight 0.3}, {t0 + dur, yBase + $laneHeight 0.3}],
     Directive[GrayLevel[0.6], Dashed, AbsoluteThickness[0.5]],
     Line[{{t0, yBase}, {t0 + dur, yBase}}],
     label}
  ];

(* Vertical tick + label for an instantaneous operation (frame/freq update). *)
iMarkerDrawable[d_Association, yBase_] :=
  Module[{t = d["T"], col = Lookup[d, "Color", $markerColor], label},
    label = If[StringQ[d["Label"]],
      {Text[Style[d["Label"], FontSize -> 7, FontColor -> col],
        {t, yBase + $laneHeight 0.35}, {0, -1}]}, {}];
    {Directive[col, AbsoluteThickness[1.5]],
     Line[{{t, yBase - $laneHeight 0.3}, {t, yBase + $laneHeight 0.3}}],
     label}
  ];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Helpers                                                                   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Time-window cropping \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)

(* Last active time (ns) of a Trace drawable: the time of its last sample whose
   amplitude clears $activeThreshold. Region/Marker report their own extent. *)
iActiveEnd[d_Association] := Switch[d["Kind"],
  "Trace",
    Module[{nz = Flatten[Position[d["Samples"], x_ /; Abs[x] > $activeThreshold]]},
      If[nz === {}, d["T0"], d["T0"] + d["Dt"] (Last[nz] - 1)]],
  "Region", d["T0"] + d["Duration"],
  "Marker", d["T"],
  _, 0];

(* All lanes unchanged when the full window is requested. *)
iCropLanes[lanes_List, All] := lanes;

(* Auto: crop to the active pulse region across every lane, plus a margin so the
   leading and trailing edges are not flush against the frame. Falls back to the
   full window when nothing clears the activity threshold. *)
iCropLanes[lanes_List, Automatic] :=
  Module[{items, tEnd},
    items = Join @@ (#["Drawables"] & /@ lanes);
    If[items === {}, Return[lanes]];
    tEnd = Max[iActiveEnd /@ items];
    If[! TrueQ[tEnd > 0], Return[lanes]];
    iCropLanes[lanes, {0, tEnd + Max[10, 0.08 tEnd]}]
  ];

(* Explicit span: crop every drawable to [a, b] (ns). *)
iCropLanes[lanes_List, {a_?NumericQ, b_?NumericQ}] :=
  Map[<|#, "Drawables" -> DeleteCases[iCropDrawable[#, a, b] & /@ #["Drawables"], Null]|> &, lanes];

(* Crop one drawable to [a, b]. A Trace keeps the sample slice inside the window
   and shifts its T0; a Region clips to the overlap; a Marker survives only if it
   falls inside. Drawables fully outside the window are dropped (Null). *)
iCropDrawable[d_Association, a_, b_] := Switch[d["Kind"],
  "Trace",
    Module[{t0 = d["T0"], dt = d["Dt"], n = Length[d["Samples"]], i0, i1},
      i0 = Max[1, Floor[(a - t0)/dt] + 1];
      i1 = Min[n, Ceiling[(b - t0)/dt] + 1];
      If[i1 <= i0, d,
        <|d, "Samples" -> d["Samples"][[i0 ;; i1]], "T0" -> t0 + (i0 - 1) dt|>]],
  "Region",
    With[{lo = Max[a, d["T0"]], hi = Min[b, d["T0"] + d["Duration"]]},
      If[hi <= lo, Null, <|d, "T0" -> lo, "Duration" -> hi - lo|>]],
  "Marker",
    If[a <= d["T"] <= b, d, Null],
  _, d];

(* Stride-decimate a sample vector for display when it exceeds $maxRenderPoints,
   always keeping the last point so the envelope closes cleanly. Returns
   {decimatedSamples, matchingTimes}. *)
iDecimate[samples_List, t0_, dt_] :=
  Module[{n = Length[samples], stride, idx},
    If[n <= $maxRenderPoints,
      {samples, Table[t0 + dt i, {i, 0, n - 1}]},
      stride = Ceiling[n / $maxRenderPoints];
      idx = Union[Range[1, n, stride], {n}];
      {samples[[idx]], t0 + dt * (idx - 1)}]
  ];

(* Deterministic per-element color via the standard palette. *)
iLaneColors[names_List] :=
  AssociationThread[names -> Table[ColorData[97, i], {i, Length[names]}]];

End[]; (* `Private` *)

EndPackage[];
