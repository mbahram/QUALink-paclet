(* ::Package:: *)

(* WolframQuantumComputation`QUALink`ConfigGeneration` -- Build QUA configuration dictionaries *)

BeginPackage["WolframQuantumComputation`QUALink`ConfigGeneration`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  $defaultFullScalePowerDbm, $defaultTimeOfFlightOPX1000,
  $intWeightCondensedKernel, $intWeightFullKernel, $intWeightKernelSuffix,
  iBuildConfig, iBuildConfigOPXplus, iBuildConfigOPX1000,
  iAssocToPython, iValueToPython, iConfigToPython,
  iControllerAnalogInputs, iControllerAnalogOutputs, iControllerDigitalOutputs,
  iCorrectionFor,
  iElementConfig, iElementConfigOPX1000,
  iFEMConfig, iFEMsConfig, iLFFilterConfig,
  iIntegrationWeightsCondensed, iIntegrationWeightsCos,
  iIntegrationWeightsFull, iIntegrationWeightsFullCos,
  iIntegrationWeightsFullMinusSin, iIntegrationWeightsFullSin,
  iIntegrationWeightsMinusSin, iIntegrationWeightsSin,
  iPortRef, iPulseConfig, iReadoutIntegrationWeights, iWaveformConfig,
  iTWPAPumpElement, iTWPAPumpPulse, iTWPAPumpPulseName, iTWPAPumpWaveforms
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAProgram::integrationMode =
  "IntegrationMode `1` is not yet supported; falling back to \"Condensed\". \
Full per-sample weights are deferred pending a hardware-verified contract.";

QUAProgram::configValueDrift =
  "No Python emission rule for value `1` (head `2`); falling back to ToString. \
This usually means the QUA config schema drifted and a new iValueToPython rule is needed.";

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Top-Level Config Builder                                                  *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Build a complete QUA config from processed element/waveform/pulse data.
   elementsData: Association of element specs
   waveformsData: Association of waveform sample lists
   pulsesData: Association of pulse specs
*)

(* Top-level dispatcher. Accepts an optional `hardware` assoc and an optional
   `calibration` assoc. When hardware["Type"] === "OPX1000", routes to
   iBuildConfigOPX1000; otherwise emits the OPX+ shape below.

   `calibration` is an Association keyed by element name whose values
   are themselves Associations with optional keys:
       "CorrectionMatrix" -> {c00, c01, c10, c11}   (identity if absent)
   When the element has an entry, its mixer `correction` tuple is emitted
   from the matrix instead of the identity hardcode. Missing entries fall
   back to identity with no warning -- callers decide what missing means. *)

iBuildConfig[elementsData_Association, waveformsData_Association,
             pulsesData_Association, hardware_:Automatic,
             calibration_:<||>] :=
  If[AssociationQ[hardware] && Lookup[hardware, "Type", None] === "OPX1000",
    iBuildConfigOPX1000[elementsData, waveformsData, pulsesData, hardware,
                        calibration],
    iBuildConfigOPXplus[elementsData, waveformsData, pulsesData, calibration]
  ];


(* Pull the correction tuple for one element out of the calibration assoc.
   Default: identity. This is the ONLY place in the kernel where the
   identity fallback lives -- grep for iCorrectionFor to find every caller. *)
iCorrectionFor[elemName_String, calibration_Association] := Module[
  {elemCal},
  elemCal = Lookup[calibration, elemName, <||>];
  If[!AssociationQ[elemCal], elemCal = <||>];
  Lookup[elemCal, "CorrectionMatrix", {1.0, 0.0, 0.0, 1.0}]
];
iCorrectionFor[_, _] := {1.0, 0.0, 0.0, 1.0};


