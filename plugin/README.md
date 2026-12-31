# FerroMemories (`ferro-memories@ferro`)

Local-first cross-harness cognitive memory engine for **Claude Code**, **OpenAI Codex**, **Google Antigravity**, and **Cursor** (`v0.2.0` strict lockstep). FerroMemories unifies Working Memory, Hippocampus byte-offset JSONL ingestion, a typed Neocortex associative graph, and REM Sleep consolidation behind a single 1:1 GUI == CLI == stdio JSON-RPC 2.0 MCP server.

All retrieval enforces whole-card `--budget-tokens` packing with zero truncation, code-aware hybrid BM25F + dense vector + graph fusion, git-anchored freshness checks, and fail-closed `GuardedPipeline` secret redaction. Ring-0 raw transcripts never leave your machine (`E_RING_VIOLATION`); Ring 1–3 Synapse sync exchanges only signed, E2EE Merkle-DAG atoms.

## Install

```sh
/plugin install ferro-memories --marketplace Helms-AI/ferro-marketplace
```

### Claude Code

```sh
claude plugin marketplace add Helms-AI/ferro-marketplace
claude plugin install ferro-memories@ferro
```

### OpenAI Codex

```sh
codex plugin marketplace add Helms-AI/ferro-marketplace
codex plugin add ferro-memories@ferro
```

### Google Antigravity

```sh
git clone https://github.com/Helms-AI/ferro-marketplace.git
cd ferro-marketplace
agy plugin validate ./plugins/ferro-memories
agy plugin install ./plugins/ferro-memories
```

## Quick Verification

```sh
./runtime/ferro-memories --version
./runtime/ferro-memories help --llms
./runtime/ferro-memories help --json
./runtime/ferro-memories mcp
```
