# Commands

All 20 commands, which are also the 20 tools your agent gets.

Every command answers in JSON with `schema_version: 1`. When it fails, `ok` is `false`, and `error` holds a code and a message.

## Read

| Command | What it does |
|---|---|
| `status` | Count memories, and show freshness and the review list |
| `briefing` | Give the short cue for a file or error |
| `search` | Search everything in the current lens |
| `get` | Read one memory in full, and strengthen it |
| `why` | Search decisions and architecture |
| `fix` | Search fixes and gotchas |
| `route-explain` | Show which vault and ring a file would get |
| `help --json` | List every command and option for a program |
| `help --llms` | Print a one-page guide for an agent |

## Change

| Command | What it does |
|---|---|
| `remember` | Save a memory |
| `supersede` | Replace a memory with a newer one |
| `pin` | Stop a memory from fading |
| `forget` | Delete a memory |
| `graduate` | Draft a rule file from a memory |
| `sync` | Read new lines from your agents’ sessions |
| `watch` | Keep reading sessions until you press Control-C |
| `sleep` | Fold copies, fade unused memories and fill the review list |

## Share

| Command | What it does |
|---|---|
| `synapse` | Review, approve, push, pull, ask and pair, chosen with `--action` |

## Modes

| Command | What it does |
|---|---|
| `mcp` | Run as an MCP server |
| `tui` | Print a one-line summary |

## Options you will use most

| Option | Used by | Meaning |
|---|---|---|
| `--query` | `search`, `why`, `fix` | What to look for |
| `--budget-tokens` | `search`, `why`, `fix`, `briefing` | The most tokens to return |
| `--kind` | `remember` | One of the [six kinds](kinds) |
| `--path` | `remember` | The file that the memory is about |
| `--error-sig` | `remember`, `briefing` | The error code |
| `--ring` | `remember` | [Who may see it](sharing#the-four-rings), from 0 to 3 |
| `--vault` | `remember`, `search` | [Which vault](vaults) |
| `--id` | `get`, `pin`, `forget`, `graduate` | The memory’s id |

## Read sessions in the background

Install a reader that starts when you log in. We have not tested this option:

```sh
ferro-memories watch --install-launch-agent true
```

Use `--uninstall-launch-agent true` to remove it.
