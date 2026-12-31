# Scoped reads and evidence

FerroMemories supports the injected transport of [`project-knowledge@0.1`, revision `0.1.0`](https://harness-spi.helms.ai/v0.1/contracts/project-knowledge@0.1/0.1.0/contract.json). This experimental provider exposes `describe`, `lookup` and `expand`. The personal CLI and MCP remain separate. A personal repository hint or a copied card cannot authorize a shared read.

## Host responsibilities

1. Configure a `KnowledgeProvider` with the bound provider ID and the namespaced dimension and kind IDs this installation supports. The provider advertises these public identifiers and its read permission. It never advertises individual records, sources or grants.
2. Publish a read-only `KnowledgeLedger` view with a nonzero `snapshot` from the authoritative source. Advance that snapshot whenever eligibility, content or evidence changes, including deletion, withdrawal and replacement. Bind each observation explicitly to its source, vault, revision, full dimension set and stable reference. Local atom IDs may collide. References are unique within the binding and cannot be reassigned.
3. Implement `KnowledgeAuthority.resolve` using the authenticated host session and actual operation. Resolve the opaque reference against current permissions, the trusted clock and the current source snapshot. Return `online = false` on any uncertainty. Never construct this answer from a request, transcript or cached authorization. The host validates external parameters against the linked contract and normalizes UTC timestamps to whole-second `YYYY-MM-DDTHH:MM:SSZ` form before injection.
4. Invoke `read_knowledge(mut host, provider, view, request)`. Forward only `payload` on success, or only `error_code` on failure. Check the live binding and authority again at any further asynchronous delivery boundary. The host owns persistence, source refresh, and atomic publication of views. The provider has no database, network client, learning callback or outbound queue.

The request can narrow permitted sources. Every dimension must match exactly across request, grant and record. Unknown and duplicate dimensions fail closed, even optional ones. Installation, account, repository, room and mission identifiers are ordinary contributed dimensions. The host decides which are mandatory for the operation. Only team and ecosystem records from allowed vaults are eligible. Old or offline authorization, changed snapshots and missing grants yield `PERMISSION_DENIED` without metadata. A hidden record is indistinguishable from a missing one within an authorized lookup.

## Payloads and budgets

The typed adapter accepts `briefing`, `search`, `why` and `fix` as local aliases for `lookup`, and `get` for `expand`. They all use the same resolution path. Only the three contract operations appear in discovery. Every read mode is non-learning. Lookup ranks only eligible matches and omits bodies. Expansion can return a body as the card's `summary` field after fresh authorization. The published schema does not include a separate body field. This implementation conservatively limits each summary to 2,048 UTF-8 bytes. Oversized cards are omitted whole.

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
