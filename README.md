# FerroMemories

Your coding agents forget everything when a session ends. FerroMemories keeps what they learned: decisions, fixes and traps, each tied to its files. The next agent starts with it, whichever agent that is.

Everything stays in one folder on your Mac until you approve a memory for sharing.

![The Overview screen for a made-up project: the memories that the next agent starts with, and four that need a look because their files changed](docs/images/app-overview.jpg)

## Install

For Claude Code:

```sh
claude plugin marketplace add Helms-AI/ferro-marketplace && claude plugin install ferro-memories@ferro
```

For Codex:

```sh
codex plugin marketplace add Helms-AI/ferro-marketplace && codex plugin add ferro-memories@ferro
```

The Mac app is under [Releases](https://github.com/Helms-AI/ferro-memories/releases). It needs Apple silicon and macOS 14 or later.

## Use it

```sh
ferro-memories remember --kind Decision --title "Prices are whole cents" --summary "Store every price as i64 cents."
ferro-memories search --query "how do we store prices"
ferro-memories briefing
```

Every command is also a tool for your agents, over MCP. `ferro-memories help --llms` prints the guide that agents read.

## What it does

- **Finds memories by what they mean.** With macOS 26 and Apple Intelligence, Apple's models on your Mac help with questions in plain language. Without them, search works by words. Nothing is downloaded or sent.
- **Shows when a memory is outdated.** The app compares each memory with Git, and marks the ones whose files changed or are gone.
- **Removes secrets.** AWS keys, GitHub tokens, common API keys, JWTs and PEM files are replaced before anything is saved.
- **Keeps projects apart.** Rules decide how far a memory may travel. Memories in an isolated vault stay out of every other search.
- **Shares only what you approve.** You read the exact words first. Approved memories go to your team through your Git remote.
- **Tidies up while you are away.** Sleep folds copies and sets unused memories aside. You can bring them back.

The native app runs on macOS. The hosts for Windows and Linux in `hosts/` are not released.

## The parts

| Part | What it is | Source |
| --- | --- | --- |
| `ferro-memories` | The command and MCP server | `hosts/macos-swiftui/` |
| `FerroMemories.app` | The Mac app, in SwiftUI | `hosts/macos-swiftui/` |
| `ferro-memories-core` | The core, in Ferro | `src/` |
| `ferro-memories-knowledge` | An optional worker that lets Workshop read project knowledge. It needs its own sign-in | `hosts/macos-swiftui/` |

## Project knowledge

See [Scoped reads and evidence](docs/PROJECT_KNOWLEDGE.md) for the read-only provider, supported tokenizers, host authorization, evidence receipts and rollback. The [Workshop worker](docs/PROJECT_KNOWLEDGE.md#workshop-worker) builds separately from the personal CLI and MCP server.

## Build, Test & Run

### 1. Pure-Ferro Cognitive Engine & 5-Trap Adversarial TDD

```sh
node .rules/sync.mjs --check
ferro check --json .
ferro test .
```

### 2. 3-Target Pure-Ferro MVU Core (`ferro-memories-core`)

Copy `plugger.lock.example` to `plugger.lock` (replacing `<FERRO_UI_ROOT>` with the released `Helms-AI/ferro-ui` v0.4.0 source directory at `fb478f4bea5ce1fb117bee864bbb00e241b7e8ab`), then compile:

```sh
ferro build --plugger plugger.lock --target macos-arm64 src/app/main.ferro -o .build/ferro-memories-core
ferro build --plugger plugger.lock --target linux-aarch64 src/app/main.ferro -o .build/ferro-memories-core-linux.o
ferro build --plugger plugger.lock --target windows-x86_64 src/app/main.ferro -o .build/ferro-memories-core-win64.obj
```

### 3. macOS SwiftUI 6 App, Tests, Bundle & Live CLI/MCP

```sh
swift test --package-path hosts/macos-swiftui
ferro-kit build                          # the app and the plugin, in dist/ferro-memories
ferro-kit build --name "Memories Scan"   # a preview that runs beside your normal app

# AI-native CLI discovery & stdio MCP
cd dist/ferro-memories
./plugin/runtime/ferro-memories help --llms
./plugin/runtime/ferro-memories help --json
./plugin/runtime/ferro-memories briefing --budget-tokens 150
./plugin/runtime/ferro-memories route-explain src/core/router.ferro
./plugin/runtime/ferro-memories mcp
```

### 4. Linux GTK4 / Wayland Host Parity Check

```sh
python3 -m py_compile hosts/linux-gtk4-wayland/*.py
python3 hosts/linux-gtk4-wayland/ferro_memories_gtk4.py
```

## Documentation

- [Product Plan & Roadmap](docs/PLAN.md)
- [Technical Architecture](docs/ARCHITECTURE.md)
- [Collective Brain Synapse Protocol](docs/SYNAPSE_PROTOCOL.md)
- [AI Integration, Harness Wiring, Universal Plugin & 1:1 CLI/MCP](docs/AI_AND_MCP.md)
- [Logo, Branding & Theme Guide](docs/BRANDING.md)
- [Interactive Mockups & Visual Audit](docs/MOCKUPS.md)
- [Performance & Verification Ledger](docs/PERFORMANCE_LEDGER.md)
