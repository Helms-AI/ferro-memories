# Freshness: is it still true?

Each memory knows its commit and its file, so Git can show when it went out of date.

| Mark | Meaning | What to do |
|---|---|---|
| `fresh` | The file has not changed since | Trust it |
| `aged` | Old, and not checked lately | Read it with care |
| `drifted(2)` | Files that it names have changed. The number counts them. | Check it, then replace or keep it |
| `orphaned` | The file is gone, or a newer memory replaced it | Do not rely on it |

## Check a project

1. Open the app on your project.
2. Select **Overview**.
3. Select **Check Git Freshness**.

In our sample project we changed one file and deleted another. Two memories became `drifted(1)` and one became `orphaned`. Four stayed `fresh`.

In version 0.1.0 only the app makes this check. The command and your agents see the result of the last one. See [limits](limits).

## Give every memory a file

A memory without `--path` has nothing to compare, so it cannot drift.
