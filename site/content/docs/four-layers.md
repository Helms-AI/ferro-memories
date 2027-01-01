# The four layers

Each layer keeps less than the one before it, for longer.

| Layer | In the app | What it holds | How long |
|---|---|---|---|
| Now | Working Memory | Your project, branch, open file and current error | While you work |
| Today | Hippocampus | Each agent’s recent sessions, with long output folded | Short |
| Lasting | Neocortex | Finished memories, linked to files, errors and commits | Until they fade or you delete them |
| Sleep | REM | The sorting itself: copies folded, old memories weakened | Runs when your Mac is idle |

## Now

This layer builds the cue that `briefing` returns. The limit is 150 tokens.

## Today

This layer reads session files and folds them. Output longer than 360 characters keeps its start and its end. Raw sessions [never leave your Mac](privacy).

## Lasting

This is what [search](search) reads. Each memory has a [kind](kinds), a [strength](strength) and a [freshness](freshness).

## Sleep

```sh
ferro-memories sleep
```

Sleep does three things:

- It folds exact copies together.
- It weakens memories that nobody used. [Pinned](strength#pin-a-memory) ones are left alone.
- It lists memories that you could [share](sharing). It does not send them.

It uses no model. In the app, choose when it runs: when idle on power, each night, or only when you say so.
