(* ::Package:: *)

(* WolframQuantumComputation`QUALink`CloudToken -- view / refresh the IQCC cloud JWT from WL.

   The IQCC cloud auth is a JWT cached at ~/.config/iqcc_cloud/config.toml
   under the [tokens] section, e.g.

       [tokens]
       arbel = "eyJ..."

   Tokens are typically short-lived (~14 days on Arbel). When a token
   expires, `QUAConnect[..., "Mode" -> "Cloud", ...]` returns a typed
   `Failure["CloudAuthFailure", ...]`. The user has three ways to refresh:

     1. Direct from WL  :  QUACloudToken["arbel" -> "<paste fresh JWT>"]
     2. Edit the file   :  open the path returned by QUACloudToken["Path"]
                           and replace the token under [tokens]
     3. iqcc-cloud CLI  :  if the binary works in the user's Python
                           (currently broken in some venvs due to
                           typer/click incompatibilities)

   The fresh JWT comes from the IQCC dashboard at https://cloud.i-qcc.com.

   QUACloudToken[] / QUACloudToken[backend] inspects the cached tokens
   and decodes their `expires` claim so the user can see at a glance
   which backends are still valid and which need refreshing. *)

BeginPackage["WolframQuantumComputation`QUALink`CloudToken`", {"WolframQuantumComputation`QUALink`"}];

(* Forward declarations -- see CLAUDE.md "Submodule context layout". *)
{
  $iqccConfigPath,
  iDecodeJwtPayload, iReadAllTokens, iWriteToken,
  iStatusRow, iStatusRowMissing
};

Begin["`Private`"];

(* ============================================================================ *)
(* Messages                                                                     *)
(* ============================================================================ *)

QUACloudToken::badJWT =
  "expected a JWT with three non-empty dot-separated base64 parts; \
got `1` parts (`2` chars total).";

QUACloudToken::writeFailed =
  "could not write token to `1`. Check directory permissions or edit \
the file manually.";

QUACloudToken::badCall =
  "expects one of QUACloudToken[], QUACloudToken[\"backend\"], \
QUACloudToken[\"backend\" -> \"jwt\"], or QUACloudToken[\"Path\"]; got `1`.";

QUACloudToken::pythonFailed =
  "external Python evaluation failed when reading the token cache at `1`. \
Is Python configured? Try ConfigureExternalEvaluator[\"Python\"].";


$iqccConfigPath = FileNameJoin[
  {$HomeDirectory, ".config", "iqcc_cloud", "config.toml"}];


(* \[HorizontalLine]\[HorizontalLine] JWT payload decode (no signature verification -- we only read the
       `expires` and `user_id` claims to display the user; auth is enforced
       server-side). \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)

