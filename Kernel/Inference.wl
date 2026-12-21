(* ::Package:: *)

(* WolframQuantumComputation`QUALink`Inference` -- LO/IF split, port assignment, experiment name detection *)

BeginPackage["WolframQuantumComputation`QUALink`Inference`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- public helpers and constants of this submodule.
   See CLAUDE.md "Submodule context layout". *)
{
  iInferLOIF,
  iClassifyElement,
  iParseWiringPort, iResolvePortField, iParseWiringEntry, iWiringIsLF, iFEMTypeAssoc,
  iLFPortRecords, iPortKey, $lfPortFields,
  iElementPortFromRec, iHardwareFromWiring, iHardwareFillUpconverters,
  iTWPAPumpsFromState,
  iAssignPortsFromHardware, iAssignPortsStep, iAssignPorts,
  $standardSweepKeys, $reservedKeys,
  iIsStandardSweep, iIsReservedKey, iIsCustomSweep,
  iRuleLooksLikeElement, iClassifySweep,
  iExperimentFlags, iCustomSweepName, iFirstCustomSweepKey,
  iSequenceName, iWaitSweepName, iDetectExperimentName,
  iParseSequenceItem, iParseSequence
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

iInferLOIF::badfreq =
  "frequency `1` is not numeric Hz (head `2`). LO/IF split requires a real \
number; returning <|\"LO\" -> Indeterminate, \"IF\" -> Indeterminate|> so the \
broken value propagates visibly into downstream config rather than silently.";

iHardwareFromWiring::badqubit =
  "qubit `1` (referenced by qubitMap target `2`) is not present in \
wiring.qubits.";

iHardwareFromWiring::badport =
  "no opx_output port found for qubitMap target `1`. Check \
wiring.qubits.<q>.<line>.opx_output.";

iAssignPortsFromHardware::badspec =
  "element `1` has a Failure spec from iHardwareFromWiring (tag `2`); \
skipping port assignment for this element. Downstream config will see only \
the Controller fallback.";

iDetectExperimentName::badrules =
  "expected a List of rules; got `1` (head `2`). Returning generic name \
\"Experiment\".";

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  LO / IF Frequency Split                                                   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Given an RF frequency (Hz), compute LO and IF such that RF = LO + IF.
   LO is rounded to nearest 100 MHz. IF is constrained to [-400 MHz, +400 MHz]. *)

iInferLOIF[freq_?NumericQ] := Module[
  {loStep = 100*^6,
   lo = Round[freq, 100*^6],
   ifreq},
  ifreq = freq - lo;
  (* If IF exceeds 400 MHz, step the LO by 100 MHz so IF stays in band *)
  If[Abs[ifreq] > 400*^6,
    lo = lo + Sign[ifreq] * loStep;
    ifreq = freq - lo;
  ];
  <|"LO" -> lo, "IF" -> Round[ifreq]|>
];

(* For DC elements, no LO/IF split needed *)
iInferLOIF[0] := <|"LO" -> 0, "IF" -> 0|>;
iInferLOIF[0.] := <|"LO" -> 0, "IF" -> 0|>;

iInferLOIF[x_] := (
  Message[iInferLOIF::badfreq, x, Head[x]];
  <|"LO" -> Indeterminate, "IF" -> Indeterminate|>
);


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Element Classification                                                    *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Classify an element rule as "Drive", "Readout", or "DC" *)

(* Drive: "Elem" -> {freq, function} *)
iClassifyElement[_String -> {freq_?NumericQ, _}] := "Drive" /; freq > 0;

(* Drive with iterator: "Elem" -> {freq, expr, {t, min, max}} *)
iClassifyElement[_String -> {freq_?NumericQ, _, {_Symbol, _?NumericQ, _?NumericQ}}] :=
  "Drive" /; freq > 0;

(* Drive with sequence: "Elem" -> {freq, {pulse1, "Wait", pulse2, ...}} *)
iClassifyElement[_String -> {freq_?NumericQ, _List}] := "Drive" /; freq > 0;

(* Readout: "Elem" -> freq (bare number) *)
iClassifyElement[_String -> freq_?NumericQ] := "Readout" /; freq > 0;

(* Readout with custom pulse: "Elem" -> {freq, pulse} where freq matches readout range *)
(* Readout with iterator: "Elem" -> {freq, expr, {t, min, max}} -- classified as Drive;
   user should use "Resonator" -> freq for standard readout *)

(* DC: "Elem" -> {0, "DC"} *)
iClassifyElement[_String -> {0, "DC"}] := "DC";
iClassifyElement[_String -> {0., "DC"}] := "DC";

(* Flux: "Elem" -> {0, fluxPulseSpec} -- a played, baseband flux pulse on a
   z/flux line. Distinct from {0, "DC"} (a static idle bias) and from a Drive
   (which needs freq > 0). The spec is any played waveform shape: a sample
   list, a named shape ("Square"), a constant amplitude, an
   InterpolatingFunction / NumericArray, or a symbolic {expr, {t, min, max}}.
   This is the z line that carries a native cz flux trajectory. *)
iClassifyElement[_String -> {0 | 0., _, {_Symbol, _?NumericQ, _?NumericQ}}] := "Flux";
iClassifyElement[_String -> {0 | 0., spec_}] := "Flux" /; spec =!= "DC";

(* Fallback -- silent on purpose. iProcessElements calls iClassifyElement on
   EVERY rule (including sweep keys like "Duration", "Averages") and uses
   "Unknown" as the filter signal "skip, not an element". Adding a Message
   here would noise-up every legitimate non-element rule. *)
