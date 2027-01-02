# FerroMemories — AI Integration, Harness Wiring, Universal Plugin & 1:1 CLI/MCP

## 1. Live Harness Wiring (`@ferro/harness-discovery@1`)

FerroMemories integrates directly with `ferro-harness-detection` (`@ferro/harness-discovery@1`) to discover every installed AI coding harness on the developer's machine (Antigravity, Claude Code, Codex, Cursor, OpenCode, Windsurf, Aider, etc.) without reading secrets, `.env` files, or MCP `env` values.

### Guided 1-Click Install With Config Diff Preview
For every detected harness, **Harness & Smart Embedding Setup** previews the exact file diffs before touching disk:
1. **MCP Server Wiring:** Registers `ferro-memories` stdio MCP server pointing at `plugin/runtime/ferro-memories mcp`.
2. **Skill Wiring:** Installs `skills/ferro-memories/SKILL.md` teaching the agent the **2-step progressive disclosure rubric** (`briefing` -> `search` compact cards -> `get` only on chosen IDs; `remember` / `supersede` after verified fixes).
3. **Optional start briefing (Claude Code and Codex):** Registers a `SessionStart` hook that runs `ferro-memories briefing --budget-tokens 150 --hook`. It prints the briefing in the fields these two agents read: [Claude Code hooks](https://code.claude.com/docs/en/hooks), [Codex hooks](https://developers.openai.com/codex/hooks). The cap covers the memories; one sentence of introduction comes on top. Codex runs the hook after you trust it once.

Users can review the exact unified diff and install/uninstall per harness in one click.

## Search by meaning on a Mac

`search`, `why` and `fix` first search by words. For a question in plain language they then ask two models that are part of macOS:

1. **Candidates.** `NLContextualEmbedding` finds the memories with the nearest meaning. Together with the best word matches, at most 24 go to the next step. The vectors are stored in the local database and calculated again when a memory changes.
2. **Choice.** Apple's on-device chat model picks up to three that answer the question, or none. It can return only numbers from that list, whatever the memories say.

The picks come first, and every word match that fits the budget stays. Names, paths and error codes alone never ask a model.

- **Needs:** macOS 26 or later with Apple Intelligence switched on. Otherwise you get the word search. The same happens if the models fail or take longer than 5 seconds.
- **Privacy:** nothing leaves the Mac. The lens and the vault rules apply before a model sees a memory.
- **Speed:** about one second per question instead of a quarter. `--words-only` skips the models.

## 2. Smart Auto-Detect Embeddings & Sleep Consolidation

FerroMemories never forces a giant download or proprietary API key. It probes the local machine and displays every option clearly with a **Recommended** badge:

- **Embedding Tiers (`@ferro/embedder@1`):**
  - `tier0-bm25-ngram` — Built-in Pure-Ferro code-aware BM25F + char/token n-gram sparse vectors (`0 MB`, always ready).
  - `tier1a-apple-nl` — macOS `NaturalLanguage` (`NLContextualEmbedding` / `NLEmbedding`, `0 MB`, recommended default on macOS).
  - `tier1a-coreml-mlx` — Apple Silicon `CoreML`/`MLX` (`bge-small`, `nomic-embed-text`, `snowflake-arctic-embed2`).
  - `tier1b-local-runtime` — Auto-detected `Ollama`, `Magnitude`, or `LM Studio` local embedding models.
  - `tier2-byo-api` — Opt-in `OpenAI`, `Voyage`, `Gemini`, or `Cohere` (API key strictly in OS Keychain / Credential Locker / `libsecret`).
- **REM Sleep Consolidation LLM:**
  - `deterministic-only` — Always on, zero LLM required (extracts verified `error -> fix` pairs, native harness artifacts, and user corrections).
  - `apple-foundation-models` — macOS 26+ Apple Silicon on-device consolidation.
  - `local-ollama-magnitude` — Auto-detected local small instruct model (`qwen3.8`, `qwen2.5:7b`) running on idle/AC power.
  - `acp-harness` — Delegates idle consolidation to an existing detected ACP harness (`opencode`, `claude`, `codex`).
  - Configurable schedule: `Idle on AC (Recommended)`, `Nightly 02:00`, `Manual Only`, or `Deterministic Only (Off)`.

## 3. Universal Harness Plugin (`ferro-memories@ferro`)

All 5 plugin manifests stay in SemVer lockstep with `VERSION`. `ferro-kit` writes and checks them:

```text
plugin/
├── .antigravity-plugin/plugin.json
├── .claude-plugin/plugin.json
├── .codex-plugin/plugin.json
├── .cursor-plugin/{plugin.json, mcp.json}
├── plugin.json
├── .mcp.json / mcp.json / mcp_config.json / mcp.windows.json
├── runtime/
│   ├── ferro-memories                     # Smart cross-platform launcher
│   ├── ferro-memories-macos-arm64         # Native macOS CLI/MCP binary
│   ├── ferro-memories-linux-aarch64       # Native Linux binary
│   └── ferro-memories-windows-x86_64.exe  # Native Windows binary
└── skills/ferro-memories/SKILL.md
```

## 4. Complete 1:1 GUI == CLI == stdio MCP Command Matrix (`23` Verbs)

Every surface routes through the same typed dispatcher and emits deterministic `schema_version: 1` RFC 8259 JSON:

| # | CLI Verb | 1:1 MCP Tool | Side Effect | Purpose |
| :-: | :--- | :--- | :--- | :--- |
| 1 | `status` | `memories_status` | `read_only` | Brain strata counts, active lens, embedder tier, freshness summary, Ring 0–3 health |
| 2 | `sync` | `memories_sync` | `local_write` | Incremental `< 50 ms` byte-offset JSONL ingestion across detected harnesses |
| 3 | `watch` | `memories_watch` | `local_write` | Live Hippocampus ingestion loop / status snapshot |
| 4 | `briefing` | `memories_briefing` | `read_only` | 1-hop spreading-activation priming cue (`<= 150` tokens by default) for current repo/files |
| 5 | `search` | `memories_search` | `read_only` | Hybrid BM25F + dense + graph RRF search returning whole compact cards within `--budget-tokens` (default `600`) |
| 6 | `get` | `memories_get` | `read_only` | Step-2 progressive disclosure: expand full atom body, causal edges, cited paths, and attribution |
| 7 | `why` | `memories_why` | `read_only` | Retrieve `Decision` and `Architecture` rationale atoms for a file, symbol, or topic |
| 8 | `fix` | `memories_fix` | `read_only` | Prioritize verified `FixPlaybook` and `Gotcha` atoms matching an error signature or symptom |
| 9 | `remember` | `memories_remember` | `local_write` | Store a new typed atom through `GuardedPipeline` + `RedactorChain` + `MemoryRouter` |
| 10 | `supersede` | `memories_supersede` | `local_write` | Create a newer causal atom that marks an obsolete atom `superseded` (`orphaned` + demoted) |
| 11 | `pin` | `memories_pin` | `local_write` | Pin or unpin an atom to make it immune to synaptic decay/pruning |
| 12 | `forget` | `memories_forget` | `local_write` | Delete/tombstone an atom from local Neocortex/Hippocampus |
| 13 | `graduate` | `memories_graduate` | `local_write` | **Rulebook Synergy:** promote a recurring `Gotcha`/`Preference` atom into a canonical `.rules/<slug>.md` draft ready for `rulebook sync` |
| 14 | `route-explain` | `memories_route_explain` | `read_only` | Execute pure-Ferro `MemoryRouter` dry run and return step-by-step `RouteTrace` |
| 15 | `sleep` | `memories_sleep` | `local_write` | Set aside exact copies and memories of deleted files that nobody used for 180 days, and offer team memories for review. `hygiene --action restore --id ID` brings a memory back |
| 16 | `tune` | `memories_tune` | `local_write` | Show or adapt the search ranking in small steps, undo the last step, stop adapting, or compact the database |
| 17 | `hygiene` | `memories_hygiene` | `local_write` | Find noise, near copies and stale memories, set them aside, and bring them back or delete them |
| 18 | `feedback` | `memories_feedback` | `local_write` | Mark a memory as `helpful` or `noise` |
| 19 | `synapse` | `memories_synapse` | `network_opt_in` | Manage Ring 1–3 Synapse Mesh: `status`, `airlock`, `approve`, `reject`, `pull`, `push`, `ask`, `pair` (blocks Ring 0 with `E_RING_VIOLATION`) |
| 20 | `tui` | `memories_tui` | `ui_overlay` | Launch interactive terminal Brain inspector / lens switcher |
| 21 | `mcp` | *(server mode)* | `stdio_rpc` | Start stdio JSON-RPC 2.0 MCP server exposing all 1:1 tools |
| 22 | `help --json` | `memories_help_json` | `read_only` | Self-teaching machine-readable capability, schema, and policy catalog |
| 23 | `help --llms` | `memories_help_llms` | `read_only` | Compact `< 2 KB` one-shot agent cheat sheet |

## 5. Rulebook Synergy (`memories graduate`)

When a `Gotcha` or `Preference` atom is repeatedly recalled (`recall_count >= 3` or pinned across multiple sessions), FerroMemories flags it as a **Graduation Candidate**. Running `ferro-memories graduate <atom-id>` renders a properly formatted Rulebook canonical markdown file (`.rules/<slug>.md` with YAML frontmatter `description`, `mode`, `paths`, `priority`) without hand-editing generated projections (`AGENTS.md`, `CLAUDE.md`), and links the graduated rule back to the originating atom.

## 6. Process-Level Security & Context-Budget Gates

- **Hard Security Floor (`On · Protected`):** `GuardedPipeline` + `RedactorChain` runs inside the process before any disk write, index write, or MCP response. Agents cannot disable it.
- **Hard Token Cap (`--budget-tokens`):** Every search/briefing response guarantees `used_tokens <= budget_tokens` and `truncated_cards == 0`.
- **Ring-0 Sovereignty (`E_RING_VIOLATION`):** No CLI flag or MCP tool argument can push a Ring-0 episode over `@ferro/synapse-transport@1`.
- **Opt-In Synapse Network Push:** Outbound Synapse push defaults to **Daily Sleep Review** approval; MCP calls can stage or inspect the airlock, and can only push already-approved envelopes when `--allow-synapse-push` is enabled.
