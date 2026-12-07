---
Template: Symbol
Name: QUASimulatorCredential
Context: WolframQuantumComputation`QUALink`
Paclet: WolframQuantumComputation/QUALink
URI: WolframQuantumComputation/QUALink/ref/QUASimulatorCredential
Keywords: [QUASimulatorCredential, QUALink, qm-saas, qm_saas, cloud, simulator, pulse, credential, keychain, SystemCredential, authentication, password]
SeeAlso: [QUAConnect, QUAControllerSimulate, QUACloudToken]
RelatedGuides: [QUALink]
Links: ["[OPX Simulator Cloud Access](https://docs.quantum-machines.co/latest/docs/Guides/qm_saas_guide/)"]
---

## Usage

<code>[QUASimulatorCredential]()[]</code> reports the stored qm-saas cloud-simulator credential as an [Association]() with the email on file, the store back end, and a presence flag, without ever revealing the password.

<code>[QUASimulatorCredential]()["Set"]</code> opens a masked [AuthenticationDialog]() and stores the email and password in the operating-system keychain via [SystemCredential](), returning the status row.

<code>[QUASimulatorCredential]()["Verify"]</code> runs a live qm-saas authentication probe, returning `"OK"` or a [Failure]().

<code>[QUASimulatorCredential]()["Clear"]</code> removes the stored credential and returns a status row.

<code>[QUASimulatorCredential]()["Key"]</code> returns the keychain key name as a string.

<code>[QUASimulatorCredential]()[<|"Email" -> $email$, "Password" -> $password$|>]</code> stores the credential non-interactively from an explicit association.

## Details & Options

- `QUASimulatorCredential` manages the standing email-and-password login for the Quantum Machines `qm-saas` cloud pulse simulator. It is the credential half of the Simulator connection mode: a handle opened with `QUAConnect["Mode" -> "Simulator"]` resolves its login through this symbol.
- The qm-saas credential is kept **separate** from the IQCC/Arbel cloud token that <code>[QUACloudToken]()</code> manages. That one is a short-lived JWT for the real QPU; this one is a long-lived login for the cloud simulator. The two never share a store.
- The secret lives in the operating-system keychain (Apple Keychain on macOS, the Windows Credential Manager, or a wallet on Linux) through [SystemCredential](), an Experimental function; where no keychain exists it falls back to an encrypted file. The record is a `SystemCredentialData[<|"Email" -> …, "Password" -> …|>, "Password"]` with the password field marked secret.
- `QUASimulatorCredential["Set"]` captures the credential through a masked [AuthenticationDialog](), so the password never enters the notebook input history. Use it both to register a new login and to rotate a changed password; the new value overwrites the old keychain record.
- `QUASimulatorCredential[]` returns a status [Association]() with keys `"Email"`, `"Store"` (one of `"Keychain"`, `"Environment"`, or `"None"`), `"Stored"`, `"Key"`, and `"Backend"`. The password is never among them.
- `"Backend"` names the active [SystemCredential]() back end: `"System"` for the macOS Keychain or the Windows Credential Manager, `"EncryptedFile"` on Linux or whenever [$SystemCredentialStore]() selects it. The outputs on this page were recorded against a temporary `"EncryptedFile"` store with a placeholder login.
- When `QUAConnect["Mode" -> "Simulator"]` resolves a credential, it consults, in order: an explicit `"Authentication" -> <|"Email" -> …, "Password" -> …|>` option, then the keychain, then the `QM_SAAS_EMAIL` and `QM_SAAS_PASSWORD` environment variables, and otherwise returns `Failure["NoSimulatorCredential", …]`. The environment fallback is the path for a headless or continuous-integration run.
- `QUASimulatorCredential["Verify"]` resolves the credential, spawns one qm-saas simulator instance, and closes it immediately, so it both checks the login and confirms the `qm_saas` package and network are reachable. It returns `"OK"` or a typed [Failure]().
- The non-interactive association form writes the same keychain record as `"Set"` but takes the password from a literal argument, which lands in the notebook input history; it issues `QUASimulatorCredential::plaintextWarn` and should be reserved for scripts. Prefer `"Set"` in a notebook.
- Most examples on this page are marked non-evaluatable: setting, verifying, or reading a credential touches the keychain, a dialog, or the qm-saas network, so the cells show the real calling forms with their results recorded in comments rather than run at build time.

## Basic Examples

Resolve the keychain key under which the credential is stored; this reads nothing and writes nothing, it just returns the namespaced key string:

```wl
QUASimulatorCredential["Key"]
```

Inspect the stored credential; the result is an [Association]() carrying the email and where the secret rests, never the password:

```wl
#| eval: false
QUASimulatorCredential[]
```

```wl
#| file: artifacts/simcred_status.wxf
#| style: Output
```

Confirm the login against the live service; a successful probe spawns and immediately closes one simulator instance:

```wl
#| eval: false
QUASimulatorCredential["Verify"]
```

