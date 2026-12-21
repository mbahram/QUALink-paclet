(* ::Package:: *)

(* WolframQuantumComputation`QUALink`QUAProgramImpl` -- Core QUAProgram compiler *)
(* This is the heart of QUALink: parses physicist-friendly Rules, infers
   all engineering details, and generates a complete QUA program + config. *)

BeginPackage["WolframQuantumComputation`QUALink`QUAProgramImpl`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  $defaultAverages, $defaultReadoutAmplitude, $defaultReadoutDuration,
  $defaultTimeOfFlight, $knownElementPatterns,
  $propertyGuideDrillProgram,
  iAddFluxBiasToFEMs, iApplyCustomSweeps, iAssembleResult,
  iAttachDriveCalibration, iAttachReadoutCalibration,
  iCalibrationFromConnect, iClassifyRules, iCollectQubitCal,
  iDriveCalibrationFromConnect, iEffectiveDrivePeak,
  iElementsExport, iExtractVariables, iFluxBiasFromConnect,
  iFluxBiasValue, iGenerateSummary, iHandleCustomSweep,
  iHardwareAugmentWithFluxBias, iLooksLikeElement,
  iLOCalibrationFromConnect, iApplyLOCalibration,
  iMergePortAssignments, iAttachIntegrationMode, iPerElementOption, iProcess2DSweep, iProcessElements,
  iProcessSweep, iProcessWaveforms, iWarnUnsweptDriveParams,
  iPropertyGuideDrillProgram, iPropertyGuideProgram,
  iReadoutCalibrationFromConnect, iResolveCalibrations, iReadoutPulseNotice, iSubstitutionHint, iDefaultLengthNote,
  iDrachmaReadoutRecord,
  iResolveHardware, iResolveMeasurementModes, iResolveOptions,
  iCompleteQubitMap, iPlaceUnmappedElement, $elementLine,
  iResolveSweepData, $validMeasurementModes, $defaultMeasurementMode,
  iWaveformsExport,
  iCompileGateLevel, iCompileGateLevelPython, iParseQASMClassical, $elementCheckPython
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUAProgram::dacRange =
  "drive element `1`: integral-match scaling would push the waveform peak \
to `2`, outside the OPX DAC range [-1, 1]. Capped to peak=1.0 -- the \
emitted pulse delivers only `3` of the calibrated x180 integral. \
amp(1.0) in your sweep will NOT be a full pi pulse. Fix by either \
lengthening the envelope (e.g. {t, 0, 48} instead of a shorter range) so \
the integral fits at peak<=1, or extending your Amplitude sweep past the \
inverse of `3`.";

QUAProgram::unmappedElement =
  "element `1` has no \"QubitMap\" entry, and the map does not name a single \
qubit whose wiring has a \"`2`\" line to place it on. Add `1` -> \"<qubit>.`2`\" \
to \"QubitMap\".";

QUAProgram::readoutSubstituted =
  "readout element `1` (`2`): the calibrated readout \"`3`\" is a `4` pulse \
(`5`); the square readout pulse \"`6`\" (`7` ns) plays instead, supplying the \
calibrated length, amplitude and integration-weights angle for every readout \
option left Automatic.`8`";

QUAProgram::readoutUnsupported =
  "readout element `1` (`2`): the calibrated readout \"`3`\" is a `4` pulse, \
which this readout shape does not play, and the resonator has no complete \
square readout pulse to stand in for it; readout options left Automatic take their \
defaults`5`.";

QUAProgram::readoutUnresolved =
  "readout element `1` (`2`): the resonator's readout operation \"`3`\" does \
not resolve to a pulse in the calibration state; readout options left \
Automatic take their defaults`4`.";

QUAProgram::readoutShape =
  "\"ReadoutShape\" -> `1` is not one of Automatic, \"Square\" or \"DRACHMA\"; \
the square readout is used.";

QUAProgram::readoutNoDrachma =
  "readout element `1` (`2`): \"ReadoutShape\" -> \"DRACHMA\" was requested, but \
the calibrated readout is not a DRACHMA pulse; the square readout is used.";

QUAProgram::readoutDrachmaFailed =
  "readout element `1` (`2`): the calibrated DRACHMA pulse cannot be played \
(`3`); the square readout is used.";

QUAProgram::readoutDrachmaLength =
  "readout element `1`: \"ReadoutDuration\" -> `2` is ignored, since the \
calibrated DRACHMA pulse and its integration weights are `3` ns long.";

QUAProgram::undefprop =
  "property `1` is undefined for this object. Use obj[\"Properties\"] to list \
the available properties.";

QUAProgram::failprop =
  "property `1` computation returned a Failure: `2`.";

QUAProgram::badMode =
  "measurement mode `1` is not recognized. Supported modes: `2`. Pass via \
\"Measurement\" -> <|element -> <|\"Mode\" -> \"...\", \"SaveAll\" -> True|False|>|>.";

QUAProgram::badMeasurementShape =
  "the value of \"Measurement\" must be an Association keyed by readout-element \
symbol, each pointing to an Association with at least \"Mode\". Got: `1`.";

QUAProgram::missingSegments =
  "mode \"DualDemodSliced\" on element `1` requires \"Segments\" -> n_Integer in \
the measurement spec. Got: `2`.";

QUAProgram::badSegments =
  "for element `1`, \"Segments\" -> `2` is not compatible with the readout \
duration: readout_len_ns / 4 / Segments = `3` must be a positive integer \
(QUA chunk size in 4-ns clock cycles). Adjust Segments or the readout \
duration so the division is integer.";

QUAProgram::saveAllNotSupported =
  "mode `1` on element `2` does not support \"SaveAll\" -> True in the \
current implementation. Per-shot retention is implemented for \"DualDemodFull\" \
only; remove the \"SaveAll\" key (or set it False) and use the averaged form.";

QUAProgram::missingWindowChunks =
  "mode \"DualDemodMovingWindow\" on element `1` requires \"WindowChunks\" -> \
n_Integer (chunks per sliding window). Got: `2`.";

QUAProgram::missingTimeTaggingKeys =
  "mode \"TimeTagging\" on element `1` requires both \"MaxTags\" -> n_Integer \
(array capacity for timestamps) and \"MaxTime\" -> max_ns_Integer (detection \
window in nanoseconds). Got MaxTags=`2`, MaxTime=`3`.";

QUAProgram::unsweptDriveParam =
  "drive element `1`: its pulse depends on the free symbol(s) `2`, which no \
sweep key resolves. No numeric waveform could be emitted for it, so the \
program's config has no playable pulse on `1`. Either sweep the symbol (add a \
custom sweep key matching the symbol name, e.g. \"`2`\" -> {...}) or give the \
pulse a numeric value for it.";

QUAProgram::ifzero =
  "Frequency sweep on `1` spans absolute IF = 0 (configured IF `2` Hz; the \
detuning range reaches absolute IF `3` to `4` Hz). At IF = 0 the IQ upconverter \
emits only local-oscillator leakage, with no single-sideband probe tone, so the \
response there is a deep artifact, not a resonance. Shift the sweep so the \
configured IF plus detuning stays clear of 0.";

QUAProgram::notCloud =
  "gate-level QUAProgram[qasm, conn] needs a Cloud-mode QUAConnect (a backend \
that exposes the openqasm2qua workflow); got Mode `1`.";

QUAProgram::noMeasure =
  "the OpenQASM declares no classical bits, so openqasm2qua has nothing to read \
out. Include measurements in the QF circuit before QuantumQASM.";

QUAProgram::compileFail =
  "openqasm2qua compile failed on backend `1`: `2`.";

QUAProgram::unknownElements =
  "the QUA program that openqasm2qua returned for backend `1` addresses elements \
`2` that the configuration returned with it does not define (first use: `3`). \
The controller would reject this program. The fault is in the converter's \
output; report it with the OpenQASM input.";

QUAProgram::elementCheckSkipped =
  "could not check the element references of the QUA program from openqasm2qua \
(`1`); the program is passed on unchecked.";

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Default parameters                                                        *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

$defaultReadoutDuration = 200;  (* ns *)
$defaultReadoutAmplitude = 0.4;
$defaultTimeOfFlight = 24;  (* ns, minimum *)
$defaultAverages = 100;

(* Element names that are known not to be sweep/option keys *)
$knownElementPatterns = {"Qubit", "Resonator", "FluxLine", "Laser", "Detector"};

(* Measurement-mode vocabulary. Each entry corresponds to a QUA primitive
   the OPX FPGA can run as the measurement reduction. Modes implemented:

     "DualDemodFull"          -- one (I, Q) scalar per shot via dual_demod.full;
                                "SaveAll" -> True retains every shot.
     "DualDemodSliced"        -- N time slices per shot via two single
                                demod.sliced calls (qm-qua has no
                                dual_demod.sliced). "Segments" -> n required.
     "DualDemodMovingWindow"  -- rolling-window demod producing N window
                                results per shot. "Segments" -> n and
                                "WindowChunks" -> w both required.
     "DualDemodAccumulated"   -- cumulative-sum demod producing N chunk
                                results per shot. "Segments" -> n required.
     "RawADC"                 -- raw 1 GS/s ADC samples via measure(...,
                                adc_stream). MW-FEM is complex I+jQ, split
                                with .real()/.image() into "<elem>_adc_I"
                                and "<elem>_adc_Q"; LF-FEM is single real.
     "TimeTagging"            -- FPGA edge detector populates a timestamp
                                array and an event-count scalar. "MaxTags"
                                and "MaxTime" required; "HighRes" -> True
                                selects time_tagging.high_res (sub-ns).

   Unknown modes are rejected at construction time with QUAProgram::badMode
   so callers cannot silently fall back to DualDemodFull when they ask for a
   more specific shape. *)
$validMeasurementModes = {
  "DualDemodFull", "DualDemodSliced",
  "DualDemodMovingWindow", "DualDemodAccumulated",
  "RawADC", "TimeTagging"};

$defaultMeasurementMode = <|"Mode" -> "DualDemodFull", "SaveAll" -> False|>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Main Entry Point                                                          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* QUAProgram constructor: takes Rules, returns QUAProgram[<data>].
   Pipeline:
     expanded   -> presets expanded
     classified -> {elementRules, sweepRules, optionRules, sequenceSpec, sweep2D}
     opts       -> Association of all named options with defaults
     hardware   -> resolved hardware spec (Automatic, Assoc, or auto-derived
                   from QUAConnect via iHardwareFromWiring)
     calibs     -> <|Calibration, ReadoutCalib, DriveCalib, FluxBiasMap|>
     elements   -> per-element data, attached with calibration + ports
     ...
   Each stage is a named helper. *)
