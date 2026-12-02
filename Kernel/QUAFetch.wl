(* ::Package:: *)

(* WolframQuantumComputation`QUALink`QUAFetchImpl` -- Retrieve results from completed jobs *)
(* Reads pre-fetched streams from the QUAExecute result and returns a Tabular of
   the demodulated I/Q against the sweep axis: index columns ("Shot",
   "SweepIndex", "SweepValue") plus hierarchical ExtendedKey[elem, "I" | "Q" |
   "Magnitude" | "Phase"] value columns. This is the canonical rich-data form
   TransmonLab's IQAnalysis consumes. No separate ExternalEvaluate call. *)

BeginPackage["WolframQuantumComputation`QUALink`QUAFetchImpl`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  iBuildResultTabular,
  iIQAnalysisReadyTabular,
  iGateLevelResult
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAFetch::jobError = "job failed: `1`";

QUAFetch::badbasisshots =
  "basis `1` maps to shot index `2` which is outside the available range \
[1, `3`]. Drop the out-of-range indices or rerun with more shots.";

QUAFetch::unsurfaced =
  "stream(s) `1` carry data but no result-schema descriptor, so they are not \
included in the returned table. This usually means a save outside a measure \
statement; fetch them directly from job[\"Streams\"].";

QUAFetch::bitstream =
  "the classical-bit stream `1` contains entries that are neither booleans nor \
numbers, so it cannot be reshaped into measurement bitstrings. The raw stream \
is still available via job[\"Streams\"].";

QUAFetch::bitvalue =
  "the classical-bit stream `1` contains value(s) `2` outside {0, 1}; they are \
kept verbatim in the returned bitstrings.";

(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Stream-shape helpers \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)

(* Normalize a stream-returned array to its physical shape. The IQCC cloud
   adapter wraps each .save_all record in a singleton outer list, so a
   per-shot 2D matrix arrives as {N_avg, 1, N_sweep} where the middle "1"
   is the wrap from "this is one save_all record". Flatten that out so
   downstream code sees the {N_avg, N_sweep} matrix it expects. Other
   shapes (1D averaged, 2D already, scalar) pass through unchanged. *)
iSqueezeSingleton[arr_] /; MatchQ[Dimensions[arr], {_, 1, _}] := Flatten[arr, {{1, 2}, {3}}];
iSqueezeSingleton[arr_] := arr;

(* Pull a single element's (I, Q) raw streams. Single-readout programs name
   the streams "I" / "Q"; multiplexed programs name them "I_<elem>"/"Q_<elem>".
   Try the multiplexed name first; fall back to the flat "I"/"Q". *)
iFetchIQ[streams_Association, elem_] := With[{eS = ToString[elem]},
  {iSqueezeSingleton @ N @ Lookup[streams, "I_" <> eS, Lookup[streams, "I", {}]],
   iSqueezeSingleton @ N @ Lookup[streams, "Q_" <> eS, Lookup[streams, "Q", {}]]}];


(* ============================================================================ *)
(*  Result Tabular                                                              *)
(* ============================================================================ *)

(* Build the canonical Tabular. Rows enumerate one data point each; columns use
   ExtendedKey[elem, "I"|"Q"|"Magnitude"|"Phase"] for the value columns and flat
   index columns ("Shot", "SweepIndex", "SweepValue") for the axes.

   Two layouts:
     - Per-shot (any element saved every shot):  N_shots * N_sweep rows, with a
       Shot column. The (Shot, SweepIndex) pairs are enumerated by
       Tuples[{Range[N_shots], Range[N_sweep]}], so the data-column ordering
       matches Flatten[matrix] (row-major).
     - Averaged (all elements default):           N_sweep rows.

   Magnitude = Sqrt[I^2 + Q^2] and Phase = ArcTan[I, Q] are precomputed as their
   own columns, machine-precision packed so exact-valued inputs stay listable. *)
iBuildResultTabular[streams_Association, elems_List, perShotElems_List,
                    sweepValues_List] := Module[
  {anySaveAll, nSweep, nShots, nRows, firstPerShotI, firstI, idxPairs,
   idxColumns, dataColumns, colsFor},

  If[elems === {}, Return[Tabular[<||>]]];
  anySaveAll = Length[perShotElems] > 0;

  (* Per-element value columns from one I/Q pair, adding Magnitude and Phase. *)
  colsFor[elem_, iV_, qV_] := With[
    {iP = Developer`ToPackedArray[N[iV]], qP = Developer`ToPackedArray[N[qV]]},
    {ExtendedKey[elem, "I"] -> iV,
     ExtendedKey[elem, "Q"] -> qV,
     ExtendedKey[elem, "Magnitude"] -> If[Length[iP] > 0 && Length[qP] > 0,
       Developer`ToPackedArray[Sqrt[iP^2 + qP^2]], {}],
     ExtendedKey[elem, "Phase"] -> If[Length[iP] > 0 && Length[qP] > 0,
       Developer`ToPackedArray[ArcTan[iP, qP]], {}]}];

  Which[
    anySaveAll,
      (* Row/column counts come from the per-shot matrix shape {N_shots, N_sweep},
         not from sweepValues (which only supplies the axis labels). *)
      firstPerShotI = iFetchIQ[streams, First[perShotElems]][[1]];
      {nShots, nSweep} = Which[
        MatrixQ[firstPerShotI], Dimensions[firstPerShotI],
        Length[firstPerShotI] > 0, {Length[firstPerShotI], 1},
        True, {1, 1}];
      idxPairs = Tuples[{Range[nShots], Range[nSweep]}];
      idxColumns = {
        "Shot"       -> idxPairs[[All, 1]],
        "SweepIndex" -> idxPairs[[All, 2]],
        "SweepValue" -> If[Length[sweepValues] === nSweep,
                           sweepValues[[ idxPairs[[All, 2]] ]],
                           idxPairs[[All, 2]]]
      };
      dataColumns = Catenate @ Map[Function[elem,
        With[{iq = iFetchIQ[streams, elem]},
          colsFor[elem, Flatten[iq[[1]]], Flatten[iq[[2]]]]]],
        elems];
      ToTabular[Join[idxColumns, dataColumns], "Columns"],

    True,
      (* Averaged: one row per sweep point. The row count is the I-vector length;
         sweepValues supplies the axis labels when its length matches. *)
      firstI = iFetchIQ[streams, First[elems]][[1]];
      nRows  = Length[firstI];
      idxColumns = {
        "SweepIndex" -> Range[nRows],
        "SweepValue" -> If[Length[sweepValues] === nRows,
                           sweepValues, Range[nRows]]
      };
      dataColumns = Catenate @ Map[Function[elem,
        With[{iq = iFetchIQ[streams, elem]},
          colsFor[elem, iq[[1]], iq[[2]]]]],
        elems];
      ToTabular[Join[idxColumns, dataColumns], "Columns"]
  ]
];

(* Adapter: build the per-basis Tabular shape that TransmonLab's
   IQAnalysis[Tabular] consumes directly (columns ExtendedKey[basis, "i"|"q"]
   with basis in {"x","y","z"}). The user supplies basisMap mapping each
   basis label to the list of shot-row indices in `tab` belonging to that
   basis. *)
iIQAnalysisReadyTabular[tab_Tabular, elem_, basisMap_Association] :=
  Enclose @ Module[{nRows = Length[tab], cols},
    cols = Catenate @ KeyValueMap[Function[{basis, shotIdx},
      ConfirmAssert[
        AllTrue[shotIdx, 1 <= # <= nRows &],
        Message[QUAFetch::badbasisshots, basis,
                First[Select[shotIdx, Not[1 <= # <= nRows] &], None],
                nRows]];
      {ExtendedKey[basis, "i"] -> Normal[tab[shotIdx, ExtendedKey[elem, "I"]]],
       ExtendedKey[basis, "q"] -> Normal[tab[shotIdx, ExtendedKey[elem, "Q"]]]}],
      basisMap];
    ToTabular[cols, "Columns"]
  ];


(* ============================================================================ *)
(*  Schema-driven reshape (primary path)                                        *)
(* ============================================================================ *)

(* These functions reshape the raw {name -> array} stream dict into a Tabular
   using the IR result schema (IR`iIRResultSchema), so the layout is driven by
   QUALink's own semantic model rather than by QUA stream-name conventions. The
   legacy name-sniffing path below is the fallback for jobs without a schema-
   bearing IR (e.g. hand-built test jobs with Program -> None). *)

(* Axis labels (outer -> inner) for one fetched array, from its rank plus the
   descriptor's PerShot / InnerAxis flags. A per-shot scalar nests {Shot, Sweep};
   a vector mode nests {Sweep..., Inner}; raw ADC (no sweep buffer) nests {Inner}.
   Sweep axes beyond the first are labelled SweepIndex2, SweepIndex3, ... *)
iAxisLabels[desc_Association, arr_] := Module[
  {rank = ArrayDepth[arr], hasInner, hasShot, nSweep},
  hasInner = desc["InnerAxis"] =!= None;
  hasShot  = TrueQ[desc["PerShot"]];
  nSweep   = Max[rank - Boole[hasInner] - Boole[hasShot], 0];
  Join[
    If[hasShot, {"Shot"}, {}],
    Table["SweepIndex" <> If[k == 1, "", ToString[k]], {k, nSweep}],
    If[hasInner, {desc["InnerAxis"]}, {}]
  ]];

(* Index columns for a row grid, in canonical order: Shot?, SweepIndex,
   SweepValue, then any inner / extra-sweep axes in grid order. SweepValue maps
   through sweepValues when the lengths agree, else falls back to the index
   (mirrors the legacy builder). *)
iIndexColumns[gridLabels_List, gridDims_List, gridRows_List, sweepValues_List] :=
  Module[{posOf, sweepPos, sweepLen, sweepIdx, lead, rest},
    posOf[lbl_] := First[FirstPosition[gridLabels, lbl, {0}]];
    sweepPos = posOf["SweepIndex"];
    lead = Join[
      If[posOf["Shot"] > 0, {"Shot" -> gridRows[[All, posOf["Shot"]]]}, {}],
      If[sweepPos > 0,
        (sweepIdx = gridRows[[All, sweepPos]];
         sweepLen = gridDims[[sweepPos]];
         {"SweepIndex" -> sweepIdx,
          "SweepValue" -> If[Length[sweepValues] === sweepLen,
            sweepValues[[sweepIdx]], sweepIdx]}),
        {}]
    ];
    rest = MapIndexed[
      Function[{lbl, p}, lbl -> gridRows[[All, First[p]]]],
      gridLabels] // Cases[#, (lbl_ -> col_) /;
        ! MemberQ[{"Shot", "SweepIndex"}, lbl]] &;
    Join[lead, rest]
  ];

(* One descriptor's value column, aligned to the fine grid. A descriptor whose
   own axes equal the grid contributes Flatten[arr] (row-major, matching
   Tuples). A coarser descriptor (its axes are a prefix of the grid, e.g.
   TimeTagging counts vs the per-tag times grid) is broadcast along the extra
   axes. *)
iValueColumn[elem_, desc_Association, arr_, labels_List,
             gridLabels_List, gridRows_List] :=
  ExtendedKey[elem, desc["Role"]] -> If[
    labels === gridLabels,
    Flatten[arr],
    With[{pos = Flatten[FirstPosition[gridLabels, #] & /@ labels]},
      Extract[arr, #[[pos]]] & /@ gridRows]
  ];

(* Magnitude / Phase for any I/Q-like quadrature pair on the fine grid. *)
iMagPhaseColumns[elem_, descs_List] := Module[{role, pick, iD, qD, iP, qP},
  role[r_] := SelectFirst[descs, #["Role"] === r &, Missing[]];
  pick = SelectFirst[{{"I", "Q"}, {"ADC_I", "ADC_Q"}},
    AllTrue[#, ! MissingQ[role[#]] &] &, Missing[]];
  If[MissingQ[pick], Return[{}]];
  {iD, qD} = role /@ pick;
  iP = Developer`ToPackedArray[Flatten[N[iD["Data"]]]];
  qP = Developer`ToPackedArray[Flatten[N[qD["Data"]]]];
  If[Length[iP] === 0 || Length[qP] === 0, Return[{}]];
  {ExtendedKey[elem, "Magnitude"] -> Developer`ToPackedArray[Sqrt[iP^2 + qP^2]],
   ExtendedKey[elem, "Phase"]     -> Developer`ToPackedArray[ArcTan[iP, qP]]}
];

(* One element's index + value columns, plus its axis signature for the
   homogeneous-merge decision. *)
iElementResult[elem_, descs_List, sweepValues_List] := Module[
  {arrs, labelsList, dimsList, fineIdx, gridLabels, gridDims, gridRows,
   valueCols},
  arrs       = #["Data"] & /@ descs;
  labelsList = MapThread[iAxisLabels, {descs, arrs}];
  dimsList   = Dimensions /@ arrs;
  fineIdx    = First @ Ordering[Length /@ labelsList, -1];
  gridLabels = labelsList[[fineIdx]];
  gridDims   = dimsList[[fineIdx]];
  gridRows   = Tuples[Range /@ gridDims];   (* row-major, matches Flatten *)
  valueCols  = MapThread[
    iValueColumn[elem, #1, #2, #3, gridLabels, gridRows] &,
    {descs, arrs, labelsList}];
  <|"Labels" -> gridLabels, "Dims" -> gridDims,
    "Index"  -> iIndexColumns[gridLabels, gridDims, gridRows, sweepValues],
    "Values" -> Join[valueCols, iMagPhaseColumns[elem, descs]]|>
];

(* Top of the schema path. Returns a Tabular when readout elements share one
   axis signature (single or homogeneous-multiplexed), or an Association
   <|elem -> Tabular|> when modes are heterogeneous. *)
iResultFromSchema[usable_List, sweepValues_List] := Module[
  {grouped, results, sigs},
  grouped = GroupBy[usable, #["Element"] &];
  results = Association @ KeyValueMap[
    #1 -> iElementResult[#1, #2, sweepValues] &, grouped];
  sigs = {#["Labels"], #["Dims"]} & /@ Values[results];
  Which[
    Length[results] === 1,
      With[{r = First[results]},
        ToTabular[Join[r["Index"], r["Values"]], "Columns"]],
    SameQ @@ sigs,
      With[{r = First[results]},
        ToTabular[Join[r["Index"],
          Catenate[#["Values"] & /@ Values[results]]], "Columns"]],
    True,
      ToTabular[Join[#["Index"], #["Values"]], "Columns"] & /@ results
  ]
];


(* ============================================================================ *)
(*  Gate-level results (Door B): bit register -> counts                         *)
(* ============================================================================ *)

(* A gate-level job (QUAProgram[qasm, conn]) returns a single classical bit
   register stream (e.g. "c"): a flat list of one single-bit save per clbit per
   shot, interleaved across shots, length num_shots * total_clbits (the shape
   IQCC's own extract_probabilities consumes). Reshape it into one Tabular row
   per observed bitstring with Counts and Probability. The clbit -> qubit map
   travels on the job (job["Program"]["ClbitMap"]) for notebook-side alignment to
   QF's qubit order. Returns an empty Tabular when the stream is absent or its
   length is not a multiple of the clbit count, rather than guessing. *)
iGateLevelResult[streams_Association, progData_Association] := Module[
  {reg, nclb, rawFlat, bits, outOfRange, mat, bitstrings, counts, total},
  reg  = First[Lookup[progData, "StreamNames", {"c"}], "c"];
  nclb = Lookup[progData, "ClbitCount", 0];
  rawFlat = Flatten @ Lookup[streams, reg, {}];
  If[nclb <= 0 || rawFlat === {} || ! Divisible[Length[rawFlat], nclb],
    Return[Tabular[<||>]]];
  (* A measured bit may arrive as a boolean (the cloud adapter), an integer, or
     a real depending on the qm-qua / iqcc adapter version; canonicalize each
     entry to a 0/1 bit. Anything that is neither a boolean nor a number is an
     unrecognized stream shape: surface it loudly rather than emit junk labels. *)
  bits = Replace[rawFlat, {True -> 1, False -> 0, x_?NumericQ :> Round[x]}, {1}];
  If[! VectorQ[bits, IntegerQ],
    Message[QUAFetch::bitstream, reg]; Return[Tabular[<||>]]];
  outOfRange = DeleteCases[Union[bits], 0 | 1];
  If[outOfRange =!= {}, Message[QUAFetch::bitvalue, reg, outOfRange]];
  mat        = Partition[bits, nclb];          (* {nshots, nclb}, each 0/1 *)
  bitstrings = StringJoin /@ Map[ToString, mat, {2}];
  counts     = ReverseSort @ Counts[bitstrings];
  total      = Total[counts];
  ToTabular[{
    "Bitstring"   -> Keys[counts],
    "Counts"      -> Values[counts],
    "Probability" -> N[Values[counts] / total]
  }, "Columns"]
];


(* ============================================================================ *)
(*  QUAFetch                                                                    *)
(* ============================================================================ *)

QUAFetch[job_QUAExecute] := Module[
  {jobData = job[[1]], progData, streams,
   sweepValues, measurementModes, schema, usable, unsurfaced,
   resonatorNames, candidateElems, elems, perShotElems},

  If[jobData["Status"] === "Error",
    Message[QUAFetch::jobError, ToString[jobData["Error"]]];
    Return[Failure["JobError",
      <|"MessageTemplate" :> QUAFetch::jobError,
        "MessageParameters" -> {ToString[jobData["Error"]]}|>
    ]];
  ];

  progData = With[{p = Lookup[jobData, "Program", <||>]},
    If[MatchQ[p, _[_Association]], p[[1]], <||>]];
  streams  = If[KeyExistsQ[jobData, "Streams"] && AssociationQ[jobData["Streams"]],
    jobData["Streams"], <||>];

  (* Gate-level (Door B) jobs carry a bit register, not I/Q demod streams, and
     no IR -- route them to the counts reshape before the I/Q machinery. *)
  If[Lookup[progData, "Kind", None] === "GateLevel",
    Return @ iGateLevelResult[streams, progData]];

  sweepValues      = Lookup[progData, "SweepValues", {}];
  measurementModes = Lookup[progData, "Measurement", <||>];

  (* Primary: schema-driven reshape when the program carries a schema-bearing IR.
     Each descriptor gains a "Data" field from the fetched streams. An element is
     surfaceable when it has a meta-resolved name with non-empty data; streams
     with data but no descriptor are flagged, not silently dropped. *)
  schema = WolframQuantumComputation`QUALink`IR`iIRResultSchema[
    Lookup[progData, "IR", Missing["NoIR"]]];
  schema = Map[
    Append[#, "Data" -> iSqueezeSingleton[N[Lookup[streams, #["Name"], {}]]]] &,
    schema];
  unsurfaced = Cases[schema,
    d_ /; MissingQ[d["Element"]] && Length[d["Data"]] > 0 :> d["Name"]];
  If[unsurfaced =!= {}, Message[QUAFetch::unsurfaced, unsurfaced]];
  usable = Select[schema, ! MissingQ[#["Element"]] && Length[#["Data"]] > 0 &];
  If[usable =!= {}, Return[iResultFromSchema[usable, sweepValues]]];

  (* Fallback: legacy name-sniffing for jobs without a schema-bearing IR
     (e.g. hand-built test jobs with Program -> None). *)
  (* Resolve the readout element names. Multiplexed streams carry "I_<elem>";
     a single-readout program carries flat "I"/"Q". Union the explicitly
     measured elements with any mux stream elements, and fall back to the
     program's Readout-type element (or "Resonator") when only flat I/Q is
     present. *)
  resonatorNames = DeleteDuplicates @ Join[
    StringDrop[#, 2] & /@ Select[Keys[streams], StringStartsQ[#, "I_"] &],
    StringDrop[#, 2] & /@ Select[Keys[streams], StringStartsQ[#, "Q_"] &]];
  candidateElems = DeleteDuplicates @ Join[
    Keys[measurementModes],
    resonatorNames,
    If[resonatorNames === {} && Length[Lookup[streams, "I", {}]] > 0,
      With[{ro = Keys @ Select[Lookup[progData, "Elements", <||>],
                   MatchQ[#["Type"], "Readout"] &]},
        If[ro === {}, {"Resonator"}, {First[ro]}]],
      {}]];

  (* Keep only elements that actually have I/Q streams. *)
  elems = Select[candidateElems, Length[iFetchIQ[streams, #][[1]]] > 0 &];
  perShotElems = Select[elems,
    TrueQ[Lookup[measurementModes, #, <||>]["SaveAll"]] &];

  iBuildResultTabular[streams, elems, perShotElems, sweepValues]
];


End[]; (* `Private` *)

EndPackage[];