```wl
#| file: artifacts/simcred_verify.wxf
#| style: Output
```

<!-- => "OK" -->

## Scope

### Setting and rotating the credential

`QUASimulatorCredential["Set"]` opens a masked dialog and writes the email and password to the keychain, returning the status row. The same call rotates a changed password, overwriting the stored record:

```wl
#| eval: false
QUASimulatorCredential["Set"]
```

```wl
#| file: artifacts/simcred_set.wxf
#| style: Output
```

---

`QUASimulatorCredential["Clear"]` removes the stored credential and reports that the key is gone:

```wl
#| eval: false
QUASimulatorCredential["Clear"]
```

```wl
#| file: artifacts/simcred_clear.wxf
#| style: Output
```

### The status row

`QUASimulatorCredential[]` returns the same status [Association]() whether the credential lives in the keychain, in the environment, or nowhere. When nothing is stored, `"Store"` is `"None"` and `"Email"` is a `Missing`:

```wl
#| eval: false
QUASimulatorCredential[]
```

```wl
#| file: artifacts/simcred_status_none.wxf
#| style: Output
```

The keys are stable and never include the password:

```wl
#| eval: false
Keys @ QUASimulatorCredential[]
```

```wl
#| file: artifacts/simcred_keys.wxf
#| style: Output
```

## Options

## Applications

### Connecting to the cloud simulator

With a credential on file, opening a Simulator-mode connection takes no password argument; the login is resolved from the keychain (or the environment), and the handle is ready to drive <code>[QUAControllerSimulate]()</code>:

```wl
#| eval: false
conn = QUAConnect["Mode" -> "Simulator"]
```

```wl
#| file: artifacts/simcred_conn.wxf
#| style: Output
```

<!-- => QUAConnect[<|"Mode" -> "Simulator", "Connected" -> True, ...|>] -->

## Properties and Relations

The credential resolved here is what <code>[QUAConnect]()</code> consumes in Simulator mode. A handle opened with no explicit `"Authentication"` falls back to the stored credential:

```wl
#| eval: false
QUAConnect["Mode" -> "Simulator"]["Mode"]
```

```wl
#| file: artifacts/simcred_connmode.wxf
#| style: Output
```

<!-- => "Simulator" -->

---

The keychain key is fixed and namespaced so it cannot collide with another application's secrets:

```wl
QUASimulatorCredential["Key"]
```

## Possible Issues

### No credential found

`QUASimulatorCredential::noCred` fires and a `Failure["NoSimulatorCredential", …]` is returned when a credential is resolved (for instance by `QUAConnect["Mode" -> "Simulator"]`) but none is found in the keychain or the environment. Set one with `QUASimulatorCredential["Set"]`:

```wl
#| eval: false
QUAConnect["Mode" -> "Simulator"]
```

```wl
#| file: artifacts/simcred_nocred.msg1.wxf
#| style: Message
```

```wl
#| file: artifacts/simcred_nocred.wxf
#| style: Output
```

<!-- => Failure["NoSimulatorCredential", <|"MessageTemplate" :> QUASimulatorCredential::noCred, ...|>] -->

### Storing from a literal argument

`QUASimulatorCredential::plaintextWarn` is a warning issued when the credential is set from a literal association rather than the masked dialog, because the password lands in the notebook input history. The store still succeeds; prefer `QUASimulatorCredential["Set"]`:

```wl
#| eval: false
QUASimulatorCredential[<|"Email" -> "you@example.com", "Password" -> "secret"|>]
```

```wl
#| file: artifacts/simcred_plaintext.msg1.wxf
#| style: Message
```

```wl
#| file: artifacts/simcred_plaintext.wxf
#| style: Output
```

### Secure storage write failed

`QUASimulatorCredential::storeFailed` fires and a `Failure["StoreFailed", …]` is returned when the email and password cannot be written to secure storage, for example when no keychain back end is available and the encrypted-file fallback cannot be created:

```wl
#| eval: false
QUASimulatorCredential[<|"Email" -> "you@example.com", "Password" -> "secret"|>]
```

```wl
#| file: artifacts/simcred_storefailed.msg1.wxf
#| style: Message
```

```wl
#| file: artifacts/simcred_storefailed.msg2.wxf
#| style: Message
```

```wl
#| file: artifacts/simcred_storefailed.wxf
#| style: Output
```

### Unrecognized call shape

`QUASimulatorCredential::badCall` fires and a `Failure["BadQUASimulatorCredentialCall", …]` is returned, whose `"MessageParameters"` echoes the offending call back via [Defer](), when the arguments fall outside the supported forms:

```wl
QUASimulatorCredential["NoSuchSubcommand", 1, 2]
```

<!-- => Failure["BadQUASimulatorCredentialCall", <|"MessageTemplate" :> QUASimulatorCredential::badCall, "MessageParameters" :> {Defer[QUASimulatorCredential["NoSuchSubcommand", 1, 2]]}|>] -->

## Neat Examples
