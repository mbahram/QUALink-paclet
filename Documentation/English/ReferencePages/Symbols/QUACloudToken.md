---
Template: Symbol
Name: QUACloudToken
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUACloudToken
Keywords: [QUACloudToken, QUALink, IQCC, cloud, JWT, Arbel, OPX1000, config.toml, tokens, authentication]
SeeAlso: [QUAConnect, QUAExecute, QUAProgram]
RelatedTutorials: [CloudExecutionOnIQCC]
RelatedGuides: [QUALink]
Links: ["[IQCC cloud dashboard](https://cloud.i-qcc.com)"]
---

## Usage

<code>[QUACloudToken]()[]</code> reports the cached IQCC cloud JWTs in the file at ``~/.config/iqcc_cloud/config.toml``, returning an [Association]() with the config path, an existence flag, and a list of per-backend status rows.

<code>[QUACloudToken]()[$backend$]</code> returns one backend's status row, a seven-key [Association]() whose Status field classifies the cached token's state.

<code>[QUACloudToken]()[$backend$ -> $jwt$]</code> writes a fresh JWT under the tokens section for that backend, preserving every other backend already in the file, then returns the new status row.

<code>[QUACloudToken]()["Path"]</code> returns the config-file path as a string.

## Details & Options

- The cache is a TOML file at ``~/.config/iqcc_cloud/config.toml``. Cached JWTs live under its ``[tokens]`` table: a line reading ``[tokens]`` on its own (a TOML section header, the same square-bracket syntax INI files use), followed by one ``backend = "jwt"`` line per backend, such as ``arbel = "eyJ..."``. <code>[QUACloudToken]()</code> reads and writes the same file as the iqcc-cloud CLI, so the two are interchangeable.
- Both the backend name and the JWT are strings: the kernel definitions are `QUACloudToken[backend_String]` and `QUACloudToken[backend_String -> jwt_String]`, so a call passes `"arbel"` and a quoted JWT, never a bare symbol.
- `QUACloudToken[]` returns an [Association]() with keys `"ConfigPath"`, `"ConfigExists"`, and `"Backends"`. `"Backends"` is a list of status rows, or `{}` when the file is absent or holds no tokens.
- A status row is the seven-key [Association]() `<|"Backend", "TokenPresent", "User", "Expires", "ExpiresIn", "Status", "Path"|>`. The same schema is produced by the single-backend call, by each entry of the all-backends `"Backends"` list, and as the return value of a successful install.
- The `"Status"` field is one of `"OK"` (token valid, more than 3 days until expiry), `"ExpiringSoon"` (valid, less than 3 days remaining), `"Expired"` (past its expiry), `"NoToken"` (no ``backend = "jwt"`` line under the ``[tokens]`` table for that backend), or one of three diagnostic codes: `"DecodeError"` (the token does not decode as a JWT payload), `"NoExpiryClaim"` (decoded but the payload has no `"expires"` claim), and `"Unknown"` (an expiry claim present but not numeric).
- The JWT payload is decoded without signature verification: auth is enforced server-side. Only the `"user_id"` and `"expires"` claims are read, to populate `"User"` and `"Expires"` for display.
- Reading the cache shells out to Python through [ExternalEvaluate]() to deserialize the on-disk TOML. When Python is unconfigured or raises, `QUACloudToken::pythonFailed` is issued and the read falls back to an empty token set.
- On install the JWT shape is validated first: three non-empty base64-url parts separated by dots. A malformed token returns `Failure["BadJWT", …]` and the config file is left untouched. On a successful write the file is set to mode `0o600` so the token is not world-readable.
- Calling with the literal string `"Path"` is a special form distinct from looking up a backend named `Path`; it returns the file path itself, suitable for [SystemOpen]().
- When a cached token has passed its expiry, <code>[QUAConnect]()</code> with `"Mode" -> "Cloud"` returns `Failure["CloudTokenExpired", …]`; a structurally valid but server-rejected token yields `Failure["CloudAuthFailure", …]`. A fresh JWT comes from the IQCC dashboard at https://cloud.i-qcc.com.

## Basic Examples

Resolve the config-file path; this neither reads nor writes the file, it just returns the location, the same string that appears under `"Path"` in every status row:

```wl
QUACloudToken["Path"]
```

A malformed token never touches the file: the JWT shape is checked first, and a string that is not three dot-separated parts returns a `Failure` whose `"MessageParameters"` is `{partCount, totalChars}`:

```wl
QUACloudToken["arbel" -> "not-a-real-jwt"]
```

<!-- => Failure["BadJWT", <|"MessageTemplate" :> QUACloudToken::badJWT, "MessageParameters" :> {1, 14}|>] -->

Inspect every cached token; the result is an [Association]() with the config path, an existence flag, and a list of per-backend status rows:

```wl
QUACloudToken[]
```

<!-- => <|"ConfigPath" -> "~/.config/iqcc_cloud/config.toml", "ConfigExists" -> True, "Backends" -> {<|"Backend" -> "arbel", "Status" -> "OK", ...|>, <|"Backend" -> "demo", "Status" -> "ExpiringSoon", ...|>}|> -->

Inspect one backend's status row, the seven-key [Association]() describing the cached token:

```wl
QUACloudToken["arbel"]
```

