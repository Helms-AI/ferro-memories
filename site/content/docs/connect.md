# Connect your agents

Give Claude Code, Codex or any MCP client the same memory.

## With the plugin

The [install page](install) has one line each for Claude Code and Codex. The plugin brings the tools and a short guide that teaches the agent when to use them.

## With any MCP client

Start the server with `ferro-memories mcp`. Most clients take an entry like this:

```json
{
  "mcpServers": {
    "ferro-memories": {
      "command": "ferro-memories",
      "args": ["mcp"]
    }
  }
}
```

It offers 20 tools. Each [command](commands) has one with the same name, such as `memories_search`.

## With the app

Open **Harnesses**. The app lists the coding agents on your Mac and shows the exact change it would make to each one’s settings. Nothing is written until you select **Install Selected Diff**, and it keeps a backup.

## Read past sessions

```sh
ferro-memories sync
```

This reads the session files that your agents already keep. It remembers where it stopped, so the next run reads only new lines.

When a command failed and then worked, the pair becomes a fix. We tested this with one check that failed four times and printed about 400 lines. One memory came out:

```text
VERIFIED FIX (G004): Recomputed the SHA-256 digests in plugger.lock. G004 is gone.
```

A session that ends without success leaves no fix behind.

## How agents should use it

1. Call `memories_briefing` at the start.
2. Call `memories_search` or `memories_fix` when stuck.
3. Call `memories_get` only for a memory worth reading in full.
4. Call `memories_remember` after a fix has been checked.
