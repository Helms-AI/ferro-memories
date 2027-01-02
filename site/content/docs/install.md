# Install FerroMemories

Add it to your coding agent, download the Mac app, or take the command alone.

You need a Mac with Apple silicon and macOS 14 or later. Version 0.1.0 has no ready-made download for Intel Macs, Linux or Windows.

## Claude Code

```sh
claude plugin marketplace add Helms-AI/ferro-marketplace && claude plugin install ferro-memories@ferro
```

Start a new session. Your agent now has 20 tools whose names begin with `memories_`.

## Codex

```sh
codex plugin marketplace add Helms-AI/ferro-marketplace && codex plugin add ferro-memories@ferro
```

## The Mac app

```sh
curl -fLO https://github.com/Helms-AI/ferro-memories/releases/download/v0.1.0/FerroMemories-0.1.0-arm64.dmg && open FerroMemories-0.1.0-arm64.dmg
```

Drag FerroMemories to Applications. Apple has notarised the app, so it opens without a warning.

To check the download first, compare it with the [published checksums](https://github.com/Helms-AI/ferro-memories/releases/download/v0.1.0/SHA256SUMS.txt):

```sh
shasum -a 256 FerroMemories-0.1.0-arm64.dmg
```

## The command alone

```sh
curl -fsSLo ferro-memories https://raw.githubusercontent.com/Helms-AI/ferro-marketplace/main/plugins/ferro-memories/runtime/ferro-memories-macos-arm64 && chmod +x ferro-memories && ./ferro-memories --version
```

It prints `ferro-memories 0.1.0`. Move the file to a folder on your `PATH`. The other pages assume that you did.

## Where your memories are

Everything is in `~/.ferro-memories`. The app, the command and every agent share that one folder.

## Remove it

```sh
claude plugin uninstall ferro-memories@ferro
```

Your memories stay. To delete them too, delete `~/.ferro-memories`. You cannot undo that.
