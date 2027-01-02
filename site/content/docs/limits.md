# Limits of version 0.1.0

What does not work yet, so that you can plan around it.

| Limit | What to do |
|---|---|
| Only Macs with Apple silicon have a ready download | Build from [source](https://github.com/Helms-AI/ferro-memories) elsewhere |
| Only the app compares memories with Git. The command repeats the last result. | Select **Check Git Freshness** in the app |
| `synapse --action pull` fetches shared memories, but `search` does not find them | Use `synapse --action ask` |
| `route-explain` skips the project’s own rules when the path is relative | Give the whole path |
| `--lens repo` loses memories saved before the project had a Git remote | Use `--lens auto` |
| `tui` prints a summary and has no interactive screen | Use the app |
| `sleep` ages memories by 30 days each time it runs | Add `--elapsed-days 0` |
| Two memories that say the same thing in different words are both kept | `forget` or `supersede` one |

We found these by running the release on a sample project, not by reading the plan.

## What we did not test

- Sharing over NATS, a direct link or cloud storage
- Pairing two Macs
- Windows and Linux
- Online search models

## Report a problem

Open an issue on [GitHub](https://github.com/Helms-AI/ferro-memories/issues). Include the output of `ferro-memories status`. It holds counts, not your memories.
