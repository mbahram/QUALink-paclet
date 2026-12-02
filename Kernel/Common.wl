(* ::Package:: *)

(* WolframQuantumComputation`QUALink`Common` -- Helpers shared by multiple submodules.
   Loaded by QUALink.wl right after Inference.wl so any later submodule can
   reference these symbols via WolframQuantumComputation`QUALink`Common`<name>. *)

BeginPackage["WolframQuantumComputation`QUALink`Common`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- keep public helpers in this file's context so
   messages and definitions inside `Private`` resolve back here via
   $ContextPath, while Module locals stay scoped to Private. *)
{
  iPack, iMakeSparse,
  iQUAIcon, iQUASummaryBox, iQUAValidQ,
  iPropertyGuideDrill, $iPropertyGuideEmpty,
  iPyString,
  iCheckTransmonLab
};

Begin["`Private`"];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Python string-literal escaping \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]
   Any user-controlled string spliced into generated QUA Python (addresses,
   backend names, job IDs, element/pulse names) goes through here. InputForm
   emits a double-quoted, backslash-escaped literal that Python parses the same
   way. This closes the injection surface where raw '<>' splices left quotes
   unescaped. The literal includes its own surrounding quotes, so callers drop
   the quotes they used to wrap the splice. *)

iPyString[s_String] := ToString[s, InputForm];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Packed-array conversion helpers \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]
   Centralizing here lets callers across files use the same names instead of
   reaching into QUAControllerSimulate's context for the originals. *)

iPack[arr_List] := Developer`ToPackedArray[arr];

iMakeSparse[arr_List] := SparseArray[arr];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] BoxForm wrapper: per-head MakeBoxes boilerplate \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]
   Encapsulates the icon construction + ArrangeSummaryBox call so each of
   the 7 head formatters in Formatting.wl just passes its color/label and
   the two row lists. *)

iQUAIcon[color_, label_String] := Graphics[{
    color, Disk[{0, 0}, 1],
    White, Text[Style[label, Bold, 9, FontFamily -> "Helvetica"], {0, 0}]
  },
  ImageSize -> Dynamic @ {Automatic,
    3.5 (CurrentValue["FontCapHeight"] / AbsoluteCurrentValue[Magnification])},
  PlotRange -> {{-1.2, 1.2}, {-1.2, 1.2}},
  Background -> None];

iQUASummaryBox[name_String, obj_, color_, iconLabel_String,
               above_, below_, format_] :=
  BoxForm`ArrangeSummaryBox[
    name, obj, iQUAIcon[color, iconLabel],
    above, below, format,
    "Interpretable" -> Automatic];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Object-validity predicate for the MakeBoxes guards \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]
   Each formatter in Formatting.wl guards on iQUAValidQ[obj] so a malformed or
   empty wrapper (e.g. QUAProgram[<||>]) renders WL's default Head[<|...|>]
   instead of a misleading summary box. The check is one distinguishing key per
   head -- the key its constructor always writes -- not deep validation. *)

iQUAValidQ[QUAProgram[d_Association]]    := KeyExistsQ[d, "Elements"];
iQUAValidQ[QUAConnect[d_Association]]    := KeyExistsQ[d, "Address"];
iQUAValidQ[QUAControllerSimulate[d_Association]]   := KeyExistsQ[d, "Source"];
iQUAValidQ[QUAExecute[d_Association]]    := KeyExistsQ[d, "Status"];
iQUAValidQ[QUAPhysics[d_Association]]    := KeyExistsQ[d, "Model"];
iQUAValidQ[_] := False;


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] PropertyGuide drill-down driver \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]
   Per-head guide tables map property names to lists of row Associations.
   The driver returns a Dataset of the matching rows, with a generic
   "no nested structure" fallback when the property isn't drillable. *)

$iPropertyGuideEmpty = {<|"Key" -> "-", "Type" -> "-",
   "Description" -> "This property has no nested structure"|>};

iPropertyGuideDrill[table_Association, prop_String] :=
  Dataset @ Lookup[table, prop, $iPropertyGuideEmpty];


(* Runtime guard for the physics functions: True when TransmonLab is loaded;
   otherwise issues QUAPhysics::TransmonLabMissing and returns False. *)
iCheckTransmonLab[_String] :=
  With[{loaded = MemberQ[$Packages, "WolframQuantumComputation`TransmonLab`"]},
    If[!loaded, Message[WolframQuantumComputation`QUALink`QUAPhysics::TransmonLabMissing]];
    loaded
  ];


End[]; (* `Private` *)

EndPackage[];
