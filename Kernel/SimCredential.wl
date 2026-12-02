(* ::Package:: *)

(* WolframQuantumComputation`QUALink`SimCredential -- store / resolve the qm-saas
   cloud-simulator credentials (email + password) from WL.

   The qm-saas cloud pulse simulator authenticates with a standing email and
   password (distinct from the IQCC/Arbel JWT that QUACloudToken manages: that
   one is a short-lived token for the real QPU; this one is a long-lived login
   for the cloud simulator). The two never share a store.

   The secret lives in the operating system keychain via SystemCredential
   (Apple Keychain / Windows Credential Manager / an encrypted file on Linux),
   not in a plaintext file, and is captured through a masked AuthenticationDialog
   so it never enters the notebook input history.

     QUASimulatorCredential["Set"]      open a masked dialog, store to keychain
     QUASimulatorCredential[]           status (email + store backend), no secret
     QUASimulatorCredential["Verify"]   live auth probe against qm-saas
     QUASimulatorCredential["Clear"]    remove the stored credential
     QUASimulatorCredential["Key"]      the SystemCredential key name

   `SystemCredential` is an Experimental WL function (since v12.1). *)

BeginPackage["WolframQuantumComputation`QUALink`SimCredential`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  $simCredKey,
  iSimCredResolve, iSimCredStore, iSimCredClear, iSimCredStatus, iSimCredVerify
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUASimulatorCredential::noCred =
  "no qm-saas credential found. Set one with QUASimulatorCredential[\"Set\"] \
(stores email + password in the OS keychain), or provide the QM_SAAS_EMAIL \
and QM_SAAS_PASSWORD environment variables.";

QUASimulatorCredential::badCall =
  "expects QUASimulatorCredential[], [\"Set\"], [\"Verify\"], [\"Clear\"], \
[\"Key\"], or [<|\"Email\" -> ..., \"Password\" -> ...|>]; got `1`.";

QUASimulatorCredential::storeFailed =
  "could not write the qm-saas credential to secure storage (key `1`). \
Check that SystemCredential has a working keychain backend on this system.";

QUASimulatorCredential::plaintextWarn =
  "storing a password from a literal argument places it in the notebook \
input history. Prefer QUASimulatorCredential[\"Set\"], which captures it \
through a masked dialog.";


(* The keychain key. Namespaced so it cannot collide with other apps' keys. *)
$simCredKey = "WolframQuantumComputation/QUALink/QMSaaS";

(* The environment-variable fallback names (also the resolution layer the
   gated live tests and headless runs use). *)
$simEmailEnv = "QM_SAAS_EMAIL";
$simPasswordEnv = "QM_SAAS_PASSWORD";


(* \[LongDash] Keychain presence check, message-free. SystemCredential of an
   absent key can emit a message; SystemCredentialKeys lets us probe quietly. *)
iSimKeyStoredQ[] := MemberQ[SystemCredentialKeys[All], $simCredKey];

(* Pull the stored {Email, Password} record, or Missing. *)
iSimCredFromKeychain[] := Module[{raw},
  If[!iSimKeyStoredQ[], Return[Missing["KeyAbsent", $simCredKey]]];
  raw = SystemCredential[$simCredKey];
  Which[
    Head[raw] === SystemCredentialData, First[raw],
    AssociationQ[raw], raw,
    True, Missing["KeyAbsent", $simCredKey]
  ]
];

(* Pull {Email, Password} from the environment, or Missing. *)
iSimCredFromEnv[] := Module[{e, p},
  e = Environment[$simEmailEnv];
  p = Environment[$simPasswordEnv];
  If[StringQ[e] && StringQ[p],
    <|"Email" -> e, "Password" -> p|>,
    Missing["EnvAbsent", {$simEmailEnv, $simPasswordEnv}]]
];

(* Normalize a record to <|"Email" -> _String, "Password" -> _String|> or $Failed.
   Accepts capitalized or lowercase keys (AuthenticationDialog returns the field
   names verbatim). *)
iSimNormalizeRecord[a_Association] := Module[{e, p},
  e = FirstCase[{a["Email"], a["email"], a["Username"], a["username"]}, _String, Missing[]];
  p = FirstCase[{a["Password"], a["password"]}, _String, Missing[]];
  If[StringQ[e] && StringQ[p], <|"Email" -> e, "Password" -> p|>, $Failed]
];
iSimNormalizeRecord[_] := $Failed;


(* ============================================================================ *)
(*  Resolution: explicit -> keychain -> environment -> Failure                  *)
(* ============================================================================ *)

(* iSimCredResolve[auth] returns <|"Email", "Password"|> or a typed Failure.
   `auth` is the (already-evaluated) Authentication option value:

     Automatic                          keychain ($simCredKey), then environment
     <|"Email" -> e, "Password" -> p|>  explicit (tests / one-off)
     SystemCredentialData[<|...|>, ...]  what SystemCredential["key"] evaluates to

   The ServiceConnect-style Environment["var"] / SystemCredential["key"] settings
   evaluate to a string / SystemCredentialData before they reach here, so a bare
   Environment[...] never arrives as such; the environment is consulted under
   Automatic instead. No secret is ever logged or returned outside the result. *)
iSimNoCredFailure[] := (
  Message[QUASimulatorCredential::noCred];
  Failure["NoSimulatorCredential", <|
    "MessageTemplate" :> QUASimulatorCredential::noCred,
    "MessageParameters" -> {}|>]
);

iSimCredResolve[] := iSimCredResolve[Automatic];

iSimCredResolve[Automatic] := Module[{kc},
  kc = iSimCredFromKeychain[];
  If[AssociationQ[kc] && StringQ[kc["Email"]] && StringQ[kc["Password"]],
    Return[<|"Email" -> kc["Email"], "Password" -> kc["Password"]|>]];
  With[{env = iSimCredFromEnv[]},
    If[AssociationQ[env], Return[env]]];
  iSimNoCredFailure[]
];

iSimCredResolve[a_Association] := With[{r = iSimNormalizeRecord[a]},
  If[AssociationQ[r], r, iSimNoCredFailure[]]];

iSimCredResolve[d_SystemCredentialData] := With[{r = iSimNormalizeRecord[First[d]]},
  If[AssociationQ[r], r, iSimNoCredFailure[]]];

iSimCredResolve[_] := iSimNoCredFailure[];


(* ============================================================================ *)
(*  Store / clear / status                                                      *)
(* ============================================================================ *)

iSimCredStore[a_Association] := Module[{rec},
  rec = iSimNormalizeRecord[a];
  If[rec === $Failed,
    Message[QUASimulatorCredential::storeFailed, $simCredKey];
    Return[Failure["StoreFailed", <|
      "MessageTemplate" :> QUASimulatorCredential::storeFailed,
      "MessageParameters" -> {$simCredKey}|>]]];
  (* A credential store that cannot hold secrets (no keychain back end) answers
     with Throw[$Failed], which Enclose does not catch: Catch it here, and require
     the key to be readable afterwards. *)
  Enclose[
    ConfirmAssert[Catch[
      SystemCredential[$simCredKey] = SystemCredentialData[
        <|"Email" -> rec["Email"], "Password" -> rec["Password"]|>, "Password"];
      True] === True];
    ConfirmAssert[Catch[iSimKeyStoredQ[]] === True];
    iSimCredStatus[]
    ,
    (Message[QUASimulatorCredential::storeFailed, $simCredKey];
     Failure["StoreFailed", <|
       "MessageTemplate" :> QUASimulatorCredential::storeFailed,
       "MessageParameters" -> {$simCredKey}|>]) &
  ]
];

iSimCredClear[] := (
  If[iSimKeyStoredQ[], Unset[SystemCredential[$simCredKey]]];
  <|"Key" -> $simCredKey, "Cleared" -> True, "Stored" -> iSimKeyStoredQ[]|>
);

(* Status carries the email and where the credential lives, never the password. *)
iSimCredStatus[] := Module[{kc, env, store, email},
  kc = iSimCredFromKeychain[];
  env = iSimCredFromEnv[];
  Which[
    AssociationQ[kc], (store = "Keychain"; email = kc["Email"]),
    AssociationQ[env], (store = "Environment"; email = env["Email"]),
    True, (store = "None"; email = Missing["NoCredential"])
  ];
  <|
    "Email" -> email,
    "Store" -> store,
    "Stored" -> (store =!= "None"),
    "Key" -> $simCredKey,
    "Backend" -> iSimCredBackendName[]
  |>
];

(* The active SystemCredential backend ("System" keychain, or "EncryptedFile"),
   for display so the user knows where the secret rests. *)
iSimCredBackendName[] := Module[{store},
  store = $SystemCredentialStore;
  If[Head[store] === SystemCredentialStoreObject,
    Lookup[First[store], "Backend", "Unknown"], "Unknown"]
];


(* ============================================================================ *)
(*  Verify: live auth probe (delegates the qm-saas surface to the transport)    *)
(* ============================================================================ *)

(* The actual qm_saas Python (auth + spawn + close) lives in exactly one place,
   the QUAControllerSimulate transport, so this whole file stays free of any
   qm_saas symbol. We resolve credentials here, then hand the probe to the
   shared seam. *)
iSimCredVerify[auth_:Automatic] := Module[{creds, probePy, result, status},
  creds = iSimCredResolve[auth];
  If[FailureQ[creds], Return[creds]];
  probePy = WolframQuantumComputation`QUALink`QUAControllerSimulateImpl`iSaaSAuthProbePython[True];
  result = WolframQuantumComputation`QUALink`QUAControllerSimulateImpl`iSimEvaluatePython[
    probePy, creds];
  status = If[AssociationQ[result], Lookup[result, "status", "Unknown"], "Unknown"];
  If[status === "ok",
    "OK",
    Failure["AuthFailure", <|
      "MessageTemplate" :> "qm-saas authentication or spawn probe failed (`1`).",
      "MessageParameters" -> {If[AssociationQ[result],
        Lookup[result, "detail", status], ToString[result]]},
      "Status" -> status|>]]
];


(* ============================================================================ *)
(*  Public surface                                                              *)
(* ============================================================================ *)

QUASimulatorCredential[] := iSimCredStatus[];

QUASimulatorCredential["Key"] := $simCredKey;

QUASimulatorCredential["Set"] := Module[{res},
  res = AuthenticationDialog[
    {"Email", "Password" -> "" -> "Masked"},
    WindowTitle -> "qm-saas credentials"];
  If[!AssociationQ[res], Return[$Canceled]];
  iSimCredStore[res]
];

QUASimulatorCredential["Verify"] := iSimCredVerify[Automatic];

QUASimulatorCredential["Clear"] := iSimCredClear[];

(* Non-interactive store: discouraged in notebooks because the literal lands in
   the input history. Warn, then store. *)
QUASimulatorCredential[a_Association] := (
  Message[QUASimulatorCredential::plaintextWarn];
  iSimCredStore[a]
);

QUASimulatorCredential[args___] := (
  Message[QUASimulatorCredential::badCall, Defer[QUASimulatorCredential[args]]];
  Failure["BadQUASimulatorCredentialCall", <|
    "MessageTemplate" :> QUASimulatorCredential::badCall,
    "MessageParameters" -> {Defer[QUASimulatorCredential[args]]}|>]
);


End[]; (* `Private` *)

EndPackage[];
