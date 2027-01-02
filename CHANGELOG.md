# Changelog

All notable changes to **FerroMemories** (`Helms-AI/ferro-memories`) are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.3.0] - 2027-01-02

### Added
- The app follows the optional style file of a theme: corners, borders, text sizes and weights, headings, line heights, links, chosen, hovered and pressed rows, lists and sheets, focus ring, icon weight, motion, and the colours of a signed record. It updates while the app runs. Reduced motion always wins.
- Settings says so when a theme's style file isn't used, and why. The theme itself keeps working.

### Changed
- The app uses Ferro UI 0.10.0.
- The search box and the question box show a gray outline while you type, not one in the accent colour. Without a style file, nothing else looks different.

## [0.2.0] - 2027-01-02

### Added
- The develop build of this product can start with a copy of your data.
- **Search finds memories by what they mean, on a Mac with macOS 26 and Apple Intelligence.** Ask `search`, `why` or `fix` a question in plain language, and the answer comes first even if it uses other words. Apple's models run on the Mac, offline and free. Word matches are always kept. Without the models, or when they take longer than 5 seconds, you get the word search. `--words-only` skips them. The Search screen of the app does the same: word matches appear at once, the others follow.
- Previews with their own name, icon, memories, settings and keys. They run beside the normal app and leave agent settings alone.
- **Quarantine:** sleep, tidying and "this is noise" set memories aside instead of deleting them. `ferro-memories hygiene --action list` shows them, and `hygiene --action restore --id ID` brings one back. Of two copies, the more trusted one stays: a memory you wrote never gives way to one read from a session.
- **Assistant** tab on the Overview: ask your memories a question, and see what came in from your agents.
- `ferro-memories feedback --id ID --rating helpful|noise` tells the search what helped. The app has the same under **More**.
- `ferro-memories tune` adapts the ranking in small, reversible steps. You can switch this off under Activity & Sleep.
- `ferro-memories hygiene` finds noise, near copies and stale memories. The app has the same under **Tidy**.
- Agent sessions teach memories again. These memories have the trust level `observed`, because nobody confirmed them.
- **Still correct** confirms a memory whose file changed. Saving an edit does the same.
- The macOS app follows shared Ferro appearance and installed themes. Saved local choices stay in effect until you choose **Follow shared appearance** in Settings. The former Helms swatch uses Cobalt.
- Separate `ferro-memories-knowledge` worker for Workshop discovery, lifecycle probes and scoped handoff. Reads require a qualified plugin identity and an independently authenticated ledger.
- Standalone FerroScopedKnowledge dynamic library for injected, summary-only project reads, with pinned Harness SPI wire and behavior checks.
- Preview recurring verified incidents as project Rulebook changes. Require fresh source access, exact approval and separate rollback consent. Manual macOS drafts preserve existing rules.
- Recipient-bound Agent Bus reference exchange with durable SQLite receipts and withdrawal tracking on macOS. Legacy full-atom relay requests now fail closed on all three hosts.
- Injected `project-knowledge@0.1` provider for live authorized reads, cited cards, bounded expansion and non-learning replay.
- Portable checks, independent review, source invalidation and replacement history for project knowledge. Existing records are preserved as observations.