iDecodeJwtPayload[token_String] := Module[{r},
  r = Check[ExternalEvaluate["Python", "
import base64, json
tok = " <> ToString[token, InputForm] <> "
parts = tok.split('.')
if len(parts) != 3:
    raise ValueError('not a JWT: expected 3 dot-separated parts, got ' + str(len(parts)))
pad = parts[1] + '=' * (-len(parts[1]) % 4)
json.loads(base64.urlsafe_b64decode(pad))
"], $Failed];
  If[AssociationQ[r], KeyMap[ToString, r], Missing["JWTDecode", r]]
];


(* \[HorizontalLine]\[HorizontalLine] Read the [tokens] section of config.toml. \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)

iReadAllTokens[] := Module[{r},
  If[!FileExistsQ[$iqccConfigPath], Return[<||>]];
  r = Check[ExternalEvaluate["Python", "
import os
path = " <> ToString[$iqccConfigPath, InputForm] <> "
try:
    import tomllib  # py3.11+
    with open(path, 'rb') as f:
        data = tomllib.load(f)
except Exception:
    import toml
    data = toml.load(path)
dict(data.get('tokens', {}))
"], $Failed];
  Which[
    r === $Failed,
      Message[QUACloudToken::pythonFailed, $iqccConfigPath]; <||>,
    AssociationQ[r],
      KeyMap[ToString, r],
    True,
      <||>
  ]
];


(* \[HorizontalLine]\[HorizontalLine] Write a token to config.toml under [tokens], preserving all other
       sections and existing backend entries. Creates the directory with
       0o700 / file with 0o600 so the token isn't world-readable. \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)

iWriteToken[backend_String, jwt_String] := Module[{r},
  r = Check[ExternalEvaluate["Python", "
import os
path = " <> ToString[$iqccConfigPath, InputForm] <> "
backend = " <> ToString[backend, InputForm] <> "
jwt = " <> ToString[jwt, InputForm] <> "
dirpath = os.path.dirname(path)
if not os.path.exists(dirpath):
    os.makedirs(dirpath, mode=0o700, exist_ok=True)
data = {}
if os.path.exists(path):
    try:
        try:
            import tomllib
            with open(path, 'rb') as f:
                data = tomllib.load(f)
        except Exception:
            import toml
            data = toml.load(path)
    except Exception:
        data = {}
tokens = data.get('tokens', {}) or {}
tokens[backend] = jwt
data['tokens'] = tokens
import toml as _tw
with open(path, 'w') as f:
    _tw.dump(data, f)
try:
    os.chmod(path, 0o600)
except Exception:
    pass
True
"], $Failed];
  r === True
];


(* \[HorizontalLine]\[HorizontalLine] Status row for one (backend, token) pair. Returns an Association
       with TokenPresent / User / Expires / ExpiresIn / Status fields the
       UI uses to render the table. \[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine]\[HorizontalLine] *)

iStatusRow[backend_String, token_String] := Module[
  {payload, expiresUnix, expDate, secsLeft, status},
  payload = iDecodeJwtPayload[token];
  expiresUnix = If[AssociationQ[payload], Lookup[payload, "expires", None], None];
  expDate = If[NumericQ[expiresUnix],
    FromUnixTime[N[expiresUnix]],
    None];
  secsLeft = If[Head[expDate] === DateObject,
    QuantityMagnitude[UnitConvert[expDate - Now, "Seconds"]],
    None];
  status = Which[
    !AssociationQ[payload], "DecodeError",
    !NumericQ[expiresUnix],  "NoExpiryClaim",
    !NumericQ[secsLeft],      "Unknown",
    secsLeft < 0,             "Expired",
    secsLeft < 3 * 86400,     "ExpiringSoon",
    True,                     "OK"
  ];
  <|
    "Backend"      -> backend,
    "TokenPresent" -> True,
    "User"         -> If[AssociationQ[payload],
                         Lookup[payload, "user_id", Missing[]], Missing[]],
    "Expires"      -> expDate,
    "ExpiresIn"    -> If[NumericQ[secsLeft],
                         Quantity[secsLeft / 86400., "Days"], Missing[]],
    "Status"       -> status,
    "Path"         -> $iqccConfigPath
  |>
];

iStatusRowMissing[backend_String] := <|
  "Backend"      -> backend,
  "TokenPresent" -> False,
  "User"         -> Missing[],
  "Expires"      -> None,
  "ExpiresIn"    -> Missing[],
  "Status"       -> "NoToken",
  "Path"         -> $iqccConfigPath
|>;


(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)
(*  Public surface                                                            *)
(* \:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550\:2550 *)

QUACloudToken[] := Module[{tokens = iReadAllTokens[]},
  If[Length[tokens] == 0,
    <|
      "ConfigPath" -> $iqccConfigPath,
      "ConfigExists" -> FileExistsQ[$iqccConfigPath],
      "Backends" -> {}
    |>
  ,
    <|
      "ConfigPath" -> $iqccConfigPath,
      "ConfigExists" -> True,
      "Backends" -> KeyValueMap[iStatusRow, tokens]
    |>
  ]
];

QUACloudToken[backend_String] := Module[{tokens = iReadAllTokens[], tok},
  tok = Lookup[tokens, backend, None];
  If[tok === None,
    iStatusRowMissing[backend],
    iStatusRow[backend, tok]]
];

QUACloudToken["Path"] := $iqccConfigPath;

QUACloudToken[backend_String -> jwt_String] := Module[{parts, ok, status},
  (* JWT shape: three dot-separated, non-empty base64url parts. *)
  parts = StringSplit[jwt, "."];
  If[Length[parts] =!= 3 || !AllTrue[parts, StringLength[#] > 0 &],
    Message[QUACloudToken::badJWT, Length[parts], StringLength[jwt]];
    Return[Failure["BadJWT", <|
      "MessageTemplate" :> QUACloudToken::badJWT,
      "MessageParameters" -> {Length[parts], StringLength[jwt]}
    |>]]
  ];
  ok = iWriteToken[backend, jwt];
  If[!TrueQ[ok],
    Message[QUACloudToken::writeFailed, $iqccConfigPath];
    Return[Failure["WriteFailed", <|
      "MessageTemplate" :> QUACloudToken::writeFailed,
      (* Snapshot the path by value: $iqccConfigPath is a Block-able global,
         so a delayed (:>) parameter would re-resolve to whatever the symbol
         holds at display time (a different path, or the user's real cache),
         making the Failure an unfaithful record. *)
      "MessageParameters" -> {$iqccConfigPath}
    |>]]
  ];
  status = iStatusRow[backend, jwt];
  status
];

(* Fallback for unrecognized shapes -- return clear failure. *)
QUACloudToken[args___] := (
  Message[QUACloudToken::badCall, Defer[QUACloudToken[args]]];
  Failure["BadQUACloudTokenCall", <|
    "MessageTemplate" :> QUACloudToken::badCall,
    "MessageParameters" -> {Defer[QUACloudToken[args]]}
  |>]
);


End[]; (* `Private` *)

EndPackage[];
