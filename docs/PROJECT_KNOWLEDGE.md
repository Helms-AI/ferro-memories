# Scoped reads and evidence

FerroMemories supports the injected transport of [`project-knowledge@0.1`, revision `0.1.0`](https://harness-spi.helms.ai/v0.1/contracts/project-knowledge@0.1/0.1.0/contract.json). This experimental provider exposes `describe`, `lookup` and `expand`. The personal CLI and MCP remain separate. A personal repository hint or a copied card cannot authorize a shared read.

## Host responsibilities

1. Configure a `KnowledgeProvider` with the bound provider ID and the namespaced dimension and kind IDs this installation supports. The provider advertises these public identifiers and its read permission. It never advertises individual records, sources or grants.
2. Publish a read-only `KnowledgeLedger` view with a nonzero `snapshot` from the authoritative source. Advance that snapshot whenever eligibility, content or evidence changes, including deletion, withdrawal and replacement. Bind each observation explicitly to its source, vault, revision, full dimension set and stable reference. Local atom IDs may collide. References are unique within the binding and cannot be reassigned.
3. Implement `KnowledgeAuthority.resolve` using the authenticated host session and actual operation. Resolve the opaque reference against current permissions, the trusted clock and the current source snapshot. Return `online = false` on any uncertainty. Never construct this answer from a request, transcript or cached authorization. The host validates external parameters against the linked contract and normalizes UTC timestamps to whole-second `YYYY-MM-DDTHH:MM:SSZ` form before injection.
4. Invoke `read_knowledge(mut host, provider, view, request)`. Forward only `payload` on success, or only `error_code` on failure. Check the live binding and authority again at any further asynchronous delivery boundary. The host owns persistence, source refresh, and atomic publication of views. The provider has no database, network client, learning callback or outbound queue.

The request can narrow permitted sources. Every dimension must match exactly across request, grant and record. Unknown and duplicate dimensions fail closed, even optional ones. Installation, account, repository, room and mission identifiers are ordinary contributed dimensions. The host decides which are mandatory for the operation. Only team and ecosystem records from allowed vaults are eligible. Old or offline authorization, changed snapshots and missing grants yield `PERMISSION_DENIED` without metadata. A hidden record is indistinguishable from a missing one within an authorized lookup.

## Payloads and budgets

The typed adapter accepts `briefing`, `search`, `why` and `fix` as local aliases for `lookup`, and `get` for `expand`. They all use the same resolution path. Only the three contract operations appear in discovery. Every read mode is non-learning. Lookup ranks only eligible matches and omits bodies. Only the internal read_knowledge API can return a body as the card's `summary` field after fresh authorization. The published schema does not include a separate body field. This implementation conservatively limits each summary to 2,048 UTF-8 bytes. Oversized cards are omitted whole.

The budget covers the exact compact JSON result including escaped strings, citations and the outcome. Transport metadata and the local token count stay outside that result. `utf8-byte` counts bytes as specified in the TCK. `ferro/lexical-v1` counts each ASCII alphanumeric run as one token and every other Unicode scalar, including spaces, separately. It is a deterministic local tokenizer. Callers must select an agreed tokenizer. A 150-token briefing may omit even one card under the byte tokenizer. A budget too small for the result envelope returns `INVALID_PARAMS`.

## Evidence and rollback

`record_observation` deduplicates exact retries by binding and request ID, rejects conflicting reuse and retains competing claims. Contribute a namespaced kind via `ClaimOrigin.kind` or a relationship via `relate_claims`. Neither requires a new case in the personal atom enum.

| Transition | Evidence required |
| --- | --- |
| Observed → proposed | Current anchored source |
| Proposed → reproduced | Failure conditions and a failing receipt matching the check and revision |
| Reproduced → verified | A passing receipt for the same check and revision with a distinct evidence reference |
| Verified → reviewed | A different reviewer, same revision and a separate review reference |
| Reviewed → adopted | Explicit adoption |
| Active → superseded or withdrawn | Existing distinct replacement in the same binding, or explicit withdrawal |

Only an authenticated evidence adapter may supply receipts and review identity. CODEOWNERS, confidence, repeated recall, transcript labels and a subsequent green command never establish review. Source edits and renames mark a claim drifted, preserving both the original anchor and the new path. Deletion, supersession and withdrawal remove it from future reads. Unknown anchors remain unknown.

`legacy_observation` projects a personal atom as an unbound observation without rewriting its original data. Dropping the projection leaves the personal store intact. On macOS the optional SQLite `episodes.check_evidence` column preserves new checks. Old rows with only a boolean cannot certify a fix. Older readers can still use the original columns. Linux accepts independent receipts during ingestion and treats stored booleans conservatively on replay. The Windows transcript watcher records observations only.

## Reproduce with synthetic fixtures

Run `ferro check --json .`, `ferro test .`, and `node .rules/sync.mjs --check`. The tests in `tests/knowledge_tests.ferro` exercise the required [published conformance vectors](https://harness-spi.helms.ai/v0.1/contracts/project-knowledge@0.1/0.1.0/tck.json) and additional authorization boundaries. `tests/evidence_tests.ferro` covers lifecycle, retries, rollback and extension kinds. Run `sh scripts/verify-crossplatform-ci.sh` with the released compiler selected through `FERRO_BIN` and the local plugger lock configured for the target builds.

## Reviewing a recurring finding for Rulebook

Use `preview_graduation(host, policy, ledger, anchor)` with the intended project,
binding, canonical rule name, and incident threshold (minimum two). Supply a
fresh authorized ledger and an anchor claim reference. The shared path only
considers current team findings with matching access dimensions, vault, check,
failure condition, kind and proposed summary. Each incident needs a distinct
artifact and distinct failed and passing receipts for its revision. Personal
notes, pinning, repeated recall, stale findings and inaccessible claims cannot
meet the threshold. Hidden evidence does not appear in exclusion diagnostics.

A ready `RuleChange` contains the proposed body, authorized evidence links,
previous body, target revision, affected scopes, effective policy change and
exact diff. An insufficient result exposes the eligible links and required
threshold. Conflicts block application. Discarding a preview has no side
effects. The separate manual macOS draft exporter now refuses to replace an
existing file and never supplies approval for this path.

The authenticated host implements `GraduationAuthority` through Rulebook's
supported operations. It owns identity, the project root, authorization and
the durable mutation ledger.

- `allows` checks current source and evidence access in that project.
  `inspect` performs read-only target inspection and impact simulation.
  Mark unavailable if any operation, revision or permission is unknown.
  This adapter supports project-scoped on-demand rules only. Report a conflict
  for protected rules, other modes, unmanaged metadata or an existing empty
  rule that would be indistinguishable from an absent target.
- Ask the operator to review the entire diff. Keep the authenticated decision
  local. On `apply_graduation`, provide the latest ledger. Verify the operator
  and exact diff, including the ledger snapshot and target revision.
- `apply_once` must serialize updates, recheck both revisions, source access
  and the approval at the write boundary, and persist one receipt per decision.
  Map `RuleMutation` to project `rules_upsert` with name, mode, body and sync,
  or `rules_remove` with name and sync for undo of a new rule. Never force.
  Reconcile an uncertain outcome by receipt before retry. A bare write without
  these guarantees is unsupported. Keep writes disabled without this adapter.
- For rollback, `committed_revision` retrieves the authenticated outcome for
  the original exact change. Use `preview_rollback` to inspect the inverse,
  then `rollback_graduation` with a separate human decision. An intervening
  edit stops the rollback.

The disposable authority in `tests/graduation_tests.ferro` exercises these
boundaries without changing a live repository or synchronizing user rules.

## Installing the injected reader

`FerroScopedKnowledge` is a separately selectable SwiftPM dynamic library for
macOS 14 and later, with Foundation as its only import. Building the library
does not link the desktop, CLI, MCP server, a database or a consumer SDK.
Build from the verified source distribution with the same Swift toolchain as
the installing host.

```sh
swift build --package-path hosts/macos-swiftui -c release --product FerroScopedKnowledge
swift test --package-path hosts/macos-swiftui --filter ScopedKnowledgeTests
```

For installation, select the library product in `hosts/macos-swiftui` at the
exact approved release and embed it with the provider component. The public
`ScopedReader` metadata identifies version `0.2.0` (unreleased), transport
`injected`, experimental `project-knowledge@0.1` revision `0.1.0`, and exactly
`describe`, `lookup`, `expand`. The schema digest is
`6aca2f35f26df2c6a005332266a88d27a58d7585a81c6e977ac52ef211caba0a`.
Neither the schema digest nor a local build verifies the publisher. The
installation authority must verify the actual release, its signer, capabilities,
selection and the installation receipt. Never promote a development checkout
to an approved release.

1. Create one `ScopedReader` per verified provider ID, binding ID and nonzero
   installation generation. Supply the public dimension and kind names and an
   authenticated `SummaryAuthority`. For a provider-owned Ferro ledger use
   `InjectedLedger` and bind the following callbacks in the host session.
2. `resolve` checks the selected installation, required policy stages, operation
   permission, room membership where applicable and current revocation. Return
   a trusted `ReadLease` with UTC time and immutable ledger snapshot. Construct
   its `ReadScope` from the authenticated authority. Never echo request data.
3. `load` receives the operation, canonical payload bytes and required snapshot.
   Translate these to a `KnowledgeRequest` at the local provider boundary and
   invoke `read_shared_summary` against that exact ledger. Return `LedgerResult`
   with its actual snapshot and compact result bytes. Throw a `ReadFailure`
   without private data on any error. Do not use personal recall or
   `read_knowledge` for this callback. Only a visible peer connected by
   `ferro-memories/disputes` makes a shared result conflicting. Expansion
   returns the authorized summary and never substitutes the atom body.
4. `validate` checks the exact returned card, provenance and evidence against
   the currently authorized source, including vault isolation and withdrawal.
   Increment the snapshot on every source or permission change. Call
   `disconnect()` on replacement or disable, retire the installation generation
   and create a new reader on reconnection. The host rechecks access again at
   any subsequent asynchronous delivery.
5. Invoke `try await reader.read(operation, payload: payload)` on the main actor.
   The payload contains only the operation parameters, encoded as compact
   sorted-key JSON with unescaped slashes. Supply `{}` for discovery. Use
   `utf8-byte` for exact serialized result budgets, including JSON escapes and
   citations. Supported modes are read, preview, explain and replay. The
   library has no write, fallback, installation or credential-loading path.

The host supplies the callbacks and local projection. This product does not
provide a network service or open a personal vault. Native provider tests cover
the Ferro projection separately. Swift tests use disposable in-process sources
and the SHA-256-pinned [wire checks](https://harness-spi.helms.ai/v0.1/contracts/project-knowledge@0.1/0.1.0/tck.json)
and [behavior cases](https://harness-spi.helms.ai/v0.1/tck/project-knowledge/1.0.0/behavior.json)
in the test-only Vectors directory. All 22 required wire checks apply. The
eight optional mutation cases exercise refusal because the reader advertises
no mutation capabilities. All 37 behavior cases run, including cancellation,
missing stages, conflicts and the 325-byte exact-fit example. These tests do
not establish a signed installation or a live external session.

## Workshop worker

**Activation is blocked.** The injected provider declares `ferro-memories`
as its owner. The [Workshop SDK](https://github.com/Helms-AI/workshop-sdk/blob/0.10.31/packages/workshop-manifest/Sources/WorkshopManifest/Declaration.swift)
requires a qualified plugin ID containing a dot. This distribution has no
approved Workshop plugin ID. The packaged worker reports the current owner
with unavailable discovery and negative probe health. It rejects reads, and
the public completion initializer refuses to open a session. Pin the approved
plugin ID in `KnowledgeWorker.installed` for both components before qualifying
a release. Never infer it from a desktop bundle, request or offer. The tests
exercise a distinct disposable owner inside the test target only.

The optional macOS 14+ product `ferro-memories-knowledge` accepts one Workshop
invocation on stdin. It can describe this offer and request independent
completion of a scoped read. It cannot read a ledger, a personal vault or a
credential. The personal app, CLI and MCP server do not install or invoke it.

### Packaging the offer

Build the worker and the authenticated component's library separately from
the same reviewed revision.

```sh
swift build --package-path hosts/macos-swiftui -c release --product ferro-memories-knowledge
swift build --package-path hosts/macos-swiftui -c release --product FerroScopedKnowledge
```

Package the executable as `bin/ferro-memories-knowledge` and include the
[opt-in declaration](../hosts/macos-swiftui/Workshop/Resources/knowledge-handoff.json)
at `Resources/knowledge-handoff.json` in the reviewed artifact. Both files
must be covered by release verification. The declaration contains only the
handoff schema and the offer ID. Removing it cannot enable direct reads from
this worker. The library belongs in the separate authenticated component.

| Offer field | Provider declaration |
| --- | --- |
| Offer ID and SPI response provider | `ferro-memories` |
| Transport | `exec` |
| Contract | `project-knowledge@0.1` revision `0.1.0`, with the schema digest above |
| Operations | `describe`, `lookup`, `expand` |
| Required features | `describe`, `lookup`, `expand` |
| Contribution | `ferro-memories/retrieval` |
| Required dimensions | `host/installation`, `host/project`, `host/account`, `host/target`, `host/revision` |
| Other supported dimensions | `host/organization`, `host/repository`, `host/worktree`, `host/mission`, `host/assignment`, `bus/room` |
| Summary kinds | `ferro-memories/decision`, `ferro-memories/fix`, `ferro-memories/finding` |

The host checks the contribution owner against the verified plugin identity.
Use that owner in `scope.providerId` and in the independent ledger lease.
The offer ID selects the executable in the opt-in declaration and identifies
the SPI response. The contribution ID names the retrieval capability.

Resolve each required dimension independently for the selected project and
principal. Each must occur once, be mandatory and match the current lease.
The value of `host/revision` must equal `scope.revision`. Every additional
dimension must be supported and match the lease exactly.
Require a distinct approved action and artifact-bound permission for each
operation. Discovery metadata alone grants no access.

### Lifecycle probes

For both `handshake` and `health`, send a single `workshop-lifecycle-probe@1`
challenge with a UUID `nonce`, the `phase` and a lowercase SHA-256
`artifactDigest`. No other fields are accepted. The worker echoes the
challenge values and supplies its own plugin ID, version, offer, ordered
operations and local health result. Health requires a qualified identity
and a successful direct discovery round trip through this worker. The
digest correlates a challenge.
The host independently verifies the archive, executable and signature and
compares the complete response with the reviewed release. A successful
probe cannot establish a live source connection or issue a grant.

### Invocation and completion

1. Send one UTF-8 `workshop-worker@1` object of at most 65,536 bytes, then
   close stdin. The object contains `schema`, a UUID `id`, `operation`
   with `contract`, `version` and `name`, and a `text` string containing the
   [SPI 0.2 request](https://github.com/Helms-AI/workshop-sdk/blob/0.10.31/packages/spi-kernel/Sources/SPIKernel/SpiKernel.swift).
   Include the exact contract and operation in both layers. Use an opaque
   reference for the SPI ID. Malformed input, unsupported operations and
   inconsistent identity fail with exit 64 and no reply.
2. Check successful exit and match the outer schema, UUID and operation.
   For `describe`, send empty parameters. The reply text is a direct SPI
   success with the public catalog. For `lookup` and `expand`, the worker
   checks the offer, scope shape, expiry, selection, tokenizer and budget.
   The only successful reply text is a control object such as
   `{"schema":"workshop-knowledge-handoff@1","id":"spi-7"}`. Match the
   original **inner** ID. Never let this message select a source, override
   a query or supply authorization.
3. In a separately authenticated provider session, construct
   `WorkshopKnowledgeSession(binding:generation:ledger:)` with the verified
   binding, current installation generation and the `InjectedLedger`
   callbacks described above. Keep the original SPI request bytes and
   protected scope with the authorized invocation. Recheck the active
   receipt, selection, scope and operation permission before completion.
   Refuse the read if this session or its authority is missing.
4. Call `session.prepare(protectedScope:original:)` once for that invocation.
   After the host checks the control and process exit, call
   `try await pending.complete()`. A component also receiving the control
   bytes can use `complete(control:)` to check them again. Both methods
   consume the same pending read, even on denial. The host must prevent
   reissuing an invocation. The reader checks the live lease, snapshot,
   source and evidence and meters the whole operation result. Return the
   resulting full SPI response unchanged. Discard errors and cancelled or
   late replies without retrying through another provider.
5. Recheck authority at delivery. On disable, replacement or revocation,
   call `session.disconnect()` and retire the generation. Require a fresh
   session before the next read.

The worker tests in `ScopedKnowledgeTests` run the executable on disposable
frames and exercise the provider callbacks in memory. They cover neither
Marketplace admission nor a live authenticated channel. This unreleased
product supplies no signed installation, registration, credentials or live
source. Keep activation disabled until those pieces and two-project
isolation have been independently verified.