QUAProgram[rules__Rule] := Module[
  {ruleList = {rules}, opts,
   elementRules, sweepRules, optionRules, sequenceSpec, sweep2D,
   hardwareRaw, qubitMap, hardware, isOPX1000, calibs,
   elementsData, portsData, waveformsData, pulsesData,
   sweepData, configAssoc, iR, sweepValues, totalShots, experimentName,
   measurementModes},

  (* Preset expansion *)
  If[MemberQ[First /@ ruleList, "Preset"],
    ruleList = WolframQuantumComputation`QUALink`Presets`iExpandPreset[ruleList];
    If[FailureQ[ruleList], Return[ruleList]]];

  (* Rule classification *)
  {elementRules, sweepRules, optionRules, sequenceSpec, sweep2D} =
    iClassifyRules[ruleList];

  (* Option + hardware + calibration resolution *)
  opts = iResolveOptions[optionRules];
  hardwareRaw = opts["Hardware"];
  qubitMap = opts["QubitMap"];
  If[Head[hardwareRaw] === QUAConnect && AssociationQ[qubitMap],
    qubitMap = iCompleteQubitMap[hardwareRaw, qubitMap, elementRules];
    If[FailureQ[qubitMap], Return[qubitMap]]];
  hardware = iResolveHardware[hardwareRaw, qubitMap, optionRules];
  isOPX1000 = AssociationQ[hardware] && Lookup[hardware, "Type", None] === "OPX1000";
  calibs = iResolveCalibrations[hardwareRaw, qubitMap, opts["FluxBias"]];

  (* When Hardware was auto-derived AND fluxBiasMap is non-empty,
     splice the LF-FEM ports + offsets into the Hardware spec so
     iBuildFEM emits the correct idle values in analog_outputs. *)
  If[isOPX1000 && Length[calibs["FluxBiasMap"]] > 0,
    hardware = iHardwareAugmentWithFluxBias[hardware, calibs["FluxBiasMap"]]];

  (* TWPA pumps: a readout on a TWPA-served line only reaches its calibrated
     single-shot fidelity with the parametric amplifier's pump energized, so a
     connection-derived OPX1000 program carries the pump element of every TWPA
     serving one of its mapped qubits (sticky config element + a pump play at
     program start, the same tone the device's own initialize_qpu sets).
     Everything is read from the state / wiring blobs; a backend without
     TWPAs contributes nothing. A TWPA that does not list its served qubits is
     kept (treated as serving all). A hand-built Hardware assoc may carry its
     own "TWPAPumps" and is left untouched. *)
  If[isOPX1000 && Head[hardwareRaw] === QUAConnect &&
      !KeyExistsQ[hardware, "TWPAPumps"],
    Module[{allPumps, mappedQubits, pumps},
      allPumps = WolframQuantumComputation`QUALink`Inference`iTWPAPumpsFromState[
        With[{s = hardwareRaw["State"]}, If[AssociationQ[s], s, <||>]],
        With[{w = hardwareRaw["Wiring"]}, If[AssociationQ[w], w, <||>]]];
      mappedQubits = DeleteDuplicates[
        First @ StringSplit[#, "."] & /@ Select[Values[qubitMap], StringQ]];
      pumps = Select[allPumps,
        With[{served = Lookup[#, "Qubits", None]},
          served === None ||
          (ListQ[served] && IntersectingQ[served, mappedQubits])] &];
      If[pumps =!= <||>,
        hardware = Append[hardware, "TWPAPumps" -> pumps]]]];

  (* Experiment name detection *)
  experimentName = opts["Name"];
  If[experimentName === Automatic,
    experimentName = WolframQuantumComputation`QUALink`Inference`iDetectExperimentName[ruleList]];

  (* Element processing pipeline: initial parse, then three attachments
     (readout cal, drive cal, port assignments). *)
  elementsData = iProcessElements[elementRules];
  (* Override inferred LO/IF with the QPU's calibrated upconverter LO before
     the FEM upconverter table is filled from element LOs below. *)
  elementsData = iApplyLOCalibration[elementsData, calibs["LOCalib"]];
  elementsData = iAttachReadoutCalibration[elementsData, calibs["ReadoutCalib"],
    opts["ReadoutAngle"], opts["ReadoutDuration"], opts["ReadoutAmplitude"],
    opts["ReadoutShape"]];
  elementsData = iAttachIntegrationMode[elementsData, opts["IntegrationMode"]];
  elementsData = iAttachDriveCalibration[elementsData, calibs["DriveCalib"],
    opts["DriveAmplitude"], opts["DriveShape"]];

  If[isOPX1000,
    hardware = WolframQuantumComputation`QUALink`Inference`iHardwareFillUpconverters[hardware, elementsData]];

  portsData = If[isOPX1000,
    WolframQuantumComputation`QUALink`Inference`iAssignPortsFromHardware[elementRules, hardware],
    WolframQuantumComputation`QUALink`Inference`iAssignPorts[elementRules]];
  elementsData = iMergePortAssignments[elementsData, portsData];

  (* Waveform + pulse generation *)
  {waveformsData, pulsesData} = iProcessWaveforms[elementsData];

  (* Sweep classification *)
  sweepData = iResolveSweepData[sweep2D, sweepRules];

  (* A Frequency sweep is a detuning around the target element's configured IF;
     warn if that detuning carries the absolute IF across 0 (the LO), where the
     upconverter emits only leakage and no single-sideband probe tone. *)
  iWarnIfSweepCrossesZero[elementsData, sweepData];

  (* Custom sweep keys generate parametric waveforms. iApplyCustomSweeps also
     rewrites the swept drive elements' "PulseNames" to the variant pulses, so
     reassign elementsData from its third return slot before config + IR. *)
  {waveformsData, pulsesData, elementsData} = iApplyCustomSweeps[
    waveformsData, pulsesData, sweepRules, sweep2D, elementRules, elementsData];

  (* Post-condition: every drive element must own at least one emitted
     waveform. A parametric pulse whose free symbol is NOT covered by a custom
     sweep is skipped by iProcessWaveforms and gains no variants here, leaving
     the element with config `operations` that reference no defined pulse. Warn
     rather than emit a silently invalid program. *)
  iWarnUnsweptDriveParams[elementsData, waveformsData];

  (* Resolve "Measurement" option into a per-readout-element mode map.
     Empty map (default) reproduces the historical averaged-scalar I/Q path.
     The readout-duration map is needed so DualDemodSliced can validate
     and derive its 4-ns ChunkSize from the user-facing Segments count. *)
  measurementModes = iResolveMeasurementModes[
    opts["Measurement"],
    Keys @ Select[elementsData, #["Type"] === "Readout" &],
    Association @ KeyValueMap[
      If[#2["Type"] === "Readout", #1 -> #2["ReadoutDuration"], Nothing] &,
      elementsData]];
  If[FailureQ[measurementModes], Return[measurementModes]];

  (* Config + IR + Python emission *)
  configAssoc = WolframQuantumComputation`QUALink`ConfigGeneration`iBuildConfig[
    elementsData, waveformsData, pulsesData, hardware, calibs["Calibration"]];
  iR = WolframQuantumComputation`QUALink`IR`iLowerToIR[
    elementsData, sweepData, sequenceSpec, opts["Averages"], sweep2D,
    measurementModes,
    With[{th = opts["Thermalization"]},
      If[NumericQ[th] && th > 0, Round[th/4], 0]],
    If[AssociationQ[hardware], Lookup[hardware, "TWPAPumps", <||>], <||>]];

  sweepValues = If[sweepData["Key"] =!= None, sweepData["Values"], {}];
  totalShots = Max[1, sweepData["Points"]] * opts["Averages"];

  QUAProgram[iAssembleResult[experimentName, opts["Averages"], elementsData,
    waveformsData, pulsesData, sweepData, sweepValues, totalShots,
    sequenceSpec, configAssoc, iR, measurementModes,
    Which[
      Head[hardwareRaw] === QUAConnect, "Connect",
      AssociationQ[hardwareRaw],        "Manual",
      hardwareRaw === Automatic,        "None",
      True,                             "Unknown"]]]
];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Gate-level entry (Door B): native OpenQASM3 -> runnable QUAProgram \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]
   A QF circuit, transpiled to the backend's native set by QuantumQASM, lowers to
   a QUA program through the cloud openqasm2qua workflow. The compiled program is
   wrapped as a QUAProgram object carrying the qua source (as "Python") and the
   qua_config (as "ConfigPython"), so the EXISTING QUAExecute Cloud branch runs it
   with no change: it sets `config = <ConfigPython>`, runs `<Python>` (which binds
   `prog` to the qua source string), and calls
   CloudQuantumMachinesManager.open_qm(config).execute(prog) -- whose adapter
   forwards the string to IQCC_Cloud.execute, which submits
   `prog + "\nconfig = {qua_config}\n"`. The job's "c" bit-register stream is then
   reshaped to counts by QUAFetch's gate-level branch. *)

Options[QUAProgram] = {"Shots" -> 2000, "Name" -> Automatic};

QUAProgram[qasm_String, conn_QUAConnect, opts:OptionsPattern[]] :=
  iCompileGateLevel[qasm, conn, opts];

iCompileGateLevel[qasm_String, conn_QUAConnect, opts:OptionsPattern[QUAProgram]] :=
 Enclose @ Module[{backend, shots, name, classical, pyOut},
   ConfirmAssert[conn["Mode"] === "Cloud",
     Message[QUAProgram::notCloud, conn["Mode"]]];
   backend   = conn["Backend"];
   shots     = OptionValue[QUAProgram, {opts}, "Shots"];
   name      = Replace[OptionValue[QUAProgram, {opts}, "Name"], Automatic -> "GateLevelQASM"];
   classical = iParseQASMClassical[qasm];
   ConfirmAssert[classical["Clbits"] > 0, Message[QUAProgram::noMeasure]];

   (* One openqasm2qua round-trip through the shared, Block-able Python seam. *)
   pyOut = ConfirmBy[
     WolframQuantumComputation`QUALink`QUAExecuteImpl`iEvaluatePython[
       iCompileGateLevelPython[backend, qasm, shots]],
     AssociationQ];
   ConfirmAssert[Lookup[pyOut, "status", "error"] === "ok",
     Message[QUAProgram::compileFail, backend, Lookup[pyOut, "error", "?"]]];
   With[{unknown = Lookup[pyOut, "unknown_elements", {}], check = Lookup[pyOut, "element_check", "ok"]},
     If[check =!= "ok", Message[QUAProgram::elementCheckSkipped, check]];
     ConfirmAssert[unknown === {},
       Message[QUAProgram::unknownElements, backend, unknown[[All, 1]], unknown[[1, 2]]]]];

   QUAProgram[<|
     "Name"               -> name,
     "Kind"               -> "GateLevel",            (* QUAFetch branch marker *)
     "Python"             -> pyOut["program"],       (* "prog = '<qua source>'" *)
     "ConfigPython"       -> pyOut["config"],        (* qua_config python literal *)
     "StreamNames"        -> {classical["Register"]},(* e.g. {"c"} *)
     "TotalShots"         -> shots,
     "HardwareProvenance" -> "Connect",              (* device-calibrated config; no warn *)
     "ClbitCount"         -> classical["Clbits"],
     "ClbitMap"           -> classical["Map"],        (* clbit index -> physical qubit *)
     "QASM"               -> qasm,
     "Backend"            -> backend,
     "Elements"           -> <||>,                    (* for the summary box *)
     "SweepValues"        -> {}
   |>]
 ];

(* Element-reference check on the converter's output, as Python source. It builds
   the QUA program from the returned script with the installed qm-qua and walks
   the program's protobuf form: QUA records every element a statement addresses
   in a field named "qe" (a {name, loc} record or a list of them), so the check
   names no QUA statement and follows the program schema of the installed qm-qua.
   The reference set is compared with the keys of the returned config's
   "elements". Defines _qualink_unknown_elements(qua_src, qua_config) ->
   [[name, loc], ...] for every addressed element the config does not define. *)
$elementCheckPython =
  "def _qualink_unknown_elements(qua_src, qua_config):\n" <>
  "    from google.protobuf.json_format import MessageToDict\n" <>
  "    _ns = {}\n" <>
  "    exec(qua_src, _ns)\n" <>
  "    _progs = [v for v in _ns.values() if hasattr(v, 'qua_program')]\n" <>
  "    if not _progs:\n" <>
  "        raise RuntimeError('the script binds no QUA program')\n" <>
  "    _refs = {}\n" <>
  "    def _walk(x):\n" <>
  "        if isinstance(x, dict):\n" <>
  "            for k, v in x.items():\n" <>
  "                if k == 'qe':\n" <>
  "                    for e in (v if isinstance(v, list) else [v]):\n" <>
  "                        if isinstance(e, dict) and 'name' in e:\n" <>
  "                            _refs.setdefault(e['name'], e.get('loc', ''))\n" <>
  "                _walk(v)\n" <>
  "        elif isinstance(x, list):\n" <>
  "            for v in x:\n" <>
  "                _walk(v)\n" <>
  "    _walk(MessageToDict(_progs[0].qua_program))\n" <>
  "    _known = set((qua_config or {}).get('elements', {}).keys())\n" <>
  "    return [[n, _refs[n].strip()] for n in sorted(_refs) if n not in _known]\n";

(* openqasm2qua call, emitted as a pure Python string (unit-testable without
   ExternalEvaluate, mirroring the QUAExecute/QUAConnect emitters). repr(qua)
   yields a safe Python string literal so `prog` is a string forwarded to
   IQCC_Cloud.execute's string branch; str(qua_config) is a plain dict literal
   for ConfigPython. The qua_config is consumed opaquely -- whatever the workflow
   emits -- so QUALink stays robust to openqasm2qua / QUA-config drift. *)
iCompileGateLevelPython[backend_String, qasm_String, shots_Integer] :=
  "import os\n" <>
  "os.environ.setdefault('QM_DISABLE_STREAMOUTPUT', '1')\n" <>
  "from iqcc_cloud_client import IQCC_Cloud\n" <>
  $elementCheckPython <>
  "try:\n" <>
  "    _qc = IQCC_Cloud(" <>
    WolframQuantumComputation`QUALink`Common`iPyString[backend] <> ")\n" <>
  "    _r  = _qc.run('openqasm2qua', {'openqasm3': " <>
    WolframQuantumComputation`QUALink`Common`iPyString[qasm] <>
    ", 'num_shots': " <> ToString[shots] <> "})\n" <>
  "    _res = _r.get('result') if isinstance(_r, dict) else None\n" <>
  "    if not isinstance(_res, dict):\n" <>
  "        _err = (_r.get('stderr') or '').strip().splitlines() if isinstance(_r, dict) else []\n" <>
  "        raise RuntimeError('the workflow returned no program' + (' (' + _err[-1] + ')' if _err else ''))\n" <>
  "    _out = {'status': 'ok',\n" <>
  "            'program': 'prog = ' + repr(_res['qua']),\n" <>
  "            'config':  str(_res['qua_config'])}\n" <>
  "    try:\n" <>
  "        _out['unknown_elements'] = _qualink_unknown_elements(_res['qua'], _res['qua_config'])\n" <>
  "        _out['element_check'] = 'ok'\n" <>
  "    except Exception as _ce:\n" <>
  "        _out['unknown_elements'] = []\n" <>
  "        _out['element_check'] = type(_ce).__name__ + ': ' + str(_ce)[:300]\n" <>
  "except Exception as _e:\n" <>
  "    _out = {'status': 'error', 'error': type(_e).__name__ + ': ' + str(_e)[:400]}\n" <>
  "_out";

(* Parse the classical side of a QuantumQASM string with no hardcoding:
     "bit[N] c;"            -> register name + width
     "c[i] = measure $q;"   -> clbit index -> physical qubit (for QF-order alignment)
   Defaults to register "c" / 0 clbits when the declaration is absent, which the
   caller treats as "no measurements" (QUAProgram::noMeasure). *)
iParseQASMClassical[qasm_String] := Module[{decl, reg, nbits, measures},
  decl = FirstCase[
    StringCases[qasm,
      "bit[" ~~ d:DigitCharacter.. ~~ "] " ~~ r:(LetterCharacter..) :> {r, FromDigits[d]}],
    {_String, _Integer}, {"c", 0}];
  {reg, nbits} = decl;
  measures = StringCases[qasm,
    (LetterCharacter..) ~~ "[" ~~ i:DigitCharacter.. ~~ "] = measure $" ~~ q:DigitCharacter.. :>
      (FromDigits[i] -> FromDigits[q])];
  <|"Register" -> reg, "Clbits" -> nbits, "Map" -> Association[measures]|>
];


(* \[HorizontalLine]\[HorizontalLine]\[HorizontalLine] Constructor stage helpers \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)

(* Pull every named option out of optionRules with its default applied. *)
iResolveOptions[optionRules_] := With[{
    raw = <|
      "Averages"          -> ("Averages" /. optionRules /. "Averages" -> $defaultAverages),
      "Name"              -> ("Name" /. optionRules /. "Name" -> Automatic),
      "Hardware"          -> ("Hardware" /. optionRules /. "Hardware" -> Automatic),
      "QubitMap"          -> ("QubitMap" /. optionRules /. "QubitMap" -> <||>),
      (* Readout fields: Automatic falls through to (calib > per-element default). *)
      "ReadoutAngle"      -> ("ReadoutAngle" /. optionRules /. "ReadoutAngle" -> Automatic),
      "ReadoutDuration"   -> ("ReadoutDuration" /. optionRules /. "ReadoutDuration" -> Automatic),
      "ReadoutAmplitude"  -> ("ReadoutAmplitude" /. optionRules /. "ReadoutAmplitude" -> Automatic),
      (* "ReadoutShape" -> Automatic | "Square" | "DRACHMA". Automatic and
         "Square" both play a constant readout envelope with constant
         integration weights; Automatic also announces when that square pulse
         stands in for a calibrated readout of another class, "Square" does
         not. "DRACHMA" plays the calibrated DRACHMA pulse with its stored
         integration weights when the qubit's calibrated readout is one. *)
      "ReadoutShape"      -> ("ReadoutShape" /. optionRules /. "ReadoutShape" -> Automatic),
      (* Drive amplitude: numeric user value wins; Automatic falls
         through to (calib > 1.0). Also accepts <|elemName -> value, ...|>,
         resolved per drive element by iPerElementOption inside
         iAttachDriveCalibration (missing key -> Automatic). *)
      "DriveAmplitude"    -> ("DriveAmplitude" /. optionRules /. "DriveAmplitude" -> Automatic),
      (* "DriveShape" -> Automatic | "User" | "Calibrated".
         Automatic resolves to "User": the user's waveform shape is sampled and
         played as written. iNormalize rescales the samples to peak 1, so the run
         amplitude is set by "DriveAmplitude" (Automatic resolves to calib > 1.0),
         not by the magnitude of the user expression. Also accepts
         <|elemName -> shape, ...|>, resolved per drive element by
         iPerElementOption inside iAttachDriveCalibration (missing key ->
         "User"), so one program can mix a "Calibrated" element with user
         envelopes; the Automatic -> "User" fixup below applies only to the
         scalar form (per-element Automatic entries resolve at lookup time). *)
      "DriveShape"        -> ("DriveShape" /. optionRules /. "DriveShape" -> Automatic),
      (* "Thermalization" -> ns of passive qubit reset (wait) between shots.
         0 (default) emits no reset; set ~3-5 * T1 for incoherent experiments
         (Ramsey/T1/Echo) so the qubit relaxes between averaging iterations. *)
      "Thermalization"    -> ("Thermalization" /. optionRules /. "Thermalization" -> 0),
      (* "IntegrationMode" -> the readout integration-weights form; only
         "Condensed" is built, any other value warns and falls back. *)
      "IntegrationMode"   -> ("IntegrationMode" /. optionRules /. "IntegrationMode" -> "Condensed"),
      (* "FluxBias" -> Automatic | Off | <num> | <Association>. *)
      "FluxBias"          -> ("FluxBias" /. optionRules /. "FluxBias" -> Automatic),
      (* Hardware-data extraction modes per readout element. Default <||>
         reproduces the historical averaged-scalar I/Q path byte-for-byte;
         setting per-element <|"Mode" -> "...", "SaveAll" -> True|> opts in
         to per-shot retention or one of the alternate FPGA-cooked / raw-ADC
         shapes (Increments 2/3). *)
      "Measurement"       -> ("Measurement" /. optionRules /. "Measurement" -> <||>)
    |>},
    Join[raw,
      If[raw["DriveShape"] === Automatic, <|"DriveShape" -> "User"|>, <||>],
      Which[
        MatchQ[raw["ReadoutShape"], Automatic | "Square" | "DRACHMA"], <||>,
        True, Message[QUAProgram::readoutShape, raw["ReadoutShape"]]; <|"ReadoutShape" -> "Square"|>]]];

(* Resolve Hardware: pass-through if an Association, auto-derive from a
   QUAConnect handle via wiring, else Automatic (OPX+ path). *)
iResolveHardware[hardwareRaw_, qubitMap_, optionRules_] :=
  Which[
    hardwareRaw === Automatic, Automatic,
    AssociationQ[hardwareRaw], hardwareRaw,
    Head[hardwareRaw] === QUAConnect,
      WolframQuantumComputation`QUALink`Inference`iHardwareFromWiring[
        hardwareRaw["Wiring"], qubitMap, optionRules, hardwareRaw["Ports"]],
    True, Automatic];

(* The wiring line an element of each classified type plays on: a static DC
   offset sits on the same single-input flux line a flux pulse plays on. *)
$elementLine = <|"Drive" -> "xy", "Readout" -> "rr", "Flux" -> "z", "DC" -> "z"|>;

(* Every program element needs a wiring line on a connection-derived OPX1000
   program: without one it gets no port. An element the "QubitMap" leaves out
   is placed on the line its type plays on, of the one qubit the map names,
   when that qubit's wiring has the line; otherwise the program fails with
   QUAProgram::unmappedElement. A handle that carries no wiring (a local or
   simulator connection) derives no hardware, so its map is left as given. *)
iCompleteQubitMap[QUAConnect[data_Association], qubitMap_Association, elementRules_List] := With[
  {wiringQubits = Lookup[Lookup[With[{w = Lookup[data, "Wiring", <||>]}, If[AssociationQ[w], w, <||>]],
     "wiring", <||>], "qubits", <||>]},
  If[wiringQubits === <||>, qubitMap,
    With[{qubits = DeleteDuplicates[First @ StringSplit[#, "."] & /@ Select[Values[qubitMap], StringQ]]},
      Enclose[
        Fold[
          Append[#1, Confirm @ iPlaceUnmappedElement[#2, qubits, wiringQubits]] &,
          qubitMap,
          Select[elementRules,
            !KeyExistsQ[qubitMap, First[#]] &&
              KeyExistsQ[$elementLine, WolframQuantumComputation`QUALink`Inference`iClassifyElement[#]] &]],
        #["Expression"] &]]]];

iPlaceUnmappedElement[rule_, qubits_List, wiringQubits_Association] := With[
  {name = First[rule],
   line = $elementLine[WolframQuantumComputation`QUALink`Inference`iClassifyElement[rule]]},
  If[Length[qubits] === 1 && KeyExistsQ[Lookup[wiringQubits, First[qubits], <||>], line],
    name -> First[qubits] <> "." <> line,
    Message[QUAProgram::unmappedElement, name, line];
    Failure["UnmappedElement", <|"Element" -> name, "Line" -> line|>]]];

(* Pull all four calibration assocs in one call. Only runs the real
   extractors when hardware is a QUAConnect handle; empty assocs otherwise. *)
iResolveCalibrations[hardwareRaw_, qubitMap_, fluxBiasOpt_] :=
  If[Head[hardwareRaw] === QUAConnect,
    <|
      "Calibration"  -> iCalibrationFromConnect[hardwareRaw, qubitMap],
      "ReadoutCalib" -> iReadoutCalibrationFromConnect[hardwareRaw, qubitMap],
      "DriveCalib"   -> iDriveCalibrationFromConnect[hardwareRaw, qubitMap],
      "LOCalib"      -> iLOCalibrationFromConnect[hardwareRaw, qubitMap],
      "FluxBiasMap"  -> If[fluxBiasOpt =!= Off,
        iFluxBiasFromConnect[hardwareRaw, qubitMap, fluxBiasOpt], <||>]
    |>,
    <|"Calibration" -> <||>, "ReadoutCalib" -> <||>,
      "DriveCalib"  -> <||>, "LOCalib" -> <||>, "FluxBiasMap"  -> <||>|>];

(* Resolve the user-facing "Measurement" option into a per-readout-element
   association of mode dictionaries. Each entry carries at least "Mode" and
   "SaveAll"; mode-specific keys (e.g. a future "Segments" for sliced demod)
   ride along untouched and are read downstream by IR.wl.

   Inputs:
     measOpt        -- the user's "Measurement" -> <|...|> Association
                      (or <||> when omitted, which produces all-defaults).
     readoutElems   -- list of readout-element keys, derived from elementsData
                      after iProcessElements has classified them.

   Returns:        Association[ elemKey -> <|"Mode" -> ..., "SaveAll" -> ...|>, ... ]

   On unknown "Mode" value: emits QUAProgram::badMode and returns $Failed.
   On structurally invalid measOpt: emits QUAProgram::badMeasurementShape. *)
(* iResolveMeasurementModes
     measOpt           -- user-supplied "Measurement" -> <|elem -> mode|>
     readoutElems      -- list of readout-element keys after iProcessElements
     readoutDurations  -- optional Association[elem -> readoutLenNs] used to
                         validate "Segments" against readout duration and to
                         compute the derived "ChunkSize" (in 4-ns clock
                         cycles) that the IR emitter consumes.

   Returns: Association[elem -> Association]. Each mode dict carries at
   least "Mode" and "SaveAll"; mode-specific keys are validated and
   normalised:

     "DualDemodSliced" gains "ChunkSize" -> readoutLenNs / 4 / Segments.
     "RawADC"          gains "StreamName" -> "adc_<elem>".

   Mode-specific errors emit QUAProgram::missingSegments, badSegments,
   saveAllNotSupported and return $Failed. *)
iResolveMeasurementModes[measOpt_, readoutElems_List,
                         readoutDurations_Association: <||>] := Enclose @ Module[
  {assoc, validate},

  assoc = Which[
    measOpt === <||>,        <||>,
    AssociationQ[measOpt],   measOpt,
    True,                    Message[QUAProgram::badMeasurementShape, measOpt];
                             ConfirmAssert[False, "bad measurement shape"]];

  validate[elem_, modeIn_Association] := Module[{mode, modeName, segments, chunkSize, durNs},
    mode     = Join[$defaultMeasurementMode, modeIn];
    modeName = mode["Mode"];
    ConfirmAssert[MemberQ[$validMeasurementModes, modeName],
      Message[QUAProgram::badMode, modeName, $validMeasurementModes]];

    (* "SaveAll" is currently only meaningful for DualDemodFull. *)
    ConfirmAssert[!TrueQ[mode["SaveAll"]] || modeName === "DualDemodFull",
      Message[QUAProgram::saveAllNotSupported, modeName, elem]];

    Switch[modeName,
      "DualDemodSliced",
        segments = Lookup[mode, "Segments", Missing[]];
        ConfirmAssert[IntegerQ[segments] && segments > 0,
          Message[QUAProgram::missingSegments, elem, segments]];
        durNs = Lookup[readoutDurations, elem, Missing[]];
        ConfirmAssert[NumericQ[durNs] && durNs > 0,
          Message[QUAProgram::missingSegments, elem,
            "readout duration not resolved (cannot compute ChunkSize)"]];
        chunkSize = durNs / 4 / segments;
        ConfirmAssert[IntegerQ[chunkSize] && chunkSize > 0,
          Message[QUAProgram::badSegments, elem, segments, chunkSize]];
        Join[mode, <|"ChunkSize" -> chunkSize|>],

      "DualDemodMovingWindow",
        (* Same Segments / ChunkSize derivation as Sliced, plus a
           WindowChunks count for the rolling window width. *)
        segments = Lookup[mode, "Segments", Missing[]];
        ConfirmAssert[IntegerQ[segments] && segments > 0,
          Message[QUAProgram::missingSegments, elem, segments]];
        With[{wc = Lookup[mode, "WindowChunks", Missing[]]},
          ConfirmAssert[IntegerQ[wc] && wc > 0,
            Message[QUAProgram::missingWindowChunks, elem, wc]]];
        durNs = Lookup[readoutDurations, elem, Missing[]];
        ConfirmAssert[NumericQ[durNs] && durNs > 0,
          Message[QUAProgram::missingSegments, elem, "readout duration unresolved"]];
        chunkSize = durNs / 4 / segments;
        ConfirmAssert[IntegerQ[chunkSize] && chunkSize > 0,
          Message[QUAProgram::badSegments, elem, segments, chunkSize]];
        Join[mode, <|"ChunkSize" -> chunkSize|>],

      "DualDemodAccumulated",
        (* Same Segments / ChunkSize derivation as Sliced. *)
        segments = Lookup[mode, "Segments", Missing[]];
        ConfirmAssert[IntegerQ[segments] && segments > 0,
          Message[QUAProgram::missingSegments, elem, segments]];
        durNs = Lookup[readoutDurations, elem, Missing[]];
        ConfirmAssert[NumericQ[durNs] && durNs > 0,
          Message[QUAProgram::missingSegments, elem, "readout duration unresolved"]];
        chunkSize = durNs / 4 / segments;
        ConfirmAssert[IntegerQ[chunkSize] && chunkSize > 0,
          Message[QUAProgram::badSegments, elem, segments, chunkSize]];
        Join[mode, <|"ChunkSize" -> chunkSize|>],

      "TimeTagging",
        With[{maxTags = Lookup[mode, "MaxTags", Missing[]],
              maxTime = Lookup[mode, "MaxTime", Missing[]]},
          ConfirmAssert[
            IntegerQ[maxTags] && maxTags > 0 &&
            IntegerQ[maxTime] && maxTime > 0,
            Message[QUAProgram::missingTimeTaggingKeys, elem, maxTags, maxTime]];
          Join[mode, <|
            "TimesVar"  -> "times_" <> ToString[elem],
            "CountsVar" -> "counts_" <> ToString[elem]|>]],

      "RawADC",
        Join[mode, <|"StreamName" -> "adc_" <> ToString[elem]|>],

      _,
        mode]];

  Association @ Map[
    Function[elem,
      elem -> validate[elem, Lookup[assoc, elem, $defaultMeasurementMode]]],
    readoutElems]
];


(* Attach readout calibration overrides to every Readout element.
   Priority for each field: user-set option > calibration from
   conn["Calibration", qubit] > per-element default. With "ReadoutShape" ->
   "DRACHMA" an element whose calibrated readout is a DRACHMA pulse takes the
   record built by iDrachmaReadoutRecord; any other element, or a DRACHMA
   pulse that cannot be played, takes the square readout below. *)
iAttachReadoutCalibration[elementsData_Association, readoutCalib_,
                          angleOpt_, durOpt_, ampOpt_, shapeOpt_ : "Square"] :=
  Association @ KeyValueMap[
    Function[{name, data},
      name -> If[data["Type"] === "Readout",
        Replace[
          If[shapeOpt === "DRACHMA",
            iDrachmaReadoutRecord[name, data, Lookup[readoutCalib, name, <||>],
              angleOpt, durOpt, ampOpt],
            None],
          None :> Module[{calibForElem = Lookup[readoutCalib, name, <||>],
                angleVal, durVal, ampVal, tofVal},
          angleVal = Which[
            angleOpt =!= Automatic, angleOpt,
            NumericQ[Lookup[calibForElem, "IntegrationWeightsAngle", None]],
              N[Lookup[calibForElem, "IntegrationWeightsAngle"]],
            True, 0];
          durVal = Which[
            durOpt =!= Automatic, durOpt,
            NumericQ[Lookup[calibForElem, "ReadoutDuration", None]],
              Lookup[calibForElem, "ReadoutDuration"],
            True, data["ReadoutDuration"]];
          ampVal = Which[
            ampOpt =!= Automatic, ampOpt,
            NumericQ[Lookup[calibForElem, "ReadoutAmplitude", None]],
              N[Lookup[calibForElem, "ReadoutAmplitude"]],
            True, data["ReadoutAmplitude"]];
          tofVal = Lookup[calibForElem, "TimeOfFlight", None];
          (* Say so whenever the calibrated readout is not what gets emitted
             and a readout field is still taken from calibration. *)
          If[shapeOpt =!= "Square" && MemberQ[{angleOpt, durOpt, ampOpt}, Automatic],
            iReadoutPulseNotice[name, Lookup[calibForElem, "Qubit", None],
              Lookup[calibForElem, "ReadoutPulse", None],
              If[durOpt === Automatic, data["ReadoutDuration"], None], shapeOpt]];
          Join[data, <|
            "ReadoutAngle"     -> angleVal,
            "ReadoutDuration"  -> durVal,
            "ReadoutAmplitude" -> ampVal|>,
            (* Carry the calibrated round-trip delay through to config
               generation; absent it, the emitter falls back to a short
               default that misaligns the demod window and destroys SNR. *)
            If[NumericQ[tofVal], <|"TimeOfFlight" -> tofVal|>, <||>]]]],
        data]],
    elementsData];

(* DRACHMA readout record for one element, or None when the square readout
   should be used instead (after saying why). The calibrated pulse fixes the
   length; "ReadoutAmplitude" sets its peak and "ReadoutAngle" its weights
   angle when given. *)
iDrachmaReadoutRecord[name_, data_, calibForElem_, angleOpt_, durOpt_, ampOpt_] := Module[
  {qubit = Lookup[calibForElem, "Qubit", None],
   op = Lookup[calibForElem, "DrachmaReadoutOperation", None],
   tofVal = Lookup[calibForElem, "TimeOfFlight", None], ro},
  Which[
    !AssociationQ[op],
      Message[QUAProgram::readoutNoDrachma, name, qubit]; None,
    FailureQ[ro = WolframQuantumComputation`QUALink`QUAConnectImpl`iDrachmaReadout[op, ampOpt]],
      Message[QUAProgram::readoutDrachmaFailed, name, qubit, ro["Message"]]; None,
    True,
      If[durOpt =!= Automatic && durOpt =!= ro["Length"],
        Message[QUAProgram::readoutDrachmaLength, name, durOpt, ro["Length"]]];
      Join[data, <|
        "ReadoutAngle"     -> If[angleOpt =!= Automatic, angleOpt, N[ro["Angle"]]],
        "ReadoutDuration"  -> ro["Length"],
        "ReadoutAmplitude" -> N[ro["Amplitude"]],
        "ReadoutSamples"   -> ro["Samples"],
        "ReadoutWeights"   -> ro["Weights"]|>,
        If[NumericQ[tofVal], <|"TimeOfFlight" -> tofVal|>, <||>]]]];

(* Per-element view of a drive option value. "DriveShape" and
   "DriveAmplitude" accept either a scalar (applies to every drive element)
   or an Association keyed by element name: each drive element reads its own
   entry, and a missing key falls back to the option's program-wide default.
   This single resolution boundary is what lets one program mix, say, a
   "Calibrated" native element with a user-envelope element, each with its
   own amplitude semantics (native-vs-candidate interleaving on one physical
   xy line via "QubitMap"). *)
iPerElementOption[opt_Association, elemName_String, default_] :=
  Lookup[opt, elemName, default];
iPerElementOption[opt_, _, _] := opt;

(* Attach drive scaling to every Drive element.
   Two scaling modes coexist:
     (a) Peak mode  -- set DriveAmplitude to a peak factor; emitted
         waveform sample[i] = peak \:05e0envelope[i] / max(envelope).
         Used when the user passes an explicit numeric "DriveAmplitude".
     (b) Integral-match mode -- set CalibratedDriveIntegral
         to (amp \:05e0dur \:05e0shape_avg) ns; the waveform sampler scales
         samples so Total[samples]*1ns equals that target, so amp(1.0)
         in the user's sweep delivers a calibrated \[Pi]-pulse on hardware
         regardless of envelope shape.
   Priority for "DriveAmplitude":
     numeric user value      -> mode (a) with that peak
     Automatic + cal integral -> mode (b) with calibrated integral
     Automatic + cal amp only -> mode (a) with calibrated peak
     Automatic + no cal       -> mode (a) with peak 1.0 (legacy)
   Both options are resolved per element through iPerElementOption: a scalar
   value applies uniformly (the historical behavior), an Association picks
   each element's own entry (missing key -> the option's default: Automatic
   for "DriveAmplitude", "User" for "DriveShape"). *)
iAttachDriveCalibration[elementsData_Association, driveCalib_,
                        driveAmpOpt_, driveShapeOpt_] :=
  Association @ KeyValueMap[
    Function[{name, data},
      name -> If[data["Type"] === "Drive",
        Module[{calibForElem = Lookup[driveCalib, name, <||>],
                ampOpt   = iPerElementOption[driveAmpOpt, name, Automatic],
                shapeOpt = Replace[iPerElementOption[driveShapeOpt, name, "User"],
                                   Automatic -> "User"],
                ampScale, calIntegral, useIntegral, useCalibShape,
                calibShape, shapeParams},
          calIntegral  = Lookup[calibForElem, "CalibratedDriveIntegral", None];
          useIntegral  = (ampOpt === Automatic && NumericQ[calIntegral]);
          calibShape   = Lookup[calibForElem, "XYDriveShape", None];
          (* Synthesise the calibrated DragCosine envelope when
             "DriveShape" -> "Calibrated" AND full DRAG params exist. *)
          useCalibShape = (shapeOpt === "Calibrated" &&
                          StringQ[calibShape] &&
                          NumericQ[Lookup[calibForElem, "XYDriveAmplitude", None]] &&
                          NumericQ[Lookup[calibForElem, "XYDriveAnharmonicity", None]]);
          ampScale = Which[
            NumericQ[ampOpt], ampOpt,
            ampOpt =!= Automatic, 1.0,
            useCalibShape || useIntegral, 1.0,
            NumericQ[Lookup[calibForElem, "XYDriveAmplitude", None]],
              N[Lookup[calibForElem, "XYDriveAmplitude"]],
            True, 1.0];
          (* Calibrated-shape peak: an explicit numeric "DriveAmplitude" sets
             the synthesised DragCosine peak (the DRAG quadrature scales with
             it), so "DriveShape" -> "Calibrated", "DriveAmplitude" -> a/2
             emits a calibrated pi/2 from the calibrated pi (x90 = x180/2).
             With "DriveAmplitude" -> Automatic the peak is the calibrated
             x180 amplitude (a full pi pulse). *)
          shapeParams = If[useCalibShape,
            <|"Amplitude"     -> If[NumericQ[ampOpt],
                                    N[ampOpt], N[calibForElem["XYDriveAmplitude"]]],
              "Duration"      -> calibForElem["XYDriveDuration"],
              "Alpha"         -> N[Lookup[calibForElem, "XYDriveAlpha", 0]],
              "Anharmonicity" -> N[calibForElem["XYDriveAnharmonicity"]],
              "Detuning"      -> N[Lookup[calibForElem, "XYDriveDetuning", 0]],
              "AxisAngle"     -> N[Lookup[calibForElem, "XYDriveAxisAngle", 0]]|>,
            <||>];
          Join[data, <|
            "DriveAmplitude" -> ampScale,
            If[useIntegral && !useCalibShape,
              "CalibratedDriveIntegral" -> N[calIntegral], Nothing],
            If[useCalibShape, "CalibratedDriveShape"  -> calibShape, Nothing],
            If[useCalibShape, "CalibratedDriveParams" -> shapeParams, Nothing]
          |>]],
        data]],
    elementsData];

(* The integration-weights form rides on every readout element. *)
iAttachIntegrationMode[elementsData_Association, mode_] :=
  Map[If[#["Type"] === "Readout", Append[#, "IntegrationMode" -> mode], #] &, elementsData];

iMergePortAssignments[elementsData_Association, portsData_Association] :=
  Association @ KeyValueMap[
    Function[{elem, data},
      elem -> If[KeyExistsQ[portsData, elem],
        Append[data, "Ports" -> portsData[elem]],
        data]],
    elementsData];

iResolveSweepData[sweep2D_, sweepRules_] :=
  Which[
    sweep2D =!= None, iProcess2DSweep[sweep2D],
    Length[sweepRules] > 0, iProcessSweep[First[sweepRules]],
    True, <|"Key" -> None, "Values" -> {}, "Points" -> 1, "VarType" -> "int"|>];

(* {Min, Max} of the Frequency sub-sweep (1D or one axis of a 2D sweep), or
   None when the program has no Frequency sweep. *)
iFrequencySweepRange[sd_Association] := Module[{f},
  Which[
    sd["Key"] === "Frequency", {sd["Min"], sd["Max"]},
    sd["Key"] === "2D",
      f = SelectFirst[{sd["Sweep1"], sd["Sweep2"]}, #["Key"] === "Frequency" &, None];
      If[f === None, None, {f["Min"], f["Max"]}],
    True, None]];

(* The element a Frequency sweep retunes: the drive if present, else the
   readout (mirrors the update_frequency target choice in IR lowering). *)
iFrequencyTargetElement[ed_Association] := With[
  {drives   = Keys @ Select[ed, #["Type"] === "Drive" &],
   readouts = Keys @ Select[ed, #["Type"] === "Readout" &]},
  Which[drives =!= {}, First[drives], readouts =!= {}, First[readouts], True, None]];

iWarnIfSweepCrossesZero[elementsData_Association, sweepData_Association] :=
  Module[{range = iFrequencySweepRange[sweepData], target, ifc, lo, hi},
    If[range === None, Return[Null]];
    target = iFrequencyTargetElement[elementsData];
    If[target === None, Return[Null]];
    ifc = Lookup[elementsData[target], "IF", 0];
    {lo, hi} = ifc + range;
    If[lo <= 0 <= hi,
      Message[QUAProgram::ifzero, target, Round[ifc], Round[lo], Round[hi]]]];
iWarnIfSweepCrossesZero[___] := Null;

(* Custom sweep keys generate parametric waveforms via iHandleCustomSweep.
   Returns {waveforms, pulses, elementsData}: iHandleCustomSweep also rewrites
   the affected drive elements' "PulseNames" to the generated variant pulses,
   so the updated elementsData must flow on to config + IR generation. The
   fold threads elementsData as the third accumulator slot, so a second custom
   key (e.g. a 2D sweep) sees the annotations from the first. *)
iApplyCustomSweeps[waveformsData_, pulsesData_, sweepRules_, sweep2D_,
                   elementRules_, elementsData_] :=
  With[{allSweepKeys = Which[
      sweep2D =!= None, sweep2D[[2, All, 1]],
      Length[sweepRules] > 0, {sweepRules[[1, 1]]},
      True, {}]},
    Fold[
      Function[{wpe, sKey},
        If[WolframQuantumComputation`QUALink`Inference`iIsCustomSweep[sKey],
          iHandleCustomSweep[sKey, sweepRules, elementRules,
                             wpe[[3]], wpe[[1]], wpe[[2]]],
          wpe]],
      {waveformsData, pulsesData, elementsData},
      allSweepKeys]];

(* Warn for any drive element that owns no emitted waveform. After
   iProcessWaveforms (which skips a parametric pulse, emitting nothing) and
   iApplyCustomSweeps (which adds variants only for the swept symbol), a drive
   pulse whose free symbol is unswept ends up with neither a base waveform nor
   variants -- a config whose `operations` reference no defined pulse. We probe
   waveformsData for any key under the element's drive-waveform base (the base
   itself or a `_<i>` variant). *)
iWarnUnsweptDriveParams[elementsData_Association, waveformsData_Association] := (
  KeyValueMap[
    Function[{elem, data},
      If[data["Type"] === "Drive",
        With[{wfBase = WolframQuantumComputation`QUALink`WaveformSampling`iWaveformName[elem, "drive"]},
          If[! AnyTrue[Keys[waveformsData], StringStartsQ[#, wfBase] &],
            Module[{pulse = Lookup[data, "Pulse", None], iterVar, freeSyms},
              iterVar = If[MatchQ[pulse, {_, {_Symbol, _, _}}], pulse[[2, 1]], Null];
              freeSyms = DeleteCases[
                DeleteDuplicates[
                  Cases[pulse, s_Symbol /; Context[s] =!= "System`", Infinity]],
                iterVar];
              Message[QUAProgram::unsweptDriveParam, elem,
                StringRiffle[ToString /@ freeSyms, ", "]]]]]]],
    elementsData];);

(* Assemble the QUAProgram result Association from the pipeline outputs.
   The `measurementModes` arg is optional for back-compat with callers that
   haven't been updated yet; it defaults to <||>, which downstream code
   interprets as "every readout uses the default DualDemodFull averaged
   pipeline" -- byte-for-byte identical to today. *)
iAssembleResult[experimentName_, averages_, elementsData_, waveformsData_,
                pulsesData_, sweepData_, sweepValues_, totalShots_,
                sequenceSpec_, configAssoc_, iR_,
                measurementModes_Association: <||>,
                hardwareProvenance_String: "Unknown"] :=
  <|
    "Python"       -> WolframQuantumComputation`QUALink`IR`iIRToPython[iR],
    "IR"           -> iR,
    "Config"       -> configAssoc,
    "ConfigPython" -> WolframQuantumComputation`QUALink`ConfigGeneration`iConfigToPython[configAssoc],
    (* Records how "Hardware" was supplied so QUAExecute can warn before a
       device-uncalibrated config reaches the QPU:
         "Connect" -- built from a QUAConnect handle (device calibration applied)
         "Manual"  -- built from a hand-written Hardware Association
         "None"    -- Hardware -> Automatic (fully idealized config) *)
    "HardwareProvenance" -> hardwareProvenance,
    "Waveforms"    -> iWaveformsExport[waveformsData],
    "Elements"     -> iElementsExport[elementsData, waveformsData],
    "Variables"    -> iExtractVariables[sweepData, sequenceSpec, averages],
    "Streams"      -> <|"I" -> "I_st", "Q" -> "Q_st"|>,
    (* Actual fetchable result-handle names, read from the IR's stream-processing
       save targets. QUAExecute fetches exactly these, so multiplexed readout and
       RawADC/TimeTagging modes are retrieved instead of being silently dropped
       by an {"I","Q"} assumption. *)
    "StreamNames"  -> WolframQuantumComputation`QUALink`IR`iIRStreamSaveNames[iR],
    "Measurement"  -> measurementModes,
    "Name"         -> experimentName,
    "SweepPoints"  -> sweepData["Points"],
    "TotalShots"   -> totalShots,
    "SweepValues"  -> sweepValues,
    "SweepKey"     -> sweepData["Key"],
    "Averages"     -> averages,
    "Timeline"     -> Null,  (* Populated by Formatting.wl on demand *)
    "Summary"      -> iGenerateSummary[experimentName, elementsData,
                                       sweepData, averages, totalShots]
  |>;

iWaveformsExport[waveformsData_Association] :=
  Association @ KeyValueMap[
    Function[{k, v},
      k -> Which[
        KeyExistsQ[v, "Samples"], v["Samples"],
        KeyExistsQ[v, "Sample"],  v["Sample"],
        True, {}]],
    waveformsData];

(* Element output: a base block plus a type-specific extension. We build
   both as plain Associations and Join them rather than splicing a
   Sequence inside an If -- Sequence in If's then-branch is auto-spliced
   into If's argument list, which fails (If::argb) once the Sequence
   carries 3+ items. The Join form is splice-free. *)
iElementsExport[elementsData_Association, waveformsData_Association] :=
  Association @ KeyValueMap[
    Function[{k, v},
      k -> Join[
        <|"Frequency" -> v["Frequency"],
          "IF"        -> v["IF"],
          "LO"        -> v["LO"],
          "Type"      -> v["Type"],
          "Ports"     -> v["Ports"]|>,
        Which[
          v["Type"] === "Readout",
            <|"ReadoutDuration"  -> v["ReadoutDuration"],
              "ReadoutAmplitude" -> v["ReadoutAmplitude"]|>,
          v["Type"] === "Drive",
            (* "Duration" -- drive pulse length in ns; required by the local
               simulator's iProcessOp[Play] to render constant-amplitude
               Drive pulses with the correct duration (a constant waveform
               has no length attached itself).
               "DriveAmplitude" -- emitted-waveform peak.
               "CalibratedDriveIntegral" (when set) -- integral target in ns;
               either non-default value signals "calibrated mode" downstream. *)
            Join[
              <|"Duration"       -> v["Duration"],
                "DriveAmplitude" -> iEffectiveDrivePeak[v, waveformsData, k]|>,
              If[NumericQ[Lookup[v, "CalibratedDriveIntegral", None]],
                <|"CalibratedDriveIntegral" -> v["CalibratedDriveIntegral"]|>,
                <||>]],
          v["Type"] === "Flux",
            (* "Duration" lets the local simulator's iProcessOp[Play] recover a
               constant (flat) flux pulse's length, exactly as for Drive. *)
            <|"Duration" -> v["Duration"]|>,
          True, <||>]]],
    elementsData];

(obj:QUAProgram[_Association])[prop_String, args___] :=
  With[{result = QUAProgramProp[obj, prop, args]},
    Which[
      FailureQ[result],
        Message[QUAProgram::failprop, prop, result]; result,
      MatchQ[result, _QUAProgramProp],
        Message[QUAProgram::undefprop,
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]];
        Missing["KeyAbsent",
          If[Length[{args}] === 0, prop, Prepend[{args}, prop]]],
      True, result
    ]
  ];

QUAProgramProp[QUAProgram[data_Association], "Properties"] :=
  Sort @ DeleteDuplicates @ Join[Keys[data], {"Properties", "PropertyGuide"}];

QUAProgramProp[QUAProgram[_Association], "PropertyGuide"] :=
  Dataset[iPropertyGuideProgram[]];

QUAProgramProp[QUAProgram[_Association], "PropertyGuide", prop_String] :=
  iPropertyGuideDrillProgram[prop];

QUAProgramProp[QUAProgram[data_Association], key_String] /;
  KeyExistsQ[data, key] := data[key];

QUAProgramProp[QUAProgram[data_Association], key1_String, key2_String] /;
  KeyExistsQ[data, key1] && AssociationQ[data[key1]] && KeyExistsQ[data[key1], key2] :=
  data[key1][key2];


(* Shared per-qubit calibration collector.

   qubitMap names which element maps to which "<qubit>.<line>" target. For each
   entry we parse the target, accept the line if `lineFilter[line]` is True,
   read `conn["Calibration", qubit]`, and ask `recordBuilder[calib, line]` to
   produce the per-element record. The builder returns Nothing to drop an
   element; otherwise it returns an Association which becomes the value at
   `elemName`. Targets that don't carry a "." use `defaultLine`. *)

iCollectQubitCal[conn_QUAConnect, qubitMap_, defaultLine_String,
                 lineFilter_, recordBuilder_] :=
  With[{map = If[AssociationQ[qubitMap], qubitMap, <||>]},
    Association @ KeyValueMap[
      Function[{elemName, target},
        If[!StringQ[target], Nothing,
          With[{parts = StringSplit[target, "."]},
            With[{qubit = If[Length[parts] == 2, parts[[1]], target],
                  line  = If[Length[parts] == 2, parts[[2]], defaultLine]},
              If[!TrueQ[lineFilter[line]], Nothing,
                With[{calib = conn["Calibration", qubit]},
                  If[!AssociationQ[calib], Nothing,
                    With[{record = recordBuilder[calib, line]},
                      If[AssociationQ[record],
                        elemName -> record,
                        Nothing]]]]]]]]],
      map]];
iCollectQubitCal[___] := <||>;


(* Per-element IQ-mixer correction matrix. *)

iCalibrationFromConnect[conn_QUAConnect, qubitMap_] :=
  iCollectQubitCal[conn, qubitMap, "xy", True &,
    Function[{calib, line},
      With[{matrix = Switch[line,
          "xy", Lookup[calib, "XYCorrectionMatrix", None],
          "rr", Lookup[calib, "ResonatorCorrectionMatrix", None],
          _, None]},
        If[MatchQ[matrix, {_?NumericQ, _?NumericQ, _?NumericQ, _?NumericQ}],
          <|"CorrectionMatrix" -> matrix|>,
          Nothing]]]];
iCalibrationFromConnect[_, _] := <||>;


(* Messages for a readout element whose calibrated readout is not what gets
   emitted: a square readout pulse stands in for an unemittable class, no
   such pulse exists, or the "readout" alias does not resolve. `dur` is the
   element's default readout duration when the duration option is left
   Automatic, and None when the user set it. *)
iReadoutPulseNotice[elem_, qubit_, sel_Association, dur_, shape_ : Automatic] := Which[
  StringQ[sel["Requested"]] && sel["RequestedClass"] === None && sel["Used"] === None,
    Message[QUAProgram::readoutUnresolved, elem, qubit, sel["Requested"], iDefaultLengthNote[dur]],
  sel["Used"] === None && StringQ[sel["RequestedClass"]],
    Message[QUAProgram::readoutUnsupported, elem, qubit, sel["Requested"],
      sel["RequestedClass"], iDefaultLengthNote[dur]],
  StringQ[sel["Used"]] && sel["Used"] =!= sel["Requested"],
    Message[QUAProgram::readoutSubstituted, elem, qubit, sel["Requested"],
      sel["RequestedClass"],
      If[NumericQ[sel["RequestedDuration"]], ToString[sel["RequestedDuration"]] <> " ns", "length unknown"],
      sel["Used"], sel["UsedDuration"], iSubstitutionHint[sel, shape]]];
iReadoutPulseNotice[___] := Null;

(* Closing sentence of readoutSubstituted: how to choose the readout
   explicitly. The DRACHMA option is offered only when the calibrated pulse
   is a DRACHMA pulse and it was not already requested. *)
iSubstitutionHint[sel_Association, shape_] := StringJoin[
  If[shape =!= "DRACHMA" && StringQ[sel["RequestedClass"]] &&
      StringContainsQ[sel["RequestedClass"], "DrachmaReadoutPulse"],
    " Set \"ReadoutShape\" -> \"DRACHMA\" to play the calibrated pulse, or",
    " Set"],
  " \"ReadoutShape\" -> \"Square\" to choose the square readout without this message."];
iDefaultLengthNote[dur_?NumericQ] := " (" <> ToString[dur] <> " ns length)";
iDefaultLengthNote[_] := "";


(* Per-readout-element angle / duration / amplitude calibration. Only
   readout-line targets (rr / readout / resonator) carry these fields. *)

iReadoutCalibrationFromConnect[conn_QUAConnect, qubitMap_] :=
  iCollectQubitCal[conn, qubitMap, "rr",
    MatchQ[ToLowerCase[#], "rr" | "readout" | "resonator"] &,
    Function[{calib, line},
      With[{angle = Lookup[calib, "IntegrationWeightsAngle", None],
            dur   = Lookup[calib, "ReadoutDuration", None],
            amp   = Lookup[calib, "ReadoutAmplitude", None],
            tof   = Lookup[calib, "TimeOfFlight", None]},
        <|
          "IntegrationWeightsAngle" -> If[NumericQ[angle], N[angle], None],
          "ReadoutDuration"         -> If[NumericQ[dur], dur, None],
          "ReadoutAmplitude"        -> If[NumericQ[amp], N[amp], None],
          (* time_of_flight must be an integer multiple of 4 ns on the hardware;
             coerce the calibrated round-trip delay to the nearest valid value. *)
          "TimeOfFlight"            -> If[NumericQ[tof], 4 Round[tof/4], None],
          "Qubit"                   -> Lookup[calib, "Qubit", None],
          "ReadoutPulse"            -> Lookup[calib, "ReadoutPulse", None],
          "DrachmaReadoutOperation" -> Lookup[calib, "DrachmaReadoutOperation", None]
        |>]]];
iReadoutCalibrationFromConnect[_, _] := <||>;


(* Per-drive-element calibrated x180 amplitude, length,
   shape, integral, and DRAG parameter bundle. Only xy-line targets carry
   drive calibration. *)

iDriveCalibrationFromConnect[conn_QUAConnect, qubitMap_] :=
  iCollectQubitCal[conn, qubitMap, "xy",
    MatchQ[ToLowerCase[#], "xy" | "drive"] &,
    Function[{calib, line},
      With[{amp         = Lookup[calib, "XYDriveAmplitude",        None],
            calIntegral = Lookup[calib, "CalibratedDriveIntegral", None]},
        If[NumericQ[amp] || NumericQ[calIntegral],
          <|
            "XYDriveAmplitude"        -> If[NumericQ[amp], N[amp], None],
            "XYDriveDuration"         -> Lookup[calib, "XYDriveDuration", None],
            "XYDriveShape"            -> Lookup[calib, "XYDriveShape", None],
            "CalibratedDriveIntegral" -> If[NumericQ[calIntegral], N[calIntegral], None],
            "XYDriveAlpha"            -> Lookup[calib, "XYDriveAlpha", None],
            "XYDriveAnharmonicity"    -> Lookup[calib, "XYDriveAnharmonicity", None],
            "XYDriveAxisAngle"        -> Lookup[calib, "XYDriveAxisAngle", 0],
            "XYDriveDetuning"         -> Lookup[calib, "XYDriveDetuning", 0]
          |>,
          Nothing]]]];
iDriveCalibrationFromConnect[_, _] := <||>;


(* Per-element calibrated upconverter LO, keyed by element name. For each
   "elem -> qX.line" in the QubitMap, pull the calibrated MW LO the QPU uses
   (XYLOFrequency for xy/drive, ResonatorLOFrequency for rr/resonator). Numeric
   entries only; missing/inferred LOs are simply absent so the element keeps
   its iInferLOIF value. *)
iLOCalibrationFromConnect[conn_QUAConnect, qubitMap_Association] :=
  Association @ KeyValueMap[
    Function[{elem, target},
      If[!StringQ[target] || !StringContainsQ[target, "."], Nothing,
        Module[{q = StringSplit[target, "."][[1]],
                line = ToLowerCase[StringSplit[target, "."][[2]]], cal, lo},
          cal = conn["Calibration", q];
          If[!AssociationQ[cal], Nothing,
            lo = Which[
              MatchQ[line, "xy" | "drive"],     Lookup[cal, "XYLOFrequency", None],
              MatchQ[line, "rr" | "resonator"], Lookup[cal, "ResonatorLOFrequency", None],
              True, None];
            If[NumericQ[lo], elem -> N[lo], Nothing]]]]],
    qubitMap];
iLOCalibrationFromConnect[_, _] := <||>;

(* Override each element's LO with the calibrated upconverter LO and recompute
   IF = RF - LO. Run after iProcessElements (which set the inferred LO/IF) and
   before iHardwareFillUpconverters (which reads back element LOs into the
   MW-FEM upconverter table), so the emitted IF and MW-FEM sideband match the
   QPU's own config. No-op when the map is empty (OPX+ / no-conn path). *)
iApplyLOCalibration[elementsData_Association, loCalib_Association] :=
  If[Length[loCalib] === 0, elementsData,
    Association @ KeyValueMap[
      Function[{name, data},
        name -> With[{lo = Lookup[loCalib, name, None]},
          If[NumericQ[lo] && AssociationQ[data] && NumericQ[Lookup[data, "Frequency", None]],
            Join[data, <|"LO" -> N[lo], "IF" -> Round[data["Frequency"] - lo]|>],
            data]]],
      elementsData]];
iApplyLOCalibration[elementsData_, _] := elementsData;


(* Per-qubit flux-bias offsets, keyed by (FEM-slot, port). Resolves the
   bias value via the FluxBias option:
     Automatic     -> use state.qubits.<q>.z.<flux_point>_offset
     <num>         -> use this scalar for every referenced qubit
     <Association> -> per-qubit override <|"qA1" -> 0.03, ...|>
     Off           -> caller skips this helper entirely

   Returns an Association of the form <|<fem_slot> -> <|<port> -> <offset>|>|>
   suitable for splicing into the Hardware spec's FEMs sub-dict via
   iHardwareAugmentWithFluxBias.

   Returns <||> if no qubit has a non-zero offset or the conn doesn't carry
   the calibration fields. *)

(* Per-qubit bias-value resolver. Picks the offset to apply for qubit `q`
   given the FluxBias option (numeric / per-qubit assoc / Automatic / Off). *)
iFluxBiasValue[fluxBiasOpt_?NumericQ, _, _]        := N[fluxBiasOpt];
iFluxBiasValue[fluxBiasOpt_Association, q_String, calib_Association] :=
  N[Lookup[fluxBiasOpt, q, Lookup[calib, "FluxBiasValue", 0]]];
iFluxBiasValue[Automatic, _, calib_Association] :=
  With[{v = Lookup[calib, "FluxBiasValue", None]},
    If[NumericQ[v], N[v], 0]];
iFluxBiasValue[_, _, _] := 0;

iFluxBiasFromConnect[conn_QUAConnect, qubitMap_, fluxBiasOpt_] :=
  With[{qubits = DeleteDuplicates[
      Cases[Values[If[AssociationQ[qubitMap], qubitMap, <||>]],
        s_String /; StringContainsQ[s, "."] :>
          StringSplit[s, "."][[1]]]]},
    GroupBy[
      Function[q,
        With[{calib = conn["Calibration", q]},
          If[!AssociationQ[calib], Nothing,
            With[{port = Lookup[calib, "FluxPortSpec", None]},
              If[!AssociationQ[port], Nothing,
                With[{val = iFluxBiasValue[fluxBiasOpt, q, calib]},
                  If[Abs[val] < 1.*^-12, Nothing,
                    {port["FEM"], port["Port"], val}]]]]]]] /@ qubits,
      First -> (#[[2]] -> #[[3]] &),
      Association]];
iFluxBiasFromConnect[_, _, _] := <||>;


(* Splice fluxBiasMap into a Hardware spec. For each (FEM, port, offset)
   triple, ensure the FEM exists (mark as "LF" if newly created), and append
   the offset under FluxBiasOffsets[<port>]. ConfigGeneration's iBuildFEM
   LF-branch reads this to override the default 0.0 V idle value. *)

iAddFluxBiasToFEMs[fems_Association, femSlot_ -> portsAndOffsets_Association] :=
  With[{femSpec = Lookup[fems, femSlot, <||>]},
    Append[fems, femSlot -> Join[
      If[!KeyExistsQ[femSpec, "Type"], <|"Type" -> "LF"|>, <||>],
      femSpec,
      <|"FluxBiasOffsets" -> Join[
          Lookup[femSpec, "FluxBiasOffsets", <||>],
          portsAndOffsets]|>
    ]]];

iHardwareAugmentWithFluxBias[hardware_Association, fluxBiasMap_Association] :=
  Append[hardware,
    "FEMs" -> Fold[iAddFluxBiasToFEMs,
      Lookup[hardware, "FEMs", <||>],
      Normal[fluxBiasMap]]];
iHardwareAugmentWithFluxBias[hardware_, _] := hardware;


(* Read back the actual peak that ended up in the emitted
   waveform after iProcessWaveforms. We probe waveformsData by the canonical
   drive-waveform name; falls back to the legacy DriveAmplitude scalar when
   the waveform isn't found (e.g. constant-only Drive). *)

iEffectiveDrivePeak[v_Association, waveformsData_Association, elemName_String] := Module[
  {wfName, wf},
  wfName = WolframQuantumComputation`QUALink`WaveformSampling`iWaveformName[elemName, "drive"];
  wf = Lookup[waveformsData, wfName, None];
  Which[
    AssociationQ[wf] && KeyExistsQ[wf, "Samples"] && Length[wf["Samples"]] > 0,
      N[Max[Abs[wf["Samples"]]]],
    AssociationQ[wf] && KeyExistsQ[wf, "Sample"],
      N[Abs[wf["Sample"]]],
    True, Lookup[v, "DriveAmplitude", 1.0]
  ]
];
iEffectiveDrivePeak[v_, _, _] := Lookup[v, "DriveAmplitude", 1.0];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  PropertyGuide Helpers                                                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iPropertyGuideProgram[] := {
  <|"Property" -> "Python", "Type" -> "String",
    "Description" -> "Complete QUA Python program source code",
    "SubKeys" -> False|>,
  <|"Property" -> "Config", "Type" -> "Association",
    "Description" -> "Hardware configuration dictionary; drill-down available",
    "SubKeys" -> True|>,
  <|"Property" -> "ConfigPython", "Type" -> "String",
    "Description" -> "Configuration as Python dict() literal",
    "SubKeys" -> False|>,
  <|"Property" -> "Waveforms", "Type" -> "Association[String \[Rule] List[Real]]",
    "Description" -> "Waveform sample arrays indexed by name (dimensionless amplitude, 1 sample per ns)",
    "SubKeys" -> False|>,
  <|"Property" -> "Elements", "Type" -> "Association",
    "Description" -> "Element definitions (Frequency, IF, LO, Type, Ports); drill-down available",
    "SubKeys" -> True|>,
  <|"Property" -> "Variables", "Type" -> "Association",
    "Description" -> "QUA program variables (Type, Kind); drill-down available",
    "SubKeys" -> True|>,
  <|"Property" -> "Streams", "Type" -> "Association[String \[Rule] String]",
    "Description" -> "Data stream mappings (e.g. I_st, Q_st)",
    "SubKeys" -> False|>,
  <|"Property" -> "StreamNames", "Type" -> "List[String]",
    "Description" -> "Fetchable result-handle names QUAExecute retrieves (I/Q, I_<elem>/Q_<elem>, adc_<elem>_I/_Q, time-tag vars)",
    "SubKeys" -> False|>,
  <|"Property" -> "Name", "Type" -> "String",
    "Description" -> "Experiment name",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepPoints", "Type" -> "Integer",
    "Description" -> "Number of sweep points (1 if no sweep)",
    "SubKeys" -> False|>,
  <|"Property" -> "TotalShots", "Type" -> "Integer",
    "Description" -> "SweepPoints \[Times] Averages",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepValues", "Type" -> "List[Real]",
    "Description" -> "Swept parameter values (Hz for Frequency, ns for Duration, dimensionless for Amplitude; empty if no sweep)",
    "SubKeys" -> False|>,
  <|"Property" -> "SweepKey", "Type" -> "String | None",
    "Description" -> "Name of swept parameter (Frequency, Amplitude, etc.)",
    "SubKeys" -> False|>,
  <|"Property" -> "Averages", "Type" -> "Integer",
    "Description" -> "Number of repetitions per sweep point",
    "SubKeys" -> False|>,
  <|"Property" -> "Timeline", "Type" -> "List[Association] | Null",
    "Description" -> "Parsed sequence of QUA operations with timestamps in ns (populated on demand)",
    "SubKeys" -> False|>,
  <|"Property" -> "Summary", "Type" -> "String",
    "Description" -> "Human-readable experiment summary text",
    "SubKeys" -> False|>,
  <|"Property" -> "Properties", "Type" -> "List[String]",
    "Description" -> "List of all available property names",
    "SubKeys" -> False|>,
  <|"Property" -> "PropertyGuide", "Type" -> "Dataset",
    "Description" -> "This guide; two-arg: obj[\"PropertyGuide\", propName]",
    "SubKeys" -> False|>
};

$propertyGuideDrillProgram = <|
  "Config" -> {
    <|"Key" -> "version", "Type" -> "Integer",
      "Description" -> "Config schema version"|>,
    <|"Key" -> "controllers", "Type" -> "Association",
      "Description" -> "OPX controller definitions (analog/digital outputs)"|>,
    <|"Key" -> "elements", "Type" -> "Association",
      "Description" -> "Element tuning (mixInputs, singleInput, outputs)"|>,
    <|"Key" -> "pulses", "Type" -> "Association",
      "Description" -> "Pulse definitions (operation, length in ns, waveforms)"|>,
    <|"Key" -> "waveforms", "Type" -> "Association",
      "Description" -> "Waveform samples (type: constant/arbitrary)"|>,
    <|"Key" -> "digital_waveforms", "Type" -> "Association",
      "Description" -> "Digital marker waveform definitions"|>,
    <|"Key" -> "integration_weights", "Type" -> "Association",
      "Description" -> "Demodulation weights (cosine, sine pairs)"|>},

  "Elements" -> {
    <|"Key" -> "[ElementName]", "Type" -> "Association",
      "Description" -> "Per-element data; access: obj[\"Elements\", name]"|>,
    <|"Key" -> "Frequency", "Type" -> "Real (Hz)",
      "Description" -> "Element RF frequency = LO + IF"|>,
    <|"Key" -> "IF", "Type" -> "Real (Hz)",
      "Description" -> "Intermediate frequency"|>,
    <|"Key" -> "LO", "Type" -> "Real (Hz)",
      "Description" -> "Local oscillator frequency"|>,
    <|"Key" -> "Type", "Type" -> "String",
      "Description" -> "\"Drive\", \"Readout\", or \"DC\""|>,
    <|"Key" -> "Ports", "Type" -> "Association",
      "Description" -> "Port mapping (awg, adc channels)"|>,
    <|"Key" -> "ReadoutDuration", "Type" -> "Integer (ns)",
      "Description" -> "Readout pulse duration (readout elements only)"|>,
    <|"Key" -> "ReadoutAmplitude", "Type" -> "Real (dimensionless)",
      "Description" -> "Readout pulse amplitude, 0-1 range (readout elements only)"|>},

  "Variables" -> {
    <|"Key" -> "[VarName]", "Type" -> "Association",
      "Description" -> "Per-variable metadata; access: obj[\"Variables\", name]"|>,
    <|"Key" -> "Type", "Type" -> "String",
      "Description" -> "QUA type: \"int\" or \"fixed\""|>,
    <|"Key" -> "Kind", "Type" -> "String",
      "Description" -> "Role: Counter, Measurement, Sweep, or Feedback"|>}
|>;

iPropertyGuideDrillProgram[prop_String] :=
  WolframQuantumComputation`QUALink`Common`iPropertyGuideDrill[$propertyGuideDrillProgram, prop];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Rule Classification                                                       *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iClassifyRules[rules_List] := Module[
  {classified, sequenceSpec = None, sweep2D = None},

  classified = GroupBy[rules, Function[rule, Module[{key = rule[[1]]},
    Which[
      key === "Sequence", "sequence",
      key === "Sweep", "sweep2D",
      key === "Averages" || key === "Name" || key === "Hardware" || key === "QubitMap" ||
        key === "ReadoutAngle" || key === "ReadoutDuration" || key === "ReadoutAmplitude" ||
        key === "DriveAmplitude" || key === "DriveShape" || key === "ReadoutShape" ||
        key === "FluxBias" || key === "Measurement" ||
        key === "Thermalization" || key === "IntegrationMode", "option",
      WolframQuantumComputation`QUALink`Inference`iIsStandardSweep[key], "sweep",
      WolframQuantumComputation`QUALink`Inference`iIsCustomSweep[key] &&
        !iLooksLikeElement[key, rule[[2]]], "sweep",
      True, "element"
    ]
  ]]];

  sequenceSpec = If[KeyExistsQ[classified, "sequence"],
    classified["sequence"][[1, 2]], None];
  sweep2D = If[KeyExistsQ[classified, "sweep2D"],
    First[classified["sweep2D"]], None];

  {
    Lookup[classified, "element", {}],
    Lookup[classified, "sweep", {}],
    Lookup[classified, "option", {}],
    sequenceSpec,
    sweep2D
  }
];

(* Heuristic: does this rule look like an element definition? *)
iLooksLikeElement[key_String, value_] := Which[
  (* {freq, expr, {t, min, max}} -- drive element with iterator *)
  MatchQ[value, {_?NumericQ, _, {_Symbol, _?NumericQ, _?NumericQ}}] && value[[1]] > 10^6, True,
  (* {freq, pulse} -- definitely an element *)
  MatchQ[value, {_?NumericQ, _}] && value[[1]] > 10^6, True,
  (* Bare frequency -- definitely an element *)
  NumericQ[value] && value > 10^6, True,
  (* {0, "DC"} -- DC element *)
  MatchQ[value, {0 | 0., "DC"}], True,
  (* {0, fluxSpec} or {0, expr, {t,min,max}} -- played flux (z) element *)
  MatchQ[value, {0 | 0., _, {_Symbol, _?NumericQ, _?NumericQ}}], True,
  MatchQ[value, {0 | 0., Except["DC"]}], True,
  (* Anything else is probably a sweep *)
  True, False
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Element Processing                                                        *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iProcessElements[elementRules_List] :=
  Association @ Map[Function[rule,
    Module[{name = rule[[1]], value = rule[[2]], elemType, freq, loif,
            pulse, duration, elemData},

      elemType = WolframQuantumComputation`QUALink`Inference`iClassifyElement[rule];

      Switch[elemType,
        "Drive",
          freq = value[[1]];
          (* Six supported Drive shapes:
             (a)  {freq, pulseExpr}                         -- single pulse
             (b)  {freq, expr, {var, min, max}}             -- symbolic pulse w/ iterator
             (c)  {freq, {p1, "Wait", p2, ...}}             -- sequence-list (Ramsey, Echo)
             (c') {freq, {p1, "Wait", p2, ...}, {t, 0, 40}} -- sequence-list w/ explicit iterator
             (d)  {freq, {iSpec, qSpec}, {t, 0, 40}}        -- two-channel {I, Q} envelope
             (d') {freq, {iSpec, qSpec}}                    -- two-channel, self-durationed channels
             For (c)/(c'), extract the first non-string element of the sequence as the
             CANONICAL pulse (so the same waveform is reused for every play in the
             sequence) and remember the sequence structure under "DriveSequence" so
             IR lowering can emit multi-play Python when sweepKey === "Wait".
             If the extracted pulse is a bare symbolic expression (no iterator),
             auto-wrap it with {var, 0, 40} using the first non-System` symbol
             found in the expression so iSampleWaveform has something to sample.
             For (d)/(d') (iTwoChannelPulseQ: a 2-item list that is neither a
             numeric sample vector nor the {expr, iter} form, no strings), each
             item is one channel's spec; "Pulse" carries the I channel in the
             usual canonical form and "PulseQ" the Q channel, so every
             single-channel consumer (duration, constancy, custom sweeps) reads
             the I channel unchanged. A two-channel pair may also be the
             canonical pulse of a sequence-list (with symbolic channels riding
             the explicit or inferred iterator); a {pulse, amp} item keeps its
             amp-replay meaning, so a pair with a bare numeric second item is
             not readable as two-channel inside a sequence. *)
          Module[{driveSeq = None, freeSyms, pulseQ = None},
            Which[
              (* shape (d): two-channel {iSpec, qSpec} with iterator *)
              Length[value] == 3 && MatchQ[value[[3]], {_Symbol, _?NumericQ, _?NumericQ}] &&
                WolframQuantumComputation`QUALink`WaveformSampling`iTwoChannelPulseQ[value[[2]]],
                pulse  = WolframQuantumComputation`QUALink`WaveformSampling`iChannelWithIterator[
                  value[[2, 1]], value[[3]]];
                pulseQ = WolframQuantumComputation`QUALink`WaveformSampling`iChannelWithIterator[
                  value[[2, 2]], value[[3]]],
              (* shape (b): symbolic with iterator *)
              Length[value] == 3 && MatchQ[value[[3]], {_Symbol, _?NumericQ, _?NumericQ}]
                && !ListQ[value[[2]]],
                pulse = {value[[2]], value[[3]]},
              (* shape (c)/(c'): sequence list containing at least one string marker.
                 Pick the canonical pulse: the first item that is neither a
                 string marker ("Wait" / "HalfWait") nor a {pulse, amp} pair
                 (those re-play the canonical pulse with an amp scaling). *)
              ListQ[value[[2]]] && AnyTrue[value[[2]], StringQ],
                driveSeq = value[[2]];
                pulse = SelectFirst[value[[2]],
                  ! StringQ[#] && ! MatchQ[#, {_, _?NumericQ}] &,
                  (* fall back: first non-string item, even if it's a pair *)
                  SelectFirst[value[[2]], ! StringQ[#] &, value[[2, 1]]]];
                (* If the chosen pulse is a {shape, amp} pair, drop the amp and keep shape *)
                If[MatchQ[pulse, {_, _?NumericQ}], pulse = pulse[[1]]];
                Which[
                  (* (c'): user supplied iterator as 3rd element *)
                  Length[value] == 3 && MatchQ[value[[3]], {_Symbol, _?NumericQ, _?NumericQ}],
                    pulse = {pulse, value[[3]]},
                  (* (c) with bare symbolic pulse: auto-infer iterator *)
                  !NumericQ[pulse] &&
                    !MatchQ[pulse, _List | _InterpolatingFunction | _TimeSeries | _NumericArray],
                    freeSyms = DeleteDuplicates[
                      Cases[pulse, s_Symbol /; Context[s] =!= "System`", Infinity]
                    ];
                    If[Length[freeSyms] >= 1,
                      pulse = {pulse, {First[freeSyms], 0, 40}}
                    ],
                  (* (c) with a bare two-channel pair: same iterator inference,
                     from the first free symbol of either channel *)
                  WolframQuantumComputation`QUALink`WaveformSampling`iTwoChannelPulseQ[pulse],
                    freeSyms = DeleteDuplicates[
                      Cases[pulse, s_Symbol /; Context[s] =!= "System`", Infinity]
                    ];
                    If[Length[freeSyms] >= 1,
                      pulse = {pulse, {First[freeSyms], 0, 40}}
                    ]
                ];
                (* A two-channel canonical pulse splits into its I / Q channel
                   specs, each riding the iterator attached above. *)
                Which[
                  MatchQ[pulse,
                    {p_ /; WolframQuantumComputation`QUALink`WaveformSampling`iTwoChannelPulseQ[p],
                     {_Symbol, _?NumericQ, _?NumericQ}}],
                    pulseQ = WolframQuantumComputation`QUALink`WaveformSampling`iChannelWithIterator[
                      pulse[[1, 2]], pulse[[2]]];
                    pulse  = WolframQuantumComputation`QUALink`WaveformSampling`iChannelWithIterator[
                      pulse[[1, 1]], pulse[[2]]],
                  WolframQuantumComputation`QUALink`WaveformSampling`iTwoChannelPulseQ[pulse],
                    pulseQ = pulse[[2]];
                    pulse  = pulse[[1]]
                ],
              (* shape (d'): two-channel pair, channels self-durationed *)
              Length[value] == 2 &&
                WolframQuantumComputation`QUALink`WaveformSampling`iTwoChannelPulseQ[value[[2]]],
                pulse  = value[[2, 1]];
                pulseQ = value[[2, 2]],
              True,
                pulse = value[[2]]
            ];
            loif = WolframQuantumComputation`QUALink`Inference`iInferLOIF[freq];
            duration = WolframQuantumComputation`QUALink`WaveformSampling`iExtractDuration[pulse];
            If[duration === Null, duration = 20];
            elemData = Join[
              <|
                "Type" -> "Drive",
                "Frequency" -> freq,
                "LO" -> loif["LO"],
                "IF" -> loif["IF"],
                "Pulse" -> pulse,
                "Duration" -> duration,
                "PulseNames" -> {WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[name, "drive"]}
              |>,
              If[pulseQ =!= None, <|"PulseQ" -> pulseQ|>, <||>],
              If[driveSeq =!= None, <|"DriveSequence" -> driveSeq|>, <||>]
            ]
          ];,

        "Readout",
          freq = value;
          loif = WolframQuantumComputation`QUALink`Inference`iInferLOIF[freq];
          elemData = <|
            "Type" -> "Readout",
            "Frequency" -> freq,
            "LO" -> loif["LO"],
            "IF" -> loif["IF"],
            "ReadoutDuration" -> $defaultReadoutDuration,
            "ReadoutAmplitude" -> $defaultReadoutAmplitude,
            "PulseNames" -> {WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[name, "readout"]}
          |>;,

        "DC",
          elemData = <|
            "Type" -> "DC",
            "Frequency" -> 0,
            "LO" -> 0,
            "IF" -> 0,
            "PulseNames" -> {}
          |>;,

        "Flux",
          (* Played baseband flux pulse on a z line. Two shapes:
             {0, fluxSpec}                  -- list / named shape / constant /
                                               InterpolatingFunction / NumericArray
             {0, fluxExpr, {t, min, max}}   -- symbolic trajectory with iterator
             The flux carrier is baseband (IF = 0). The trajectory's amplitude is
             physical (it sets the detuning at the {|11>,|02>} crossing), so it is
             sampled amplitude-preserving in iProcessWaveforms, not peak-scaled. *)
          Which[
            Length[value] == 3 && MatchQ[value[[3]], {_Symbol, _?NumericQ, _?NumericQ}],
              pulse = {value[[2]], value[[3]]},
            True,
              pulse = value[[2]]
          ];
          duration = WolframQuantumComputation`QUALink`WaveformSampling`iExtractDuration[pulse];
          If[duration === Null, duration = 16];
          elemData = <|
            "Type" -> "Flux",
            "Frequency" -> 0,
            "LO" -> 0,
            "IF" -> 0,
            "Pulse" -> pulse,
            "Duration" -> duration,
            "PulseNames" -> {WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[name, "flux"]}
          |>;,

        _,
          elemData = <|"Type" -> "Unknown"|>;
      ];

      name -> elemData
    ]
  ], elementRules];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Waveform & Pulse Processing                                               *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iProcessWaveforms[elementsData_Association] :=
  Fold[
    Function[{acc, elem},
      Module[{waveforms = acc[[1]], pulses = acc[[2]],
              data = elementsData[elem], wfName, pName, samples, duration,
              isConst, qIsConst, constVal, newWf, newPulse},

        Switch[data["Type"],
          "Drive",
            wfName = WolframQuantumComputation`QUALink`WaveformSampling`iWaveformName[elem, "drive"];
            pName = WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[elem, "drive"];
            isConst = WolframQuantumComputation`QUALink`WaveformSampling`iIsConstant[data["Pulse"]];
            (* A two-channel element carries its Q channel under "PulseQ"; it
               counts as parametric when EITHER channel still holds a free
               sweep symbol, so the skip-parametric clause below sees both. *)
            qIsConst = If[KeyExistsQ[data, "PulseQ"],
              WolframQuantumComputation`QUALink`WaveformSampling`iIsConstant[data["PulseQ"]],
              True];

            Which[
              (* Calibrated DragCosine + DRAG synthesis. Wins over
                 every legacy path when CalibratedDriveShape + Params are set
                 (i.e. user opted in via "DriveShape" -> "Calibrated" and conn
                 carries the full DragCosine parameter bundle). Falls through
                 to the legacy paths only if the synthesizer returns $Failed
                 (unknown shape, missing params). *)
              KeyExistsQ[data, "CalibratedDriveShape"] &&
                ListQ[WolframQuantumComputation`QUALink`WaveformSampling`iCalibratedDrivePulse[
                  data["CalibratedDriveShape"], data["CalibratedDriveParams"]]],
                Module[{iqPair, IRot, QRot, dur},
                  iqPair = WolframQuantumComputation`QUALink`WaveformSampling`iCalibratedDrivePulse[
                    data["CalibratedDriveShape"], data["CalibratedDriveParams"]];
                  {IRot, QRot} = iqPair;
                  dur = Length[IRot];
                  newWf = <|
                    wfName -> <|"Type" -> "arbitrary", "Samples" -> IRot|>,
                    wfName <> "_q" -> <|"Type" -> "arbitrary", "Samples" -> QRot|>
                  |>;
                  newPulse = <|pName -> <|
                    "Operation" -> "control",
                    "Length" -> dur,
                    "WaveformI" -> wfName,
                    "WaveformQ" -> wfName <> "_q"
                  |>|>;
                  {Join[waveforms, newWf], Join[pulses, newPulse]}
                ],
              (* Custom-sweep parametric pulse: iIsConstant returns a symbolic
                 inequality (neither True nor False) when the pulse still
                 contains a free sweep symbol, so the sampled waveform would be
                 non-numeric. Emit no base waveform or pulse here;
                 iHandleCustomSweep generates one concrete numeric variant per
                 sweep value, and IR lowering plays them via switch_/case_ on
                 the loop index. For a two-channel element the same rule
                 applies when either channel is parametric. *)
              (isConst =!= True && isConst =!= False) ||
                (qIsConst =!= True && qIsConst =!= False),
                {waveforms, pulses},
              (* Two-channel {I, Q} custom envelope: sample both channels raw
                 on the shared 1 GS/s grid, then level them JOINTLY. The pair
                 is one complex envelope z = I + i Q, so the peak that
                 normalization and the DAC-range cap see is max sqrt(I^2 + Q^2)
                 (per-channel peaks would corrupt the I:Q ratio, e.g. a DRAG
                 derivative relation), while the integral-match target applies
                 to the I channel: the rotation-generating quadrature, whose
                 area is what CalibratedDriveIntegral records (calibrated
                 amp * dur * I-envelope time average). The Q channel is
                 emitted as an arbitrary waveform of its own. *)
              KeyExistsQ[data, "PulseQ"],
                Module[{pair, iRaw, qRaw, jointPeak, iNorm, qNorm,
                        userIntegral, scale, peakAfter, scaleCapped},
                  pair = WolframQuantumComputation`QUALink`WaveformSampling`iSampleWaveformPair[
                    {data["Pulse"], data["PulseQ"]}];
                  If[!ListQ[pair],
                    (* Channel sampling failed; iSampleWaveformPair issued the
                       message. Emit nothing, as for a parametric pulse, so
                       iWarnUnsweptDriveParams also flags the element. *)
                    {waveforms, pulses},
                    {iRaw, qRaw} = pair;
                    duration = Length[iRaw];
                    jointPeak = Max[Sqrt[iRaw^2 + qRaw^2]];
                    {iNorm, qNorm} = If[jointPeak == 0 || jointPeak == 0.,
                      {iRaw, qRaw},
                      {iRaw/jointPeak, qRaw/jointPeak}];
                    scale = Which[
                      NumericQ[Lookup[data, "CalibratedDriveIntegral", None]],
                        userIntegral = Total[iNorm];
                        If[NumericQ[userIntegral] && Abs[userIntegral] > 1.*^-12,
                          N[data["CalibratedDriveIntegral"] / userIntegral],
                          Lookup[data, "DriveAmplitude", 1.0]],
                      True, Lookup[data, "DriveAmplitude", 1.0]
                    ];
                    peakAfter = Max[Sqrt[(iNorm scale)^2 + (qNorm scale)^2]];
                    If[peakAfter > 1.0 + 1.*^-9,
                      scaleCapped = scale / peakAfter;
                      Message[QUAProgram::dacRange,
                        elem,
                        NumberForm[peakAfter, {4, 3}],
                        NumberForm[scaleCapped / scale, {4, 3}]];
                      iNorm = iNorm scaleCapped; qNorm = qNorm scaleCapped
                    ,
                      iNorm = iNorm scale; qNorm = qNorm scale
                    ];
                    newWf = <|
                      wfName -> <|"Type" -> "arbitrary", "Samples" -> iNorm|>,
                      wfName <> "_q" -> <|"Type" -> "arbitrary", "Samples" -> qNorm|>
                    |>;
                    newPulse = <|pName -> <|
                      "Operation" -> "control",
                      "Length" -> duration,
                      "WaveformI" -> wfName,
                      "WaveformQ" -> wfName <> "_q"
                    |>|>;
                    {Join[waveforms, newWf], Join[pulses, newPulse]}
                  ]
                ],
              (* Constant waveform *)
              TrueQ[isConst],
                constVal = WolframQuantumComputation`QUALink`WaveformSampling`iConstantValue[data["Pulse"]];
                duration = data["Duration"];
                (* Constant waveforms have integral
                   = constVal \:05e0duration. If integral-match target is set,
                   solve constVal = target / duration; otherwise peak-scale
                   by DriveAmplitude. *)
                constVal = If[NumericQ[Lookup[data, "CalibratedDriveIntegral", None]] && duration > 0,
                  data["CalibratedDriveIntegral"] / duration,
                  constVal * Lookup[data, "DriveAmplitude", 1.0]];
                newWf = <|
                  wfName -> <|"Type" -> "constant", "Sample" -> constVal|>,
                  wfName <> "_q" -> <|"Type" -> "constant", "Sample" -> 0.0|>
                |>;
                newPulse = <|pName -> <|
                  "Operation" -> "control",
                  "Length" -> duration,
                  "WaveformI" -> wfName,
                  "WaveformQ" -> wfName <> "_q"
                |>|>;
                {Join[waveforms, newWf], Join[pulses, newPulse]},
              (* Arbitrary (numeric) waveform *)
              True,
                samples = WolframQuantumComputation`QUALink`WaveformSampling`iSampleWaveform[data["Pulse"]];
                duration = Length[samples];
                (* When CalibratedDriveIntegral is set, scale
                   samples so Total[samples]*1ns equals that target -- i.e.
                   the emitted envelope's integral matches the calibrated
                   x180 integral, regardless of envelope shape. Otherwise
                   fall back to peak-based scaling.

                   The OPX DAC accepts samples only in [-1, 1]. If the
                   user's envelope is too short for its area to reach the
                   calibrated x180 integral within DAC range, we cap the
                   scale to the largest DAC-safe value and emit a Message
                   so the user knows their amp(1.0) won't deliver a full
                   pi pulse (they should lengthen the envelope or extend
                   their Amplitude sweep range). *)
                Module[{userIntegral, scale, peakAfter, dacCap, scaleCapped},
                  scale = Which[
                    NumericQ[Lookup[data, "CalibratedDriveIntegral", None]],
                      userIntegral = Total[samples];
                      If[NumericQ[userIntegral] && Abs[userIntegral] > 1.*^-12,
                        N[data["CalibratedDriveIntegral"] / userIntegral],
                        Lookup[data, "DriveAmplitude", 1.0]],
                    True, Lookup[data, "DriveAmplitude", 1.0]
                  ];
                  peakAfter = Max[Abs[samples * scale]];
                  If[peakAfter > 1.0 + 1.*^-9,
                    dacCap = N[1.0 / Max[Abs[samples]]];
                    scaleCapped = Min[scale, dacCap];
                    Message[QUAProgram::dacRange,
                      elem,
                      NumberForm[peakAfter, {4, 3}],
                      NumberForm[scaleCapped / scale, {4, 3}]];
                    samples = samples * scaleCapped
                  ,
                    samples = samples * scale
                  ];
                ];
                newWf = <|
                  wfName -> <|"Type" -> "arbitrary", "Samples" -> samples|>,
                  wfName <> "_q" -> <|"Type" -> "constant", "Sample" -> 0.0|>
                |>;
                newPulse = <|pName -> <|
                  "Operation" -> "control",
                  "Length" -> duration,
                  "WaveformI" -> wfName,
                  "WaveformQ" -> wfName <> "_q"
                |>|>;
                {Join[waveforms, newWf], Join[pulses, newPulse]}
            ],

          "Readout",
            wfName = WolframQuantumComputation`QUALink`WaveformSampling`iWaveformName[elem, "readout"];
            pName = WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[elem, "readout"];
            duration = data["ReadoutDuration"];

            newWf = If[KeyExistsQ[data, "ReadoutSamples"],
              <|wfName -> <|"Type" -> "arbitrary", "Samples" -> Re[data["ReadoutSamples"]]|>,
                wfName <> "_q" -> <|"Type" -> "arbitrary", "Samples" -> Im[data["ReadoutSamples"]]|>|>,
              <|wfName -> <|"Type" -> "constant", "Sample" -> data["ReadoutAmplitude"]|>,
                wfName <> "_q" -> <|"Type" -> "constant", "Sample" -> 0.0|>|>];

            newPulse = <|pName -> <|
              "Operation" -> "measurement",
              "Length" -> duration,
              "WaveformI" -> wfName,
              "WaveformQ" -> wfName <> "_q",
              "IntegrationWeights" -> <|
                "cos" -> ToLowerCase[elem] <> "_cos",
                "sin" -> ToLowerCase[elem] <> "_sin",
                "minus_sin" -> ToLowerCase[elem] <> "_minus_sin"
              |>
            |>|>;

            {Join[waveforms, newWf], Join[pulses, newPulse]},

          "DC",
            (* DC elements have no waveforms *)
            {waveforms, pulses},

          "Flux",
            (* Played baseband flux pulse on a single-input z line. One
               waveform (no I/Q), referenced as "single" in the pulse config.
               Amplitude is preserved (iSampleFluxWaveform clips to the DAC
               range but does NOT peak-normalize), so the trajectory the user
               supplies is the trajectory played. A flat trajectory collapses
               to a QUA "constant" waveform; a shaped one is "arbitrary". *)
            wfName = WolframQuantumComputation`QUALink`WaveformSampling`iWaveformName[elem, "flux"];
            pName = WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[elem, "flux"];
            isConst = WolframQuantumComputation`QUALink`WaveformSampling`iIsConstant[data["Pulse"]];
            Which[
              (* Parametric flux pulse with a free (unswept) symbol: emit
                 nothing here, mirroring the Drive custom-sweep path. *)
              isConst =!= True && isConst =!= False,
                {waveforms, pulses},
              (* Flat trajectory -> constant waveform, length from context. *)
              TrueQ[isConst],
                constVal = Clip[N[WolframQuantumComputation`QUALink`WaveformSampling`iConstantValue[data["Pulse"]]],
                  {-1., 1.}];
                duration = data["Duration"];
                newWf = <|wfName -> <|"Type" -> "constant", "Sample" -> constVal|>|>;
                newPulse = <|pName -> <|
                  "Operation" -> "control",
                  "Length" -> duration,
                  "WaveformSingle" -> wfName
                |>|>;
                {Join[waveforms, newWf], Join[pulses, newPulse]},
              (* Shaped trajectory -> arbitrary waveform, amplitude-preserving. *)
              True,
                samples = WolframQuantumComputation`QUALink`WaveformSampling`iSampleFluxWaveform[data["Pulse"]];
                duration = Length[samples];
                newWf = <|wfName -> <|"Type" -> "arbitrary", "Samples" -> samples|>|>;
                newPulse = <|pName -> <|
                  "Operation" -> "control",
                  "Length" -> duration,
                  "WaveformSingle" -> wfName
                |>|>;
                {Join[waveforms, newWf], Join[pulses, newPulse]}
            ],

          _,
            {waveforms, pulses}
        ]
      ]
    ],
    {<||>, <||>},
    Keys[elementsData]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Sweep Processing                                                          *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iProcessSweep[rule_Rule] := Module[
  {key = rule[[1]], values = rule[[2]], evalValues},
  evalValues = If[Head[values] === List, values, N /@ Range @@ values];
  (* If Range was given symbolically, evaluate it *)
  If[!ListQ[evalValues], evalValues = List @@ evalValues];
  WolframQuantumComputation`QUALink`Inference`iClassifySweep[key, evalValues]
];

iProcess2DSweep[rule_Rule] := Module[
  {specs = rule[[2]], sweep1, sweep2},
  sweep1 = WolframQuantumComputation`QUALink`Inference`iClassifySweep[specs[[1, 1]], specs[[1, 2]]];
  sweep2 = WolframQuantumComputation`QUALink`Inference`iClassifySweep[specs[[2, 1]], specs[[2, 2]]];
  <|
    "Key" -> "2D",
    "Sweep1" -> sweep1,
    "Sweep2" -> sweep2,
    "Points" -> sweep1["Points"] * sweep2["Points"],
    "VarType" -> "fixed",
    "Values" -> <|
      sweep1["Key"] -> sweep1["Values"],
      sweep2["Key"] -> sweep2["Values"]
    |>
  |>
];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Custom Sweep Handling                                                     *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* For custom sweep keys (like "\[Alpha]"), find parameterized functions in element
   definitions and generate one concrete numeric waveform/pulse per sweep value.

   The accumulator carries three pieces: {waveforms, pulses, elementsData}.
   For every drive element whose pulse depends on the sweep symbol we append
   the variant waveforms/pulses AND rewrite that element's "PulseNames" to the
   ordered variant pulse names. iProcessWaveforms emitted no base waveform for
   such a pulse (its samples are non-numeric), so the variants are the only
   playable pulses; listing them in "PulseNames" makes them appear in the
   element's config `operations`, and IR lowering selects among them by loop
   index via switch_/case_.

   A two-channel element (a "PulseQ" alongside "Pulse") is swept the same way:
   the sweep value substitutes into BOTH channels and each variant emits its
   own {I, Q} arbitrary pair, leveled jointly to peak 1 on the complex
   magnitude, mirroring the per-variant peak normalization of the
   single-channel path. *)

iHandleCustomSweep[sweepKey_String, sweepRules_List, elementRules_List,
                    elementsData_Association, waveformsIn_Association,
                    pulsesIn_Association] :=
  Module[{sweepRule, sweepValues, paramSymbol},

    sweepRule = SelectFirst[sweepRules, #[[1]] === sweepKey &];
    If[MissingQ[sweepRule], Return[{waveformsIn, pulsesIn, elementsData}]];

    sweepValues = If[Head[sweepRule[[2]]] === List,
      sweepRule[[2]],
      N /@ Range @@ sweepRule[[2]]
    ];

    (* Find the symbol used in element definitions *)
    paramSymbol = Symbol[sweepKey];

    (* For each drive element, check if pulse contains the sweep symbol *)
    Fold[
      Function[{wpe, elem},
        If[elementsData[elem]["Type"] === "Drive",
          Module[{pulse = elementsData[elem]["Pulse"],
                  pulseQ = Lookup[elementsData[elem], "PulseQ", None],
                  wfBase, pBase,
                  variantWf, variantPulses, variantPulseNames},
            (* Check if either channel is symbolic (contains the parameter) *)
            If[!FreeQ[{pulse, pulseQ}, paramSymbol],
              wfBase = WolframQuantumComputation`QUALink`WaveformSampling`iWaveformName[elem, "drive"];
              pBase = WolframQuantumComputation`QUALink`WaveformSampling`iPulseName[elem, "drive"];

              variantPulseNames = Table[
                pBase <> "_" <> ToString[i], {i, Length[sweepValues]}];

              (* Generate waveforms and pulses for all sweep values at once *)
              {variantWf, variantPulses} = Transpose @ Table[
                Module[{val = sweepValues[[i]], wfName, pName, concretePulse,
                        samples, pair, iVar, qVar},
                  wfName = wfBase <> "_" <> ToString[i];
                  pName = variantPulseNames[[i]];
                  concretePulse = pulse /. paramSymbol -> val;
                  If[pulseQ === None,
                    samples = WolframQuantumComputation`QUALink`WaveformSampling`iSampleWaveform[concretePulse];
                    {
                      <|wfName -> <|"Type" -> "arbitrary", "Samples" -> samples|>,
                        wfName <> "_q" -> <|"Type" -> "constant", "Sample" -> 0.0|>|>,
                      <|pName -> <|
                        "Operation" -> "control",
                        "Length" -> Length[samples],
                        "WaveformI" -> wfName,
                        "WaveformQ" -> wfName <> "_q"
                      |>|>
                    }
                  ,
                    (* Two-channel variant: substitute into both channels and
                       joint-normalize on the complex magnitude (the pair-wise
                       analog of iSampleWaveform's peak-1 normalization). *)
                    pair = WolframQuantumComputation`QUALink`WaveformSampling`iSampleWaveformPair[
                      {concretePulse, pulseQ /. paramSymbol -> val}];
                    {iVar, qVar} = If[ListQ[pair],
                      With[{pk = Max[Sqrt[pair[[1]]^2 + pair[[2]]^2]]},
                        If[pk == 0 || pk == 0., pair, pair/pk]],
                      (* Sampling failed (message already issued); the failure
                         lands in the variant samples, as it does on the
                         single-channel path. *)
                      {pair, pair}];
                    {
                      <|wfName -> <|"Type" -> "arbitrary", "Samples" -> iVar|>,
                        wfName <> "_q" -> <|"Type" -> "arbitrary", "Samples" -> qVar|>|>,
                      <|pName -> <|
                        "Operation" -> "control",
                        "Length" -> Length[iVar],
                        "WaveformI" -> wfName,
                        "WaveformQ" -> wfName <> "_q"
                      |>|>
                    }
                  ]
                ],
                {i, Length[sweepValues]}
              ];

              {Join[wpe[[1]], Sequence @@ variantWf],
               Join[wpe[[2]], Sequence @@ variantPulses],
               MapAt[Append[#, "PulseNames" -> variantPulseNames] &,
                 wpe[[3]], {Key[elem]}]}
              ,
              wpe
            ]
          ],
          wpe
        ]
      ],
      {waveformsIn, pulsesIn, elementsData},
      Keys[elementsData]
    ]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Variable Extraction                                                       *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iExtractVariables[sweepData_Association, sequenceSpec_, averages_Integer] :=
  Association @ Flatten @ {
    (* Averaging counter *)
    "n" -> <|"Type" -> "int", "Kind" -> "Counter"|>,

    (* Measurement variables *)
    "I" -> <|"Type" -> "fixed", "Kind" -> "Measurement"|>,
    "Q" -> <|"Type" -> "fixed", "Kind" -> "Measurement"|>,

    (* Sweep variable *)
    If[sweepData["Key"] =!= None && sweepData["Key"] =!= "2D",
      WolframQuantumComputation`QUALink`IR`iSweepVarName[sweepData["Key"]] ->
        <|"Type" -> sweepData["VarType"], "Kind" -> "Sweep"|>,
      Nothing
    ],

    (* 2D sweep variables *)
    If[sweepData["Key"] === "2D",
      Module[{s1 = sweepData["Sweep1"], s2 = sweepData["Sweep2"]},
        {WolframQuantumComputation`QUALink`IR`iSweepVarName[s1["Key"]] ->
           <|"Type" -> s1["VarType"], "Kind" -> "Sweep"|>,
         WolframQuantumComputation`QUALink`IR`iSweepVarName[s2["Key"]] ->
           <|"Type" -> s2["VarType"], "Kind" -> "Sweep"|>}
      ],
      Nothing
    ],

    (* Sequence-bound variables *)
    If[sequenceSpec =!= None,
      Map[
        If[MatchQ[#, Rule["Readout", sym_Symbol]],
          ToString[#[[2]]] -> <|"Type" -> "fixed", "Kind" -> "Feedback"|>,
          Nothing
        ] &,
        sequenceSpec
      ],
      Nothing
    ]
  };


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Summary Text Generation                                                   *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iGenerateSummary[name_String, elementsData_Association,
                 sweepData_Association, averages_Integer, totalShots_Integer] :=
  StringRiffle[Flatten @ {
    "Experiment: " <> name,

    (* Elements *)
    "Elements:",
    KeyValueMap[
      Function[{elem, data},
        Switch[data["Type"],
          "Drive",
            "  " <> elem <> ": Drive at " <>
              ToString[NumberForm[N[data["Frequency"]/10^9], {5, 3}]] <> " GHz" <>
              " (LO " <> ToString[N[data["LO"]/10^9]] <>
              ", IF " <> ToString[N[data["IF"]/10^6]] <> " MHz)",
          "Readout",
            "  " <> elem <> ": Readout at " <>
              ToString[NumberForm[N[data["Frequency"]/10^9], {5, 3}]] <> " GHz" <>
              " (LO " <> ToString[N[data["LO"]/10^9]] <>
              ", IF " <> ToString[N[data["IF"]/10^6]] <> " MHz)",
          "DC",
            "  " <> elem <> ": DC bias (single output)",
          _,
            Nothing
        ]
      ],
      elementsData
    ],

    (* Sweep. The 2D branch carries no "Min"/"Max" (iProcess2DSweep emits only
       per-axis "Values"), so it gets a points-only line; reading Min/Max on a
       2D sweep would splice Missing[...] into the summary text. *)
    Which[
      sweepData["Key"] === None, Nothing,
      sweepData["Key"] === "2D",
        "Sweep: 2D (" <> ToString[sweepData["Points"]] <> " points)",
      True,
        "Sweep: " <> sweepData["Key"] <> " = " <>
          ToString[sweepData["Min"]] <> " to " <> ToString[sweepData["Max"]] <>
          " (" <> ToString[sweepData["Points"]] <> " points)"
    ],

    "Averages: " <> ToString[averages],
    "Total shots: " <> ToString[totalShots]
  }, "\n"];


End[]; (* `Private` *)

EndPackage[];