### Changed
- Releases are built with Xcode 26.3, so they include the search by meaning. A test stops a build that leaves Apple's models out.
- The menu-bar menu and the list of places to search use plain words: "Sleep now", "Review sharing", "Look in: This project".
- **The Assistant answers with your memories in their own words.** It also finds them by meaning, and warns when the files of a memory have changed. It no longer passes them to a local Ollama model, which could add things that no memory says.
- **Settings is one page in plain words.** The log says who did what, joins equal entries, and asks before it deletes everything. The start screen can only be a tab that is visible.
- **The Agents screen replaces Harnesses.** It shows which agents use your memory, every file that connecting one changes, and whether an older connection needs an update.
- **The Vaults screen says in plain words how far each memory may travel.** It lists the rules in order, with the number of memories each one decides. If older memories go further than the rules allow, one button moves them closer. "Try a file" answers while you type.
- Choosing a vault shows only what is in it. Before, the isolated lens always showed the vault `isolated-client`.
- **An installed theme now changes more than the main colours.** The macOS app also takes corners, spacing, fonts, animation times, side panels, row lines, warning backgrounds and the focus frame from it. A square theme is square everywhere. Spacing stops at twice the default so that the smallest window still works. A background that would hide its text is not used.
- Editing a rule keeps the conditions that the form doesn't show.
- The Graph screen is now **Map**. It shows the folders and files of a project, how many memories each file has, and which ones are outdated. Choose a file to read its memories. Beside the map are the folders that no memory mentions yet. The 3D view, its path tracer and its export are gone.
- The Activity & Sleep screen now says what the last sleep did, and lists the memories that are set aside, each with its reason and **Bring back**. Below them is what your agents taught it. The settings say in plain words when sleep runs and what it may do.
- The choice of a language model for sleep is gone from the app. Sleep never used one.
- `sleep` no longer takes `--elapsed-days`.
- The Search screen now answers one question: what does an agent get if it asks this? It searches as you type, underlines the words it found, says why each memory was found, and shows which ones don't fit in the token budget.
- The Synapse screen is now **Sharing**. It shows the exact words that leave this Mac, puts copies with an email address, a server name, a long number or a changed file first, and underlines what to check. You approve each copy after you read it, so **Approve All** is gone.
- **Keep on this Mac** changes who may read the memory, so the next sleep doesn't offer it again. **Take back approval** returns an approved copy to the review.
- The app remembers what it sent. A send that fails or stays in the local repository says so, and the activity log no longer records it as a success.
- The Overview screen of the macOS app starts with the memories that the next agent will get. Memories whose file changed or was deleted come first, each with its reason. One panel holds the chosen memory and its actions.
- The app checks the open project against Git when it starts.

### Removed

- **Controls that had no effect:** the choice of search model, the model download and new API keys. Keys you saved earlier stay in your Keychain, and the Agents screen can remove them.
- "Verify All 5-Trap Gates" in Settings. One of its checks could not fail, so its result proved little. The automatic tests check these rules.
- Restoring a whole settings file, because it also undid later changes by other programs. The copies stay beside the files.

### Fixed
- A memory whose file is gone no longer comes before the others when Apple's models choose the results.
- `--help` after a command shows help. Before, it ran the command, so `sleep --help` started a sleep.
- Sleep could report that Apple's model or an agent had sorted the memories, although only its fixed rules had run. Both choices are gone.
- An empty map says how it fills, instead of "Agents know something about 0 files".
- The Assistant took every question with a word like "remove", "clean" or "status" for a question about the memories themselves. "How do I remove a user" now searches.
- Disconnecting an agent also clears its second settings file, leaves files without our entry untouched, and reports settings that it can't read.
- **Claude Code and Codex can now read the briefing at the start of a session.** The hook printed a result whose fields neither agent reads, and Codex was given settings it ignores. Connect the agent again to get the new hook. Codex asks you to trust it once.
- Cursor, OpenCode, Gemini CLI and other agents no longer get a start script that nothing runs. They still have the memory tools and the guide.
- Connecting Codex no longer replaces settings that can't be read as text.
- The app installs the full agent guide on every Mac.
- **The rules of your vaults now apply when a memory is saved.** Before, only the rule simulator used them, so a memory about a file under `clients/` was saved for your team. A rule is a limit: it can keep a memory closer, never send it further. Of several files, the strictest rule decides.
- A path in `.memoriesignore` or `ignore_globs` is refused with `E_PATH_IGNORED`.
- `default_vault` and `isolated = true` in `.ferro-memories.toml` now work.
- `remember` without `--ring` and `--vault` follows the rules. Outside the Helms-AI organisation that now means your own devices, not your team.
- Sleep no longer offers a memory for sharing when a rule keeps it closer.
- **Data loss:** sleep no longer deletes recent memories. Each sleep aged every memory by 30 days, and sleep can run every 30 minutes, so a memory whose file was deleted, or only missing on another branch, could be gone after three idle hours. Now a memory goes to the quarantine, and only when its files are gone and nobody used it for 180 days.
- **Data loss:** sleep folds two memories only when they are exact copies in the same project and vault, and merges near copies only inside one vault. Before, the same words in two projects left one project without its memory.
- **Data loss:** sleep reads the saved memories again before it starts. Before, `ferro-memories watch` could remove a memory that you just pinned or used, undo an edit, or bring back a memory that you forgot.
- `ferro-memories watch` follows a changed sleep setting without a restart.
- The switches for removing and sharing memories now work. Before, sleep did both with the switches off, and reported 0.
- "Deterministic Only (Off)" no longer sleeps every minute while the Mac is idle. The app, the command line and agents now share the time of the last sleep.
- **Security:** a copy of a memory that you forgot, edited, replaced or kept on this Mac is never sent. Before, its approved copy stayed in the queue.
- **Security:** home folders are removed from shared text wherever they stand, for example in backticks, quotes or brackets. Before, only a path after a space was shortened.
- Search no longer returns memories that only share words such as "the" or "is" with the question, or that only look similar letter by letter. An agent that asks about something you never saved now gets nothing, instead of unrelated memories.
- Search finds singular and plural forms: "refund" finds "refunds".
- Sleep no longer queues the same memory twice or clears its approval.
- Looking at a memory in the app no longer counts as use by an agent, so it no longer raises the strength of that memory.
- Themes show their own fonts and bold text again. The app read the theme's list of fonts as the name of one font.
- Editing a memory also updates the longer text when it was the same as the summary.
- The tabs no longer cover the Lens menu in a small window.
- Pin `ferro.memories` as the Workshop owner for lifecycle probes, discovery and scoped reads. The offer and personal plugin retain `ferro-memories`.
- A memory in the quarantine is never sent: its copy leaves the sharing queue.
- A store made by either development line gets the missing tables and columns when it opens.
- A successful command or transcript label alone can no longer certify a failed check.

