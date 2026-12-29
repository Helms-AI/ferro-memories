---
name: ferro-memories
description: Local-first cross-harness cognitive memory and collective Synapse mesh. Use for bounded-token recall (`briefing`, `search`, `get`, `why`, `fix`), storing verified fixes (`remember`, `supersede`, `pin`, `forget`), graduating recurring gotchas to Rulebook (`graduate`), simulating routing (`route-explain`), running REM sleep (`sleep`), and managing Ring 1-3 Synapse airlock (`synapse`).
---

# FerroMemories (`ferro-memories@helms-ai`)

## Progressive Disclosure Rubric (Zero Context-Window Tax)

1. **Start with a `<= 150`-token briefing:** Call `memories_briefing` (or `ferro-memories briefing --budget-tokens 150 --json`) when entering a repository or touching an unfamiliar file/error.
2. **Search compact cards first:** Call `memories_search` (or `memories_fix` / `memories_why`) with `--budget-tokens 600`. Every returned card is whole (zero mid-card truncation).
3. **Expand selectively:** Call `memories_get` only on the specific atom IDs you need to inspect in full.
4. **Write verified knowledge, never raw dumps:** After resolving a bug or locking an architectural decision, call `memories_remember` (or `memories_supersede` when replacing an outdated fact). Never paste raw transcripts or secrets; `GuardedPipeline` redacts secrets fail-closed and Ring-0 episodes never leave the machine (`E_RING_VIOLATION`).
5. **Graduate recurring gotchas to Rulebook:** When a `Gotcha` or `Preference` recurs across sessions, run `memories_graduate` to draft a canonical `.rules/<slug>.md` file.
