(* ::Package:: *)

(* QUALink -- High-level Mathematica interface for quantum experiments on OPX *)
(* Version 1.0.0 *)

BeginPackage["WolframQuantumComputation`QUALink`"];

(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Public symbols                                                            *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

QUAProgram::usage =
"QUAProgram[\"Element\" \[Rule] signal, \"SweepKey\" \[Rule] values, \"Averages\" \[Rule] n] \
compiles a quantum experiment specification into a complete QUA program for the OPX controller.

QUAProgram[qasm, conn] compiles a native OpenQASM3 string (from QuantumQASM, transpiled to the \
backend's native gate set) into a runnable gate-level QUAProgram via the cloud openqasm2qua \
workflow. conn must be a Cloud-mode QUAConnect. Run it with QUAExecute[conn, prog]; QUAFetch[job] \
returns a counts Tabular (Bitstring, Counts, Probability). Options: \"Shots\" -> n (default 2000), \
\"Name\". Example:
  qm   = QUAConnect[\"arbel\", \"Mode\" -> \"Cloud\"];
  qasm = QuantumQASM[qc, {\"x\",\"sx\",\"rz\",\"cz\"}, \"CouplingMap\" -> qm[\"CouplingMap\"]];
  prog = QUAProgram[qasm, qm, \"Shots\" -> 2000];
  res  = QUAFetch[QUAExecute[qm, prog]];

Elements:
  \"Qubit\" \[Rule] {freq, pulse}                 Drive element with InterpolatingFunction, List, or TimeSeries pulse
  \"Qubit\" \[Rule] {freq, expr, {t, tMin, tMax}} Drive element with symbolic expression sampled over [tMin, tMax]
  \"Qubit\" \[Rule] {freq, {iSpec, qSpec}, {t, tMin, tMax}} Drive element with an explicit two-channel {I, Q} envelope (e.g. a DRAG pair); leveled jointly on max Sqrt[I^2+Q^2]
  \"Qubit\" \[Rule] {freq, \"Square\"}              Drive element with a flat constant-amplitude pulse (scaled by \"DriveAmplitude\")
  \"Resonator\" \[Rule] freq                      Readout element at frequency freq (constant readout pulse auto-generated)
  \"FluxLine\" \[Rule] {0, \"DC\"}                DC bias element (single output, no oscillator)

Standard sweep keys:
  \"Amplitude\" \[Rule] Range[min, max, step]    Sweep pulse amplitude (0-1)
  \"Duration\" \[Rule] Range[min, max, step]     Sweep pulse duration in ns (multiples of 4)
  \"Frequency\" \[Rule] Range[min, max, step]    Sweep IF frequency offset in Hz
  \"Wait\" \[Rule] Range[min, max, step]         Sweep delay between drive and readout in ns
  \"Flux\" \[Rule] Range[min, max, step]         Sweep DC offset voltage in V

Custom sweep keys (for parameterized pulses):
  \"\[Alpha]\" \[Rule] Range[-2, 2, 0.05]       Any non-standard key is a custom parameter

Options:
  \"Averages\" \[Rule] n               Number of averaging repetitions (default 100)
  \"Name\" \[Rule] \"string\"          Override auto-detected experiment name
  \"Sequence\" \[Rule] {...}           Explicit pulse sequence (escape hatch)
  \"Hardware\" \[Rule] spec            Target hardware profile (default: OPX+ auto-assigned ports)
  \"QubitMap\" \[Rule] <|...|>        Used with \"Hardware\" -> QUAConnect[...]: maps element names to qubit.line targets
  \"DriveShape\" \[Rule] \"User\" | \"Calibrated\" | <|elem \[Rule] shape|>   Drive envelope source; an Association resolves per drive element (missing key \[Rule] \"User\")
  \"DriveAmplitude\" \[Rule] Automatic | amp | <|elem \[Rule] amp|>      Drive scaling; an Association resolves per drive element (missing key \[Rule] Automatic)

Hardware profile (for OPX1000 cloud backends like Arbel):
  Manual assoc:
    \"Hardware\" -> <|
      \"Type\" -> \"OPX1000\", \"Controller\" -> \"con1\",
      \"FEMs\" -> <|1 -> <|\"Type\"->\"MW\", \"Band\"->2,
                           \"Upconverters\"-><|1 -> 7.0*^9|>,
                           \"DownconverterFrequency\" -> 7.0*^9|>|>,
      \"ElementPorts\" -> <|
        \"Qubit\"     -> <|\"Line\"->\"xy\", \"FEM\"->1, \"Port\"->2, \"Upconverter\"->1|>,
        \"Resonator\" -> <|\"Line\"->\"rr\", \"FEM\"->1, \"Port\"->1, \"InputPort\"->1, \"Upconverter\"->1|>
      |>
    |>
  Auto-derive from Connection:
    \"Hardware\" -> conn,                              (* conn = QUAConnect[..., \"Mode\"->\"Cloud\"] *)
    \"QubitMap\" -> <|\"Qubit\"->\"qA1.xy\", \"Resonator\"->\"qA1.rr\"|>

Returns QUAProgram[<data>] with properties:
  prog[\"Python\"]         Generated QUA Python source code
  prog[\"Config\"]         Complete QUA configuration dictionary
  prog[\"Waveforms\"]      Sampled waveform arrays
  prog[\"Elements\"]       Element table with frequencies, IF, LO, ports
  prog[\"Variables\"]       Declared QUA variables
  prog[\"Streams\"]        Stream processing description
  prog[\"Name\"]           Auto-detected or user-provided experiment name
  prog[\"SweepPoints\"]    Number of sweep points
  prog[\"TotalShots\"]     Sweep points \[Times] averages
  prog[\"SweepValues\"]    The evaluated sweep list
  prog[\"Timeline\"]       Time-domain plot of all signals
  prog[\"Summary\"]        Formatted summary string

Examples:
  (* Using symbolic expression with iterator -- recommended *)
  prog = QUAProgram[
    \"Qubit\"     \[Rule] {5.105*^9, Exp[-(t - 20)^2/100], {t, 0, 40}},
    \"Resonator\" \[Rule] 6.012*^9,
    \"Amplitude\" \[Rule] Range[0, 1, 0.01],
    \"Averages\"  \[Rule] 100
  ]

  (* Using InterpolatingFunction *)
  gauss = FunctionInterpolation[Exp[-(t-10)^2/8], {t, 0, 20}];
  prog = QUAProgram[
    \"Qubit\"     \[Rule] {5.105*^9, gauss},
    \"Resonator\" \[Rule] 6.012*^9,
    \"Amplitude\" \[Rule] Range[0, 1, 0.01],
    \"Averages\"  \[Rule] 100
  ]";

QUACloudToken::usage =
"QUACloudToken[] reports the cached IQCC cloud JWTs in ~/.config/iqcc_cloud/config.toml.

QUACloudToken[backend] returns one backend's status as <|\"Backend\", \"User\", \"Expires\", \"ExpiresIn\", \"Status\", \"Path\"|>. Status is \"OK\", \"ExpiringSoon\" (< 3 days), \"Expired\", or \"NoToken\".

QUACloudToken[backend -> jwt] writes a fresh JWT for that backend, preserving any other backends already in the file. The JWT comes from the IQCC dashboard at https://cloud.i-qcc.com.

QUACloudToken[\"Path\"] returns the config-file path.

Examples:
  QUACloudToken[]                                  (* status across all backends  *)
  QUACloudToken[\"arbel\"]                          (* one backend                  *)
  QUACloudToken[\"arbel\" -> \"eyJ...\"]            (* set/refresh a token          *)
  SystemOpen[QUACloudToken[\"Path\"]]              (* open config.toml in an editor *)";

QUASimulatorCredential::usage =
"QUASimulatorCredential[] reports the stored qm-saas cloud-simulator credential as <|\"Email\", \"Store\", \"Stored\", \"Key\", \"Backend\"|>, without revealing the password.

QUASimulatorCredential[\"Set\"] opens a masked dialog and stores the email + password in the operating-system keychain (via SystemCredential). Use it for a new login and for password rotation; the secret never enters the notebook input history.

QUASimulatorCredential[\"Verify\"] runs a live qm-saas authentication probe, returning \"OK\" or a Failure.

QUASimulatorCredential[\"Clear\"] removes the stored credential. QUASimulatorCredential[\"Key\"] returns the keychain key name.

The qm-saas credential (a standing email/password for the cloud pulse simulator) is kept separate from the IQCC/Arbel JWT managed by QUACloudToken. Used by QUAConnect[\"Mode\" -> \"Simulator\"].

Examples:
  QUASimulatorCredential[\"Set\"]                  (* store via masked dialog       *)
  QUASimulatorCredential[]                         (* status, no password           *)
  QUASimulatorCredential[\"Verify\"]               (* live auth probe               *)";

QUAConnect::usage =
"QUAConnect[address] connects to a Quantum Machines Manager (QMM) server.

  qm = QUAConnect[\"192.168.1.1\"]

QUAConnect[_, \"Mode\" -> \"Cloud\", \"Backend\" -> name] connects to an
IQCC cloud backend via iqcc_cloud_client (e.g. \"arbel\"):

  qm = QUAConnect[\"arbel\", \"Mode\" -> \"Cloud\", \"Backend\" -> \"arbel\"]

Options:
  \"Mode\"     -> \"Direct\" (default) or \"Cloud\"
  \"Backend\"  -> cloud backend name (required when Mode -> \"Cloud\")

Returns QUAConnect[<data>] with properties:
  qm[\"Address\"]        Server address (or \"cloud://<backend>\" in Cloud mode)
  qm[\"Version\"]        QMM server version (or \"IQCC cloud adapter\")
  qm[\"Controllers\"]    Connected controller IDs (empty in Cloud mode)
  qm[\"Connected\"]      Connection status (True/False)
  qm[\"Mode\"]           \"Direct\" or \"Cloud\"
  qm[\"Backend\"]        Cloud backend name (Cloud mode only)
  qm[\"Rights\"]         Access rights dict (Cloud mode only)
  qm[\"Summary\"]        Backend summary dict (Cloud mode only)
  qm[\"Wiring\"]         Hardware wiring dict from cloud state (Cloud mode only; consumable by QUAProgram[..., \"Hardware\"->qm])
  qm[\"CouplingMap\"]    Directed cz pairs {{i,j},...} from the live transpiler_target (Cloud mode only; feed to QuantumQASM)
  qm[\"CZErrors\"]       Per-pair cz error <|{i,j}->err|> for screening high-fidelity pairs (Cloud mode only)

Direct mode requires: Python with qm-qua, QMM server reachable.
Cloud mode requires: pip install 'iqcc_cloud_client[all]' and a prior
`iqcc-cloud setup` that stored a JWT in ~/.config/iqcc_cloud/config.toml.";

QUAControllerSimulate::usage =
"QUAControllerSimulate[qm, prog] simulates a compiled QUA program on the QMM server.
QUAControllerSimulate[prog] runs the local IR-driven timeline executor (no QMM required).

  sim = QUAControllerSimulate[qm, prog, \"Duration\" \[Rule] 1000]
  sim = QUAControllerSimulate[prog]

Options (both option names are accepted; both interpret their value in OPX clock cycles):
  \"Duration\"       \[Rule] Automatic   User-facing alias for \"DurationCycles\"; numeric value overrides the cycles default
  \"DurationCycles\" \[Rule] 1000        Simulation duration in OPX clock cycles (1 cycle = 4 ns)
  \"Loopback\"       \[Rule] None        Connect outputs to inputs for closed-loop simulation
  \"Noise\"          \[Rule] 0.0         Gaussian noise on simulated ADC inputs

Returns QUAControllerSimulate[<data>] with properties:
  sim[\"AnalogOutputs\"]     Simulated analog output waveforms (per element)
  sim[\"Envelopes\"]         Raw baseband sample arrays (per element; 1 sample per ns)
  sim[\"DigitalOutputs\"]    Simulated digital trigger signals
  sim[\"WaveformReport\"]    Detailed pulse-timing report
  sim[\"Timeline\"]          Parsed operation sequence with timestamps in ns
  sim[\"Duration\"]          Simulated duration in ns (= DurationCycles * 4)
  sim[\"DurationCycles\"]    Simulated duration in OPX clock cycles
  sim[\"Plot\"]              ListLinePlot of the baseband envelopes (one trace per element)
  sim[\"Elements\"]          Element names in the simulation
  sim[\"SweepFrames\"]       Per-sweep-point simulation snapshots

Local mode (no qm) requires no QMM connection. Server-side mode (with qm) requires a Direct-mode
QMM connection: the IQCC cloud adapter has no simulate().";

QUAPulsePlot::usage =
"QUAPulsePlot[obj] draws a multi-lane pulse-sequence diagram, one horizontal lane \
per element, showing pulse envelopes, readout windows, and instantaneous markers.

  QUAPulsePlot[sim]    sim  = QUAControllerSimulate[...]  plots the simulated baseband envelopes
  QUAPulsePlot[prog]   prog = QUAProgram[...]   simulates the program, then plots

Accepts QUAControllerSimulate and QUAProgram objects. Any Graphics \
option is forwarded, e.g. QUAPulsePlot[sim, ImageSize -> 900].

Returns a Graphics object. With no plottable signal it returns a labeled placeholder.";

QUAExecute::usage =
"QUAExecute[qm, prog] sends a compiled program to the OPX hardware, blocks until \
execution finishes, and returns the completed job.

  job = QUAExecute[qm, prog]

Execution is synchronous: QUAExecute waits for all result streams before \
returning, so the job has already finished when you get it back. (Use QUAFetch[job] \
to retrieve the measurement data.)

Returns QUAExecute[<data>] with properties:
  job[\"ID\"]              Job identifier
  job[\"Status\"]          \"Completed\" or \"Error\"
  job[\"Progress\"]        Fraction completed (1.0 for a finished job)
  job[\"Elapsed\"]         Wall-clock time the execution took
  job[\"ETA\"]             Estimated time remaining (0 for a finished job)
  job[\"ShotsCompleted\"]  Number of shots acquired
  job[\"Cancel\"]          No-op for a finished job; reports there is nothing to cancel

Requires: Physical OPX hardware.";

QUAFetch::usage =
"QUAFetch[job] waits for a running job to complete and retrieves the measurement data.

  results = QUAFetch[job]

Returns a Tabular of the demodulated I/Q against the sweep axis:
  index columns  \"SweepIndex\", \"SweepValue\" (plus \"Shot\" for per-shot acquisitions)
  value columns  ExtendedKey[elem, \"I\" | \"Q\" | \"Magnitude\" | \"Phase\"], one group
                 per readout element.

Read a column with Normal[results[All, ExtendedKey[elem, \"I\"]]]. This is the
canonical form TransmonLab's IQAnalysis consumes.

Requires: Completed QUAExecute job.";

QUAPhysics::usage =
"QUAPhysics[sim, options] runs quantum dynamics on QUAControllerSimulate waveforms.

Bridges the gap between electrical waveforms (what the DAC sends) and quantum measurement
outcomes (what the qubit/resonator actually does).

For QUA-independent physics simulation, use WolframQuantumComputation`TransmonLab`:
  Needs[\"WolframQuantumComputation`TransmonLab`\"]
  TransmonPhysics[seq, sys, sweep, opts]

QUAPhysics accepts TransmonLab objects and delegates to TransmonPhysics:
  QUAPhysics[seq_PulseSequence, sys_TransmonSystem, ...]  \[RightArrow] TransmonPhysics

Models (delegated to WolframQuantumComputation`TransmonLab`TransmonPhysics):
  \"QubitOnly\"         2x2 Bloch/Lindblad: Rabi, T1, T2, Ramsey, Echo
  \"Dispersive\"        Qubit + cavity in the dispersive approximation
  \"JaynesCummings\"    Full qubit\[CircleTimes]resonator: dispersive readout, cavity dynamics
  \"Duffing\"           Anharmonic (multi-level) transmon + cavity
  \"FastDuffing\"       Reduced-cost Duffing variant

Options:
  \"Model\" \[Rule] \"QubitOnly\"                   Physics model (one of the five above)
  \"OmegaMax\" \[Rule] 2\[Pi] \[Times] 30*^6          Peak Rabi frequency (rad/s)
  \"T1\" \[Rule] 50*^-6                            Relaxation time (s)
  \"T2\" \[Rule] 30*^-6                            Dephasing time (s)
  \"DetuningQubit\" \[Rule] 0                      Qubit-drive detuning (rad/s)
  \"g\" \[Rule] 2\[Pi] \[Times] 100*^6              Coupling strength (JC only, rad/s)
  \"Chi\" \[Rule] 2\[Pi] \[Times] 2*^6              Dispersive shift (JC only, rad/s)
  \"Kappa\" \[Rule] 2\[Pi] \[Times] 1*^6            Cavity linewidth (JC only, rad/s)
  \"NMax\" \[Rule] 5                                Fock space truncation (JC only)

Returns QUAPhysics[<data>] with properties:
  phys[\"Populations\"]       P(|0\[RightAngleBracket]), P(|1\[RightAngleBracket]) vs sweep
  phys[\"PredictedIQ\"]       Predicted measurement I/Q
  phys[\"PredictedResult\"]   Tabular with physics-based I/Q
  phys[\"BlochTrajectories\"] Bloch vector time traces (QubitOnly)
  phys[\"DensityMatrices\"]   Final \[Rho] per sweep point
  phys[\"CavityAlpha\"]       \[LeftAngleBracket]a\[RightAngleBracket] at readout (JC)
  phys[\"Plot\"]              Population vs sweep visualization
  phys[\"Parameters\"]        All physics parameters used

Example (QUA path):
  phys = QUAPhysics[sim,
    \"OmegaMax\" \[Rule] 2 Pi * 30*^6,
    \"T1\" \[Rule] 50*^-6,
    \"T2\" \[Rule] 30*^-6,
    \"Model\" \[Rule] \"QubitOnly\"
  ]

Example (TransmonLab path -- recommended):
  Needs[\"WolframQuantumComputation`TransmonLab`\"]
  result = TransmonPhysics[seq, sys, sweep, \"Model\" \[Rule] \"QubitOnly\"]";


$CalibrationStalenessHours::usage =
"$CalibrationStalenessHours is the calibration age (in hours) beyond which \
QUAConnect[..., \"Mode\" -> \"Cloud\"] warns that a backend's calibration is \
stale (QUAConnect::staleCal). Default 12. Set it (e.g. \
$CalibrationStalenessHours = 24) before calling QUAConnect to change the \
threshold.";

(* Public, user-overridable default. Declared here (the main package context)
   so a top-level `$CalibrationStalenessHours = ...` resolves to this symbol via
   $ContextPath; QUAConnect.wl reads it by its full public path. Guarded so a
   value the user set before loading QUALink is preserved across reloads. *)
If[!ValueQ[$CalibrationStalenessHours], $CalibrationStalenessHours = 12.];


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  TransmonLab: optional dependency                                          *)
(*  QUALink installs and loads with no dependency on TransmonLab.  Only       *)
(*  QUAPhysics needs it; when TransmonLab is not installed the loader warns    *)
(*  once and stubs that function.                                             *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

(* Minimal, static warning -- names the function that needs TransmonLab. *)
QUAPhysics::TransmonLabMissing =
  "QUAPhysics requires the TransmonLab paclet, which is not installed.";

(* The runtime guard for the physics functions, iCheckTransmonLab, lives in
   Common.wl and is reached as WolframQuantumComputation`QUALink`Common`iCheckTransmonLab. *)


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  QUA-Independent Physics objects (TransmonSystem, PulseSequence, Sweep,    *)
(*  TransmonPhysics, ...) live in WolframQuantumComputation`TransmonLab`, not QUALink.  QUAPhysics      *)
(*  accepts them as arguments; users load WolframQuantumComputation`TransmonLab` to build them.         *)
(*  QUALink does not declare or re-export these symbols.                      *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Load submodules                                                           *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

Begin["`Private`"];

(* Is the optional TransmonLab paclet installed?  This is the only check the
   loader makes -- QUALink core neither requires nor loads TransmonLab. *)
$QUALinkTransmonLabAvailable = PacletFind["WolframQuantumComputation/TransmonLab"] =!= {};

(* Load QUALink submodules -- use file paths relative to this package file.
   Order matters: IR.wl defines the lowering + Python emitter used by
   QUAProgram.wl, so it must load first. *)
$QUALinkKernelDir = DirectoryName[$InputFileName];

Get[FileNameJoin[{$QUALinkKernelDir, "Inference.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "Common.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "WaveformSampling.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "ConfigGeneration.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "IR.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "Presets.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "QUAProgram.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "CloudToken.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "SimCredential.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "QUAConnect.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "QUAControllerSimulate.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "PulsePlot.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "QUAExecute.wl"}]];
Get[FileNameJoin[{$QUALinkKernelDir, "QUAFetch.wl"}]];
(* The physics submodule's BeginPackage lists "WolframQuantumComputation`TransmonLab`" as a parent
   context, so it can't load without it.  When TransmonLab is not installed,
   warn once and stub the function to return $Failed; the rest of QUALink
   is unaffected. *)
If[$QUALinkTransmonLabAvailable,
  Get[FileNameJoin[{$QUALinkKernelDir, "QUAPhysics.wl"}]],
  Message[QUAPhysics::TransmonLabMissing];
  WolframQuantumComputation`QUALink`QUAPhysics[___] := (WolframQuantumComputation`QUALink`Common`iCheckTransmonLab["QUAPhysics"]; $Failed);
];

Get[FileNameJoin[{$QUALinkKernelDir, "Formatting.wl"}]];

End[]; (* `Private` *)

EndPackage[];