<!-- => <|"Backend" -> "arbel", "TokenPresent" -> True, "User" -> "u-123", "Expires" -> DateObject[...], "ExpiresIn" -> Quantity[11.2, "Days"], "Status" -> "OK", "Path" -> "~/.config/iqcc_cloud/config.toml"|> -->

## Scope

### The status-row schema

Every status row, whether produced by the single-backend call, by the all-backends `"Backends"` list, or as the return value of a successful install, uses the same seven-key schema. Read one backend's row:

```wl
QUACloudToken["arbel"]
```

<!-- => <|"Backend" -> "arbel", "TokenPresent" -> True, "User" -> "u-123", "Expires" -> DateObject[...], "ExpiresIn" -> Quantity[11.2, "Days"], "Status" -> "OK", "Path" -> "~/.config/iqcc_cloud/config.toml"|> -->

The keys are stable and safe to depend on across all three producers:

```wl
Keys @ QUACloudToken["arbel"]
```

<!-- => {"Backend", "TokenPresent", "User", "Expires", "ExpiresIn", "Status", "Path"} -->

---

A backend with no ``backend = "jwt"`` line under the ``[tokens]`` table returns a row with `"TokenPresent" -> False` and `"Status" -> "NoToken"` rather than a failure, so a missing backend is a normal, inspectable result. Read a backend that is not in the file:

```wl
QUACloudToken["nonexistent-backend"]
```

<!-- => <|"Backend" -> "nonexistent-backend", "TokenPresent" -> False, "User" -> Missing[], "Expires" -> None, "ExpiresIn" -> Missing[], "Status" -> "NoToken", "Path" -> "~/.config/iqcc_cloud/config.toml"|> -->

Its `"Status"` is the sentinel `"NoToken"`:

```wl
QUACloudToken["nonexistent-backend"]["Status"]
```

<!-- => "NoToken" -->

### The "Path" argument

Calling with the literal string `"Path"` is a special form distinct from looking up a backend named `Path`. It reads nothing from disk, it just hands back the location, the string you would pass to [SystemOpen]() to open the file in the front end:

```wl
QUACloudToken["Path"]
```

## Options

## Applications

## Properties and Relations

The `"Status"` field of a status row classifies the cached token's state, driving whether a refresh is needed before a cloud connect. Read it for one backend:

```wl
QUACloudToken["arbel"]["Status"]
```

<!-- => "OK" -->

---

`"ExpiresIn"` is the time remaining until expiry as a [Quantity]() in days, or `Missing[]` when there is no decodable expiry claim:

```wl
QUACloudToken["arbel"]["ExpiresIn"]
```

<!-- => Quantity[13.0, "Days"] -->

---

The all-backends call's `"Backends"` list holds one status row per cached token, the same rows the single-backend call returns:

```wl
#["Status"] & /@ QUACloudToken[]["Backends"]
```

<!-- => {"OK", "ExpiringSoon"} -->

## Possible Issues

### Malformed JWT shape

`QUACloudToken::badJWT` fires and a `Failure["BadJWT", …]` is returned, leaving the config file untouched, when the JWT is not three non-empty base64-url parts separated by dots; the failure's `"MessageParameters"` is `{partCount, totalChars}`. A three-character string is one part:

```wl
QUACloudToken["arbel" -> "abc"]
```

<!-- => Failure["BadJWT", <|"MessageTemplate" :> QUACloudToken::badJWT, "MessageParameters" :> {1, 3}|>] -->

### Config-file write error

`QUACloudToken::writeFailed` fires and a `Failure["WriteFailed", …]` is returned, with the unwritable path in `"MessageParameters"` and any existing file left untouched, when the JWT passes the shape check but the write to the config file fails (permission denied, full disk, or an uncreatable parent directory). Point the cache at an unwritable path and install a structurally valid JWT:

```wl
Block[{WolframQuantumComputation`QUALink`CloudToken`$iqccConfigPath = "/nonexistent-root/iqcc/config.toml"},
  QUACloudToken["arbel" -> "aaa.bbb.ccc"]]
```

<!-- => Failure["WriteFailed", <|"MessageTemplate" :> QUACloudToken::writeFailed, "MessageParameters" :> {"/nonexistent-root/iqcc/config.toml"}|>] (QUACloudToken::writeFailed issued) -->

### Unrecognized call shape

`QUACloudToken::badCall` fires and a `Failure["BadQUACloudTokenCall", …]` is returned, whose `"MessageParameters"` echoes the offending call back via [Defer]() so the diagnostic shows the literal invocation, when the arguments fall outside the four supported forms:

```wl
QUACloudToken[1, 2, 3]
```

<!-- => Failure["BadQUACloudTokenCall", <|"MessageTemplate" :> QUACloudToken::badCall, "MessageParameters" :> {Defer[QUACloudToken[1, 2, 3]]}|>] -->

### External Python evaluation failed

`QUACloudToken::pythonFailed` fires when reading the cache shells out to Python and that call raises or returns `$Failed`; it is a warning that names the offending cache path, after which the read falls back to an empty token set, so `QUACloudToken[]` reports an empty `"Backends"` list and `QUACloudToken[backend]` returns a `"NoToken"` row. Bind Python with `ConfigureExternalEvaluator["Python"]` and inspect the cache:

```wl
#| eval: false
QUACloudToken[]
```

<!-- => <|"ConfigPath" -> "~/.config/iqcc_cloud/config.toml", "ConfigExists" -> True, "Backends" -> {}|> (QUACloudToken::pythonFailed issued) -->

## Neat Examples
