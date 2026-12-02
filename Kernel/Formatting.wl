(* ::Package:: *)

(* WolframQuantumComputation`QUALink`Formatting` -- MakeBoxes formatting for all 5 QUALink objects *)
(* Uses BoxForm`ArrangeSummaryBox following QuantumFramework conventions *)

BeginPackage["WolframQuantumComputation`QUALink`Formatting`", {"WolframQuantumComputation`QUALink`", "WolframQuantumComputation`QUALink`Common`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  $quaOrange, $quaGreen, $quaCyan, $quaBlue, $quaMagenta,
  iFormatFreq, iFormatTime, iFormatRate
};

Begin["`Private`"];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Color palette                                                             *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

$quaOrange = RGBColor[0.93, 0.49, 0.19];   (* QUAProgram *)
$quaGreen  = RGBColor[0.2, 0.65, 0.32];    (* QUAConnect *)
$quaCyan   = RGBColor[0.18, 0.62, 0.78];   (* QUAControllerSimulate *)
$quaBlue   = RGBColor[0.24, 0.42, 0.75];   (* QUAExecute *)
$quaMagenta = RGBColor[0.75, 0.20, 0.75];   (* QUAPhysics *)


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Helper: Frequency Formatting                                              *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iFormatFreq[freq_?NumericQ] := Which[
  Abs[freq] >= 10^9,
    ToString[NumberForm[N[freq/10^9], {5, 3}]] <> " GHz",
  Abs[freq] >= 10^6,
    ToString[NumberForm[N[freq/10^6], {5, 3}]] <> " MHz",
  Abs[freq] >= 10^3,
    ToString[NumberForm[N[freq/10^3], {5, 3}]] <> " kHz",
  True,
    ToString[N[freq]] <> " Hz"
];

iFormatFreq[0] := "0 Hz";
iFormatFreq[0.] := "0 Hz";


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAProgram Formatting                                                     *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

QUAProgram /: MakeBoxes[obj : QUAProgram[data_Association], format_] /;
    iQUAValidQ[obj] :=
  Module[{name = Lookup[data, "Name", "Experiment"],
          elements = Lookup[data, "Elements", <||>],
          sweepKey = Lookup[data, "SweepKey", None],
          sweepPts = Lookup[data, "SweepPoints", 0],
          averages = Lookup[data, "Averages", 0],
          totalShots = Lookup[data, "TotalShots", 0],
          sweepVals = Lookup[data, "SweepValues", {}],
          above, below, sweepSummary},

    (* Sweep summary *)
    sweepSummary = If[sweepKey =!= None && sweepKey =!= "2D",
      With[{mn = If[Length[sweepVals] > 0, N[First[sweepVals]], 0],
            mx = If[Length[sweepVals] > 0, N[Last[sweepVals]], 0],
            step = If[Length[sweepVals] > 1, N[sweepVals[[2]] - sweepVals[[1]]], 0]},
        Row[{sweepKey, ": ", ToString[mn], " \[Rule] ", ToString[mx],
          Style[" (\[CapitalDelta]=" <> ToString[step] <> ", " <> ToString[sweepPts] <> " pts)", Gray]}]
      ],
      If[sweepKey === "2D",
        "2D (nested)",
        Style["None", Gray]
      ]
    ];

    (* Always visible rows -- Name on top, then each element *)
    above = {
      {BoxForm`SummaryItem[{"Name: ", name}]}
    };
    above = Join[above,
      Table[
        {BoxForm`SummaryItem[{elem <> ": ",
          Row[{
            iFormatFreq[elements[elem]["Frequency"]],
            Style[" (" <> elements[elem]["Type"] <> ")", Gray]
          }]
        }]},
        {elem, Keys[elements]}
      ]
    ];

    (* Rows revealed on expand *)
    below = {
      {
        BoxForm`SummaryItem[{"Sweep: ", sweepSummary}]
      },
      {
        BoxForm`SummaryItem[{"Averages: ", averages}],
        BoxForm`SummaryItem[{"Sweep points: ", sweepPts}]
      },
      {
        BoxForm`SummaryItem[{"Total shots: ", NumberForm[totalShots, DigitBlock -> 3]}]
      }
    };

    (* Add per-element frequency details in expanded view *)
    below = Join[below,
      Table[
        {BoxForm`SummaryItem[{elem <> ": ",
          Row[{
            "\[Omega]=" <> iFormatFreq[elements[elem]["Frequency"]],
            Style["  LO=" <> iFormatFreq[elements[elem]["LO"]] <>
              ", IF=" <> ToString[N[elements[elem]["IF"]/10^6]] <> " MHz", Gray]
          }]
        }]},
        {elem, Keys[elements]}
      ]
    ];

    iQUASummaryBox["QUAProgram", obj, $quaOrange, "QP", above, below, format]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAConnect Formatting                                                     *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

QUAConnect /: MakeBoxes[obj : QUAConnect[data_Association], format_] /;
    iQUAValidQ[obj] :=
  Module[{connected = Lookup[data, "Connected", False],
          statusDisplay, above, below},

    statusDisplay = If[connected,
      Row[{Style["\[FilledCircle]", Darker[Green]], " Connected"}],
      Row[{Style["\[FilledCircle]", Red], " Disconnected"}]
    ];

    above = {
      {
        BoxForm`SummaryItem[{"Address: ", Lookup[data, "Address", "?"]}]
      },
      {
        BoxForm`SummaryItem[{"Status: ", statusDisplay}]
      }
    };

    below = {
      {
        BoxForm`SummaryItem[{"QMM Version: ", Lookup[data, "Version", "?"]}]
      },
      {
        BoxForm`SummaryItem[{"Controllers: ",
          StringRiffle[Lookup[data, "Controllers", {}], ", "]}]
      }
    };

    iQUASummaryBox["QUAConnect", obj, $quaGreen, "QC", above, below, format]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAControllerSimulate Formatting                                                    *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

QUAControllerSimulate /: MakeBoxes[obj : QUAControllerSimulate[data_Association], format_] /;
    iQUAValidQ[obj] :=
  Module[{name = Lookup[data, "Name", "Simulation"],
          duration = Lookup[data, "Duration", 0],
          compilationStatus = Lookup[data, "CompilationStatus", "?"],
          nPlayed = Length[Lookup[data, "PlayedWaveforms", {}]],
          nAdc = Length[Lookup[data, "AdcAcquisitions", {}]],
          nEvents = Length[Lookup[data, "Events", {}]],
          sweepKey = Lookup[data, "SweepKey", None],
          sweepPts = Lookup[data, "SweepPoints", 1],
          compilationDisplay, above, below},

    compilationDisplay = If[StringQ[compilationStatus] && StringContainsQ[compilationStatus, "OK"],
      Row[{Style["\[Checkmark]", Darker[Green]], " ", compilationStatus}],
      Row[{Style["\[Cross]", Red], " ", compilationStatus}]
    ];

    above = {
      {
        BoxForm`SummaryItem[{"Name: ", name}],
        BoxForm`SummaryItem[{"Duration: ",
          ToString[duration] <> " ns"}]
      },
      {
        BoxForm`SummaryItem[{"Compilation: ", compilationDisplay}]
      },
      {
        BoxForm`SummaryItem[{"Played waveforms: ", nPlayed}],
        If[sweepKey =!= None,
          BoxForm`SummaryItem[{"Sweep: ",
            ToString[sweepKey] <> " (" <> ToString[sweepPts] <> " pts)"}],
          Nothing
        ]
      }
    };

    below = {
      {
        BoxForm`SummaryItem[{"Duration (cycles): ",
          Lookup[data, "DurationCycles", 0]}]
      },
      {
        BoxForm`SummaryItem[{"Source: ", Lookup[data, "Source", "Local"]}]
      },
      {
        BoxForm`SummaryItem[{"Elements: ",
          StringRiffle[Lookup[data, "Elements", {}], ", "]}]
      },
      {
        BoxForm`SummaryItem[{"ADC acquisitions: ", nAdc}],
        BoxForm`SummaryItem[{"Events: ", nEvents}]
      },
      {
        BoxForm`SummaryItem[{"Sweep frames: ",
          Length[Lookup[data, "SweepFrames", <||>]]}]
      }
    };

    iQUASummaryBox["QUAControllerSimulate", obj, $quaCyan, "QS", above, below, format]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAExecute Formatting                                                     *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

QUAExecute /: MakeBoxes[obj : QUAExecute[data_Association], format_] /;
    iQUAValidQ[obj] :=
  Module[{status = Lookup[data, "Status", "Unknown"],
          name = Lookup[data, "Name", "Experiment"],
          jobId = Lookup[data, "ID", "?"],
          totalShots = Lookup[data, "TotalShots", 0],
          shotsCompleted = Lookup[data, "ShotsCompleted", 0],
          statusDisplay, above, below},

    (* Execution is synchronous, so a returned job is already finished: status
       is "Completed" or "Error". No live progress bar, since it would always
       read 100%. *)
    statusDisplay = Switch[status,
      "Completed", Row[{Style["\[Checkmark]", Darker[Green]], " Completed"}],
      "Error",     Row[{Style["\[Cross]", Red], " Error"}],
      _,           Style[status, Gray]
    ];

    above = {
      {
        BoxForm`SummaryItem[{"Name: ", name}],
        BoxForm`SummaryItem[{"Status: ", statusDisplay}]
      }
    };

    below = {
      {
        BoxForm`SummaryItem[{"Job ID: ",
          Style[StringTake[jobId, UpTo[15]] <> "...", FontFamily -> "Courier"]}]
      },
      {
        BoxForm`SummaryItem[{"Shots: ",
          ToString[shotsCompleted] <> " / " <>
          ToString[NumberForm[totalShots, DigitBlock -> 3]]}]
      },
      If[status === "Error" && KeyExistsQ[data, "Error"],
        {BoxForm`SummaryItem[{"Error: ", Style[ToString[data["Error"]], Red]}]},
        Nothing]
    };

    iQUASummaryBox["QUAExecute", obj, $quaBlue, "QE", above, below, format]
  ];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUAPhysics Formatting                                                    *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

iFormatTime[sec_?NumericQ] := Which[
  sec >= 60, ToString[NumberForm[N[sec/60], {4, 1}]] <> " min",
  sec >= 1, ToString[NumberForm[N[sec], {4, 2}]] <> " s",
  sec >= 10^-3, ToString[NumberForm[N[sec * 10^3], {4, 1}]] <> " ms",
  True, ToString[NumberForm[N[sec * 10^6], {4, 1}]] <> " \[Micro]s"
];

iFormatRate[val_?NumericQ] := Which[
  Abs[val] >= 2 Pi * 10^9,
    ToString[NumberForm[N[val / (2 Pi * 10^9)], {5, 2}]] <> " GHz",
  Abs[val] >= 2 Pi * 10^6,
    ToString[NumberForm[N[val / (2 Pi * 10^6)], {5, 2}]] <> " MHz",
  Abs[val] >= 2 Pi * 10^3,
    ToString[NumberForm[N[val / (2 Pi * 10^3)], {5, 2}]] <> " kHz",
  True,
    ToString[NumberForm[N[val / (2 Pi)], {5, 2}]] <> " Hz"
];

QUAPhysics /: MakeBoxes[obj : QUAPhysics[data_Association], format_] /;
    iQUAValidQ[obj] :=
  Module[{model = Lookup[data, "Model", "?"],
          params = Lookup[data, "Parameters", <||>],
          name = Lookup[data, "Name", "Physics"],
          sweepKey = Lookup[data, "SweepKey", None],
          sweepPts = Lookup[data, "SweepPoints", 0],
          execTime = Lookup[data, "ExecutionTime", 0],
          pops = Lookup[data, "Populations", <||>],
          omegaMax, T1, T2, above, below},

    omegaMax = Lookup[params, "OmegaMax", 0];
    T1 = Lookup[params, "T1", 0];
    T2 = Lookup[params, "T2", 0];

    above = {
      {
        BoxForm`SummaryItem[{"Name: ", name}],
        BoxForm`SummaryItem[{"Model: ",
          Style[model, Bold]}]
      },
      {
        BoxForm`SummaryItem[{"\[CapitalOmega]max: ",
          iFormatRate[omegaMax] <> " (Rabi)"}]
      },
      {
        BoxForm`SummaryItem[{"T1: ", iFormatTime[T1]}],
        BoxForm`SummaryItem[{"T2: ", iFormatTime[T2]}]
      }
    };

    below = {
      {
        BoxForm`SummaryItem[{"Sweep: ",
          If[sweepKey =!= None,
            ToString[sweepKey] <> " (" <> ToString[sweepPts] <> " pts)",
            Style["None", Gray]
          ]}]
      },
      {
        BoxForm`SummaryItem[{"Execution time: ",
          iFormatTime[execTime]}]
      },
      If[model === "JaynesCummings",
        Splice[{
          {BoxForm`SummaryItem[{"g: ", iFormatRate[Lookup[params, "g", 0]]}],
           BoxForm`SummaryItem[{"\[Chi]: ", iFormatRate[Lookup[params, "Chi", 0]]}]},
          {BoxForm`SummaryItem[{"\[Kappa]: ", iFormatRate[Lookup[params, "Kappa", 0]]}],
           BoxForm`SummaryItem[{"Nmax: ", Lookup[params, "NMax", 0]}]}
        }],
        Nothing],
      If[AssociationQ[pops] && KeyExistsQ[pops, "1"] && Length[pops["1"]] > 0,
        {BoxForm`SummaryItem[{"P(|1\[RightAngleBracket]): ",
          "min=" <> ToString[NumberForm[Min[pops["1"]], 3]] <>
          "  max=" <> ToString[NumberForm[Max[pops["1"]], 3]]}]},
        Nothing]
    };

    iQUASummaryBox["QUAPhysics", obj, $quaMagenta, "Q\[Phi]", above, below, format]
  ];


End[]; (* `Private` *)

EndPackage[];