iBuildConfigOPXplus[elementsData_Association, waveformsData_Association,
                    pulsesData_Association, calibration_:<||>] :=
  Module[{intWeights, mixerDefs, readoutElems, driveElems},

    (* Select elements by type *)
    readoutElems = Select[elementsData, #["Type"] === "Readout" &];
    driveElems = Select[elementsData, #["Type"] === "Drive" &];

    (* Build integration weights from readout elements. The per-element
       "IntegrationMode" option selects between the condensed 3-triplet
       form (default) and the full per-sample form (opt-in). *)
    intWeights = Join @@ KeyValueMap[
      Function[{name, data},
        iReadoutIntegrationWeights[name, data]],
      readoutElems
    ];

    (* Build mixer definitions. Correction tuples come from `calibration`
       when the element has a CorrectionMatrix entry; otherwise identity. *)
    mixerDefs = Join[
      Association @@ KeyValueMap[
        Function[{name, data},
          ToLowerCase[name] <> "_mixer" -> {
            <|
              "intermediate_frequency" -> data["IF"],
              "lo_frequency" -> data["LO"],
              "correction" -> iCorrectionFor[name, calibration]
            |>
          }
        ],
        readoutElems
      ],
      Association @@ KeyValueMap[
        Function[{name, data},
          ToLowerCase[name] <> "_mixer" -> {
            <|
              "intermediate_frequency" -> data["IF"],
              "lo_frequency" -> data["LO"],
              "correction" -> iCorrectionFor[name, calibration]
            |>
          }
        ],
        driveElems
      ]
    ];

    <|
      "controllers" -> <|
        "con1" -> <|
          "analog_outputs" -> iControllerAnalogOutputs[elementsData],
          "digital_outputs" -> iControllerDigitalOutputs[elementsData],
          "analog_inputs" -> iControllerAnalogInputs[elementsData]
        |>
      |>,
      "elements" -> Association[
        KeyValueMap[iElementConfig, elementsData]
      ],
      "pulses" -> Association[
        KeyValueMap[iPulseConfig, pulsesData]
      ],
      "waveforms" -> Association[
        KeyValueMap[iWaveformConfig, waveformsData]
      ],
      "digital_waveforms" -> <|
        "ON" -> <|"samples" -> {{1, 0}}|>
      |>,
      "integration_weights" -> intWeights,
      "mixers" -> mixerDefs
    |>
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Controller Port Configs                                                   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iControllerAnalogOutputs[elementsData_Association] :=
  Join @@ KeyValueMap[
    Function[{name, data},
      With[{ports = data["Ports"]},
        Join[
          If[KeyExistsQ[ports, "I"],
            <|
              ToString[ports["I"]] -> <|"offset" -> 0.0|>,
              ToString[ports["Q"]] -> <|"offset" -> 0.0|>
            |>,
            <||>
          ],
          If[KeyExistsQ[ports, "Single"],
            <|ToString[ports["Single"]] -> <|"offset" -> 0.0|>|>,
            <||>
          ]
        ]
      ]
    ],
    elementsData
  ];

iControllerDigitalOutputs[elementsData_Association] :=
  Join @@ KeyValueMap[
    Function[{name, data},
      With[{ports = data["Ports"]},
        If[KeyExistsQ[ports, "Digital"],
          <|ToString[ports["Digital"]] -> <||>|>,
          <||>
        ]
      ]
    ],
    elementsData
  ];

iControllerAnalogInputs[elementsData_Association] :=
  Join @@ KeyValueMap[
    Function[{name, data},
      With[{ports = data["Ports"]},
        If[KeyExistsQ[ports, "ADC_I"],
          <|
            ToString[ports["ADC_I"]] -> <|"offset" -> 0.0|>,
            ToString[ports["ADC_Q"]] -> <|"offset" -> 0.0|>
          |>,
          <||>
        ]
      ]
    ],
    elementsData
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Element Config                                                            *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Per-type pattern dispatch. One rule per element kind, plus a catch-all
   that returns elemName -> <||> for unknown types. *)

iElementConfig[elemName_String, data : KeyValuePattern["Type" -> "Drive"]] :=
  With[{ports = data["Ports"], lowerName = ToLowerCase[elemName]},
    elemName -> <|
      "mixInputs" -> <|
        "I" -> iPortRef["con1", ports["I"]],
        "Q" -> iPortRef["con1", ports["Q"]],
        "lo_frequency" -> data["LO"],
        "mixer" -> lowerName <> "_mixer"|>,
      "intermediate_frequency" -> data["IF"],
      "operations" -> Association[# -> # & /@ data["PulseNames"]]
    |>];

iElementConfig[elemName_String, data : KeyValuePattern["Type" -> "Readout"]] :=
  With[{ports = data["Ports"], lowerName = ToLowerCase[elemName]},
    elemName -> <|
      "mixInputs" -> <|
        "I" -> iPortRef["con1", ports["I"]],
        "Q" -> iPortRef["con1", ports["Q"]],
        "lo_frequency" -> data["LO"],
        "mixer" -> lowerName <> "_mixer"|>,
      "intermediate_frequency" -> data["IF"],
      "operations" -> Association[# -> # & /@ data["PulseNames"]],
      "outputs" -> <|
        "out1" -> iPortRef["con1", ports["ADC_I"]],
        "out2" -> iPortRef["con1", ports["ADC_Q"]]|>,
      (* time_of_flight: round-trip delay in ns from pulse start to ADC capture.
         Must be calibrated per-hardware from raw ADC data. 200 ns is a safe
         loopback default; real transmon setups typically need 200-300 ns.
         Must be divisible by 4 (one clock cycle). *)
      "time_of_flight" -> Lookup[data, "TimeOfFlight", 200],
      "smearing"       -> Lookup[data, "Smearing", 0]
    |>];

iElementConfig[elemName_String, data : KeyValuePattern["Type" -> "DC"]] :=
  With[{ports = data["Ports"]},
    elemName -> <|
      "singleInput" -> <|"port" -> iPortRef["con1", ports["Single"]]|>,
      "operations"  -> <||>
    |>];

(* Flux (z) line: a single-input element that PLAYS a baseband flux pulse
   (unlike DC, which only holds a static offset). It carries the flux pulse in
   `operations` so a sequence `play(...)` can target it; the IF is baseband
   (0). This is the line a native cz drives. *)
iElementConfig[elemName_String, data : KeyValuePattern["Type" -> "Flux"]] :=
  With[{ports = data["Ports"]},
    elemName -> <|
      "singleInput" -> <|"port" -> iPortRef["con1", ports["Single"]]|>,
      "intermediate_frequency" -> Lookup[data, "IF", 0],
      "operations" -> Association[# -> # & /@ data["PulseNames"]]
    |>];

iElementConfig[elemName_String, _Association] := elemName -> <||>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Pulse Config                                                              *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Pattern dispatch on "Operation": "control" / "measurement". *)

(* Single-waveform control pulse (a z/flux line plays into a `singleInput`
   element, so the pulse references one waveform under "single", not the I/Q
   pair). Matched first: a flux pulse carries "WaveformSingle"; drive / readout
   pulses do not, so they fall through to the I/Q rules below. *)
iPulseConfig[pulseName_String, data : KeyValuePattern["WaveformSingle" -> wf_]] :=
  pulseName -> <|
    "operation" -> Lookup[data, "Operation", "control"],
    "length"    -> data["Length"],
    "waveforms" -> <|"single" -> wf|>
  |>;

iPulseConfig[pulseName_String, data : KeyValuePattern["Operation" -> "control"]] :=
  pulseName -> <|
    "operation" -> "control",
    "length"    -> data["Length"],
    "waveforms" -> <|"I" -> data["WaveformI"], "Q" -> data["WaveformQ"]|>
  |>;

iPulseConfig[pulseName_String, data : KeyValuePattern["Operation" -> "measurement"]] :=
  pulseName -> <|
    "operation" -> "measurement",
    "length"    -> data["Length"],
    "waveforms" -> <|"I" -> data["WaveformI"], "Q" -> data["WaveformQ"]|>,
    "digital_marker"      -> "ON",
    "integration_weights" -> data["IntegrationWeights"]
  |>;

iPulseConfig[pulseName_String, _Association] := pulseName -> <||>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Waveform Config                                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Pattern dispatch on "Type". Unknown type falls back to a zero constant. *)

iWaveformConfig[wfName_String, data : KeyValuePattern["Type" -> "arbitrary"]] :=
  wfName -> <|"type" -> "arbitrary", "samples" -> data["Samples"]|>;

iWaveformConfig[wfName_String, data : KeyValuePattern["Type" -> "constant"]] :=
  wfName -> <|"type" -> "constant", "sample" -> data["Sample"]|>;

iWaveformConfig[wfName_String, _Association] :=
  wfName -> <|"type" -> "constant", "sample" -> 0.0|>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Integration Weights                                                       *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Generate integration weight arrays for demodulation *)

(* The QUA SDK schema expects each integration_weights entry to be a dict with
   "cosine" and "sine" keys, each holding a list of {amplitude, duration} tuples.
   The cos/sin/minus_sin NAMED weights correspond to the classical
   cos/sin/-sin demodulation kernels used in dual-demod and single-demod calls.

   Optional angle rotates the weights so that the demodulated (I, Q) plane
   aligns with the |g> / |e> discriminator on the real hardware. For Arbel
   the calibrated angle per qubit is in state.qubits.<q>.resonator.operations
   .readout.integration_weights_angle. When angle == 0 the weights reduce to
   the canonical (1, 0) / (0, 1) / (0, -1) triplet.

   The Condensed form returns a paired (cosine, sine) demod kernel -- each
   named kernel implements a 2D rotation, so its weights are linear
   combinations of (Cos[theta], Sin[theta]). The Full form returns a flat
   list of per-ns {amplitude, 1} pairs at the IF rate for a single scalar
   kernel (used as the I- or Q-quadrature weight directly). *)

(* Condensed-form coefficient pair (cosine, sine) per named kernel. *)
$intWeightCondensedKernel = <|
  "Cos"      -> ({#1, -#2} &),   (* {  c, -s } *)
  "Sin"      -> ({#2,  #1} &),   (* {  s,  c } *)
  "MinusSin" -> ({-#2, -#1} &)   (* { -s, -c } *)
|>;

(* Full-form scalar per-named-kernel -- Cos/Sin/MinusSin of (ph t + theta). *)
$intWeightFullKernel = <|
  "Cos"      -> (Cos[#1] &),
  "Sin"      -> (Sin[#1] &),
  "MinusSin" -> (-Sin[#1] &)
|>;

iIntegrationWeightsCondensed[kind_String, durationNs_Integer, theta_:0] :=
  With[{vals = $intWeightCondensedKernel[kind][Cos[theta], Sin[theta]]},
    <|"cosine" -> {{N[vals[[1]]], durationNs}},
      "sine"   -> {{N[vals[[2]]], durationNs}}|>];

iIntegrationWeightsFull[kind_String, ifFreqHz_?NumericQ, durationNs_Integer,
                       theta_:0] :=
  With[{ph = 2. Pi ifFreqHz * 10.^-9,
        kernel = $intWeightFullKernel[kind]},
    Table[{N[kernel[ph t + theta]], 1}, {t, 0, durationNs - 1}]];

(* Back-compat aliases -- original 6 functions, now thin wrappers. *)
iIntegrationWeightsCos[ifFreqHz_, dur_, theta_:0]      := iIntegrationWeightsCondensed["Cos", dur, theta];
iIntegrationWeightsSin[ifFreqHz_, dur_, theta_:0]      := iIntegrationWeightsCondensed["Sin", dur, theta];
iIntegrationWeightsMinusSin[ifFreqHz_, dur_, theta_:0] := iIntegrationWeightsCondensed["MinusSin", dur, theta];
iIntegrationWeightsFullCos[ifFreqHz_, dur_, theta_:0]      := iIntegrationWeightsFull["Cos", ifFreqHz, dur, theta];
iIntegrationWeightsFullSin[ifFreqHz_, dur_, theta_:0]      := iIntegrationWeightsFull["Sin", ifFreqHz, dur, theta];
iIntegrationWeightsFullMinusSin[ifFreqHz_, dur_, theta_:0] := iIntegrationWeightsFull["MinusSin", ifFreqHz, dur, theta];


(* Per-element integration-weights builder, dispatching on the element's
   "IntegrationMode" option.

   Today's only supported mode is "Condensed" -- the 3-triplet cos/sin/
   minus_sin form. A "Full" per-sample
   branch is intentionally deferred: the QOP's handling of per-sample
   weights (IF-rotation applied server-side vs. pre-baked) differs from
   the condensed form, and we won't ship it without a hardware-verified
   contract test. The orphan helpers iIntegrationWeightsFull{Cos,Sin}
   remain defined for a follow-up workstream. *)

iReadoutIntegrationWeights[name_String, data_Association] := Module[
  {ln = ToLowerCase[name],
   ifFreq = data["IF"],
   dur = data["ReadoutDuration"],
   theta = Lookup[data, "ReadoutAngle", 0],
   mode = Lookup[data, "IntegrationMode", "Condensed"]},
  If[mode =!= "Condensed",
    Message[QUAProgram::integrationMode, mode]];
  (* Stored {weight, ns} pieces (a DRACHMA readout) scale each kernel's
     constant (cosine, sine) pair piece by piece. *)
  With[{pieces = Lookup[data, "ReadoutWeights", None]},
    If[MatchQ[pieces, {{_?NumericQ, _Integer} ..}],
      Association @ Map[
        Function[{kind},
          ln <> $intWeightKernelSuffix[kind] ->
            With[{c = N[$intWeightCondensedKernel[kind][Cos[theta], Sin[theta]]]},
              <|"cosine" -> ({c[[1]] #1, #2} & @@@ pieces),
                "sine"   -> ({c[[2]] #1, #2} & @@@ pieces)|>]],
        {"Cos", "Sin", "MinusSin"}],
      <|
        ln <> "_cos"       -> iIntegrationWeightsCos[ifFreq, dur, theta],
        ln <> "_sin"       -> iIntegrationWeightsSin[ifFreq, dur, theta],
        ln <> "_minus_sin" -> iIntegrationWeightsMinusSin[ifFreq, dur, theta]
      |>]]
];

$intWeightKernelSuffix = <|"Cos" -> "_cos", "Sin" -> "_sin", "MinusSin" -> "_minus_sin"|>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Config to Python String                                                   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Convert a config Association to a Python dict string *)

iConfigToPython[config_Association] :=
  iAssocToPython[config, 0];

iAssocToPython[assoc_Association, indent_Integer] := Module[
  {ind = StringRepeat["    ", indent],
   ind1 = StringRepeat["    ", indent + 1],
   pairs},

  pairs = KeyValueMap[
    Function[{k, v},
      ind1 <> "\"" <> ToString[k] <> "\": " <> iValueToPython[v, indent + 1]
    ],
    assoc
  ];

  "{\n" <> StringRiffle[pairs, ",\n"] <> "\n" <> ind <> "}"
];

iValueToPython[assoc_Association, indent_Integer] :=
  iAssocToPython[assoc, indent];

(* Port reference: emit as Python tuple ("controller", port_number)
   QUA config requires tuples for port addressing, not lists. *)
iValueToPython[iPortRef[ctrl_String, port_Integer], _Integer] :=
  "(\"" <> ctrl <> "\", " <> ToString[port] <> ")";

(* OPX1000 3-tuple port reference: ("controller", fem_slot, port) *)
iValueToPython[iPortRef[ctrl_String, fem_Integer, port_Integer], _Integer] :=
  "(\"" <> ctrl <> "\", " <> ToString[fem] <> ", " <> ToString[port] <> ")";

iValueToPython[list_List, indent_Integer] := Module[
  {ind1 = StringRepeat["    ", indent + 1], items},
  If[Length[list] == 0, Return["[]"]];
  If[AllTrue[list, NumericQ],
    (* CForm for Python-compatible scientific notation -- avoids Mathematica's
       "3.72665 10^-6" display form which isn't parseable Python. *)
    "[" <> StringRiffle[ToString[CForm[N[#]]] & /@ list, ", "] <> "]",
    (* Complex list *)
    items = (ind1 <> iValueToPython[#, indent + 1]) & /@ list;
    "[\n" <> StringRiffle[items, ",\n"] <> "\n" <>
      StringRepeat["    ", indent] <> "]"
  ]
];

iValueToPython[s_String, _Integer] := "\"" <> s <> "\"";
iValueToPython[n_Integer, _Integer] := ToString[n];
(* CForm renders Reals in Python-compatible scientific notation (e.g. 3.72665e-06).
   ToString[N[n]] alone uses Mathematica's display form which inserts a space for
   small/large magnitudes (3.72665 10^-6) -- breaks Python syntax when emitted. *)
iValueToPython[n_Real, _Integer] := ToString[CForm[N[n]]];
iValueToPython[n_Rational, _Integer] := ToString[CForm[N[n]]];
iValueToPython[True, _Integer] := "True";
iValueToPython[False, _Integer] := "False";
iValueToPython[None, _Integer] := "None";
iValueToPython[Null, _Integer] := "None";
(* Fall-through: no typed rule matched. Keep the ToString output, but flag it so
   an unexpected value head (config schema drift, or an unsampled waveform left as
   an inert expression) surfaces instead of emitting silent non-Python. *)
iValueToPython[x_, _Integer] := (
  Message[QUAProgram::configValueDrift, x, Head[x]];
  ToString[x]
);


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  OPX1000 MW-FEM Config Generation                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* OPX1000 builds a `controllers.con1.fems.{slot}.{...}` structure with MW-FEM
   and LF-FEM entries. Element ports are 3-tuples (con, fem, port).
   Per the adapter and qua-libs references:
     - Drive element (Line "xy"):    MWInput: {port, upconverter}
     - Readout element (Line "rr"):  MWInput + MWOutput + time_of_flight + smearing
     - Flux element (Line "z"):      singleInput on an LF-FEM port
   The top-level `oscillators` / `mixers` sections are emitted empty (the
   MW-FEM mixer is integrated); TWPA pump elements ride in from
   hardware["TWPAPumps"] when the backend serves its readout through a
   parametric amplifier. *)

$defaultTimeOfFlightOPX1000 = 28;     (* ns -- matches qua-libs MW-FEM examples *)
$defaultFullScalePowerDbm    = -3;    (* safe default; MW-FEM accepts discrete set *)

iBuildConfigOPX1000[elementsData_Association, waveformsData_Association,
                    pulsesData_Association, hardware_Association,
                    calibration_:<||>] :=
  Module[{ctrl, elementPorts, readoutElemNames, readoutElems, intWeights,
          pumps},

    ctrl = Lookup[hardware, "Controller", "con1"];
    elementPorts = Lookup[hardware, "ElementPorts", <||>];
    pumps = Lookup[hardware, "TWPAPumps", <||>];
    If[!AssociationQ[pumps], pumps = <||>];

    readoutElemNames = Select[Keys[elementsData],
      Lookup[Lookup[elementPorts, #, <||>], "Line", None] === "rr" &];
    readoutElems = KeyTake[elementsData, readoutElemNames];

    intWeights = If[Length[readoutElems] === 0, <||>,
      Join @@ KeyValueMap[
        iReadoutIntegrationWeights, readoutElems
      ]
    ];

    <|
      "controllers" -> <|
        ctrl -> <|
          "type" -> "opx1000",
          "fems" -> iFEMsConfig[hardware, elementsData]
        |>
      |>,
      "elements" -> Join[
        Association[
          KeyValueMap[iElementConfigOPX1000[#1, #2, hardware] &, elementsData]],
        Association[
          KeyValueMap[iTWPAPumpElement[#1, #2, ctrl] &, pumps]]
      ],
      "pulses" -> Join[
        Association[KeyValueMap[iPulseConfig, pulsesData]],
        Association[KeyValueMap[iTWPAPumpPulse, pumps]]
      ],
      "waveforms" -> Join[
        Association[KeyValueMap[iWaveformConfig, waveformsData]],
        Sequence @@ KeyValueMap[iTWPAPumpWaveforms, pumps]
      ],
      "digital_waveforms" -> <|
        "ON" -> <|"samples" -> {{1, 0}}|>
      |>,
      "integration_weights" -> intWeights,
      (* Top-level sections the device's generate_config always carries. Both
         are empty on a MW-FEM controller (the mixer is integrated), but their
         presence is part of the schema the server receives from the vendor
         toolchain, so the emitted config keeps structural parity. *)
      "oscillators" -> <||>,
      "mixers" -> <||>
    |>
  ];


(* Build the fems dict. For each FEM slot declared in hardware["FEMs"],
   collect all elements on that FEM (from hardware["ElementPorts"]) and emit
   the per-FEM assoc via pattern-dispatched iFEMConfig (LF / MW / fallback).
   TWPA pump ports (hardware["TWPAPumps"]) ride along per FEM; a pump can land
   on a FEM slot no program element uses, and that slot still needs its MW
   entry so the pump's output port is declared. *)
iFEMsConfig[hardware_Association, elementsData_Association] :=
  With[{fems = Lookup[hardware, "FEMs", <||>],
        elementPorts = Lookup[hardware, "ElementPorts", <||>],
        pumps = Lookup[hardware, "TWPAPumps", <||>]},
    With[{elementsByFEM = GroupBy[Normal[elementPorts],
          (#[[2]]["FEM"] &) -> Identity],
          pumpsByFEM = If[AssociationQ[pumps],
            GroupBy[Normal[pumps], (#[[2]]["FEM"] &) -> Identity], <||>]},
      Association @ Map[
        Function[slot,
          slot -> iFEMConfig[slot,
            Lookup[fems, slot, <|"Type" -> "MW"|>],
            Lookup[elementsByFEM, slot, {}], elementsData, hardware,
            Lookup[pumpsByFEM, slot, {}]]],
        DeleteDuplicates @ Join[Keys[fems], Keys[pumpsByFEM]]]]];


(* Per-FEM config: pattern-dispatched on Type. LF and MW rules emit the
   matching shape; a catch-all returns a safe stub for unknown types.
   `elementsOnFem` is a list of rules (elemName -> portSpec). *)

(* LF-FEM: flux bias / low-frequency direct-drive lines. Fields per
   qua-libs configuration_with_lf_fem.py 'Single-Fixed-Transmon:
     analog_outputs[port] = {offset, output_mode, sampling_rate,
                              upsampling_mode, (optional) delay}
     analog_inputs[port]  = {offset, gain_db, sampling_rate}  (rare on flux)
   Defaults: offset 0.0 V, "direct" mode (1 Vpp, 750 MHz BW),
   1 GS/s sampling, "mw" upsampling. User can override per-port through
   femSpec["AnalogOutputs"] if needed.
   Per-port flux-bias offsets injected by iHardwareAugmentWithFluxBias
   become the analog_outputs[port].offset (idle value between jobs).
   A connection-derived FEM carries femSpec["Ports"] (Inference
   iLFPortRecords): the device's own per-port delay, output / upsampling
   mode, sampling rate, shareable flag and pre-distortion filters. Those
   win over the FEM-level values, so a played flux pulse reaches the chip
   with the device's timing and step-response correction. *)

(* The device's pre-distortion filters for one LF output port, as the QM
   config "filter" entry: feedforward taps, exponential (amplitude, time
   constant) pairs, and the DC-gain or high-pass term when the device sets
   one. Empty when the port carries no filter. *)
iLFFilterConfig[rec_Association] :=
  With[{f = DeleteCases[<|
      "feedforward"         -> Lookup[rec, "FeedforwardFilter", Missing[]],
      "exponential"         -> Lookup[rec, "ExponentialFilter", Missing[]],
      "exponential_dc_gain" -> Lookup[rec, "ExponentialDCGain", Missing[]],
      "high_pass"           -> Lookup[rec, "HighPassFilter", Missing[]]|>,
      _Missing | Null]},
    If[f === <||>, <||>, <|"filter" -> f|>]];
iLFFilterConfig[_] := <||>;
iFEMConfig[slot_Integer, femSpec : KeyValuePattern["Type" -> "LF"],
           elementsOnFem_List, elementsData_Association, hardware_Association,
           pumpsOnFem_List : {}] :=
  Module[{outputMode = Lookup[femSpec, "OutputMode", "direct"],
          samplingRate = Lookup[femSpec, "SamplingRate", 1000000000],
          upsamplingMode = Lookup[femSpec, "UpsamplingMode", "mw"],
          femDelay = Lookup[femSpec, "Delay", None],
          fluxBiasOffsets = Lookup[femSpec, "FluxBiasOffsets", <||>],
          portRecords = Lookup[femSpec, "Ports", <||>],
          outPorts, inPorts, outs, ins},
    outPorts = DeleteDuplicates[Join[
      DeleteCases[
        Cases[elementsOnFem, (_ -> spec_Association) :> Lookup[spec, "Port", None]],
        None],
      Keys[fluxBiasOffsets]]];
    inPorts = DeleteDuplicates @ DeleteCases[
      Cases[elementsOnFem, (_ -> spec_Association) :> Lookup[spec, "InputPort", None]],
      None];
    outs = Association @ Map[
      Function[p,
        With[{rec = Lookup[portRecords, p, <||>]},
          ToString[p] -> Join[
            <|"offset"          -> N[Lookup[fluxBiasOffsets, p, 0.0]],
              "output_mode"     -> Lookup[rec, "OutputMode", outputMode],
              "sampling_rate"   -> Lookup[rec, "SamplingRate", samplingRate],
              "upsampling_mode" -> Lookup[rec, "UpsamplingMode", upsamplingMode]|>,
            With[{d = Lookup[rec, "Delay", femDelay]},
              If[NumericQ[d], <|"delay" -> d|>, <||>]],
            If[BooleanQ[Lookup[rec, "Shareable", None]],
              <|"shareable" -> rec["Shareable"]|>, <||>],
            iLFFilterConfig[rec]]]],
      outPorts];
    ins = Association @ Map[
      Function[p,
        ToString[p] -> <|
          "offset"        -> 0.0,
          "gain_db"       -> 0,
          "sampling_rate" -> samplingRate|>],
      inPorts];
    <|"type"            -> "LF",
      "analog_outputs"  -> outs,
      "analog_inputs"   -> ins,
      "digital_outputs" -> <||>|>];

(* MW-FEM: fires when Type is explicitly "MW" OR is missing (legacy default).

   analog_outputs are grouped per physical port (several elements, or an
   element and a TWPA pump, can share one). Each port emits the full device
   port record: band / delay / shareable / sampling_rate /
   full_scale_power_dbm off the port spec (resolved from the state ports doc
   by the wiring parser, schema defaults otherwise), plus the upconverter:
     - one distinct LO on the port, indexed 1 -> the scalar
       upconverter_frequency of the device schema;
     - several LOs (or an explicit index other than 1, from a hand-built
       Hardware spec) -> the indexed upconverters dict, one entry per
       (index, LO), so no element's LO is ever silently dropped.
   Element LO resolution order: port spec "LO" (filled per-port by
   iHardwareFillUpconverters), the element's own LO, the hand-built
   femSpec["Upconverters"] table, 0.0.

   analog_inputs emit the device record: band / downconverter_frequency /
   sampling_rate / shareable plus gain_db and lo_mode when the port spec
   carries them. lo_mode keeps the downconversion LO active across the whole
   sequence; a readout delayed past the LO gate window demodulates to zero
   without it (hardware-proven on Arbel, 2026-07-08). *)
iFEMConfig[slot_Integer, femSpec_Association,
           elementsOnFem_List, elementsData_Association, hardware_Association,
           pumpsOnFem_List : {}] /;
    Lookup[femSpec, "Type", "MW"] === "MW" :=
  Module[{band, upconvDefs, downconvFreq, entryLO, outRecs, inRecs, outs, ins},
    band         = Lookup[femSpec, "Band", 2];
    upconvDefs   = Lookup[femSpec, "Upconverters", <|1 -> 0.0|>];
    downconvFreq = Lookup[femSpec, "DownconverterFrequency", None];

    entryLO[elemName_, spec_] := With[{fromSpec = Lookup[spec, "LO", None]},
      Which[
        NumericQ[fromSpec], fromSpec,
        KeyExistsQ[elementsData, elemName] &&
          NumericQ[Lookup[elementsData[elemName], "LO", None]],
          elementsData[elemName]["LO"],
        True, Lookup[upconvDefs, Lookup[spec, "Upconverter", 1], 0.0]]];

    (* One output record per element / pump on this FEM. *)
    outRecs = Join[
      Map[Function[elemPair,
        With[{name = elemPair[[1]], spec = elemPair[[2]]},
          <|"Port"         -> spec["Port"],
            "Upconverter"  -> Lookup[spec, "Upconverter", 1],
            "LO"           -> entryLO[name, spec],
            "Band"         -> Lookup[spec, "Band", band],
            "Power"        -> Lookup[spec, "Power", $defaultFullScalePowerDbm],
            "Delay"        -> Lookup[spec, "Delay", 0],
            "Shareable"    -> Lookup[spec, "Shareable", False],
            "SamplingRate" -> Lookup[spec, "SamplingRate", 1000000000]|>]],
        elementsOnFem],
      Map[Function[pumpPair,
        With[{spec = pumpPair[[2]]},
          <|"Port"         -> spec["Port"],
            "Upconverter"  -> Lookup[spec, "Upconverter", 1],
            "LO"           -> With[{lo = Lookup[spec, "UpconverterFrequency", None]},
              If[NumericQ[lo], lo, 0.0]],
            "Band"         -> With[{b = Lookup[spec, "Band", None]},
              If[NumericQ[b], b, band]],
            "Power"        -> With[{p = Lookup[spec, "Power", None]},
              If[NumericQ[p], p, $defaultFullScalePowerDbm]],
            "Delay"        -> With[{d = Lookup[spec, "Delay", None]},
              If[NumericQ[d], d, 0]],
            "Shareable"    -> TrueQ @ Lookup[spec, "Shareable", False],
            "SamplingRate" -> With[{sr = Lookup[spec, "SamplingRate", None]},
              If[NumericQ[sr], sr, 1000000000]]|>]],
        pumpsOnFem]];

    outs = Association @ KeyValueMap[
      Function[{port, recs},
        With[{first = First[recs],
              pairs = DeleteDuplicates[
                {#["Upconverter"], #["LO"]} & /@ recs]},
          ToString[port] -> Join[
            <|"band"                 -> first["Band"],
              "delay"                -> first["Delay"],
              "shareable"            -> first["Shareable"],
              "sampling_rate"        -> first["SamplingRate"],
              "full_scale_power_dbm" -> first["Power"]|>,
            If[Length[pairs] === 1 && pairs[[1, 1]] === 1,
              <|"upconverter_frequency" -> pairs[[1, 2]]|>,
              <|"upconverters" -> Association @ Map[
                (ToString[#[[1]]] -> <|"frequency" -> #[[2]]|>) &, pairs]|>]]]],
      GroupBy[outRecs, #["Port"] &]];

    (* One input record per readout element on this FEM. *)
    inRecs = Map[
      Function[elemPair,
        With[{spec = elemPair[[2]]},
          If[Lookup[spec, "Line", None] =!= "rr", Nothing,
            <|"Port" -> Lookup[spec, "InputPort", Lookup[spec, "Port", 1]],
              "Band" -> Lookup[spec, "InputBand", Lookup[spec, "Band", band]],
              "SamplingRate" -> Lookup[spec, "InputSamplingRate", 1000000000],
              "Shareable"    -> Lookup[spec, "InputShareable", False],
              "GainDb"       -> Lookup[spec, "InputGainDb", None],
              "LoMode"       -> Lookup[spec, "LoMode",
                Lookup[femSpec, "LoMode", None]]|>]]],
      elementsOnFem];

    ins = Association @ KeyValueMap[
      Function[{port, recs},
        With[{first = First[recs]},
          ToString[port] -> Join[
            <|"band" -> first["Band"],
              "downconverter_frequency" ->
                If[downconvFreq === None, 0.0, downconvFreq],
              "sampling_rate" -> first["SamplingRate"],
              "shareable"     -> first["Shareable"]|>,
            If[NumericQ[first["GainDb"]], <|"gain_db" -> first["GainDb"]|>, <||>],
            If[StringQ[first["LoMode"]], <|"lo_mode" -> first["LoMode"]|>, <||>]]]],
      GroupBy[inRecs, #["Port"] &]];

    <|"type" -> "MW",
      "analog_outputs"  -> outs,
      "analog_inputs"   -> ins,
      "digital_outputs" -> <||>|>];

(* Unknown FEM type -- safe stub so the rest of the config emission still
   produces a structurally valid result. *)
iFEMConfig[_, femSpec_Association, _, _, _, pumpsOnFem_List : {}] :=
  <|"type"            -> Lookup[femSpec, "Type", "Unknown"],
    "analog_outputs"  -> <||>,
    "analog_inputs"   -> <||>,
    "digital_outputs" -> <||>|>;


(* Per-element config for OPX1000. Dispatches on the Hardware-supplied "Line"
   tag ("xy" | "rr" | "z"), not on the classifier's Type. Falls back to the
   OPX+ iElementConfig if Line is missing (e.g. DC elements on OPX1000 with
   no Hardware entry -- they'd hit the OPX+ branch anyway via top-level dispatch). *)
iElementConfigOPX1000[elemName_String, data_Association, hardware_Association] :=
  Module[{portSpec, line, ctrl, fem, outPort, inPort, upIdx, tof, smearing},

    portSpec = Lookup[Lookup[hardware, "ElementPorts", <||>], elemName, <||>];
    line = Lookup[portSpec, "Line", None];
    ctrl = Lookup[hardware, "Controller", "con1"];
    fem = Lookup[portSpec, "FEM", None];

    Switch[line,
      "xy",
        outPort = Lookup[portSpec, "Port", None];
        upIdx   = Lookup[portSpec, "Upconverter", 1];
        elemName -> <|
          "MWInput" -> <|
            "port" -> iPortRef[ctrl, fem, outPort],
            "upconverter" -> upIdx
          |>,
          "intermediate_frequency" -> data["IF"],
          "operations" -> Association[# -> # & /@ data["PulseNames"]]
        |>,

      "rr",
        outPort = Lookup[portSpec, "Port", None];
        inPort  = Lookup[portSpec, "InputPort", outPort];
        upIdx   = Lookup[portSpec, "Upconverter", 1];
        tof     = Lookup[portSpec, "TimeOfFlight",
                         If[KeyExistsQ[data, "TimeOfFlight"],
                            data["TimeOfFlight"], $defaultTimeOfFlightOPX1000]];
        smearing = Lookup[portSpec, "Smearing",
                          If[KeyExistsQ[data, "Smearing"], data["Smearing"], 0]];
        elemName -> <|
          "MWInput" -> <|
            "port" -> iPortRef[ctrl, fem, outPort],
            "upconverter" -> upIdx
          |>,
          "MWOutput" -> <|
            "port" -> iPortRef[ctrl, fem, inPort]
          |>,
          "intermediate_frequency" -> data["IF"],
          "operations" -> Association[# -> # & /@ data["PulseNames"]],
          "time_of_flight" -> tof,
          "smearing" -> smearing
        |>,

      "z",
        (* LF-FEM flux element: a single-input baseband line that plays a flux
           pulse. The flux pulse(s) live in `operations` so a sequence
           play(...) can target this line (e.g. a native cz flux trajectory);
           the LF-FEM analog_output port itself is emitted by iFEMConfig. IF is
           baseband (0). *)
        elemName -> <|
          "singleInput" -> <|
            "port" -> iPortRef[ctrl, fem, Lookup[portSpec, "Port", 1]]
          |>,
          "intermediate_frequency" -> Lookup[data, "IF", 0],
          "operations" -> Association[# -> # & /@ data["PulseNames"]]
        |>,

      _,
        (* No Line tag -- fall back to OPX+ emission so we don't silently drop
           elements that lack a Hardware entry. *)
        iElementConfig[elemName, data]
    ]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  TWPA Pump Elements                                                        *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* A dispersive readout on a TWPA-served line only reaches the calibrated
   single-shot fidelity with the traveling-wave parametric amplifier's pump
   tone on. Each pump is a sticky MW element played once at program start
   (see IR.wl's pump preamble); the specs come from hardware["TWPAPumps"]
   (Inference`iTWPAPumpsFromState), every value read from the device state.
   Naming matches the device's own generate_config: element "<twpa>.pump",
   pulse "<element>.<op>.pulse", waveforms "<element>.<op>.wf.I" / ".wf.Q". *)

iTWPAPumpPulseName[elemName_String, spec_Association] :=
  elemName <> "." <> Lookup[spec, "Operation", "pump"] <> ".pulse";

iTWPAPumpElement[elemName_String, spec_Association, ctrl_String] :=
  elemName -> Join[
    <|"MWInput" -> <|
        "port" -> iPortRef[
          With[{c = Lookup[spec, "Controller", ctrl]}, If[StringQ[c], c, ctrl]],
          spec["FEM"], spec["Port"]],
        "upconverter" -> Lookup[spec, "Upconverter", 1]|>,
      "intermediate_frequency" -> With[
        {f = Lookup[spec, "IntermediateFrequency", 0]},
        If[NumericQ[f], f, 0]],
      "operations" -> <|
        Lookup[spec, "Operation", "pump"] -> iTWPAPumpPulseName[elemName, spec]|>|>,
    With[{sticky = Lookup[spec, "Sticky", None]},
      If[AssociationQ[sticky], <|"sticky" -> sticky|>, <||>]]];

iTWPAPumpPulse[elemName_String, spec_Association] :=
  With[{op = Lookup[spec, "Operation", "pump"]},
    iTWPAPumpPulseName[elemName, spec] -> Join[
      <|"operation" -> "control",
        "length"    -> Lookup[spec, "PulseLength", 16],
        "waveforms" -> <|
          "I" -> elemName <> "." <> op <> ".wf.I",
          "Q" -> elemName <> "." <> op <> ".wf.Q"|>|>,
      With[{marker = Lookup[spec, "DigitalMarker", None]},
        If[StringQ[marker], <|"digital_marker" -> marker|>, <||>]]]];

(* The pump pulse is a constant square of the state's amplitude, split into
   I/Q by the axis angle (I = A cos(theta), Q = A sin(theta)). *)
iTWPAPumpWaveforms[elemName_String, spec_Association] :=
  With[{op = Lookup[spec, "Operation", "pump"],
        a  = With[{v = Lookup[spec, "PulseAmplitude", 1]},
          If[NumericQ[v], N[v], 1.]],
        th = With[{v = Lookup[spec, "AxisAngle", 0]},
          If[NumericQ[v], N[v], 0.]]},
    <|elemName <> "." <> op <> ".wf.I" ->
        <|"type" -> "constant", "sample" -> a Cos[th]|>,
      elemName <> "." <> op <> ".wf.Q" ->
        <|"type" -> "constant", "sample" -> a Sin[th]|>|>];


End[]; (* `Private` *)

EndPackage[];