iClassifyElement[_] := "Unknown";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Port Assignment                                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Auto-assign OPX ports to elements.
   Drive/Readout: 2 analog outputs (I/Q). Readout also gets 2 analog inputs + 1 digital output.
   DC: 1 analog output. *)

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Wiring Parser -- build Hardware assoc from IQCC cloud wiring data          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Parse a wiring port-pointer string like "#/ports/mw_outputs/con1/1/2" into
   its components. Returns Association with Kind / Controller / FEM / Port,
   or <||> on malformed input. *)
iParseWiringPort[s_String] := Module[{cleaned, parts},
  cleaned = StringTrim[StringReplace[s, StartOfString ~~ "#" -> ""], "/"];
  parts = StringSplit[cleaned, "/"];
  (* Expected: {"ports", kind, con, fem, port} OR {kind, con, fem, port} *)
  parts = If[Length[parts] >= 5 && parts[[1]] === "ports", Rest[parts], parts];
  If[Length[parts] >= 4,
    <|
      "Kind"       -> parts[[1]],
      "Controller" -> parts[[2]],
      "FEM"        -> ToExpression[parts[[3]]],
      "Port"       -> ToExpression[parts[[4]]]
    |>,
    <||>
  ]
];
iParseWiringPort[_] := <||>;


(* Follow a QuAM port pointer ("#/ports/<kind>/<con>/<fem>/<port>") into the
   cloud `ports` document and read one leaf field (e.g. "full_scale_power_dbm").
   `ports` is the state blob's "ports" section (mw_outputs / mw_inputs /
   analog_* keyed dict); its fem/port keys are JSON string keys, so we walk
   with the raw string segments of the pointer (same convention as
   QUAConnect's iResolveAbsoluteAlias). Returns the field value, or a
   Missing[...] when the pointer is malformed, the path is absent, or the
   leaf doesn't carry the field, so callers can apply their own default. *)
iResolvePortField[ports_Association, ref_String, field_String] :=
  Module[{leaf},
    If[!StringStartsQ[ref, "#/ports/"], Return[Missing["BadPortRef", ref]]];
    leaf = Fold[
      Function[{cur, key},
        If[AssociationQ[cur], Lookup[cur, key, Missing["KeyAbsent", key]], cur]],
      ports,
      StringSplit[StringDrop[ref, 8], "/"]];
    If[AssociationQ[leaf], Lookup[leaf, field, Missing["KeyAbsent", field]], leaf]
  ];
iResolvePortField[_, _, _] := Missing["NoPorts"];


(* Build a Hardware assoc from an IQCC wiring dict plus a user-supplied
   qubitMap that names which element maps to which qubit/line.

   wiring     : the Association returned by qc.state.get_latest('wiring').data
                (shape: <|"wiring" -> <|"qubits" -> <|qN -> <|xy, rr, z -> ...|>|>, ...|>, ...|>).
   qubitMap   : <|elementName -> "qX.line"|>, e.g. <|"Qubit" -> "qA1.xy"|>.
   optionRules: the full option-rule list from QUAProgram (for future
                per-element Band/Power/LO overrides; unused in the current baseline).
   ports      : the state blob's "ports" section (mw_outputs / mw_inputs /
                analog_* dict). Each element's opx_output pointer is resolved
                against it to read the calibrated full_scale_power_dbm. Empty
                <||> (the default) makes every Power fall back to -3 dBm.

   Defaults: Band 2; Power from ports[...].full_scale_power_dbm, falling back
   to -3 dBm when the ports doc is empty or lacks the port; LO derived from
   element frequency by the caller (stitched into FEMs.Upconverters after
   iProcessElements runs). This function resolves ports + gives each element a
   unique upconverter index on its FEM. The LO values are filled in later by
   iHardwareFillUpconverters (called from QUAProgram after iProcessElements). *)
(* Pass 1: parse one qubitMap entry into either a raw record (Association
   carrying Line/FEM/Port/InputPort/Controller/Kind plus the per-port fields
   resolved from the ports doc) or a typed Failure. No upconverter index here;
   iHardwareFillUpconverters assigns it per port once element LOs are known. *)

iParseWiringEntry[qubits_Association, ports_Association][elemName_ -> target_] :=
  With[{parts = If[StringQ[target], StringSplit[target, "."], {}]},
    Which[
      Length[parts] < 2,
        elemName -> <||>,
      Lookup[qubits, parts[[1]], <||>] === <||>,
        (Message[iHardwareFromWiring::badqubit, parts[[1]], target];
         elemName -> Failure["BadQubit", <|
           "MessageTemplate"   :> iHardwareFromWiring::badqubit,
           "MessageParameters" -> {parts[[1]], target},
           "Qubit"  -> parts[[1]],
           "Target" -> target|>]),
      True,
        With[{lineEntry = Lookup[qubits[parts[[1]]], parts[[2]], <||>], line = parts[[2]]},
          With[{outRef = Lookup[lineEntry, "opx_output", ""],
                inRef  = Lookup[lineEntry, "opx_input", ""]},
            With[{outSpec = iParseWiringPort[outRef], inSpec = iParseWiringPort[inRef]},
              If[outSpec === <||>,
                (Message[iHardwareFromWiring::badport, target];
                 elemName -> Failure["BadPort", <|
                   "MessageTemplate"   :> iHardwareFromWiring::badport,
                   "MessageParameters" -> {target},
                   "Target" -> target|>]),
                elemName -> Join[
                  <|
                    "Line"       -> line,
                    "FEM"        -> outSpec["FEM"],
                    "Port"       -> outSpec["Port"],
                    "InputPort"  -> If[inSpec === <||>, Automatic, inSpec["Port"]],
                    "Controller" -> outSpec["Controller"],
                    "Kind"       -> Lookup[outSpec, "Kind", "mw_outputs"],
                    (* Calibrated per-port fields. Each opx_output / opx_input
                       pointer resolves into the state ports doc; a Missing or
                       Null resolution is dropped by iElementPortFromRec so the
                       config emitter applies its own default (Power -> -3 dBm,
                       Band -> the FEM band, schema defaults for the rest). *)
                    "Power"      -> iResolvePortField[ports, outRef, "full_scale_power_dbm"],
                    "Band"         -> iResolvePortField[ports, outRef, "band"],
                    "Delay"        -> iResolvePortField[ports, outRef, "delay"],
                    "Shareable"    -> iResolvePortField[ports, outRef, "shareable"],
                    "SamplingRate" -> iResolvePortField[ports, outRef, "sampling_rate"]
                  |>,
                  (* Input-port fields (readout lines only). lo_mode keeps the
                     MW-FEM downconversion LO active across the whole sequence;
                     without it a readout delayed past the LO gate window
                     demodulates to zero (hardware-proven, 2026-07-08). *)
                  If[inSpec === <||>, <||>,
                    <|
                      "LoMode"            -> iResolvePortField[ports, inRef, "lo_mode"],
                      "InputBand"         -> iResolvePortField[ports, inRef, "band"],
                      "InputSamplingRate" -> iResolvePortField[ports, inRef, "sampling_rate"],
                      "InputShareable"    -> iResolvePortField[ports, inRef, "shareable"],
                      "InputGainDb"       -> iResolvePortField[ports, inRef, "gain_db"]
                    |>]
                ]]]]]
    ]];