## [0.1.0] - 2026-12-29

### Added
- **Phase 0 Bootstrap:** Local GitFlow (`main` + `develop`), Rulebook `ferro-hub` integration (`base`, `plugger`, `app`), `VERSION` lockstep, `workspace.ferro`, and checksum-pinned Ferro `v0.2.0` CI workflow.
- **Phase 1 Architecture & Protocol Specs:** `docs/PLAN.md`, `docs/ARCHITECTURE.md`, `docs/SYNAPSE_PROTOCOL.md`, `docs/AI_AND_MCP.md`, and `docs/PERFORMANCE_LEDGER.md`.
- **Phase 2 Branding & Visual Identity:** Forged-steel neural `F` icon concepts (`branding/concepts/`), promoted `AppIcon.icns` + `1024`/`512` PNGs, monochrome/active tray SVGs, dark/light `Syne` wordmarks, and `docs/BRANDING.md`.
- **Phase 3 Interactive Mockups:** Full-surface interactive `mockups/index.html` across all 9 cognitive views + 6 `@ferro/theme@1` themes, `1440x900` audit screenshots (`mockups/screenshots/`), and `docs/MOCKUPS.md`.
- **Phase 4 Core, Hosts & Universal Plugin:**
  - Pure-Ferro cognitive engine (`ferro-memories-core`) implementing 4-strata memory, Hebbian synaptic plasticity, `MemoryRouter` (`RouteTrace`), fail-closed `GuardedPipeline` + `RedactorChain`, hybrid BM25F + dense + graph RRF retrieval, bounded-token card packing, cryptographic Ring 0–3 Synapse Merkle-DAG, and 5-Trap adversarial red-team TDD suite.
  - 3-target native builds (`macos-arm64`, `linux-aarch64`, `windows-x86_64`) via `plugger.lock` + `ferro-ui` `@ferro/theme@1` / `UiAuditVisitor`.
  - macOS SwiftUI 6 `FerroMemories.app` + persistent menu-bar Brain HUD + 1:1 AI-native CLI & stdio JSON-RPC 2.0 MCP server (`ferro-memories`).
  - Universal `plugin/` manifests in strict `0.1.0` lockstep across Antigravity, Claude Code, Codex, and Cursor.
  - Cross-platform parity hosts for Windows WinUI 3 (`hosts/windows-winui3/`) and Linux GTK4/Wayland (`hosts/linux-gtk4-wayland/`).
