# FerroMemories — Collective Brain Synapse Protocol (`@ferro/synapse-transport@1`)

## 1. Design Philosophy: Sync Signed Atoms, NEVER Raw Vectors or Transcripts

When multiple developer machines or teammates collaborate through FerroMemories, they form a **Collective Brain Mesh** without giving up privacy, local model choice, or cryptographic verifiability:

1. **Zero Raw Transcripts on Wire:** Raw session transcripts, retries, stdout dumps, and local workspace history stay strictly in **Ring 0 (Subconscious)**. Attempting to emit a Ring-0 episodic item over `@ferro/synapse-transport@1` fails closed with hard error **`E_RING_VIOLATION`**.
2. **Zero Raw Vectors on Wire:** Embeddings are never serialized across nodes. Embedding inversion attacks can reconstruct sensitive source text from float vectors, and vector spaces break whenever peers use different embedders (`NaturalLanguage` vs `bge-small` vs `nomic-embed-text`). Instead, peers exchange **E2EE, Ed25519-signed, BLAKE3 content-addressed distilled atoms**, and each receiving node decrypts and embeds into its own local vector space.
3. **Causal Merkle-DAG:** Every shared atom links causally via `corroborates`, `supersedes`, or `disputes` edges referencing parent BLAKE3 hashes, enabling conflict-free convergence across disconnected Git branches, offline laptops, and async teams.

## 2. Four Concentric Trust Rings

| Ring | Name | Audience | Permitted Atom Types | Wire Encryption & Signing |
| :---: | :--- | :--- | :--- | :--- |
| **Ring 0** | **Subconscious** | Local node ONLY | Raw episodes, working memory, `.env`-adjacent context, unreviewed notes | Never transmitted (`E_RING_VIOLATION` on any egress attempt) |
| **Ring 1** | **Personal Cortex** | Your own paired devices | Distilled atoms, personal preferences, cross-repo playbooks | E2EE personal MLS/Noise group key + device Ed25519 signature |
| **Ring 2** | **Team / Repo Synapse** | Trusted team / repo peers | Redacted, path-generalized `Decision`, `Gotcha`, `FixPlaybook`, `Architecture` | E2EE team MLS group key + author Ed25519 signature + CODEOWNERS tag |
| **Ring 3** | **Ecosystem Packs** | Public read-only subscribers | Maintainer-signed library/framework gotchas & upgrade playbooks | Cleartext signed bundle + maintainer Ed25519 signature chain |

## 3. Canonical Wire Envelope (`SynapseEnvelope`, `schema_version: 1`)

```json
{
  "schema_version": 1,
  "contract_id": "@ferro/synapse-transport@1",
  "atom_hash": "blake3:9d4f...",
  "ring": 2,
  "channel": "helms-ai/ferro-memories",
  "author_pubkey": "ed25519:7a1c...",
  "signature": "ed25519-sig:44b0...",
  "valid_as_of_commit": "8233b1b",
  "causal_edges": [
    { "kind": "supersedes", "target_hash": "blake3:31ab..." },
    { "kind": "corroborates", "target_hash": "blake3:77ef..." }
  ],
  "ciphertext_suite": "MLS_128_DHKEMX25519_CHACHA20POLY1305_SHA256_Ed25519",
  "payload_ciphertext": "<base64-aead-ciphertext-of-redacted-MemoryAtom>",
  "vector_bytes_omitted": true
}
```

### Wire Validation Rules (Fail-Closed)
- Reject if `ring == 0` -> `E_RING_VIOLATION`.
- Reject if `vector` / `embedding` fields appear anywhere in the outbound payload -> `E_VECTOR_EGRESS_FORBIDDEN`.
- Reject if signature verification fails or `atom_hash` does not match canonical BLAKE3 digest -> `E_SIGNATURE_INVALID`.
- Reject if `GuardedPipeline` / `RedactorChain` detects any residual secret pattern before encryption -> `E_SECRET_BLOCKED` + record to `DeadLetterSink`.
- Idempotent reception via `IdempotentReceiver`: duplicate `atom_hash` envelopes are folded cleanly without duplicate graph nodes.

## 4. Three-Gate Outbound Airlock

Every atom targeting Ring 1, Ring 2, or Ring 3 MUST clear three ordered fail-closed gates before reaching any transport:

1. **Gate 1 — Fail-Closed Secret & PII Redactor:**
   - Runs `GuardedPipeline` + `RedactorChain` across `title`, `summary`, `body`, `cited_paths`, and `error_sig`.
   - Any secret hit (`AKIA*`, `ghp_`, `sk-`, JWT, PEM, `.env` path) either hard-blocks egress (`E_SECRET_BLOCKED`) or quarantines to `DeadLetterSink`.
2. **Gate 2 — Path & Username Generalizer:**
   - Rewrites absolute machine paths (`/Users/ryan/GitHub/helms-ai/repo/src/a.ferro`, `C:\Users\alice\...`, `/home/dev/...`) to repo-relative canonical paths (`src/a.ferro`) and strips hostnames, local IPs, and OS usernames.