iWiringIsLF[rec_Association] :=
  StringStartsQ[Lookup[rec, "Kind", ""], "analog_"];
iWiringIsLF[_] := False;

(* Per-FEM type classification used by femsOut. A FEM is LF if any element
   routed to it used an analog_* port kind. The Cases pattern needs parens
   around the LHS -- WL parses `_ -> r_Association /; cond :> rhs` as
   `_ -> (r_Association /; cond :> rhs)`, which is not the intended
   "(rule-pattern with condition) :> rhs". *)
iFEMTypeAssoc[recs_, femSlot_, defaultBand_, ports_Association,
              controller_String] :=
  With[{kinds = Cases[recs,
      (_ -> r_Association /; AssociationQ[r] && Lookup[r, "FEM", None] === femSlot)
        :> Lookup[r, "Kind", "mw_outputs"]]},
    If[AnyTrue[kinds, StringStartsQ[#, "analog_"] &],
      <|"Type"           -> "LF",
        "OutputMode"     -> "direct",
        "SamplingRate"   -> 1000000000,
        "UpsamplingMode" -> "mw",
        "Ports"          -> iLFPortRecords[ports, controller, femSlot]|>,
      <|"Type"                   -> "MW",
        "Band"                   -> defaultBand,
        "Upconverters"           -> <||>,
        "DownconverterFrequency" -> None|>
    ]];

(* Calibrated LF-FEM output-port records, read off the state ports doc for
   every analog output of one FEM: <|port -> <|field -> value|>|>. A flux
   line's timing (delay), DAC interpolation (upsampling_mode) and the
   pre-distortion filters that undo the line's step response
   (feedforward / exponential / exponential_dc_gain / high_pass) are
   properties of the physical port, so they are carried for every port the
   device documents, whether a program element or only a flux-bias offset
   lands on it. Null or absent fields are dropped so the config emitter
   applies the schema default. *)
$lfPortFields = <|
  "delay"               -> "Delay",
  "output_mode"         -> "OutputMode",
  "upsampling_mode"     -> "UpsamplingMode",
  "sampling_rate"       -> "SamplingRate",
  "shareable"           -> "Shareable",
  "feedforward_filter"  -> "FeedforwardFilter",
  "exponential_filter"  -> "ExponentialFilter",
  "exponential_dc_gain" -> "ExponentialDCGain",
  "high_pass_filter"    -> "HighPassFilter"|>;

iLFPortRecords[ports_Association, controller_String, fem_] :=
  With[{byPort = Lookup[
      Lookup[Lookup[ports, "analog_outputs", <||>], controller, <||>],
      ToString[fem], <||>]},
    If[!AssociationQ[byPort], <||>,
      Association @ KeyValueMap[
        Function[{port, rec},
          iPortKey[port] -> DeleteCases[
            KeyMap[$lfPortFields, KeyTake[rec, Keys[$lfPortFields]]],
            _Missing | Null]],
        Select[byPort, AssociationQ]]]];
iLFPortRecords[_, _, _] := <||>;

(* A ports-doc port key as the port number the config uses: a string of digits
   reads as an integer, anything else stays as given (never evaluated). *)
iPortKey[port_String] /; StringMatchQ[port, DigitCharacter ..] := FromDigits[port];
iPortKey[port_] := port;

(* Per-MW-element record -> final port spec. LF elements get the minimal spec;
   failures pass through. The upconverter index defaults to 1 here: MW-FEM
   upconverters are a per-port resource, and iHardwareFillUpconverters assigns
   the final per-port index once element LOs are known. Per-port fields
   resolved off the state ports doc (Band, Delay, Shareable, SamplingRate,
   LoMode, and the input-side variants) ride through when present; Missing /
   Null resolutions are dropped so the config emitter applies its own
   defaults. *)
iElementPortFromRec[defaultBand_, defaultPower_][elemName_ -> rec_] :=
  Which[
    FailureQ[rec],
      elemName -> rec,
    !AssociationQ[rec] || !KeyExistsQ[rec, "FEM"],
      elemName -> <||>,
    iWiringIsLF[rec],
      elemName -> <|
        "Line" -> rec["Line"],
        "FEM"  -> rec["FEM"],
        "Port" -> rec["Port"]|>,
    True,
      elemName -> Join[
        <|
          "Line"        -> rec["Line"],
          "FEM"         -> rec["FEM"],
          "Port"        -> rec["Port"],
          "Upconverter" -> 1,
          "Band"        -> With[{b = Lookup[rec, "Band", Missing[]]},
            If[NumericQ[b], b, defaultBand]],
          "Power"       -> With[{p = Lookup[rec, "Power", Missing[]]},
            If[NumericQ[p], p, defaultPower]]
        |>,
        DeleteCases[
          KeyTake[rec, {"Delay", "Shareable", "SamplingRate", "LoMode",
            "InputBand", "InputSamplingRate", "InputShareable", "InputGainDb"}],
          _Missing | Null],
        If[rec["Line"] === "rr",
          <|"InputPort" -> If[rec["InputPort"] === Automatic, rec["Port"], rec["InputPort"]]|>,
          <||>]]
  ];

iHardwareFromWiring[wiring_Association, qubitMap_Association, optionRules_List,
                    ports_Association : <||>] :=
  Module[{qubits, rawPairs, ctrlRec, controller,
          elementPortsOut, femSlots, femsOut,
          defaultBand = 2, defaultPower = -3},

    qubits = Lookup[Lookup[wiring, "wiring", <||>], "qubits", <||>];

    (* Pass 1: parse each entry into elemName -> rec | Failure | <||>. *)
    rawPairs = iParseWiringEntry[qubits, ports] /@ Normal[qubitMap];

    (* Controller: last successful entry wins (matches the original Do[]'s
       last-write semantics for ctrl). Fall back to "con1". *)
    ctrlRec = Last[
      Cases[rawPairs,
        (_ -> r_Association /; KeyExistsQ[r, "Controller"]) :> r["Controller"]],
      "con1"];
    controller = If[StringQ[ctrlRec], ctrlRec, "con1"];

    (* Pass 2: build the final per-element port specs. Upconverter indices are
       per-port and depend on element LOs, so they are assigned later by
       iHardwareFillUpconverters. *)
    elementPortsOut = Association[
      iElementPortFromRec[defaultBand, defaultPower] /@ rawPairs];

    (* FEMs dict: one entry per unique FEM, classified MW vs LF. *)
    femSlots = DeleteDuplicates @ DeleteCases[
      Cases[rawPairs, (_ -> r_Association) :> Lookup[r, "FEM", None]],
      None];
    femsOut = AssociationMap[
      iFEMTypeAssoc[rawPairs, #, defaultBand, ports, controller] &, femSlots];

    <|
      "Type"         -> "OPX1000",
      "Controller"   -> controller,
      "FEMs"         -> femsOut,
      "ElementPorts" -> elementPortsOut
    |>
  ];


(* Fill the per-port upconverter tables and per-FEM DownconverterFrequency
   from the processed elementsData (which has LOs from iInferLOIF, or the QPU
   calibration). Called by QUAProgram after iProcessElements. Returns the
   updated Hardware assoc.

   MW-FEM upconverters are a per-port resource: each analog output port
   carries its own bank, indexed from 1. For every (FEM, port) this pass
   collects the distinct LOs of the elements that play on the port, in
   element order:
     - femSpec["PortUpconverters"] -> <|port -> {lo1, ...}|> drives the
       analog_outputs emission (a single-LO port emits the scalar
       upconverter_frequency of the device schema; a multi-LO port emits the
       indexed upconverters dict);
     - each ElementPorts spec gets "Upconverter" -> the 1-based position of
       its LO on its port, and "LO" -> its own LO, so the element's
       MWInput.upconverter always names the port entry carrying its
       frequency. *)
iHardwareFillUpconverters[hardware_Association, elementsData_Association] :=
  If[Lookup[hardware, "Type", None] =!= "OPX1000", hardware,
    Module[{elementPorts, recs, losByFemPort, upIdxFor, femIdToDownLO,
            elementPortsOut, femsOut},
      elementPorts = Lookup[hardware, "ElementPorts", <||>];

      (* One {elemName, fem, port, lo, isReadout} record per routed element. *)
      recs = KeyValueMap[
        Function[{elemName, spec},
          If[!AssociationQ[spec] || !KeyExistsQ[elementsData, elemName] ||
             !KeyExistsQ[spec, "FEM"],
            Nothing,
            {elemName, Lookup[spec, "FEM"], Lookup[spec, "Port", None],
             Lookup[elementsData[elemName], "LO", 0],
             Lookup[spec, "Line", None] === "rr"}]],
        elementPorts];

      (* Distinct LOs per (FEM, port), in element order: position = index. *)
      losByFemPort = GroupBy[recs, ({#[[2]], #[[3]]} &) -> (#[[4]] &),
        DeleteDuplicates];
      upIdxFor[fem_, port_, lo_] := First @ FirstPosition[
        Lookup[losByFemPort, Key[{fem, port}], {lo}], lo, {1}];

      (* Last readout's LO per FEM keeps the downconverter aligned with the
         readout chain (last-write semantic, matching the wiring order). *)
      femIdToDownLO = GroupBy[Select[recs, Last], (#[[2]] &) -> (#[[4]] &), Last];

      elementPortsOut = Association @ KeyValueMap[
        Function[{elemName, spec},
          elemName -> If[!AssociationQ[spec] || !KeyExistsQ[spec, "FEM"] ||
              !KeyExistsQ[elementsData, elemName],
            spec,
            <|spec,
              "Upconverter" -> upIdxFor[Lookup[spec, "FEM"],
                Lookup[spec, "Port", None],
                Lookup[elementsData[elemName], "LO", 0]],
              "LO" -> Lookup[elementsData[elemName], "LO", 0]|>]],
        elementPorts];

      femsOut = Association @ KeyValueMap[
        Function[{femSlot, femSpec},
          (* Only MW-FEM carries upconverter / downconverter tables. LF-FEM
             shape (direct / sampling_rate / upsampling_mode) is left alone. *)
          If[Lookup[femSpec, "Type", "MW"] === "LF",
            femSlot -> femSpec,
            femSlot -> <|femSpec,
              "PortUpconverters" -> Association @ KeyValueMap[
                Function[{femPort, los}, femPort[[2]] -> los],
                KeySelect[losByFemPort, First[#] === femSlot &]],
              "DownconverterFrequency" -> Lookup[femIdToDownLO, femSlot,
                Lookup[femSpec, "DownconverterFrequency", None]]
            |>
          ]],
        Lookup[hardware, "FEMs", <||>]];

      <|hardware, "FEMs" -> femsOut, "ElementPorts" -> elementPortsOut|>
    ]];


(* TWPA pump channels, read from the QuAM state's `twpas` section plus the
   wiring's twpas port pointers. Returns <|"<twpa>.pump" -> spec|>, one entry
   per TWPA that is marked for initialization and has a pump channel wired to
   a MW-FEM output; <||> when the backend publishes no TWPAs.

   The spec carries everything the config emission and the program preamble
   need, all read from the blobs (never literal):
     Controller / FEM / Port / Band / Power / Delay / Shareable / SamplingRate
         the pump line's MW output port (per-port fields off the ports doc);
     UpconverterFrequency  the port LO in Hz;
     Upconverter           the channel's upconverter index;
     IntermediateFrequency the channel's configured IF in Hz;
     PumpFrequency / AmplitudeScale  the calibrated pump tone: the program
         preamble retunes the element to PumpFrequency - LO and plays the pump
         operation scaled by AmplitudeScale, the same tone the device's
         initialize_qpu sets;
     Operation / PulseName / PulseLength / PulseAmplitude / AxisAngle /
     DigitalMarker          the pump pulse (a constant square);
     Sticky                 <|analog, digital, duration|> (the element keeps
         emitting after the pulse ends) or None;
     Qubits                 the qubit names this TWPA amplifies (None when the
         state does not list them; callers treat None as serving all). *)
iTWPAPumpsFromState[state_Association, wiring_Association] := Module[
  {twpas, wiringTwpas, ports},
  twpas = Lookup[state, "twpas", <||>];
  wiringTwpas = Lookup[Lookup[wiring, "wiring", <||>], "twpas", <||>];
  ports = Lookup[state, "ports", <||>];
  If[!AssociationQ[twpas] || twpas === <||> || !AssociationQ[wiringTwpas],
    Return[<||>]];
  Association @ KeyValueMap[
    Function[{twpaName, twpa},
      Module[{ch, outRef, outSpec, ops, opName, opRec, sticky, lo, elemName},
        ch = If[AssociationQ[twpa], Lookup[twpa, "pump", None], None];
        If[!AssociationQ[ch] || Lookup[twpa, "initialization", True] === False,
          Nothing,
          outRef = Lookup[
            Lookup[Lookup[wiringTwpas, twpaName, <||>], "pump", <||>],
            "opx_output", None];
          outSpec = iParseWiringPort[outRef];
          ops = Lookup[ch, "operations", <||>];
          opName = Which[
            KeyExistsQ[ops, "pump"], "pump",
            AssociationQ[ops] && Length[ops] > 0, First[Keys[ops]],
            True, None];
          If[outSpec === <||> || Lookup[outSpec, "Kind", None] =!= "mw_outputs" ||
             opName === None,
            Nothing,
            opRec = Lookup[ops, opName, <||>];
            sticky = Lookup[ch, "sticky", None];
            lo = iResolvePortField[ports, outRef, "upconverter_frequency"];
            elemName = twpaName <> ".pump";
            elemName -> <|
              "Controller"   -> outSpec["Controller"],
              "FEM"          -> outSpec["FEM"],
              "Port"         -> outSpec["Port"],
              "Band"         -> iResolvePortField[ports, outRef, "band"],
              "Power"        -> iResolvePortField[ports, outRef, "full_scale_power_dbm"],
              "Delay"        -> iResolvePortField[ports, outRef, "delay"],
              "Shareable"    -> iResolvePortField[ports, outRef, "shareable"],
              "SamplingRate" -> iResolvePortField[ports, outRef, "sampling_rate"],
              "UpconverterFrequency" -> If[NumericQ[lo], lo, None],
              "Upconverter"  -> Lookup[ch, "upconverter", 1],
              "IntermediateFrequency" -> Lookup[ch, "intermediate_frequency", 0],
              "PumpFrequency"  -> Lookup[twpa, "pump_frequency", None],
              "AmplitudeScale" -> Lookup[twpa, "pump_amplitude", None],
              "Operation"      -> opName,
              "PulseLength"    -> Lookup[opRec, "length", 16],
              "PulseAmplitude" -> Lookup[opRec, "amplitude", 1],
              "AxisAngle"      -> Lookup[opRec, "axis_angle", 0],
              "DigitalMarker"  -> Lookup[opRec, "digital_marker", None],
              "Sticky" -> If[AssociationQ[sticky] &&
                  Lookup[sticky, "enabled", True] =!= False,
                <|"analog"   -> TrueQ @ Lookup[sticky, "analog", True],
                  "digital"  -> TrueQ @ Lookup[sticky, "digital", True],
                  "duration" -> Lookup[sticky, "duration", 16]|>,
                None],
              "Qubits" -> Lookup[twpa, "qubits", None]
            |>]]]],
    twpas]
];


(* OPX1000 port assignment. Reads per-element port specs from the user's
   Hardware assoc instead of auto-assigning sequentially. Returns the same
   shape contract as iAssignPorts: an Association[elemName -> portAssoc].
   portAssoc contains every field the OPX1000 config emitter needs:
     Controller, FEM, Port, InputPort (rr only), Upconverter, Band, LO, Power,
     Line ("xy"/"rr"/"z"), plus optional TimeOfFlight / Smearing overrides. *)
iAssignPortsFromHardware[elementRules_List, hardware_Association] := Module[
  {controller, elementPorts, fems},

  controller = Lookup[hardware, "Controller", "con1"];
  elementPorts = Lookup[hardware, "ElementPorts", <||>];
  fems = Lookup[hardware, "FEMs", <||>];

  Association @ Map[
    Function[rule,
      Module[{name = rule[[1]], spec, femSlot, femSpec, bandFromFem, loFromFem},
        spec = Lookup[elementPorts, name, <||>];
        Which[
          spec === <||>,
            name -> <|"Controller" -> controller|>,
          FailureQ[spec],
            Message[iAssignPortsFromHardware::badspec, name, spec[[1]]];
            name -> <|"Controller" -> controller|>,
          True,
            femSlot = Lookup[spec, "FEM", None];
          femSpec = Lookup[fems, femSlot, <||>];
          bandFromFem = Lookup[femSpec, "Band", None];
          loFromFem = Lookup[
            Lookup[femSpec, "Upconverters", <||>],
            Lookup[spec, "Upconverter", 1],
            None];
          name -> Join[
            <|
              "Controller" -> controller,
              "FEM"         -> femSlot,
              "Port"        -> Lookup[spec, "Port", None],
              "Line"        -> Lookup[spec, "Line", None]
            |>,
            If[Lookup[spec, "Line", None] === "rr",
              <|"InputPort" -> Lookup[spec, "InputPort", Lookup[spec, "Port", None]]|>,
              <||>
            ],
            <|
              "Upconverter" -> Lookup[spec, "Upconverter", 1],
              "Band"        -> Lookup[spec, "Band", bandFromFem],
              "LO"          -> Lookup[spec, "LO", loFromFem],
              "Power"       -> Lookup[spec, "Power", -3]
            |>,
            (* Propagate optional per-element overrides *)
            KeyTake[spec, {"TimeOfFlight", "Smearing"}]
          ]
        ]
      ]
    ],
    elementRules
  ]
];


(* Per-element-type port assignment step. One DownValue per element type;
   the catch-all leaves state unchanged for "Unknown" elements. *)

iAssignPortsStep[state_, name_, "Drive"] :=
  With[{nOut = state["nextOut"]},
    <|state,
      "result" -> <|state["result"],
        name -> <|"Controller" -> "con1", "I" -> nOut, "Q" -> nOut + 1|>|>,
      "nextOut" -> nOut + 2|>];

iAssignPortsStep[state_, name_, "Readout"] :=
  With[{nOut = state["nextOut"], nIn = state["nextIn"], nDig = state["nextDig"]},
    <|state,
      "result" -> <|state["result"],
        name -> <|"Controller" -> "con1",
          "I" -> nOut, "Q" -> nOut + 1,
          "ADC_I" -> nIn, "ADC_Q" -> nIn + 1,
          "Digital" -> nDig|>|>,
      "nextOut" -> nOut + 2, "nextIn" -> nIn + 2, "nextDig" -> nDig + 1|>];

iAssignPortsStep[state_, name_, "DC"] :=
  With[{nOut = state["nextOut"]},
    <|state,
      "result" -> <|state["result"],
        name -> <|"Controller" -> "con1", "Single" -> nOut|>|>,
      "nextOut" -> nOut + 1|>];

(* Flux (z) line: one analog output, same single-port shape as DC. The flux
   element plays a baseband pulse rather than holding a static offset, but the
   port topology is identical. *)
iAssignPortsStep[state_, name_, "Flux"] :=
  With[{nOut = state["nextOut"]},
    <|state,
      "result" -> <|state["result"],
        name -> <|"Controller" -> "con1", "Single" -> nOut|>|>,
      "nextOut" -> nOut + 1|>];

iAssignPortsStep[state_, _, _] := state;

iAssignPorts[elementRules_List] :=
  Fold[
    Function[{state, rule},
      iAssignPortsStep[state, rule[[1]], iClassifyElement[rule]]],
    <|"result" -> <||>, "nextOut" -> 1, "nextIn" -> 1, "nextDig" -> 1|>,
    elementRules
  ]["result"];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Sweep Classification                                                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Standard sweep keys with their QUA mapping *)
$standardSweepKeys = {"Amplitude", "Duration", "Frequency", "Wait", "Flux"};

(* Reserved non-sweep keys *)
$reservedKeys = {"Averages", "Hardware", "QubitMap", "Sequence", "Name", "Sweep",
  "ReadoutAngle", "ReadoutDuration", "ReadoutAmplitude", "ReadoutShape",
  "DriveAmplitude", "DriveShape", "FluxBias", "Measurement", "Thermalization",
  "IntegrationMode"};

iIsStandardSweep[key_String] := MemberQ[$standardSweepKeys, key];
iIsReservedKey[key_String] := MemberQ[$reservedKeys, key];
iIsCustomSweep[key_String] := !iIsStandardSweep[key] && !iIsReservedKey[key];

(* Predicate filters: non-string keys are not sweep keys. Silent False matches
   the way Select / AnyTrue treat unevaluated returns and avoids noising the
   common case of mixed-shape rule lists. *)
iIsStandardSweep[_] := False;
iIsReservedKey[_]   := False;
iIsCustomSweep[_]   := False;

(* Check if a rule looks like an element definition (not a sweep) *)
iRuleLooksLikeElement[rule_Rule] := Module[{val = rule[[2]]},
  (* {freq, expr, {t, min, max}} -- drive element with iterator *)
  (MatchQ[val, {_?NumericQ, _, {_Symbol, _?NumericQ, _?NumericQ}}] && val[[1]] > 10^6) ||
  (* {freq, pulse} -- drive element *)
  (MatchQ[val, {_?NumericQ, _}] && val[[1]] > 10^6) ||
  (* Bare frequency -- readout element *)
  (NumericQ[val] && val > 10^6) ||
  (* {0, "DC"} -- DC element *)
  MatchQ[val, {0 | 0., "DC"}] ||
  (* {0, fluxSpec} or {0, expr, {t,min,max}} -- played flux (z) element *)
  MatchQ[val, {0 | 0., Except["DC"]}] ||
  MatchQ[val, {0 | 0., _, {_Symbol, _?NumericQ, _?NumericQ}}]
];
iRuleLooksLikeElement[_] := False;

(* Classify a sweep specification *)
iClassifySweep[key_String, values_] := Module[
  {evalValues, nPoints, varType},
  evalValues = If[Head[values] === Range, List @@ values, values];
  If[!ListQ[evalValues], evalValues = {evalValues}];
  (* A Frequency sweep drives update_frequency(elem, f, "Hz"), which the QOP
     requires to take an integer-Hz variable. A real-valued frequency range
     (e.g. Range[-25.*^6, 25.*^6, 0.5*^6]) would otherwise declare f as fixed
     and the program fails to compile ("Expected type int but got fixed"), so
     round the values to integer Hz and force the int loop variable. *)
  If[key === "Frequency", evalValues = Round[evalValues]];
  nPoints = Length[evalValues];
  varType = If[key === "Frequency" || AllTrue[evalValues, IntegerQ], "int", "fixed"];

  <|
    "Key" -> key,
    "Values" -> evalValues,
    "Points" -> nPoints,
    "VarType" -> varType,
    "IsStandard" -> iIsStandardSweep[key],
    (* A custom (non-standard) key parametrizes the drive waveform SHAPE, not a
       runtime QUA primitive (amp / update_frequency / duration). The loop
       variable becomes an integer index 0..nPoints-1 that selects a
       precompiled per-value pulse via switch_/case_; "Values" keeps the real
       sweep values for plotting / fitting. *)
    "IsCustom" -> iIsCustomSweep[key],
    "Min" -> Min[evalValues],
    "Max" -> Max[evalValues],
    "Step" -> If[nPoints > 1, evalValues[[2]] - evalValues[[1]], 0]
  |>
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Experiment Name Auto-Detection                                            *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Detect experiment name from the structure of the rules.

   The dispatcher reads pre-computed flags via `iExperimentFlags` and walks a
   single Which over the named-helper outputs. Sub-domains that need their
   own dispatch -- custom sweeps, sequences, Wait-sweep drive shapes -- each
   live in a per-domain helper below. *)

(* Build the once-evaluated flag bundle the dispatchers all consume. *)
iExperimentFlags[rules_List] :=
  With[{ruleKeys = First /@ rules},
    <|
      "Rules"       -> rules,
      "RuleKeys"    -> ruleKeys,
      "SweepKeys"   -> Select[ruleKeys, iIsStandardSweep],
      "HasSequence" -> MemberQ[ruleKeys, "Sequence"],
      "HasSweep2D"  -> MemberQ[ruleKeys, "Sweep"],
      "HasDrive"    -> AnyTrue[rules, iClassifyElement[#] === "Drive"  &],
      "HasReadout"  -> AnyTrue[rules, iClassifyElement[#] === "Readout" &],
      "HasDC"       -> AnyTrue[rules, iClassifyElement[#] === "DC"      &]
    |>];

(* Custom-sweep name -- keyed by the sweep symbol. Pattern-dispatched per
   recognized name; the catch-all wraps any unrecognized key. *)
iCustomSweepName["\[Alpha]"] := "DRAG Calibration";
iCustomSweepName["alpha"]    := "DRAG Calibration";
iCustomSweepName["nPi"]      := "CPMG";
iCustomSweepName["rate"]     := "Adiabatic Passage";
iCustomSweepName[k_String]   := "Custom Sweep (" <> k <> ")";

(* The first custom-sweep key in the rules (skipping rules that look like
   element definitions). *)
iFirstCustomSweepKey[rules_List] :=
  With[{r = SelectFirst[rules,
      (iIsCustomSweep[#[[1]]] && !iRuleLooksLikeElement[#]) &, None]},
    If[r === None, None, r[[1]]]];

(* Sequence-based dispatch: pattern-walk the "Sequence" rule's value list. *)
iSequenceName[flags_Association] :=
  With[{seq = "Sequence" /. flags["Rules"],
        sweepKeys = flags["SweepKeys"]},
    Which[
      AnyTrue[seq, MatchQ[#, Rule["Readout", _Symbol]] &] &&
        AnyTrue[seq, MatchQ[#, _If] &],
        "Active Reset",
      AnyTrue[seq, MatchQ[#, Rule["StrictTiming", _]] &],
        "CPMG",
      AnyTrue[seq, MatchQ[#, Rule["Chirp", _]] &],
        "Adiabatic Passage",
      Count[seq, x_ /; FreeQ[x, Rule]] >= 2 &&
        AnyTrue[seq, MatchQ[#, Rule["Wait", _]] &] &&
        MemberQ[seq, "Readout"] &&
        MemberQ[sweepKeys, "Wait"],
        "Ramsey",
      Count[seq, x_ /; FreeQ[x, Rule]] >= 3 &&
        Count[seq, x_ /; MatchQ[x, Rule["Wait", _]]] >= 2 &&
        MemberQ[seq, "Readout"] &&
        MemberQ[sweepKeys, "Wait"],
        "Hahn Echo",
      True,
        "Custom Sequence"
    ]];

(* Wait-sweep dispatch: T1 / Ramsey / Hahn Echo distinguished by drive shape. *)
iWaitSweepName[flags_Association] :=
  With[{driveRule = SelectFirst[flags["Rules"],
      iClassifyElement[#] === "Drive" &, None]},
    With[{driveSignal = If[driveRule === None, None, driveRule[[2]]]},
      Which[
        MatchQ[driveSignal, {_, _List}] && Length[driveSignal[[2]]] >= 5,
          "Hahn Echo",
        MatchQ[driveSignal, {_, _List}] && Length[driveSignal[[2]]] >= 3,
          "Ramsey",
        True,
          "T1"
      ]]];

iDetectExperimentName[bad_] /; Head[bad] =!= List := (
  Message[iDetectExperimentName::badrules, bad, Head[bad]];
  "Experiment"
);

iDetectExperimentName[rules_List] :=
  With[{flags = iExperimentFlags[rules],
        customKey = iFirstCustomSweepKey[rules]},
    With[{sweepKeys = flags["SweepKeys"],
          hasDrive = flags["HasDrive"], hasReadout = flags["HasReadout"]},
      Which[
        flags["HasSweep2D"],                    "Chevron (2D)",
        customKey =!= None,                     iCustomSweepName[customKey],
        flags["HasSequence"],                   iSequenceName[flags],
        MemberQ[sweepKeys, "Amplitude"] && hasDrive && hasReadout, "Power Rabi",
        MemberQ[sweepKeys, "Duration"] && hasDrive && hasReadout, "Time Rabi",
        MemberQ[sweepKeys, "Wait"] && hasDrive && hasReadout,    iWaitSweepName[flags],
        MemberQ[sweepKeys, "Frequency"] && !hasDrive && hasReadout, "Resonator Spectroscopy",
        MemberQ[sweepKeys, "Frequency"] && hasDrive && hasReadout,  "Qubit Spectroscopy",
        MemberQ[sweepKeys, "Flux"] && flags["HasDC"],            "Flux Sweep",
        !AnyTrue[flags["RuleKeys"], iIsStandardSweep] &&
          !flags["HasSequence"] && !flags["HasSweep2D"],         "Single Shot",
        True,                                                    "Experiment"
      ]]];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Sequence Parsing                                                          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Parse a sequence list into ordered actions. One DownValue per shape:
   the WL pattern matcher tries them in definition order, so the catch-all
   `iParseSequenceItem[item_]` must come last. *)

iParseSequenceItem[Rule["Readout", s_Symbol]] :=
  <|"Action" -> "MeasureBind", "Symbol" -> s|>;

iParseSequenceItem["Readout"] :=
  <|"Action" -> "Measure"|>;

iParseSequenceItem[i_If /; Length[i] == 2] :=
  <|"Action" -> "If", "Condition" -> i[[1]], "Then" -> i[[2]]|>;

iParseSequenceItem[i_If /; Length[i] == 3] :=
  <|"Action" -> "IfElse", "Condition" -> i[[1]],
    "Then" -> i[[2]], "Else" -> i[[3]]|>;

(* While loop -> QUA while_. The Rule form is the by-value-safe surface: a bare
   While[cond, body] evaluates to Null before the parser sees it (While, unlike
   If, does not stay unevaluated for a symbolic condition), so a loop in a
   "Sequence" list is written "While" -> {cond, body}. The condition is an
   unevaluated comparison (e.g. v < 10) exactly like an If condition; body is a
   list of sequence items. The held-While clause below covers direct/internal
   callers that pass an unevaluated While. *)
iParseSequenceItem[Rule["While", {cond_, body_}]] :=
  <|"Action" -> "While", "Condition" -> cond,
    "Body" -> If[ListQ[body], body, {body}]|>;

iParseSequenceItem[w_While] :=
  <|"Action" -> "While", "Condition" -> w[[1]],
    "Body" -> If[ListQ[w[[2]]], w[[2]], {w[[2]]}]|>;

iParseSequenceItem[Rule["Wait", n_?NumericQ]] :=
  <|"Action" -> "Wait", "Duration" -> n|>;

iParseSequenceItem[Rule["Phase", a_]] :=
  <|"Action" -> "Phase", "Angle" -> a|>;

iParseSequenceItem[Rule["StrictTiming", b_]] :=
  <|"Action" -> "StrictTiming", "Body" -> b|>;

iParseSequenceItem[Rule["ForEach", {v_Symbol, vals_List, body_}]] :=
  <|"Action" -> "ForEach", "Var" -> v, "Values" -> vals, "Body" -> body|>;

iParseSequenceItem[Rule["Chirp", p_]] :=
  <|"Action" -> "Chirp", "Params" -> p|>;

(* Element-addressed play: "Play" -> "<elem>" plays that element's own pulse,
   on any element type (xy drive, z flux, ...), not just the first drive. This
   is how a native cz plays its flux trajectory on the z line. The bare-item
   catch-all below stays the single-drive shorthand. *)
iParseSequenceItem[Rule["Play", elem_String]] :=
  <|"Action" -> "Play", "Element" -> elem|>;

(* Explicit align: "Align" aligns every element; "Align" -> {elems} aligns the
   listed subset. Used to bracket a flux pulse against the qubits involved. *)
iParseSequenceItem["Align"] :=
  <|"Action" -> "Align"|>;
iParseSequenceItem[Rule["Align", elems_List]] :=
  <|"Action" -> "Align", "Elements" -> elems|>;

(* Catch-all: bare function/symbol becomes a play. *)
iParseSequenceItem[item_] :=
  <|"Action" -> "Play", "Pulse" -> item|>;

iParseSequence[seq_List] := iParseSequenceItem /@ seq;
iParseSequence[_] := {};

End[]; (* `Private` *)

EndPackage[];