3. **Gate 3 — Human Approval Policy (Daily Sleep Review Default):**
   - **Default (`DailyReview`):** Candidates wait in the **Synapse Outbound Airlock** queue until reviewed and approved in the **Daily Sleep Review** (Desktop UI, Tray HUD, or `ferro-memories synapse approve`).
   - **Opt-In Auto-Share (`AutoVerifiedFix`):** Explicitly enabled per-rule only for verified `FixPlaybook` atoms tied to an already-pushed Git commit hash (`valid_as_of_commit` present on remote).

## 5. Five Pluggable Transports (`@ferro/synapse-transport@1`)

All 5 transports implement one zero-vtable `SynapseTransport` trait in pure Ferro:

| # | Transport | Mechanism | Best For | Infrastructure Required |
| :-: | :--- | :--- | :--- | :--- |
| **1** | **Git-Native Synapse** | Orphan Git ref `refs/ferro/memories` storing append-only signed JSONL/pack objects | Teams already on GitHub / GitLab / Bitbucket; inherits SSH/HTTPS repo auth | **Zero** (uses existing Git remote) |
| **2** | **NATS JetStream / `agent-bus`** | Blind E2EE pub-sub subject `ferro.synapse.<channel>` | Real-time push between paired workstations and active multi-agent teams | Existing `agent-bus` / NATS server |
| **3** | **Direct P2P / LAN / Tailscale** | mDNS / Tailscale peer discovery + Noise IK / mTLS direct sync | Personal Ring 1 laptop-to-desktop or private LAN team sync | Zero cloud servers |
| **4** | **BYO E2EE Cloud Sync** | Encrypted Merkle pack objects on S3, Cloudflare R2, iCloud Drive, Google Drive, or WebDAV | Async multi-device Ring 1/2 backup using user's own storage | User's existing bucket/drive |
| **5** | **Federated "Ask the Mesh"** | Live query broadcast over authorized Ring 2 peers returning signed, redacted compact cards | Asking teammates' brains about an unfamiliar error without full replication | NATS or P2P peer channel |

## 6. Peer Pairing & Key Management

- **Pairing Modes:**
  1. **Signed Invite Token** (`ferro-memories synapse invite --ring 2 --ttl 15m`)
  2. **QR Code Scan** (between personal Ring 1 devices)
  3. **Git SSH / Signing Key Trust** (verify teammate Ed25519 key against repository `CODEOWNERS` / allowed_signers)
- **Key Storage:** Private Ed25519 identity keys and MLS/Noise group secrets live strictly in the OS Secret Store (macOS Keychain, Windows Credential Locker, Linux `libsecret`) — never in `.ferro-memories.toml`, logs, or JSON outputs.

## 7. Trust-Weighted Retrieval & Attribution

When retrieving across local and synced atoms, FerroMemories applies explicit trust-tier weighting and preserves exact source attribution on every returned card:

$$\text{Trust Priority: } \text{self} \; (1.00) > \text{codeowners} \; (0.90) > \text{corroborated}(\ge 2) \; (0.82) > \text{single peer} \; (0.68) > \text{external pack} \; (0.55)$$

- **Disputed Atoms:** Any atom with an active `disputes` edge carries a visible `Disputed` status badge and never auto-suppresses the user's own local `self` atom.
- **Corroboration Boost:** When `>= 2` distinct trusted peers independently confirm a `FixPlaybook` or `Gotcha`, it receives decay protection and elevated ranking in RRF fusion.

## Private project references over Agent Bus

Project references use a separate encrypted message domain, `ferro-references-v1`.
The macOS host adapter accepts an injected `SynapseReferenceAuthority`. It must
obtain the current operator, active project, sender, destination installation,
exact room and single recipient from trusted session state. Require an approved
recipient-specific pairing key. Never substitute a room key or infer a grant from
a packet. Map a source UUID to one immutable local source in that project. Use
an opaque lowercase alphanumeric revision (up to 64 bytes) with no credentials.

1. Present one `ReferenceNotice` per recipient for human approval. The approved
   fields include the entire route, source, revision, operator, expiry in UTC
   epoch seconds, action and positive sequence. The host compares the whole
   notice and active destination on each publish and checks current membership,
   vault policy, source eligibility and revocation. Call `publishReference`.
   A successful send does not confirm import. Retry with the original notice.
2. Supply the exact body of a verified Agent Bus delivery to `receiveReference`.
   Verify the authenticated sender, room, local identity and destination in the
   session. Reject unverifiable or offline deliveries without advancing. Never
   infer sender identity from encryption alone. Allow a withdrawal from the
   authorized origin even after removing source read access.
3. Each route starts at sequence 1. Resume at `referenceCursor + 1`. On a gap,
   fetch the missing entry and redeliver later entries. The SQLite transaction
   stores the accepted reference, terminal withdrawal or rejection. A duplicate
   can be acknowledged again. A conflicting sequence requires reconciliation.
   A withdrawn revision cannot be imported again on that route.
4. Retrieve a reference by sequence via `reference(at:route:authority:)`.
   Revalidate live access again at final delivery. Never cache a permission.
   A withdrawal prevents future resolution. It cannot erase information a
   recipient already saw, copied or independently recorded.

The harness uses a private synthetic relay, disposable SQLite stores and
ephemeral keys. It does not exercise a production room or provision identities.
Existing whole-atom approvals no longer authorize Agent Bus sends on any host.
The CLI and desktop skip legacy sharing until an authenticated session is wired.
The Linux and Windows adapters currently deny this operation.
